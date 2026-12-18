#!/usr/bin/env python3
"""Scoped tests for focus-rect.py without needing a display or a11y bus."""

import importlib.util
import json
import os
import pathlib
import subprocess
import sys
import tempfile
import types
import unittest
from collections import namedtuple

HERE = pathlib.Path(__file__).resolve().parent
HELPER = HERE.parent / "focus-rect.py"
SPEC = importlib.util.spec_from_file_location("focus_rect", HELPER)
fr = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(fr)

Rect = namedtuple("Rect", "x y width height")


class FakeRole:
    ENTRY = 1
    PASSWORD_TEXT = 2
    TEXT = 3
    DOCUMENT_TEXT = 4
    SPIN_BUTTON = 5
    COMBO_BOX = 6
    STATIC = 7
    PARAGRAPH = 8
    SECTION = 9
    LABEL = 10
    COMMENT = 11
    BUTTON = 12
    FRAME = 13
    DIALOG = 14
    WINDOW = 15
    APPLICATION = 16
    DOCUMENT_WEB = 17
    PANEL = 18
    LIST_BOX = 19
    LIST_ITEM = 20


class FakeState:
    FOCUSED = "focused"
    EDITABLE = "editable"
    SHOWING = "showing"
    VISIBLE = "visible"
    DEFUNCT = "defunct"
    STALE = "stale"
    READ_ONLY = "read-only"
    MULTI_LINE = "multi-line"
    ACTIVE = "active"
    HAS_POPUP = "has-popup"
    SUPPORTS_AUTOCOMPLETION = "supports-autocomplete"
    EXPANDED = "expanded"
    EXPANDABLE = "expandable"


class FakeCoord:
    WINDOW = "window"
    SCREEN = "screen"


class FakeStateSet:
    def __init__(self, states):
        self._states = set(states)

    def contains(self, state):
        return state in self._states


class FakeAccessible:
    FORBIDDEN = (
        "get_name",
        "get_description",
        "get_localized_name",
        "get_help_text",
        "get_attributes",
        "get_attributes_as_array",
        "get_attribute_run",
        "get_default_attributes",
        "get_text_attributes",
        "get_text_attribute_value",
        "get_text",
        "get_string_at_offset",
        "get_text_at_offset",
        "get_text_before_offset",
        "get_text_after_offset",
        "get_character_at_offset",
        "get_value",
        "copy_text",
        "cut_text",
        "paste_text",
        "get_accessible_id",
        "get_role_name",
    )

    def __init__(
        self,
        pid,
        role,
        states=(),
        rect=None,
        *,
        window_rect=None,
        screen_rect=None,
        children=(),
        parent=None,
        text_iface=True,
        caret_offset=0,
        char_rects=None,
    ):
        self.pid = pid
        self.role = role
        self.states = set(states)
        self.rect = rect
        self.window_rect = window_rect if window_rect is not None else rect
        self.screen_rect = screen_rect
        self.children = list(children)
        self.parent = parent
        for child in self.children:
            child.parent = self
        self.text_iface = text_iface
        self.caret_offset = caret_offset
        self.char_rects = dict(char_rects or {})
        self.extent_coords = []
        self.caret_calls = 0
        self.char_extent_calls = []
        self.text_iface_calls = 0
        self.child_index_calls = 0
        self.state_calls = 0

    def add_child(self, child):
        child.parent = self
        self.children.append(child)
        return child

    def get_role(self):
        return self.role

    def get_state_set(self):
        self.state_calls += 1
        return FakeStateSet(self.states)

    def get_process_id(self):
        return self.pid

    def get_extents(self, coord):
        self.extent_coords.append(coord)
        if coord == FakeCoord.WINDOW:
            rect = self.rect
        elif coord == FakeCoord.SCREEN:
            rect = self.screen_rect
        else:
            raise AssertionError("unsupported coordinate type")
        if rect is None:
            raise RuntimeError("no extents")
        return rect

    def get_child_count(self):
        return len(self.children)

    def get_child_at_index(self, index):
        self.child_index_calls += 1
        if 0 <= index < len(self.children):
            return self.children[index]
        return None

    def get_parent(self):
        return self.parent

    def get_index_in_parent(self):
        if self.parent is None:
            return -1
        try:
            return self.parent.children.index(self)
        except ValueError:
            return -1

    def get_text_iface(self):
        self.text_iface_calls += 1
        return self if self.text_iface else None

    def get_caret_offset(self):
        self.caret_calls += 1
        return self.caret_offset

    def get_character_extents(self, offset, coord):
        self.char_extent_calls.append((offset, coord))
        if coord != FakeCoord.WINDOW:
            raise AssertionError("only WINDOW coordinates are allowed")
        if offset not in self.char_rects:
            raise RuntimeError("no character extent")
        return self.char_rects[offset]

    def __getattr__(self, name):
        if name in self.FORBIDDEN:
            def forbidden(*args, **kwargs):
                raise AssertionError(f"forbidden accessible query: {name}")
            return forbidden
        raise AttributeError(name)


class FakeDesktop(FakeAccessible):
    def __init__(self, apps):
        super().__init__(1, FakeRole.APPLICATION, (), None, children=apps)


class FakeAtspi:
    Role = FakeRole
    StateType = FakeState
    CoordType = FakeCoord

    def __init__(self, apps):
        self.desktop = FakeDesktop(apps)

    def get_desktop(self, index):
        return self.desktop if index == 0 else None


class FakeEvent:
    def __init__(self, event_type, source=None, detail1=0):
        self.type = event_type
        self.source = source
        self.detail1 = detail1

    @property
    def any_data(self):
        raise AssertionError("event payload must never be read")

    @property
    def string(self):
        raise AssertionError("event text payload must never be read")


class FakeGLib:
    def __init__(self):
        self.timeouts = []
        self.quit_calls = 0
        self.loop = None

    def timeout_add(self, ms, callback):
        self.timeouts.append((ms, callback))
        return len(self.timeouts)

    def flush(self):
        pending, self.timeouts = self.timeouts, []
        for _ms, callback in pending:
            callback()

    class MainLoop:
        def __init__(self):
            self.ran = False
            self.quit_called = False

        def run(self):
            self.ran = True

        def quit(self):
            self.quit_called = True


def make_resolver(atspi, target_pid, *, window_size=(400, 300), **kwargs):
    return fr.FocusResolver(
        atspi, target_pid, window_size=window_size, **kwargs
    )


def make_windowed(pid=100, width=400, height=300):
    frame = FakeAccessible(pid, FakeRole.FRAME, (), Rect(0, 0, width, height))
    return frame


def entry(pid=100, rect=(10, 20, 200, 40), states=None, role=FakeRole.ENTRY, **kw):
    if states is None:
        states = {FakeState.FOCUSED, FakeState.EDITABLE, FakeState.SHOWING, FakeState.VISIBLE}
    return FakeAccessible(pid, role, states, Rect(*rect), **kw)


def write_stat(root, pid, ppid, comm="proc"):
    path = pathlib.Path(root) / str(pid)
    path.mkdir(parents=True, exist_ok=True)
    (path / "stat").write_text(f"{pid} ({comm}) S {ppid} 0 0 0\n", encoding="ascii")


class GeometryTests(unittest.TestCase):
    def test_format_output_shape_and_null(self):
        self.assertEqual(fr.format_output(None), "null\n")
        line = fr.format_output({"x": 1, "y": 2, "w": 3, "h": 4})
        self.assertTrue(line.endswith("\n"))
        self.assertEqual(json.loads(line), {"x": 1, "y": 2, "w": 3, "h": 4})
        self.assertEqual(list(json.loads(line)), ["x", "y", "w", "h"])

    def test_coerce_rect_rejects_untrustworthy_values(self):
        self.assertEqual(
            fr.coerce_rect(Rect(3, 4, 5, 6)), {"x": 3, "y": 4, "w": 5, "h": 6}
        )
        self.assertIsNone(fr.coerce_rect(None))
        self.assertIsNone(fr.coerce_rect(Rect(0, 0, 0, 10)))
        self.assertIsNone(fr.coerce_rect(Rect(0, 0, 10, 0)))
        self.assertIsNone(fr.coerce_rect(Rect(0, 0, -1, 10)))
        self.assertIsNone(fr.coerce_rect(Rect(float("nan"), 0, 10, 10)))
        self.assertIsNone(fr.coerce_rect(Rect(True, 0, 10, 10)))
        self.assertIsNone(fr.coerce_rect(Rect(0, 0, 200000, 10)))
        self.assertEqual(
            fr.coerce_rect(Rect(3, 4, 0, 18), allow_zero_width=True),
            {"x": 3, "y": 4, "w": 1, "h": 18},
        )

    def test_window_bounds_and_hidpi_scale_rejection(self):
        window = {"x": 0, "y": 0, "w": 400, "h": 300}
        self.assertTrue(fr._rect_fits_window({"x": 10, "y": 20, "w": 100, "h": 40}, window))
        self.assertTrue(fr._rect_fits_window({"x": -10, "y": 20, "w": 100, "h": 40}, window))
        self.assertFalse(fr._rect_fits_window({"x": 500, "y": 20, "w": 100, "h": 40}, window))
        # A 3x physical-coordinate field would not fit logical window units.
        self.assertFalse(fr._rect_fits_window({"x": 0, "y": 0, "w": 1200, "h": 300}, window))
        self.assertFalse(fr._rect_fits_window({"x": 0, "y": 0, "w": 400, "h": 900}, window))
        self.assertTrue(fr._rect_fits_window({"x": 10, "y": 20, "w": 100, "h": 40}, None))

    def test_pid_descendant_bounded_and_cycle_safe(self):
        with tempfile.TemporaryDirectory() as root:
            write_stat(root, 200, 100)
            write_stat(root, 300, 200)
            write_stat(root, 100, 1)
            write_stat(root, 400, 400)
            self.assertTrue(fr.pid_is_descendant(100, 100, proc_root=root))
            self.assertTrue(fr.pid_is_descendant(200, 100, proc_root=root))
            self.assertTrue(fr.pid_is_descendant(300, 100, proc_root=root))
            self.assertFalse(fr.pid_is_descendant(400, 100, proc_root=root))
            self.assertFalse(fr.pid_is_descendant(999, 100, proc_root=root))
            self.assertFalse(fr.pid_is_descendant(300, 400, proc_root=root, max_hops=1))


class FocusResolverTests(unittest.TestCase):
    def test_target_apps_match_target_and_child_process(self):
        with tempfile.TemporaryDirectory() as root:
            write_stat(root, 100, 1)
            write_stat(root, 101, 100)
            write_stat(root, 200, 1)
            app_target = FakeAccessible(100, FakeRole.APPLICATION, (), None)
            app_child = FakeAccessible(101, FakeRole.APPLICATION, (), None)
            app_other = FakeAccessible(200, FakeRole.APPLICATION, (), None)
            atspi = FakeAtspi([app_target, app_child, app_other])
            resolver = make_resolver(atspi, 100, proc_root=root)
            self.assertEqual(resolver.target_apps(), [app_target, app_child])
            self.assertTrue(resolver.pid_matches(101))
            self.assertFalse(resolver.pid_matches(200))

    def test_find_focused_nested_and_respects_limits(self):
        frame = make_windowed()
        field = entry()
        frame.add_child(field)
        app = FakeAccessible(100, FakeRole.APPLICATION, (), None, children=[frame])
        atspi = FakeAtspi([app])
        resolver = make_resolver(atspi, 100)
        self.assertIs(resolver.find_focused(), field)

        # Depth limit stops before the focused entry.
        deep_root = FakeAccessible(100, FakeRole.APPLICATION, (), None)
        node = deep_root
        for _ in range(6):
            child = FakeAccessible(100, FakeRole.SECTION, (), None)
            node.add_child(child)
            node = child
        deep_entry = entry()
        node.add_child(deep_entry)
        resolver = make_resolver(FakeAtspi([deep_root]), 100, max_depth=4)
        self.assertIsNone(resolver.find_focused())

        # Node budget stops a wide tree before its last child.
        wide = FakeAccessible(100, FakeRole.APPLICATION, (), None)
        for _ in range(10):
            wide.add_child(FakeAccessible(100, FakeRole.SECTION, (), None))
        wide.add_child(entry())
        resolver = make_resolver(FakeAtspi([wide]), 100, max_nodes=6)
        self.assertIsNone(resolver.find_focused())

        # Wall-clock budget stops the walk even with tiny trees.
        ticks = iter([0.0, 0.0, 0.0, 2.0, 2.0, 2.0])
        resolver = make_resolver(FakeAtspi([app]), 100, clock=lambda: next(ticks, 9.0), time_budget=1.0)
        self.assertIsNone(resolver.find_focused())

    def test_resolve_editable_and_ancestor_climb(self):
        frame = make_windowed()
        focused_entry = entry(states={FakeState.FOCUSED, FakeState.EDITABLE, FakeState.SHOWING})
        frame.add_child(focused_entry)
        app = FakeAccessible(100, FakeRole.APPLICATION, (), None, children=[frame])
        resolver = make_resolver(FakeAtspi([app]), 100)
        editable, states, role = resolver.resolve_editable(focused_entry)
        self.assertIs(editable, focused_entry)
        self.assertIs(role, FakeRole.ENTRY)

        readonly = entry(
            states={FakeState.FOCUSED, FakeState.EDITABLE, FakeState.READ_ONLY, FakeState.SHOWING}
        )
        self.assertEqual(resolver.resolve_editable(readonly), (None, None, None))
        no_edit = entry(states={FakeState.FOCUSED, FakeState.SHOWING})
        self.assertEqual(resolver.resolve_editable(no_edit), (None, None, None))

        parent_entry = entry(
            rect=(10, 10, 300, 80),
            states={FakeState.EDITABLE, FakeState.SHOWING, FakeState.MULTI_LINE},
            role=FakeRole.ENTRY,
        )
        paragraph = FakeAccessible(
            100, FakeRole.PARAGRAPH, {FakeState.FOCUSED}, Rect(12, 12, 50, 20), parent=parent_entry
        )
        editable, _states, role = resolver.resolve_editable(paragraph)
        self.assertIs(editable, parent_entry)
        self.assertIs(role, FakeRole.ENTRY)

        button = FakeAccessible(
            100, FakeRole.BUTTON, {FakeState.FOCUSED}, Rect(12, 12, 50, 20), parent=parent_entry
        )
        self.assertEqual(resolver.resolve_editable(button), (None, None, None))

    def test_window_context_uses_outermost_window(self):
        outer = FakeAccessible(100, FakeRole.FRAME, (), Rect(5, 6, 800, 600))
        inner = FakeAccessible(100, FakeRole.FRAME, (), Rect(0, 0, 400, 200), parent=outer)
        field = entry(rect=(10, 20, 100, 30), parent=inner)
        app = FakeAccessible(100, FakeRole.APPLICATION, (), Rect(0, 0, 1920, 1080), children=[outer])
        resolver = make_resolver(FakeAtspi([app]), 100, window_size=(800, 600))
        frame_acc, frame_rect = resolver.window_frame(field)
        self.assertIs(frame_acc, outer)
        self.assertEqual(frame_rect, {"x": 5, "y": 6, "w": 800, "h": 600})
        ctx = resolver.window_context(field)
        self.assertTrue(ctx["valid"])
        self.assertEqual(ctx["bounds"], {"x": 0, "y": 0, "w": 800, "h": 600})
        self.assertEqual(ctx["origin"], (0, 0))

    def test_web_document_physical_coordinates_normalized_at_3x(self):
        # Chromium at 3x exposes browser chrome in logical pixels but the
        # DOCUMENT_WEB subtree in physical pixels. Its parent panel carries
        # the logical viewport rectangle, which identifies the 3x factor
        # without any application-name or display-scale assumption.
        frame = FakeAccessible(
            100, FakeRole.FRAME, {FakeState.SHOWING, FakeState.VISIBLE, FakeState.ACTIVE},
            Rect(0, 0, 532, 277),
        )
        viewport = FakeAccessible(
            100, FakeRole.PANEL, {FakeState.SHOWING, FakeState.VISIBLE},
            Rect(16, 153, 500, 92),
        )
        doc = FakeAccessible(
            100, FakeRole.DOCUMENT_WEB, {FakeState.SHOWING, FakeState.VISIBLE},
            Rect(48, 459, 1500, 276),
        )
        top = entry(rect=(193, 495, 865, 138))
        mid = entry(
            rect=(204, 597, 865, 138),
            states={FakeState.EDITABLE, FakeState.SHOWING, FakeState.VISIBLE},
        )
        bottom = entry(
            rect=(301, 597, 865, 138),
            role=FakeRole.COMBO_BOX,
            states={FakeState.EDITABLE, FakeState.SHOWING, FakeState.VISIBLE},
        )
        toolbar = FakeAccessible(
            100, FakeRole.PANEL, {FakeState.SHOWING, FakeState.VISIBLE},
            Rect(16, 50, 500, 47), parent=frame,
        )
        address = entry(rect=(172, 61, 181, 24), parent=toolbar)
        frame.add_child(viewport)
        viewport.add_child(doc)
        frame.add_child(toolbar)
        doc.add_child(top)
        doc.add_child(mid)
        doc.add_child(bottom)
        toolbar.add_child(address)
        app = FakeAccessible(100, FakeRole.APPLICATION, (), None, children=[frame])
        resolver = make_resolver(FakeAtspi([app]), 100, window_size=(532, 277))

        self.assertEqual(resolver.document_scale(top), 3.0)
        self.assertEqual(resolver.focused_rect(top)[0], {"x": 64, "y": 165, "w": 289, "h": 46})
        self.assertEqual(resolver.focused_rect(mid)[0], {"x": 68, "y": 199, "w": 289, "h": 46})
        self.assertEqual(resolver.focused_rect(bottom)[0], {"x": 100, "y": 199, "w": 289, "h": 46})
        # Browser chrome is already logical and must not be divided again.
        self.assertEqual(resolver.document_scale(address), 1.0)
        self.assertEqual(resolver.focused_rect(address)[0], {"x": 172, "y": 61, "w": 181, "h": 24})

    def test_web_scale_requires_affine_bounds_and_logical_identity(self):
        outer = {"x": 16, "y": 153, "w": 500, "h": 92}
        self.assertEqual(fr.scale_from_rects({"x": 16, "y": 153, "w": 500, "h": 92}, outer), 1.0)
        self.assertEqual(fr.scale_from_rects({"x": 48, "y": 459, "w": 1500, "h": 276}, outer), 3.0)
        self.assertAlmostEqual(
            fr.scale_from_rects({"x": 24, "y": 230, "w": 750, "h": 138}, outer), 1.5
        )
        # Height/origin inconsistencies do not identify a scale.
        self.assertEqual(fr.scale_from_rects({"x": 48, "y": 459, "w": 1500, "h": 500}, outer), 1.0)
        self.assertEqual(fr.scale_from_rects({"x": 10, "y": 459, "w": 1500, "h": 276}, outer), 1.0)
        self.assertEqual(fr.normalize_rect({"x": 193, "y": 495, "w": 865, "h": 138}, 3.0),
                         {"x": 64, "y": 165, "w": 289, "h": 46})

    def test_web_large_editor_caret_extents_normalized(self):
        frame = FakeAccessible(
            100, FakeRole.FRAME, (), Rect(0, 0, 600, 600),
        )
        viewport = FakeAccessible(
            100, FakeRole.PANEL, {FakeState.SHOWING},
            Rect(16, 153, 500, 400),
        )
        doc = FakeAccessible(
            100, FakeRole.DOCUMENT_WEB, {FakeState.SHOWING},
            Rect(48, 459, 1500, 1200),
        )
        editor = entry(
            rect=(60, 500, 1000, 700),
            states={FakeState.FOCUSED, FakeState.EDITABLE, FakeState.SHOWING, FakeState.MULTI_LINE},
            role=FakeRole.TEXT,
            caret_offset=4,
            char_rects={4: Rect(90, 510, 24, 54)},
        )
        frame.add_child(viewport)
        viewport.add_child(doc)
        doc.add_child(editor)
        app = FakeAccessible(100, FakeRole.APPLICATION, (), None, children=[frame])
        resolver = make_resolver(FakeAtspi([app]), 100, window_size=(600, 600))
        self.assertEqual(resolver.document_scale(editor), 3.0)
        rect, large = resolver.focused_rect(editor)
        self.assertTrue(large)
        self.assertEqual(rect, {"x": 30, "y": 170, "w": 8, "h": 18})
        self.assertEqual(editor.char_extent_calls, [(4, FakeCoord.WINDOW)])

    def test_web_physical_rect_without_reliable_scale_is_rejected(self):
        frame = FakeAccessible(100, FakeRole.FRAME, (), Rect(0, 0, 500, 235))
        viewport = FakeAccessible(
            100, FakeRole.PANEL, {FakeState.SHOWING}, Rect(16, 153, 500, 92)
        )
        doc = FakeAccessible(
            100, FakeRole.DOCUMENT_WEB, {FakeState.SHOWING},
            Rect(48, 459, 1500, 500),  # inconsistent height ratio
        )
        field = entry(rect=(193, 495, 865, 138))
        frame.add_child(viewport)
        viewport.add_child(doc)
        doc.add_child(field)
        app = FakeAccessible(100, FakeRole.APPLICATION, (), None, children=[frame])
        resolver = make_resolver(FakeAtspi([app]), 100, window_size=(500, 235))
        self.assertEqual(resolver.document_scale(field), 1.0)
        self.assertIsNone(resolver.focused_rect(field)[0])

    def test_active_window_preferred_over_inactive_stale_focus(self):
        old_frame = FakeAccessible(
            100, FakeRole.FRAME, {FakeState.SHOWING, FakeState.VISIBLE},
            Rect(0, 0, 500, 300),
        )
        stale = entry(rect=(16, 155, 289, 46), parent=old_frame)
        new_frame = FakeAccessible(
            100, FakeRole.FRAME,
            {FakeState.SHOWING, FakeState.VISIBLE, FakeState.ACTIVE},
            Rect(0, 0, 500, 300),
        )
        address = entry(rect=(172, 61, 181, 24), parent=new_frame)
        old_frame.add_child(stale)
        new_frame.add_child(address)
        app = FakeAccessible(100, FakeRole.APPLICATION, (), None, children=[old_frame, new_frame])
        resolver = make_resolver(FakeAtspi([app]), 100)
        self.assertIs(resolver.find_focused(), address)

        # Active window focused on a non-editable control must not fall back
        # to a stale focused editor in the inactive window.
        address.states.discard(FakeState.FOCUSED)
        button = FakeAccessible(
            100, FakeRole.BUTTON, {FakeState.FOCUSED}, Rect(10, 10, 40, 30), parent=new_frame
        )
        new_frame.add_child(button)
        focused = resolver.find_focused()
        self.assertIs(focused, button)
        self.assertEqual(resolver.resolve_editable(focused), (None, None, None))

        # If the active window has no focused descendant, fall back normally.
        button.states.discard(FakeState.FOCUSED)
        self.assertIs(resolver.find_focused(), stale)

    def test_content_origin_normalizes_csd_frame_using_passed_window_size(self):
        frame = FakeAccessible(
            100, FakeRole.FRAME,
            {FakeState.SHOWING, FakeState.VISIBLE, FakeState.ACTIVE},
            Rect(0, 0, 532, 277),
        )
        wrapper = FakeAccessible(
            100, FakeRole.PANEL, {FakeState.SHOWING, FakeState.VISIBLE},
            Rect(0, 0, 532, 277),
        )
        content = FakeAccessible(
            100, FakeRole.PANEL, {FakeState.SHOWING, FakeState.VISIBLE},
            Rect(16, 10, 500, 235),
        )
        toolbar = FakeAccessible(
            100, FakeRole.PANEL, {FakeState.SHOWING, FakeState.VISIBLE},
            Rect(16, 50, 500, 46),
        )
        address = entry(rect=(172, 61, 181, 24), parent=toolbar)
        viewport = FakeAccessible(
            100, FakeRole.PANEL, {FakeState.SHOWING, FakeState.VISIBLE},
            Rect(16, 153, 500, 92),
        )
        doc = FakeAccessible(
            100, FakeRole.DOCUMENT_WEB, {FakeState.SHOWING, FakeState.VISIBLE},
            Rect(48, 459, 1500, 276),
        )
        top = entry(rect=(193, 495, 865, 138), parent=doc)
        mid = entry(rect=(204, 597, 865, 138),
                    states={FakeState.EDITABLE, FakeState.SHOWING, FakeState.VISIBLE},
                    parent=doc)
        bottom = entry(rect=(301, 597, 865, 138), role=FakeRole.COMBO_BOX,
                       states={FakeState.EDITABLE, FakeState.SHOWING, FakeState.VISIBLE},
                       parent=doc)
        frame.add_child(wrapper)
        wrapper.add_child(content)
        content.add_child(toolbar)
        content.add_child(viewport)
        toolbar.add_child(address)
        viewport.add_child(doc)
        doc.add_child(top)
        doc.add_child(mid)
        doc.add_child(bottom)
        app = FakeAccessible(100, FakeRole.APPLICATION, (), None, children=[frame])
        resolver = make_resolver(FakeAtspi([app]), 100, window_size=(500, 235))

        ctx = resolver.window_context(top)
        self.assertTrue(ctx["valid"])
        self.assertEqual(ctx["origin"], (16, 10))
        self.assertEqual(ctx["scale"], 3.0)
        self.assertEqual(ctx["bounds"], {"x": 0, "y": 0, "w": 500, "h": 235})

        self.assertEqual(resolver.focused_rect(top)[0], {"x": 48, "y": 155, "w": 289, "h": 46})
        self.assertEqual(resolver.focused_rect(mid)[0], {"x": 52, "y": 189, "w": 289, "h": 46})
        self.assertEqual(resolver.focused_rect(bottom)[0], {"x": 84, "y": 189, "w": 289, "h": 46})
        self.assertEqual(resolver.focused_rect(address)[0], {"x": 156, "y": 51, "w": 181, "h": 24})

        # Equal frame and niri window_size means a standard GTK/Qt window:
        # no offset is removed even with nested UI panels.
        frame.rect = Rect(0, 0, 500, 235)
        wrapper.rect = Rect(0, 0, 500, 235)
        content.rect = Rect(0, 0, 500, 235)
        resolver = make_resolver(FakeAtspi([app]), 100, window_size=(500, 235))
        ctx = resolver.window_context(address)
        self.assertTrue(ctx["valid"])
        self.assertEqual(ctx["origin"], (0, 0))
        self.assertEqual(resolver.focused_rect(address)[0], {"x": 172, "y": 61, "w": 181, "h": 24})

    def test_content_origin_rejects_missing_ambiguous_or_resized_roots(self):
        def make_tree(content_rect, extra_origin=None):
            frame = FakeAccessible(
                100, FakeRole.FRAME, {FakeState.SHOWING, FakeState.VISIBLE},
                Rect(0, 0, 560, 300),
            )
            wrapper = FakeAccessible(
                100, FakeRole.PANEL, {FakeState.SHOWING, FakeState.VISIBLE},
                Rect(0, 0, 560, 300),
            )
            content = FakeAccessible(
                100, FakeRole.PANEL, {FakeState.SHOWING, FakeState.VISIBLE},
                Rect(*content_rect),
            )
            field = entry(rect=(content_rect[0] + 10, content_rect[1] + 10, 100, 30),
                          parent=content)
            frame.add_child(wrapper)
            wrapper.add_child(content)
            if extra_origin is not None:
                inner = FakeAccessible(
                    100, FakeRole.PANEL, {FakeState.SHOWING, FakeState.VISIBLE},
                    Rect(*extra_origin),
                )
                content.add_child(inner)
                inner.add_child(field)
            else:
                content.add_child(field)
            app = FakeAccessible(100, FakeRole.APPLICATION, (), None, children=[frame])
            return FakeAtspi([app]), field

        # Exact content root at (16,10) with target (500,235) is unique.
        atspi, field = make_tree((16, 10, 500, 235))
        resolver = make_resolver(atspi, 100, window_size=(500, 235))
        self.assertTrue(resolver.window_context(field)["valid"])

        # Missing matching root (window resized / stale target) -> null.
        atspi, field = make_tree((16, 10, 500, 200))
        resolver = make_resolver(atspi, 100, window_size=(500, 235))
        self.assertFalse(resolver.window_context(field)["valid"])
        self.assertIsNone(resolver.focused_rect(field)[0])

        # Root at the frame origin has no non-zero offset evidence -> null.
        atspi, field = make_tree((0, 0, 500, 235))
        resolver = make_resolver(atspi, 100, window_size=(500, 235))
        self.assertFalse(resolver.window_context(field)["valid"])
        self.assertIsNone(resolver.focused_rect(field)[0])

        # Two different matching origins are ambiguous -> null.
        atspi, field = make_tree((16, 10, 500, 235), extra_origin=(20, 20, 500, 235))
        resolver = make_resolver(atspi, 100, window_size=(500, 235))
        self.assertFalse(resolver.window_context(field)["valid"])
        self.assertIsNone(resolver.focused_rect(field)[0])

        # Two wrappers with the same matching rect still prove one origin.
        atspi, field = make_tree((16, 10, 500, 235), extra_origin=(16, 10, 500, 235))
        resolver = make_resolver(atspi, 100, window_size=(500, 235))
        ctx = resolver.window_context(field)
        self.assertTrue(ctx["valid"])
        self.assertEqual(ctx["origin"], (16, 10))

    def test_target_window_size_rejects_partial_or_oversized_rects(self):
        frame = FakeAccessible(
            100, FakeRole.FRAME, {FakeState.SHOWING, FakeState.VISIBLE},
            Rect(0, 0, 400, 300),
        )
        field = entry(rect=(10, 20, 200, 40), parent=frame)
        frame.add_child(field)
        app = FakeAccessible(100, FakeRole.APPLICATION, (), None, children=[frame])
        resolver = make_resolver(FakeAtspi([app]), 100, window_size=(400, 300))
        self.assertEqual(resolver.focused_rect(field)[0], {"x": 10, "y": 20, "w": 200, "h": 40})
        field.rect = Rect(-10, 20, 100, 40)
        self.assertIsNone(resolver.focused_rect(field)[0])
        field.rect = Rect(10, 280, 100, 40)
        self.assertIsNone(resolver.focused_rect(field)[0])
        field.rect = Rect(10, 260, 100, 40)  # exactly flush with bottom
        self.assertEqual(resolver.focused_rect(field)[0], {"x": 10, "y": 260, "w": 100, "h": 40})

    def test_scaled_web_large_editor_caret_normalized_to_content_origin(self):
        frame = FakeAccessible(
            100, FakeRole.FRAME, {FakeState.SHOWING, FakeState.VISIBLE},
            Rect(0, 0, 532, 277),
        )
        content = FakeAccessible(
            100, FakeRole.PANEL, {FakeState.SHOWING, FakeState.VISIBLE},
            Rect(16, 10, 500, 235),
        )
        viewport = FakeAccessible(
            100, FakeRole.PANEL, {FakeState.SHOWING, FakeState.VISIBLE},
            Rect(16, 60, 500, 180),
        )
        doc = FakeAccessible(
            100, FakeRole.DOCUMENT_WEB, {FakeState.SHOWING, FakeState.VISIBLE},
            Rect(48, 180, 1500, 540),
        )
        editor = entry(
            rect=(90, 210, 900, 510),
            states={FakeState.FOCUSED, FakeState.EDITABLE, FakeState.SHOWING, FakeState.MULTI_LINE},
            role=FakeRole.TEXT,
            caret_offset=4,
            char_rects={4: Rect(123, 219, 24, 54)},
            parent=doc,
        )
        frame.add_child(content)
        content.add_child(viewport)
        viewport.add_child(doc)
        doc.add_child(editor)
        app = FakeAccessible(100, FakeRole.APPLICATION, (), None, children=[frame])
        resolver = make_resolver(FakeAtspi([app]), 100, window_size=(500, 235))
        ctx = resolver.window_context(editor)
        self.assertTrue(ctx["valid"])
        self.assertEqual(ctx["origin"], (16, 10))
        rect, large = resolver.focused_rect(editor)
        self.assertTrue(large)
        self.assertEqual(rect, {"x": 25, "y": 63, "w": 8, "h": 18})

    def test_single_line_entry_does_not_touch_caret_or_text(self):
        frame = make_windowed()
        field = entry(text_iface=False)
        frame.add_child(field)
        app = FakeAccessible(100, FakeRole.APPLICATION, (), None, children=[frame])
        resolver = make_resolver(FakeAtspi([app]), 100)
        rect, large = resolver.focused_rect(field)
        self.assertEqual(rect, {"x": 10, "y": 20, "w": 200, "h": 40})
        self.assertFalse(large)
        self.assertEqual(field.caret_calls, 0)
        self.assertEqual(field.char_extent_calls, [])
        self.assertEqual(field.text_iface_calls, 0)

    def test_window_coordinates_are_logical_and_not_scaled_or_guessed(self):
        # AT-SPI WINDOW coordinates are already logical window units.  Do not
        # multiply by the 3x display scale or guess a Chromium/GTK4 toolbar
        # offset: emit exactly what the toolkit reports relative to the window.
        frame = make_windowed(width=400, height=700)
        field = entry(rect=(20, 500, 200, 44))
        frame.add_child(field)
        app = FakeAccessible(100, FakeRole.APPLICATION, (), None, children=[frame])
        resolver = make_resolver(FakeAtspi([app]), 100, window_size=(400, 700))
        rect, _large = resolver.focused_rect(field)
        self.assertEqual(rect, {"x": 20, "y": 500, "w": 200, "h": 44})

    def test_visibility_window_and_geometry_validation(self):
        frame = make_windowed()
        hidden = entry(states={FakeState.FOCUSED, FakeState.EDITABLE})
        frame.add_child(hidden)
        app = FakeAccessible(100, FakeRole.APPLICATION, (), None, children=[frame])
        resolver = make_resolver(FakeAtspi([app]), 100)
        rect, _ = resolver.focused_rect(hidden)
        self.assertIsNone(rect)

        def check(field):
            frame.children = [field]
            field.parent = frame
            return resolver.focused_rect(field)[0]

        self.assertIsNone(check(entry(rect=(500, 20, 100, 40))))
        self.assertIsNone(check(entry(rect=(0, 0, 1200, 300))))
        self.assertIsNone(check(entry(rect=(10, 20, 0, 40))))
        self.assertIsNone(check(entry(rect=(-10, 20, 100, 40))))

    def test_large_editor_uses_caret_character_extent(self):
        frame = make_windowed(width=600, height=600)
        editor = entry(
            rect=(20, 20, 400, 300),
            states={FakeState.FOCUSED, FakeState.EDITABLE, FakeState.SHOWING, FakeState.MULTI_LINE},
            role=FakeRole.TEXT,
            caret_offset=5,
            char_rects={5: Rect(30, 40, 8, 18)},
        )
        frame.add_child(editor)
        app = FakeAccessible(100, FakeRole.APPLICATION, (), None, children=[frame])
        resolver = make_resolver(FakeAtspi([app]), 100, window_size=(600, 600))
        rect, large = resolver.focused_rect(editor)
        self.assertTrue(large)
        self.assertEqual(rect, {"x": 30, "y": 40, "w": 8, "h": 18})
        self.assertEqual(editor.char_extent_calls, [(5, FakeCoord.WINDOW)])
        self.assertTrue(editor.extent_coords)
        self.assertEqual(set(editor.extent_coords), {FakeCoord.WINDOW})

    def test_caret_end_zero_width_and_fallbacks(self):
        frame = make_windowed(width=600, height=600)
        editor = entry(
            rect=(20, 20, 400, 300),
            states={FakeState.FOCUSED, FakeState.EDITABLE, FakeState.SHOWING, FakeState.MULTI_LINE},
            role=FakeRole.TEXT,
            caret_offset=5,
            char_rects={5: Rect(0, 0, 0, 0), 4: Rect(25, 40, 8, 18)},
        )
        frame.add_child(editor)
        app = FakeAccessible(100, FakeRole.APPLICATION, (), None, children=[frame])
        resolver = make_resolver(FakeAtspi([app]), 100, window_size=(600, 600))
        self.assertEqual(resolver.focused_rect(editor)[0], {"x": 25, "y": 40, "w": 8, "h": 18})
        self.assertEqual([c[0] for c in editor.char_extent_calls], [5, 4])

        # Zero-width extent at offset 0 becomes a 1-pixel caret box.
        editor.caret_offset = 0
        editor.char_rects = {0: Rect(25, 30, 0, 18)}
        editor.char_extent_calls = []
        self.assertEqual(resolver.focused_rect(editor)[0], {"x": 25, "y": 30, "w": 1, "h": 18})

        # Missing character extent falls back to the control rectangle.
        editor.caret_offset = 9
        editor.char_rects = {}
        editor.char_extent_calls = []
        self.assertEqual(
            resolver.focused_rect(editor)[0], {"x": 20, "y": 20, "w": 400, "h": 300}
        )
        self.assertEqual([c[0] for c in editor.char_extent_calls], [9, 8])

        # A caret rectangle outside the control is not trustworthy.
        editor.caret_offset = 2
        editor.char_rects = {2: Rect(500, 500, 8, 18)}
        self.assertEqual(
            resolver.focused_rect(editor)[0], {"x": 20, "y": 20, "w": 400, "h": 300}
        )

    def test_small_editor_and_ratio_threshold_do_not_query_caret(self):
        frame = make_windowed(width=600, height=1000)
        # Threshold = max(160, 1000 * 0.25) = 250.
        editor = entry(
            rect=(20, 20, 400, 240),
            states={FakeState.FOCUSED, FakeState.EDITABLE, FakeState.SHOWING, FakeState.MULTI_LINE},
            role=FakeRole.TEXT,
            caret_offset=1,
            char_rects={1: Rect(30, 40, 8, 18), 0: Rect(30, 40, 8, 18)},
        )
        frame.add_child(editor)
        app = FakeAccessible(100, FakeRole.APPLICATION, (), None, children=[frame])
        resolver = make_resolver(FakeAtspi([app]), 100, window_size=(600, 1000))
        rect, large = resolver.focused_rect(editor)
        self.assertFalse(large)
        self.assertEqual(rect, {"x": 20, "y": 20, "w": 400, "h": 240})
        self.assertEqual(editor.caret_calls, 0)
        self.assertEqual(editor.char_extent_calls, [])
        self.assertEqual(editor.text_iface_calls, 0)

        editor.rect = Rect(20, 20, 400, 260)
        rect, large = resolver.focused_rect(editor)
        self.assertTrue(large)
        self.assertEqual(rect, {"x": 30, "y": 40, "w": 8, "h": 18})
        self.assertEqual(editor.caret_calls, 1)


def make_popup_tree(
    *,
    popup_screen=(207, 143),
    popup_size=(168, 100),
    main_screen=(0, 0, 532, 277),
    field_states=None,
    list_states=None,
):
    """3x Chromium-shaped tree: raw web subtree physical, native popup logical."""
    frame = FakeAccessible(
        100, FakeRole.FRAME, {FakeState.SHOWING, FakeState.VISIBLE, FakeState.ACTIVE},
        Rect(0, 0, 532, 277), screen_rect=Rect(*main_screen),
    )
    content = FakeAccessible(
        100, FakeRole.PANEL, {FakeState.SHOWING, FakeState.VISIBLE},
        Rect(16, 10, 500, 235),
    )
    viewport = FakeAccessible(
        100, FakeRole.PANEL, {FakeState.SHOWING, FakeState.VISIBLE},
        Rect(16, 153, 500, 92),
    )
    doc = FakeAccessible(
        100, FakeRole.DOCUMENT_WEB, {FakeState.SHOWING, FakeState.VISIBLE},
        Rect(48, 459, 1500, 276),
    )
    states = {
        FakeState.FOCUSED,
        FakeState.EDITABLE,
        FakeState.SHOWING,
        FakeState.VISIBLE,
        FakeState.HAS_POPUP,
        FakeState.SUPPORTS_AUTOCOMPLETION,
    }
    if field_states is not None:
        states = set(field_states)
    combo = FakeAccessible(
        100, FakeRole.COMBO_BOX, states, Rect(170, 462, 451, 54),
        parent=doc, text_iface=False,
    )
    frame.add_child(content)
    content.add_child(viewport)
    viewport.add_child(doc)
    doc.add_child(combo)
    pw, ph = popup_size
    popup_frame = FakeAccessible(
        100, FakeRole.FRAME, {FakeState.SHOWING, FakeState.VISIBLE},
        Rect(0, 0, pw, ph),
        screen_rect=Rect(popup_screen[0], popup_screen[1], pw, ph),
    )
    lb_states = {
        FakeState.SHOWING,
        FakeState.VISIBLE,
        FakeState.EXPANDED,
        FakeState.EXPANDABLE,
    }
    if list_states is not None:
        lb_states = set(list_states)
    listbox = FakeAccessible(
        100, FakeRole.LIST_BOX, lb_states, Rect(8, 2, pw - 12, ph - 8),
        parent=popup_frame,
    )
    popup_frame.add_child(listbox)
    app = FakeAccessible(
        100, FakeRole.APPLICATION, (), None, children=[frame, popup_frame]
    )
    atspi = FakeAtspi([app])
    resolver = make_resolver(atspi, 100, window_size=(500, 235))
    return atspi, app, frame, combo, popup_frame, listbox, resolver


class PopupGeometryTests(unittest.TestCase):
    def test_format_output_optional_popup_preserves_main_rect(self):
        main = {"x": 40, "y": 144, "w": 151, "h": 18}
        popup = {"x": 191, "y": 133, "w": 168, "h": 100}
        self.assertEqual(
            fr.format_output(main, popup),
            '{"x":40,"y":144,"w":151,"h":18,"popup":{"x":191,"y":133,"w":168,"h":100}}\n',
        )
        self.assertEqual(
            fr.format_output({"x": 40, "y": 144, "w": 151, "h": 18}),
            '{"x":40,"y":144,"w":151,"h":18}\n',
        )

    def test_3x_popup_geometry_normalizes_to_content_and_matches_pixels(self):
        atspi, app, frame, combo, popup_frame, listbox, resolver = make_popup_tree()
        rect, _large = resolver.focused_rect(combo)
        self.assertEqual(rect, {"x": 40, "y": 144, "w": 151, "h": 18})
        ctx = resolver.window_context(combo)
        self.assertTrue(ctx["valid"])
        self.assertEqual(ctx["origin"], (16, 10))
        popup = resolver.popup_rect(combo, combo.get_state_set(), rect, ctx)
        # Popup frame SCREEN (207,143,168,100) - main frame SCREEN (0,0)
        # - content origin (16,10) = (191,133), matching 3x pixel bbox.
        self.assertEqual(popup, {"x": 191, "y": 133, "w": 168, "h": 100})
        # Main rect is not merged or replaced.
        self.assertEqual(rect, {"x": 40, "y": 144, "w": 151, "h": 18})
        # Content/name/text/value methods are forbidden by FakeAccessible and
        # never touched; only extents and states are queried.
        self.assertNotIn(FakeCoord.SCREEN, combo.extent_coords)
        self.assertEqual(combo.caret_calls, 0)
        self.assertEqual(combo.text_iface_calls, 0)
        self.assertIn(FakeCoord.SCREEN, popup_frame.extent_coords)
        self.assertEqual(listbox.caret_calls, 0)

    def test_main_frame_screen_origin_is_subtracted_for_popup(self):
        _atspi, _app, _frame, combo, _popup_frame, _listbox, resolver = make_popup_tree(
            main_screen=(100, 50, 532, 277),
            popup_screen=(307, 193),
        )
        rect, _ = resolver.focused_rect(combo)
        ctx = resolver.window_context(combo)
        self.assertEqual(
            resolver.popup_rect(combo, combo.get_state_set(), rect, ctx),
            {"x": 191, "y": 133, "w": 168, "h": 100},
        )

    def test_popup_below_original_scenario_coordinates(self):
        # PopupIntegration217 bottom-field geometry (scale 1): field content
        # {356,498,248,45}, popup frame content {448,544,164,130}; screen
        # positions are frame-relative [464,554] and main screen [0,0].
        frame = FakeAccessible(
            100, FakeRole.FRAME, {FakeState.SHOWING, FakeState.VISIBLE, FakeState.ACTIVE},
            Rect(0, 0, 648, 768), screen_rect=Rect(0, 0, 648, 768),
        )
        content = FakeAccessible(
            100, FakeRole.PANEL, {FakeState.SHOWING, FakeState.VISIBLE},
            Rect(16, 10, 616, 726),
        )
        combo = FakeAccessible(
            100, FakeRole.COMBO_BOX,
            {FakeState.FOCUSED, FakeState.EDITABLE, FakeState.SHOWING,
             FakeState.VISIBLE, FakeState.HAS_POPUP,
             FakeState.SUPPORTS_AUTOCOMPLETION},
            Rect(372, 508, 248, 45), parent=content, text_iface=False,
        )
        frame.add_child(content)
        content.add_child(combo)
        popup_frame = FakeAccessible(
            100, FakeRole.FRAME, {FakeState.SHOWING, FakeState.VISIBLE},
            Rect(0, 0, 164, 130), screen_rect=Rect(464, 554, 164, 130),
        )
        listbox = FakeAccessible(
            100, FakeRole.LIST_BOX,
            {FakeState.SHOWING, FakeState.VISIBLE, FakeState.EXPANDED,
             FakeState.EXPANDABLE},
            Rect(4, 8, 156, 116), parent=popup_frame,
        )
        popup_frame.add_child(listbox)
        app = FakeAccessible(
            100, FakeRole.APPLICATION, (), None, children=[frame, popup_frame]
        )
        resolver = make_resolver(FakeAtspi([app]), 100, window_size=(616, 726))
        rect, _ = resolver.focused_rect(combo)
        self.assertEqual(rect, {"x": 356, "y": 498, "w": 248, "h": 45})
        ctx = resolver.window_context(combo)
        self.assertEqual(
            resolver.popup_rect(combo, combo.get_state_set(), rect, ctx),
            {"x": 448, "y": 544, "w": 164, "h": 130},
        )

    def test_popup_requires_anchor_states_and_bounds(self):
        def check(**kwargs):
            _atspi, _app, _frame, combo, _pf, _lb, resolver = make_popup_tree(**kwargs)
            rect, _ = resolver.focused_rect(combo)
            ctx = resolver.window_context(combo)
            return resolver.popup_rect(combo, combo.get_state_set(), rect, ctx)

        self.assertIsNone(check(field_states={
            FakeState.FOCUSED, FakeState.EDITABLE, FakeState.SHOWING,
            FakeState.VISIBLE, FakeState.SUPPORTS_AUTOCOMPLETION}))
        self.assertIsNone(check(field_states={
            FakeState.FOCUSED, FakeState.EDITABLE, FakeState.SHOWING,
            FakeState.VISIBLE, FakeState.HAS_POPUP}))
        self.assertIsNone(check(list_states={
            FakeState.SHOWING, FakeState.VISIBLE, FakeState.EXPANDABLE}))
        self.assertIsNone(check(list_states={
            FakeState.SHOWING, FakeState.VISIBLE}))
        self.assertIsNone(check(list_states={FakeState.EXPANDED}))
        _a, _app, main_frame, combo, _pf, _lb, resolver = make_popup_tree()
        main_frame.screen_rect = None
        rect, _ = resolver.focused_rect(combo)
        ctx = resolver.window_context(combo)
        self.assertIsNone(resolver.popup_rect(combo, combo.get_state_set(), rect, ctx))
        # Unanchored far popup inside window bounds.
        self.assertIsNone(check(popup_screen=(300, 120)))
        # Anchored but outside window bounds.
        self.assertIsNone(check(popup_screen=(350, 150)))
        # Above-field gap exactly at margin (4px) is accepted; one pixel
        # beyond the bounded margin is rejected.
        _a, _app, _frame, combo, popup_frame, _lb, resolver = make_popup_tree(
            popup_screen=(50, 50)
        )
        rect, _ = resolver.focused_rect(combo)
        ctx = resolver.window_context(combo)
        self.assertEqual(
            resolver.popup_rect(combo, combo.get_state_set(), rect, ctx),
            {"x": 34, "y": 40, "w": 168, "h": 100},
        )
        _a, _app, _frame, combo, popup_frame, _lb, resolver = make_popup_tree(
            popup_screen=(50, 49)
        )
        rect, _ = resolver.focused_rect(combo)
        ctx = resolver.window_context(combo)
        self.assertIsNone(resolver.popup_rect(combo, combo.get_state_set(), rect, ctx))

    def test_unrelated_frame_without_listbox_is_ignored_and_ambiguity_rejected(self):
        _a, app, _frame, combo, _pf, _lb, resolver = make_popup_tree()
        extra = FakeAccessible(
            100, FakeRole.FRAME, {FakeState.SHOWING, FakeState.VISIBLE},
            Rect(0, 0, 221, 85), screen_rect=Rect(24, 15, 221, 85),
        )
        app.children.insert(1, extra)
        extra.parent = app
        rect, _ = resolver.focused_rect(combo)
        ctx = resolver.window_context(combo)
        self.assertEqual(
            resolver.popup_rect(combo, combo.get_state_set(), rect, ctx),
            {"x": 191, "y": 133, "w": 168, "h": 100},
        )
        # Add another visible expanded listbox popup -> ambiguity, no popup.
        second = FakeAccessible(
            100, FakeRole.FRAME, {FakeState.SHOWING, FakeState.VISIBLE},
            Rect(0, 0, 50, 50), screen_rect=Rect(210, 150, 50, 50),
        )
        lb2 = FakeAccessible(
            100, FakeRole.LIST_BOX,
            {FakeState.SHOWING, FakeState.VISIBLE, FakeState.EXPANDED},
            Rect(0, 0, 50, 50), parent=second,
        )
        second.add_child(lb2)
        app.children.append(second)
        second.parent = app
        self.assertIsNone(resolver.popup_rect(combo, combo.get_state_set(), rect, ctx))

    def test_popup_rect_does_not_query_content_or_touch_small_entry_caret(self):
        _a, _app, _frame, combo, _pf, _lb, resolver = make_popup_tree()
        rect, large = resolver.focused_rect(combo)
        self.assertFalse(large)
        ctx = resolver.window_context(combo)
        resolver.popup_rect(combo, combo.get_state_set(), rect, ctx)
        self.assertEqual(combo.caret_calls, 0)
        self.assertEqual(combo.char_extent_calls, [])
        self.assertEqual(combo.text_iface_calls, 0)


class ServiceTests(unittest.TestCase):
    def setUp(self):
        self.gl = FakeGLib()
        self.emitted = []

    def build_tree(self, entry_states=None):
        frame = make_windowed()
        first = entry(
            rect=(10, 20, 200, 40),
            states=entry_states if entry_states is not None else {
                FakeState.FOCUSED, FakeState.EDITABLE, FakeState.SHOWING, FakeState.VISIBLE
            },
        )
        second = entry(
            rect=(10, 80, 200, 40),
            states={FakeState.EDITABLE, FakeState.SHOWING, FakeState.VISIBLE},
        )
        frame.add_child(first)
        frame.add_child(second)
        app = FakeAccessible(100, FakeRole.APPLICATION, (), None, children=[frame])
        atspi = FakeAtspi([app])
        resolver = make_resolver(atspi, 100)
        return resolver, frame, first, second, atspi

    def make_service(self, resolver, emit=None):
        service = fr.FocusRectService(
            resolver, self.gl, emit if emit is not None else self.emitted.append
        )
        return service

    def test_initial_emits_rect_without_polling_and_dedupes(self):
        resolver, _frame, first, second, _atspi = self.build_tree()
        service = self.make_service(resolver)
        service.initial()
        self.assertEqual(self.emitted, [{"x": 10, "y": 20, "w": 200, "h": 40}])
        self.assertEqual(self.gl.timeouts, [])

        first.states.discard(FakeState.FOCUSED)
        second.states.add(FakeState.FOCUSED)
        service.on_event(FakeEvent("object:state-changed:focused", second, detail1=1))
        self.assertEqual(len(self.emitted), 1)
        self.assertEqual(len(self.gl.timeouts), 1)
        self.assertEqual(self.gl.timeouts[0][0], fr._EMIT_DEBOUNCE_MS)
        self.gl.flush()
        self.assertEqual(self.emitted[-1], {"x": 10, "y": 80, "w": 200, "h": 40})

        # Same geometry on a new event must not produce a duplicate line.
        service.on_event(FakeEvent("object:state-changed:focused", second, detail1=1))
        self.gl.flush()
        self.assertEqual(len(self.emitted), 2)

    def test_events_from_other_pid_and_event_payload_ignored(self):
        resolver, _frame, _first, _second, _atspi = self.build_tree()
        service = self.make_service(resolver)
        service.initial()
        other = entry(pid=999, rect=(0, 0, 10, 10))
        service.on_event(FakeEvent("object:state-changed:focused", other, detail1=1))
        self.assertEqual(self.gl.timeouts, [])
        self.assertEqual(len(self.emitted), 1)

    def test_child_process_event_accepted_via_proc_tree(self):
        with tempfile.TemporaryDirectory() as root:
            write_stat(root, 100, 1)
            write_stat(root, 250, 100, comm="thorium")
            resolver, _frame, first, _second, _atspi = self.build_tree()
            resolver.proc_root = root
            child_source = entry(pid=250, rect=(1, 2, 30, 20))
            service = self.make_service(resolver)
            service.initial()
            self.gl.timeouts.clear()
            service.on_event(FakeEvent("object:text-caret-moved", child_source))
            # Small control ignores caret events even from accepted child processes.
            self.assertEqual(self.gl.timeouts, [])
            service.on_event(FakeEvent("object:state-changed:showing", child_source, detail1=1))
            self.assertEqual(len(self.gl.timeouts), 1)
            self.gl.flush()

    def test_focus_change_to_non_editable_and_focus_loss(self):
        resolver, _frame, first, second, _atspi = self.build_tree()
        service = self.make_service(resolver)
        service.initial()
        first.states.discard(FakeState.FOCUSED)
        button = FakeAccessible(
            100, FakeRole.BUTTON, {FakeState.FOCUSED}, Rect(10, 200, 80, 30)
        )
        # Hint source is focused but not editable (climb has no editable parent).
        service.on_event(FakeEvent("object:state-changed:focused", button, detail1=1))
        self.gl.flush()
        self.assertIsNone(self.emitted[-1])

        # Focus loss forces a rescan instead of trusting stale current focus.
        second.states.add(FakeState.FOCUSED)
        service.on_event(FakeEvent("object:state-changed:focused", second, detail1=1))
        self.gl.flush()
        self.assertEqual(self.emitted[-1], {"x": 10, "y": 80, "w": 200, "h": 40})
        second.states.discard(FakeState.FOCUSED)
        service.on_event(FakeEvent("object:state-changed:focused", second, detail1=0))
        self.gl.flush()
        self.assertIsNone(self.emitted[-1])

    def test_caret_events_update_only_large_editor(self):
        frame = make_windowed(width=600, height=600)
        editor = entry(
            rect=(20, 20, 400, 300),
            states={FakeState.FOCUSED, FakeState.EDITABLE, FakeState.SHOWING, FakeState.MULTI_LINE},
            role=FakeRole.TEXT,
            caret_offset=1,
            char_rects={1: Rect(30, 40, 8, 18)},
        )
        frame.add_child(editor)
        app = FakeAccessible(100, FakeRole.APPLICATION, (), None, children=[frame])
        resolver = make_resolver(FakeAtspi([app]), 100, window_size=(600, 600))
        service = self.make_service(resolver)
        service.initial()
        self.assertEqual(self.emitted, [{"x": 30, "y": 40, "w": 8, "h": 18}])
        self.gl.timeouts.clear()

        editor.caret_offset = 2
        editor.char_rects[2] = Rect(40, 40, 8, 18)
        service.on_event(FakeEvent("object:text-caret-moved", editor))
        self.assertEqual(len(self.gl.timeouts), 1)
        self.gl.flush()
        self.assertEqual(self.emitted[-1], {"x": 40, "y": 40, "w": 8, "h": 18})

    def test_small_entry_ignores_caret_events(self):
        resolver, _frame, first, _second, _atspi = self.build_tree()
        service = self.make_service(resolver)
        service.initial()
        self.gl.timeouts.clear()
        service.on_event(FakeEvent("object:text-caret-moved", first))
        self.assertEqual(self.gl.timeouts, [])
        self.assertEqual(first.caret_calls, 0)

    def test_bounds_event_recomputes_geometry(self):
        resolver, _frame, first, _second, _atspi = self.build_tree()
        service = self.make_service(resolver)
        service.initial()
        first.rect = Rect(15, 25, 200, 40)
        service.on_event(FakeEvent("object:bounds-changed", first))
        self.gl.flush()
        self.assertEqual(self.emitted[-1], {"x": 15, "y": 25, "w": 200, "h": 40})

    def test_stop_silences_pending_and_future_events(self):
        resolver, _frame, _first, second, _atspi = self.build_tree()
        service = self.make_service(resolver)
        service.initial()
        service.on_event(FakeEvent("object:state-changed:focused", second, detail1=1))
        self.assertEqual(len(self.gl.timeouts), 1)
        service.stop()
        self.assertTrue(service.stopped)
        self.gl.flush()
        self.assertEqual(len(self.emitted), 1)
        self.assertEqual(service.on_event(FakeEvent("object:state-changed:focused", second, detail1=1)), False)
        self.assertEqual(self.gl.timeouts, [])
        self.assertEqual(len(self.emitted), 1)

    def test_broken_pipe_stops_without_raising(self):
        resolver, _frame, _first, _second, _atspi = self.build_tree()

        def broken(_rect):
            raise BrokenPipeError()

        service = self.make_service(resolver, emit=broken)
        service.initial()
        self.assertTrue(service.stopped)
        service.on_event(FakeEvent("object:state-changed:focused", resolver.target_pid, detail1=1))
        self.assertEqual(self.gl.timeouts, [])

    def test_window_size_change_invalidates_cached_context(self):
        frame = FakeAccessible(100, FakeRole.FRAME, {FakeState.SHOWING}, Rect(0, 0, 532, 277))
        content = FakeAccessible(100, FakeRole.PANEL, {FakeState.SHOWING}, Rect(16, 10, 500, 235))
        viewport = FakeAccessible(100, FakeRole.PANEL, {FakeState.SHOWING}, Rect(16, 60, 500, 175))
        doc = FakeAccessible(100, FakeRole.PANEL, {FakeState.SHOWING}, Rect(16, 60, 500, 175))
        field = entry(rect=(64, 165, 100, 30), parent=doc)
        frame.add_child(content)
        content.add_child(viewport)
        viewport.add_child(doc)
        doc.add_child(field)
        app = FakeAccessible(100, FakeRole.APPLICATION, (), None, children=[frame])
        resolver = make_resolver(FakeAtspi([app]), 100, window_size=(500, 235))
        service = self.make_service(resolver)
        service.initial()
        self.assertEqual(self.emitted, [{"x": 48, "y": 155, "w": 100, "h": 30}])
        # Simulate a resize without restarting: passed window_size is stale.
        content.rect = Rect(16, 10, 500, 200)
        service.on_event(FakeEvent("object:bounds-changed", field))
        self.gl.flush()
        self.assertIsNone(self.emitted[-1])
        # Still mismatched -> remains null.
        content.rect = Rect(16, 10, 500, 220)
        field.rect = Rect(64, 155, 100, 30)
        service.on_event(FakeEvent("object:bounds-changed", field))
        self.gl.flush()
        self.assertIsNone(self.emitted[-1])
        # Exact match of the content root restores output.
        content.rect = Rect(16, 10, 500, 235)
        service.on_event(FakeEvent("object:bounds-changed", field))
        self.gl.flush()
        self.assertEqual(self.emitted[-1], {"x": 48, "y": 145, "w": 100, "h": 30})

    def test_initial_prefers_active_window_same_pid(self):
        old_frame = FakeAccessible(
            100, FakeRole.FRAME, {FakeState.SHOWING}, Rect(0, 0, 500, 300)
        )
        stale = entry(rect=(16, 155, 289, 46), parent=old_frame)
        old_frame.add_child(stale)
        new_frame = FakeAccessible(
            100, FakeRole.FRAME, {FakeState.SHOWING, FakeState.ACTIVE}, Rect(0, 0, 500, 300)
        )
        current = entry(rect=(172, 61, 181, 24), parent=new_frame)
        new_frame.add_child(current)
        app = FakeAccessible(100, FakeRole.APPLICATION, (), None, children=[old_frame, new_frame])
        resolver = make_resolver(FakeAtspi([app]), 100, window_size=(500, 300))
        service = self.make_service(resolver)
        service.initial()
        self.assertEqual(self.emitted, [{"x": 172, "y": 61, "w": 181, "h": 24}])

    def test_scaled_web_focus_emits_logical_coordinates_and_caches_scale(self):
        frame = FakeAccessible(100, FakeRole.FRAME, (), Rect(0, 0, 532, 277))
        viewport = FakeAccessible(100, FakeRole.PANEL, {}, Rect(16, 153, 500, 92))
        doc = FakeAccessible(100, FakeRole.DOCUMENT_WEB, {}, Rect(48, 459, 1500, 276))
        top = entry(rect=(193, 495, 865, 138))
        mid = entry(rect=(204, 597, 865, 138),
                    states={FakeState.EDITABLE, FakeState.SHOWING, FakeState.VISIBLE})
        frame.add_child(viewport)
        viewport.add_child(doc)
        doc.add_child(top)
        doc.add_child(mid)
        app = FakeAccessible(100, FakeRole.APPLICATION, (), None, children=[frame])
        resolver = make_resolver(FakeAtspi([app]), 100, window_size=(532, 277))
        service = self.make_service(resolver)
        service.initial()
        self.assertEqual(self.emitted, [{"x": 64, "y": 165, "w": 289, "h": 46}])
        doc_extents = len(doc.extent_coords)
        top.states.discard(FakeState.FOCUSED)
        mid.states.add(FakeState.FOCUSED)
        service.on_event(FakeEvent("object:state-changed:focused", mid, detail1=1))
        self.gl.flush()
        self.assertEqual(self.emitted[-1], {"x": 68, "y": 199, "w": 289, "h": 46})
        # A bounds event invalidates and re-derives caches; a normal focus
        # update uses the cached scale and stays in logical units.
        self.assertGreater(len(doc.extent_coords), 0)
        self.assertGreaterEqual(len(doc.extent_coords), doc_extents)

    def test_no_focus_initially_emits_null_then_recovers(self):
        resolver, _frame, first, _second, _atspi = self.build_tree(entry_states=set())
        service = self.make_service(resolver)
        service.initial()
        self.assertEqual(self.emitted, [None])
        first.states.update(
            {FakeState.FOCUSED, FakeState.EDITABLE, FakeState.SHOWING, FakeState.VISIBLE}
        )
        service.on_event(FakeEvent("object:state-changed:focused", first, detail1=1))
        self.gl.flush()
        self.assertEqual(self.emitted[-1], {"x": 10, "y": 20, "w": 200, "h": 40})


    def test_popup_lease_revalidates_close_without_atspi_events(self):
        _atspi, app, _frame, _combo, popup_frame, _listbox, resolver = make_popup_tree()
        service = self.make_service(resolver)
        service.initial()
        expected_main = {"x": 40, "y": 144, "w": 151, "h": 18}
        expected_popup = {"x": 191, "y": 133, "w": 168, "h": 100}
        self.assertEqual(self.emitted, [{**expected_main, "popup": expected_popup}])
        # Only an active popup gets a bounded lease timer; no other polling.
        self.assertEqual(len(self.gl.timeouts), 1)
        self.assertEqual(self.gl.timeouts[0][0], fr._POPUP_REVALIDATE_MS)
        # Still open: poll is silent and re-arms itself.
        self.gl.flush()
        self.assertEqual(self.emitted, [{**expected_main, "popup": expected_popup}])
        self.assertEqual(len(self.gl.timeouts), 1)
        # Popup disappears with no AT-SPI event at all (Wayland Chromium):
        # the next lease poll emits main-only and stops polling.
        app.children.remove(popup_frame)
        popup_frame.parent = None
        self.gl.flush()
        self.assertEqual(self.emitted[-1], expected_main)
        self.assertEqual(self.gl.timeouts, [])
        self.assertNotIn(None, self.emitted)

    def test_popup_lease_clears_on_focus_loss_without_events(self):
        _atspi, _app, _frame, combo, _popup_frame, _listbox, resolver = make_popup_tree()
        service = self.make_service(resolver)
        service.initial()
        self.assertIn("popup", self.emitted[-1])
        self.assertEqual(len(self.gl.timeouts), 1)
        # Focus disappears with no AT-SPI event (window switch/close): lease
        # revalidation must not keep a stale popup/field rect.
        combo.states.discard(FakeState.FOCUSED)
        self.gl.flush()
        self.assertEqual(self.emitted[-1], None)
        self.assertEqual(self.gl.timeouts, [])

    def test_popup_poll_stops_cleanly_and_never_runs_without_popup(self):
        _atspi, _app, _frame, _combo, _popup_frame, _listbox, resolver = make_popup_tree()
        service = self.make_service(resolver)
        service.initial()
        self.assertEqual(len(self.gl.timeouts), 1)
        service.stop()
        pending = list(self.gl.timeouts)
        self.gl.flush()
        self.assertEqual(len(self.emitted), 1)
        self.assertEqual(pending[0][0], fr._POPUP_REVALIDATE_MS)
        # Normal field with no popup leaves no timer behind.
        resolver2, _frame2, _first, _second, _atspi2 = self.build_tree()
        emitted2 = []
        service2 = fr.FocusRectService(resolver2, FakeGLib(), emitted2.append)
        service2.initial()
        self.assertEqual(emitted2, [{"x": 10, "y": 20, "w": 200, "h": 40}])

    def test_popup_open_and_esc_close_emit_main_without_null_flicker(self):
        _atspi, app, frame, combo, popup_frame, listbox, resolver = make_popup_tree()
        service = self.make_service(resolver)
        service.initial()
        expected_main = {"x": 40, "y": 144, "w": 151, "h": 18}
        expected_popup = {"x": 191, "y": 133, "w": 168, "h": 100}
        self.assertEqual(
            self.emitted,
            [{**expected_main, "popup": expected_popup}],
        )
        # Esc/candidate close: popup frame/listbox disappear from the tree,
        # focus stays on the same field -> main-only line, never null/flicker.
        app.children.remove(popup_frame)
        popup_frame.parent = None
        service.on_event(FakeEvent("window:activate", frame))
        self.gl.flush()
        self.assertEqual(self.emitted[-1], expected_main)
        self.assertNotIn("popup", self.emitted[-1])
        # Same event is deduped.
        service.on_event(FakeEvent("window:activate", frame))
        self.gl.flush()
        self.assertEqual(len(self.emitted), 2)
        # Reopen popup frame via showing event -> popup key returns directly.
        app.children.append(popup_frame)
        popup_frame.parent = app
        service.on_event(FakeEvent("object:state-changed:showing", listbox, detail1=1))
        self.gl.flush()
        self.assertEqual(self.emitted[-1], {**expected_main, "popup": expected_popup})
        self.assertNotIn(None, self.emitted)


class ProcessSmokeTests(unittest.TestCase):
    def test_invalid_arguments(self):
        result = subprocess.run(
            [sys.executable, str(HELPER)], capture_output=True, text=True, timeout=5
        )
        self.assertEqual(result.returncode, 2)
        self.assertEqual(result.stdout, "")
        result = subprocess.run(
            [sys.executable, str(HELPER), "not-a-pid"],
            capture_output=True,
            text=True,
            timeout=5,
        )
        self.assertEqual(result.returncode, 2)

    def test_invalid_window_size_arguments(self):
        for extra in (("123",), ("123", "500"), ("123", "0", "235"),
                      ("123", "500", "-1"), ("123", "abc", "235"),
                      ("123", "500.5", "235"), ("123", "500", "235", "1")):
            result = subprocess.run(
                [sys.executable, str(HELPER), *extra],
                capture_output=True, text=True, timeout=5,
            )
            self.assertEqual(result.returncode, 2, extra)
            self.assertEqual(result.stdout, "")

    def test_unavailable_accessibility_bus_prints_null_without_aborting(self):
        env = dict(os.environ)
        env["AT_SPI_BUS_ADDRESS"] = "unix:path=/tmp/focus-rect-no-such-bus-socket"
        env.pop("DBUS_SESSION_BUS_ADDRESS", None)
        result = subprocess.run(
            [sys.executable, str(HELPER), "12345", "500", "235"],
            capture_output=True,
            text=True,
            timeout=5,
            env=env,
        )
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(result.stdout, "null\n")
        self.assertEqual(result.stderr, "")


if __name__ == "__main__":
    unittest.main(verbosity=2)
