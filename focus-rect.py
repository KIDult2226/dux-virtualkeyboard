#!/usr/bin/env python3
"""Print the focused editable control rectangle of one application.

Usage: focus-rect.py PID WIDTH HEIGHT

WIDTH and HEIGHT are the focused client's niri layout.window_size in logical
pixels. Output coordinates are relative to that application window content.

Emits one JSON object per line:

    {"x": 12, "y": 140, "w": 360, "h": 44}

When a native candidate/list popup is provably anchored to the focused
control, an optional separate ``"popup": {"x": ..., "y": ..., "w": ..., "h": ...}``
is added; the main control rectangle is never merged with it.  ``null`` is
emitted when the application exposes no trustworthy focused editable control.  The process is event-driven and stays quiet until focus, caret,
visibility or bounds events arrive for PID or its child processes.
"""

import json
import math
import os
import signal
import sys
import time

_EMIT_DEBOUNCE_MS = 10
_MAX_LOOKUP_DEPTH = 20
_MAX_LOOKUP_NODES = 600
_LOOKUP_TIME_BUDGET = 0.60
_MAX_DESKTOP_APPS = 128
_MAX_ANCESTOR_STEPS = 8
_MAX_WINDOW_ANCESTOR_STEPS = 16
_MAX_PID_ANCESTOR_HOPS = 16
_MAX_COORD = 1_000_000
_MAX_DIM = 100_000
_LARGE_EDITOR_MIN_HEIGHT = 160
_LARGE_EDITOR_WINDOW_RATIO = 0.25
_MAX_DOCUMENT_SCAN_DEPTH = 24
_MAX_COORD_SCALE = 16.0
_SCALE_TOLERANCE = 3.0
_POPUP_MAX_FRAMES = 32
_POPUP_MAX_FRAME_CHILDREN = 64
_POPUP_MAX_DEPTH = 8
_POPUP_MAX_NODES = 120
_POPUP_TIME_BUDGET = 0.12
_POPUP_ANCHOR_MARGIN = 4
_POPUP_REVALIDATE_MS = 150

_FOCUS_EVENT = "object:state-changed:focused"
_CARET_EVENT = "object:text-caret-moved"
_EVENTS = (
    _FOCUS_EVENT,
    _CARET_EVENT,
    "object:state-changed:showing",
    "object:state-changed:visible",
    "object:bounds-changed",
    "object:visible-data-changed",
    "object:destroy",
    "window:activate",
)
_UNSET = object()


def _number(value):
    if isinstance(value, bool) or not isinstance(value, (int, float)):
        return None
    if isinstance(value, float) and not math.isfinite(value):
        return None
    return int(round(value))


def coerce_rect(rect, allow_zero_width=False):
    """Turn an Atspi.Rect-like value into a bounded integer rectangle."""
    if rect is None:
        return None
    try:
        x = _number(getattr(rect, "x"))
        y = _number(getattr(rect, "y"))
        w = _number(getattr(rect, "width"))
        h = _number(getattr(rect, "height"))
    except Exception:
        return None
    if None in (x, y, w, h) or h <= 0:
        return None
    if w < 0 or (w == 0 and not allow_zero_width):
        return None
    if w == 0:
        w = 1
    if any(abs(v) > _MAX_COORD for v in (x, y)) or w > _MAX_DIM or h > _MAX_DIM:
        return None
    return {"x": x, "y": y, "w": w, "h": h}


def normalize_rect(rect, scale):
    """Convert a rectangle reported in scaled physical pixels to logical units."""
    if rect is None:
        return None
    if scale is None or not math.isfinite(scale) or scale <= 0 or abs(scale - 1.0) <= 1e-9:
        return rect
    inv = 1.0 / scale
    x0 = math.floor(rect["x"] * inv)
    y0 = math.floor(rect["y"] * inv)
    x1 = math.ceil((rect["x"] + rect["w"]) * inv)
    y1 = math.ceil((rect["y"] + rect["h"]) * inv)
    w = int(x1 - x0)
    h = int(y1 - y0)
    x = int(x0)
    y = int(y0)
    if w <= 0 or h <= 0:
        return None
    if any(abs(v) > _MAX_COORD for v in (x, y)) or w > _MAX_DIM or h > _MAX_DIM:
        return None
    return {"x": x, "y": y, "w": w, "h": h}


def offset_rect(rect, dx, dy):
    if rect is None or (dx == 0 and dy == 0):
        return rect
    x = rect["x"] + dx
    y = rect["y"] + dy
    if any(abs(v) > _MAX_COORD for v in (x, y)):
        return None
    return {"x": x, "y": y, "w": rect["w"], "h": rect["h"]}


def scale_from_rects(inner, outer):
    """Detect an affine physical-pixel web subtree from its logical container.

    Chromium reports browser chrome in logical window pixels but can report
    the DOCUMENT_WEB subtree in physical pixels at fractional/3x scale.  The
    document's direct parent still has the logical web-viewport rectangle, so
    an exact affine enlargement (origin and size) identifies the factor
    without hardcoding a display scale or application name.
    """
    if inner is None or outer is None:
        return 1.0
    if outer["w"] <= 0 or outer["h"] <= 0:
        return 1.0
    if inner["w"] <= outer["w"] and inner["h"] <= outer["h"]:
        return 1.0
    kw = inner["w"] / outer["w"]
    kh = inner["h"] / outer["h"]
    factor = kw if outer["w"] >= outer["h"] else kh
    if not math.isfinite(factor) or factor <= 1.05 or factor > _MAX_COORD_SCALE:
        return 1.0
    if kw <= 1.05 and kh <= 1.05:
        return 1.0
    tol = _SCALE_TOLERANCE
    if abs(inner["w"] - outer["w"] * factor) > tol:
        return 1.0
    if abs(inner["h"] - outer["h"] * factor) > tol:
        return 1.0
    if abs(inner["x"] - outer["x"] * factor) > tol:
        return 1.0
    if abs(inner["y"] - outer["y"] * factor) > tol:
        return 1.0
    return factor


def _intersects(a, b):
    return (
        a["x"] < b["x"] + b["w"]
        and a["x"] + a["w"] > b["x"]
        and a["y"] < b["y"] + b["h"]
        and a["y"] + a["h"] > b["y"]
    )


def _rect_fits_window(rect, window_rect):
    if window_rect is None:
        return True
    if not _intersects(rect, window_rect):
        return False
    # A visible control cannot be larger than its toplevel window.  This
    # also rejects DIP-vs-physical 3x coordinates from HiDPI toolkits.
    return rect["w"] <= window_rect["w"] + 2 and rect["h"] <= window_rect["h"] + 2


def _rect_inside_window(rect, window_rect):
    if window_rect is None:
        return True
    return (
        rect["x"] >= window_rect["x"]
        and rect["y"] >= window_rect["y"]
        and rect["x"] + rect["w"] <= window_rect["x"] + window_rect["w"]
        and rect["y"] + rect["h"] <= window_rect["y"] + window_rect["h"]
    )


def _intersects_with_margin(a, b, margin=2):
    expanded = {
        "x": b["x"] - margin,
        "y": b["y"] - margin,
        "w": b["w"] + margin * 2,
        "h": b["h"] + margin * 2,
    }
    return _intersects(a, expanded)


def _popup_is_anchored(popup, field, margin=_POPUP_ANCHOR_MARGIN):
    """True when a popup shares a side/overlap with the focused control.

    Native candidate lists open immediately above/below the editor with
    horizontal overlap, or beside it with vertical overlap.  Requiring a
    bounded edge gap plus an overlap rejects unrelated popups elsewhere in
    the window instead of trusting any list box in the application.
    """
    x_overlap = min(popup["x"] + popup["w"], field["x"] + field["w"]) - max(
        popup["x"], field["x"]
    )
    y_overlap = min(popup["y"] + popup["h"], field["y"] + field["h"]) - max(
        popup["y"], field["y"]
    )
    hgap = max(
        popup["x"] - (field["x"] + field["w"]),
        field["x"] - (popup["x"] + popup["w"]),
        0,
    )
    vgap = max(
        popup["y"] - (field["y"] + field["h"]),
        field["y"] - (popup["y"] + popup["h"]),
        0,
    )
    if x_overlap > 0 and vgap <= margin:
        return True
    if y_overlap > 0 and hgap <= margin:
        return True
    return False


def _state_contains(states, atspi_state):
    if states is None:
        return False
    try:
        return bool(states.contains(atspi_state))
    except Exception:
        return False


def _safe_states(acc):
    try:
        return acc.get_state_set()
    except Exception:
        return None


def _role_names(atspi, names):
    role = atspi.Role
    values = []
    for name in names:
        value = getattr(role, name, None)
        if value is not None:
            values.append(value)
    return tuple(values)


def _editable_roles(atspi):
    return _role_names(
        atspi,
        (
            "ENTRY",
            "PASSWORD_TEXT",
            "TEXT",
            "DOCUMENT_TEXT",
            "SPIN_BUTTON",
            "COMBO_BOX",
        ),
    )


def _editor_roles(atspi):
    return _role_names(atspi, ("TEXT", "DOCUMENT_TEXT"))


def _document_roles(atspi):
    return _role_names(atspi, ("DOCUMENT_WEB",))


def _climb_roles(atspi):
    return _role_names(
        atspi,
        (
            "TEXT",
            "STATIC",
            "PARAGRAPH",
            "SECTION",
            "GROUPING",
            "ARTICLE",
            "FILLER",
            "PANEL",
            "LABEL",
            "COMMENT",
            "DOCUMENT_TEXT",
        ),
    )


def _window_roles(atspi):
    return _role_names(atspi, ("FRAME", "DIALOG", "WINDOW"))


def _listbox_roles(atspi):
    return _role_names(atspi, ("LIST_BOX",))


def _is_defunct(states, atspi):
    stale = getattr(atspi.StateType, "STALE", None)
    return _state_contains(states, atspi.StateType.DEFUNCT) or (
        stale is not None and _state_contains(states, stale)
    )


def _is_focused_state(states, atspi):
    return (
        states is not None
        and not _is_defunct(states, atspi)
        and _state_contains(states, atspi.StateType.FOCUSED)
    )


def _is_editable(acc, states, role, atspi):
    if states is None or _is_defunct(states, atspi):
        return False
    if role not in _editable_roles(atspi):
        return False
    if not _state_contains(states, atspi.StateType.EDITABLE):
        return False
    read_only = getattr(atspi.StateType, "READ_ONLY", None)
    if read_only is not None and _state_contains(states, read_only):
        return False
    return True


def _is_visible(states, atspi):
    if states is None:
        return False
    return _state_contains(states, atspi.StateType.SHOWING) or _state_contains(
        states, atspi.StateType.VISIBLE
    )


def _is_large_editor(role, states, control_rect, window_rect, atspi):
    if role not in _editor_roles(atspi) and not _state_contains(
        states, atspi.StateType.MULTI_LINE
    ):
        return False
    threshold = _LARGE_EDITOR_MIN_HEIGHT
    if window_rect is not None:
        threshold = max(
            threshold, int(window_rect["h"] * _LARGE_EDITOR_WINDOW_RATIO)
        )
    return control_rect["h"] >= threshold


def _read_proc_ppid(pid, proc_root):
    try:
        with open(os.path.join(proc_root, str(pid), "stat"), "r", encoding="ascii") as fh:
            data = fh.read()
        tail = data.rsplit(")", 1)[1].strip().split()
        return int(tail[1])
    except Exception:
        return None


def pid_is_descendant(pid, ancestor_pid, proc_root="/proc", max_hops=_MAX_PID_ANCESTOR_HOPS):
    """Check whether pid is ancestor_pid or a process-tree descendant of it."""
    if not isinstance(pid, int) or not isinstance(ancestor_pid, int):
        return False
    if pid <= 0 or ancestor_pid <= 0:
        return False
    current = pid
    seen = set()
    for _ in range(max_hops + 1):
        if current == ancestor_pid:
            return True
        if current <= 1 or current in seen:
            return False
        seen.add(current)
        parent = _read_proc_ppid(current, proc_root)
        if parent is None:
            return False
        current = parent
    return False


class FocusResolver:
    """AT-SPI queries bounded in tree depth, node count and wall time."""

    def __init__(
        self,
        atspi,
        target_pid,
        *,
        window_size,
        proc_root="/proc",
        clock=time.monotonic,
        max_depth=_MAX_LOOKUP_DEPTH,
        max_nodes=_MAX_LOOKUP_NODES,
        time_budget=_LOOKUP_TIME_BUDGET,
        max_apps=_MAX_DESKTOP_APPS,
    ):
        self.atspi = atspi
        self.target_pid = target_pid
        self.window_size = (int(window_size[0]), int(window_size[1]))
        if self.window_size[0] <= 0 or self.window_size[1] <= 0:
            raise ValueError("window_size must be positive")
        self.proc_root = proc_root
        self.clock = clock
        self.max_depth = max_depth
        self.max_nodes = max_nodes
        self.time_budget = time_budget
        self.max_apps = max_apps
        self._pid_cache = {}

    def pid_matches(self, pid):
        if pid == self.target_pid:
            return True
        if not isinstance(pid, int) or pid <= 0:
            return False
        cached = self._pid_cache.get(pid)
        if cached is not None:
            return cached
        result = pid_is_descendant(pid, self.target_pid, proc_root=self.proc_root)
        if len(self._pid_cache) < 256:
            self._pid_cache[pid] = result
        return result

    def target_apps(self):
        try:
            desktop = self.atspi.get_desktop(0)
        except Exception:
            return []
        if desktop is None:
            return []
        try:
            count = int(desktop.get_child_count())
        except Exception:
            return []
        if count <= 0:
            return []
        apps = []
        for index in range(min(count, self.max_apps)):
            try:
                app = desktop.get_child_at_index(index)
            except Exception:
                continue
            if app is None:
                continue
            try:
                pid = app.get_process_id()
            except Exception:
                pid = None
            if isinstance(pid, int) and self.pid_matches(pid):
                apps.append(app)
        return apps

    def _extents_at(self, acc, coord, allow_zero_width=False):
        try:
            rect = acc.get_extents(coord)
        except Exception:
            return None
        return coerce_rect(rect, allow_zero_width=allow_zero_width)

    def _extents(self, acc, allow_zero_width=False):
        return self._extents_at(
            acc, self.atspi.CoordType.WINDOW, allow_zero_width=allow_zero_width
        )

    def find_focused(self, apps=None):
        """Find the focused accessible in the target application tree(s)."""
        if apps is None:
            apps = self.target_apps()
        deadline = self.clock() + self.time_budget
        budget = {"nodes": 0, "fetches": 0, "exhausted": False}

        def check_budget():
            if budget["nodes"] >= self.max_nodes or budget["fetches"] >= self.max_nodes:
                budget["exhausted"] = True
                return False
            if self.clock() > deadline:
                budget["exhausted"] = True
                return False
            return True

        def visit(acc, depth, known_states=None):
            if not check_budget():
                return None
            budget["nodes"] += 1
            states = known_states if known_states is not None else _safe_states(acc)
            if states is None or _is_defunct(states, self.atspi):
                return None
            if _state_contains(states, self.atspi.StateType.FOCUSED):
                return acc
            if depth >= self.max_depth:
                return None
            try:
                child_count = int(acc.get_child_count())
            except Exception:
                return None
            if child_count <= 0:
                return None
            for index in range(child_count):
                if not check_budget():
                    return None
                budget["fetches"] += 1
                try:
                    child = acc.get_child_at_index(index)
                except Exception:
                    continue
                if child is None:
                    continue
                found = visit(child, depth + 1)
                if found is not None:
                    return found
                if budget["exhausted"]:
                    return None
            return None

        for app in apps:
            if not check_budget():
                break
            app_states = _safe_states(app)
            if app_states is not None and _state_contains(
                app_states, self.atspi.StateType.FOCUSED
            ):
                return app
            try:
                child_count = int(app.get_child_count())
            except Exception:
                child_count = 0
            children = []
            for index in range(child_count):
                if not check_budget():
                    break
                budget["fetches"] += 1
                try:
                    child = app.get_child_at_index(index)
                except Exception:
                    continue
                if child is None:
                    continue
                children.append((child, _safe_states(child)))
            # An inactive window in the same process can retain a stale
            # FOCUSED descendant (for example an older browser window).
            active = []
            inactive = []
            for item in children:
                if item[1] is not None and _state_contains(
                    item[1], self.atspi.StateType.ACTIVE
                ):
                    active.append(item)
                else:
                    inactive.append(item)
            for child, child_states in active + inactive:
                if budget["exhausted"]:
                    break
                found = visit(child, 1, child_states)
                if found is not None:
                    return found
            if budget["exhausted"]:
                break
        return None

    def resolve_editable(self, focused, focused_states=None):
        """Return (editable, states, role) for a focused accessible."""
        if focused is None:
            return None, None, None
        states = focused_states if focused_states is not None else _safe_states(focused)
        if states is None or _is_defunct(states, self.atspi):
            return None, None, None
        try:
            role = focused.get_role()
        except Exception:
            return None, None, None
        if role in _editable_roles(self.atspi):
            if _is_editable(focused, states, role, self.atspi):
                return focused, states, role
            return None, None, None
        if role not in _climb_roles(self.atspi):
            return None, None, None
        current = focused
        for _ in range(_MAX_ANCESTOR_STEPS):
            try:
                parent = current.get_parent()
            except Exception:
                return None, None, None
            if parent is None:
                return None, None, None
            parent_states = _safe_states(parent)
            if parent_states is None:
                return None, None, None
            try:
                parent_role = parent.get_role()
            except Exception:
                return None, None, None
            if _is_editable(parent, parent_states, parent_role, self.atspi):
                return parent, parent_states, parent_role
            current = parent
        return None, None, None

    def window_frame(self, acc):
        """Outermost window ancestor and its raw WINDOW-coordinate rectangle."""
        if acc is None:
            return None, None
        found_acc = None
        found_rect = None
        current = acc
        for _ in range(_MAX_WINDOW_ANCESTOR_STEPS):
            try:
                role = current.get_role()
            except Exception:
                break
            if role in _window_roles(self.atspi):
                rect = self._extents(current)
                if rect is not None:
                    found_acc = current
                    found_rect = rect
            try:
                parent = current.get_parent()
            except Exception:
                break
            if parent is None:
                break
            current = parent
        return found_acc, found_rect

    def content_origin(self, editable, frame_rect):
        """Find a unique content root matching niri window_size inside a CSD frame.

        Only an ancestor of the focused control with the exact logical size
        reported by niri and a non-zero origin is considered trustworthy.  No
        toolkit-specific or fixed margin is assumed.
        """
        if frame_rect is None:
            return None
        target_w, target_h = self.window_size
        if frame_rect["w"] == target_w and frame_rect["h"] == target_h:
            return (0, 0)
        origins = set()
        current = None
        try:
            current = editable.get_parent()
        except Exception:
            current = None
        for _ in range(_MAX_DOCUMENT_SCAN_DEPTH):
            if current is None:
                break
            try:
                role = current.get_role()
                parent = current.get_parent()
            except Exception:
                break
            if role in _window_roles(self.atspi):
                break
            states = _safe_states(current)
            rect = self._extents(current)
            if (
                rect is not None
                and states is not None
                and not _is_defunct(states, self.atspi)
                and _is_visible(states, self.atspi)
                and rect["w"] == target_w
                and rect["h"] == target_h
            ):
                x, y = rect["x"], rect["y"]
                if (
                    (x, y) != (0, 0)
                    and x >= frame_rect["x"]
                    and y >= frame_rect["y"]
                    and x + target_w <= frame_rect["x"] + frame_rect["w"]
                    and y + target_h <= frame_rect["y"] + frame_rect["h"]
                ):
                    origins.add((x, y))
            current = parent
        if len(origins) == 1:
            return next(iter(origins))
        return None

    def window_context(self, acc):
        """Resolve frame bounds, web coordinate scale, and content origin."""
        _frame, frame_rect = self.window_frame(acc)
        scale = self.document_scale(acc)
        if frame_rect is None:
            return {"bounds": None, "scale": scale, "origin": (0, 0), "valid": False}
        target_w, target_h = self.window_size
        if frame_rect["w"] == target_w and frame_rect["h"] == target_h:
            bounds = {"x": 0, "y": 0, "w": target_w, "h": target_h}
            return {"bounds": bounds, "scale": scale, "origin": (0, 0), "valid": True}
        origin = self.content_origin(acc, frame_rect)
        if origin is None:
            return {"bounds": None, "scale": scale, "origin": (0, 0), "valid": False}
        bounds = {"x": 0, "y": 0, "w": target_w, "h": target_h}
        return {"bounds": bounds, "scale": scale, "origin": origin, "valid": True}

    def document_scale(self, acc):
        """Return the web-subtree physical/logical factor when detectable."""
        if acc is None:
            return 1.0
        document = None
        parent_of_document = None
        current = acc
        for _ in range(_MAX_DOCUMENT_SCAN_DEPTH):
            if current is None:
                break
            try:
                role = current.get_role()
                parent = current.get_parent()
            except Exception:
                break
            if role in _document_roles(self.atspi):
                document = current
                parent_of_document = parent
            if parent is None:
                break
            current = parent
        if document is None or parent_of_document is None:
            return 1.0
        inner = self._extents(document)
        outer = self._extents(parent_of_document)
        return scale_from_rects(inner, outer)

    def _caret_rect(self, acc, control_rect):
        try:
            getter = getattr(acc, "get_text_iface", None)
            text = getter() if getter is not None else acc
            if text is None:
                return None
            offset = text.get_caret_offset()
        except Exception:
            return None
        if isinstance(offset, bool) or not isinstance(offset, int) or offset < 0:
            return None
        candidates = [offset]
        if offset > 0:
            candidates.append(offset - 1)
        fallback_zero_width = None
        for candidate_offset in candidates:
            try:
                raw = text.get_character_extents(
                    candidate_offset, self.atspi.CoordType.WINDOW
                )
            except Exception:
                continue
            rect = coerce_rect(raw, allow_zero_width=True)
            if rect is None:
                continue
            orig_width = _number(getattr(raw, "width", 0)) or 0
            if orig_width <= 0:
                if candidate_offset == offset and fallback_zero_width is None:
                    fallback_zero_width = rect
                continue
            if not _intersects_with_margin(rect, control_rect):
                continue
            return rect
        if fallback_zero_width is not None:
            if _intersects_with_margin(fallback_zero_width, control_rect):
                return fallback_zero_width
        return None

    def _visible_list_boxes(self, frame, deadline):
        """Collect visible LIST_BOX descendants bounded by depth/node/time."""
        found = []
        state_count = {"nodes": 0}

        def visit(acc, depth):
            if state_count["nodes"] >= _POPUP_MAX_NODES or self.clock() > deadline:
                return False
            state_count["nodes"] += 1
            states = _safe_states(acc)
            if states is None or _is_defunct(states, self.atspi):
                return True
            try:
                role = acc.get_role()
            except Exception:
                return True
            if role in _listbox_roles(self.atspi) and _is_visible(states, self.atspi):
                found.append(states)
                if len(found) > 1:
                    return False
            if depth >= _POPUP_MAX_DEPTH:
                return True
            try:
                child_count = int(acc.get_child_count())
            except Exception:
                return True
            for index in range(min(child_count, _POPUP_MAX_FRAME_CHILDREN)):
                if state_count["nodes"] >= _POPUP_MAX_NODES or self.clock() > deadline:
                    return False
                try:
                    child = acc.get_child_at_index(index)
                except Exception:
                    continue
                if child is None:
                    continue
                if not visit(child, depth + 1):
                    return False
            return True

        if not visit(frame, 0):
            return None
        return found

    def _popup_frame_candidates(self, main_frame, deadline):
        parent = None
        try:
            parent = main_frame.get_parent()
        except Exception:
            return None
        if parent is None:
            return None
        try:
            child_count = int(parent.get_child_count())
        except Exception:
            return None
        if child_count <= 0:
            return None
        main_index = None
        try:
            index = main_frame.get_index_in_parent()
            if isinstance(index, int) and index >= 0:
                main_index = index
        except Exception:
            main_index = None
        candidates = []
        for index in range(min(child_count, _POPUP_MAX_FRAMES)):
            if self.clock() > deadline:
                return None
            try:
                child = parent.get_child_at_index(index)
            except Exception:
                continue
            if child is None:
                continue
            if index == main_index or child is main_frame:
                continue
            child_states = _safe_states(child)
            if child_states is None or _is_defunct(child_states, self.atspi):
                continue
            if not _is_visible(child_states, self.atspi):
                continue
            try:
                role = child.get_role()
            except Exception:
                continue
            if role not in _window_roles(self.atspi) and role not in _listbox_roles(
                self.atspi
            ):
                continue
            listboxes = self._visible_list_boxes(child, deadline)
            if listboxes is None:
                return None
            if not listboxes:
                continue
            expanded = getattr(self.atspi.StateType, "EXPANDED", None)
            if expanded is None or any(
                not _state_contains(states, expanded) for states in listboxes
            ):
                return None
            candidates.append(child)
            if len(candidates) > 1:
                return None
        if len(candidates) != 1:
            return None
        return candidates[0]

    def popup_rect(self, editable, editable_states, control_rect, context):
        """Return a trusted native candidate popup rect in content coordinates.

        Only emitted when the focused control advertises a popup/autocomplete
        (HAS_POPUP + SUPPORTS_AUTOCOMPLETION), the same application has exactly
        one visible expanded LIST_BOX in a separate visible top-level frame,
        that frame's screen geometry normalizes inside the target window and
        is anchored to the focused control.  Never reads names, values, text,
        list contents or event payloads.
        """
        if (
            editable is None
            or control_rect is None
            or context is None
            or not context.get("valid")
        ):
            return None
        states = editable_states if editable_states is not None else _safe_states(editable)
        if states is None or _is_defunct(states, self.atspi):
            return None
        has_popup = getattr(self.atspi.StateType, "HAS_POPUP", None)
        autocomplete = getattr(
            self.atspi.StateType, "SUPPORTS_AUTOCOMPLETION", None
        )
        if has_popup is None or autocomplete is None:
            return None
        if not _state_contains(states, has_popup) or not _state_contains(
            states, autocomplete
        ):
            return None
        window_rect = context.get("bounds")
        if window_rect is None:
            return None
        main_frame, _frame_rect = self.window_frame(editable)
        if main_frame is None:
            return None
        main_screen = self._extents_at(main_frame, self.atspi.CoordType.SCREEN)
        if main_screen is None:
            return None
        popup_frame = self._popup_frame_candidates(
            main_frame, self.clock() + _POPUP_TIME_BUDGET
        )
        if popup_frame is None:
            return None
        popup_screen = self._extents_at(popup_frame, self.atspi.CoordType.SCREEN)
        if popup_screen is None:
            return None
        ox, oy = context.get("origin", (0, 0))
        local = offset_rect(
            popup_screen,
            -(main_screen["x"] + ox),
            -(main_screen["y"] + oy),
        )
        if local is None:
            return None
        if not _rect_fits_window(local, window_rect):
            return None
        if not _rect_inside_window(local, window_rect):
            return None
        if not _popup_is_anchored(local, control_rect):
            return None
        return local

    def focused_rect(
        self,
        focused,
        editable=_UNSET,
        editable_states=None,
        editable_role=None,
        context=_UNSET,
    ):
        """Compute the output rectangle and whether it is a large editor.

        Returns (rect_or_None, is_large_editor).
        """
        if focused is None:
            return None, False
        if editable is _UNSET:
            editable, editable_states, editable_role = self.resolve_editable(
                focused
            )
        if editable is None:
            return None, False
        if not _is_visible(editable_states, self.atspi):
            return None, False
        control_raw = self._extents(editable)
        if control_raw is None:
            return None, False
        if context is _UNSET:
            context = self.window_context(editable)
        if context is None or not context.get("valid"):
            return None, False
        scale = context["scale"]
        window_rect = context["bounds"]
        ox, oy = context["origin"]
        control_rect = normalize_rect(control_raw, scale)
        control_rect = offset_rect(control_rect, -ox, -oy)
        if control_rect is None:
            return None, False
        if window_rect is not None and not _rect_fits_window(control_rect, window_rect):
            return None, False
        if not _rect_inside_window(control_rect, window_rect):
            return None, False
        large = _is_large_editor(
            editable_role, editable_states, control_rect, window_rect, self.atspi
        )
        if large:
            caret_raw = self._caret_rect(editable, control_raw)
            if caret_raw is not None:
                caret = normalize_rect(caret_raw, scale)
                caret = offset_rect(caret, -ox, -oy)
                if (
                    caret is not None
                    and (window_rect is None or _rect_fits_window(caret, window_rect))
                    and _rect_inside_window(caret, window_rect)
                    and _intersects_with_margin(caret, control_rect)
                ):
                    control_rect = caret
        if not _rect_fits_window(control_rect, window_rect):
            return None, False
        if not _rect_inside_window(control_rect, window_rect):
            return None, False
        return control_rect, large


def format_output(rect, popup=None):
    if rect is None:
        return "null\n"
    ordered = {"x": rect["x"], "y": rect["y"], "w": rect["w"], "h": rect["h"]}
    if popup is None and isinstance(rect, dict) and "popup" in rect:
        popup = rect.get("popup")
    if popup is not None:
        ordered["popup"] = {
            "x": popup["x"],
            "y": popup["y"],
            "w": popup["w"],
            "h": popup["h"],
        }
    return json.dumps(ordered, separators=(",", ":")) + "\n"


class FocusRectService:
    """Event-driven glue: coalesce AT-SPI events, resolve and emit changes."""

    def __init__(self, resolver, glib, emit, *, debounce_ms=_EMIT_DEBOUNCE_MS):
        self.resolver = resolver
        self.glib = glib
        self.emit = emit
        self.debounce_ms = debounce_ms
        self.current_focused = None
        self.current_editable = None
        self.current_is_large = False
        self.window_context = _UNSET
        self._last_output = _UNSET
        self._pending_hint = _UNSET
        self._scheduled = False
        self._popup_poll_scheduled = False
        self._stopped = False
        self._loop = None

    def stop(self):
        if self._stopped:
            return
        self._stopped = True
        loop = self._loop
        if loop is not None:
            try:
                loop.quit()
            except Exception:
                pass

    @property
    def stopped(self):
        return self._stopped

    def _write(self, rect, popup=None):
        if self._stopped:
            return
        if rect is None:
            payload = None
        else:
            payload = {
                "x": rect["x"],
                "y": rect["y"],
                "w": rect["w"],
                "h": rect["h"],
            }
            if popup is not None:
                payload["popup"] = {
                    "x": popup["x"],
                    "y": popup["y"],
                    "w": popup["w"],
                    "h": popup["h"],
                }
        if payload == self._last_output:
            return
        try:
            self.emit(payload)
        except (BrokenPipeError, OSError):
            self.stop()
            return
        self._last_output = payload

    def _schedule(self):
        if self._stopped or self._scheduled:
            return
        self._scheduled = True
        self.glib.timeout_add(self.debounce_ms, self._flush_scheduled)

    def _flush_scheduled(self):
        self._scheduled = False
        if self._stopped:
            return False
        self._step()
        return False

    def _schedule_popup_poll(self):
        if self._stopped or self._popup_poll_scheduled:
            return
        self._popup_poll_scheduled = True
        self.glib.timeout_add(_POPUP_REVALIDATE_MS, self._poll_popup)

    def _poll_popup(self):
        self._popup_poll_scheduled = False
        if self._stopped:
            return False
        self._step()
        return False

    def _event_source(self, event):
        source = getattr(event, "source", None)
        if source is None:
            return None
        try:
            pid = source.get_process_id()
        except Exception:
            pid = None
        if not isinstance(pid, int) or pid <= 0:
            try:
                app = source.get_application()
                pid = app.get_process_id() if app is not None else None
            except Exception:
                pid = None
        if not isinstance(pid, int) or not self.resolver.pid_matches(pid):
            return None
        return source

    def on_event(self, event):
        if self._stopped:
            return False
        try:
            etype = event.type
        except Exception:
            return False
        source = self._event_source(event)
        if source is None:
            return False
        if etype == _FOCUS_EVENT:
            try:
                gained = bool(event.detail1)
            except Exception:
                gained = False
            if gained:
                self._pending_hint = source
            else:
                self._pending_hint = None
            self._schedule()
        elif etype == _CARET_EVENT:
            if self.current_editable is None or self.current_is_large:
                self._schedule()
        elif etype in (
            "object:state-changed:showing",
            "object:state-changed:visible",
            "object:bounds-changed",
            "object:visible-data-changed",
            "object:destroy",
            "window:activate",
        ):
            self.window_context = _UNSET
            self._schedule()
        return False

    def initial(self, apps=None):
        self._step(apps=apps)

    def _step(self, apps=None):
        if self._stopped:
            return
        hint = self._pending_hint
        self._pending_hint = _UNSET
        focused = None
        focused_states = None
        focus_lost = hint is None
        if hint is not _UNSET and hint is not None:
            states = _safe_states(hint)
            if _is_focused_state(states, self.resolver.atspi):
                focused = hint
                focused_states = states
        if (
            focused is None
            and not focus_lost
            and self.current_focused is not None
        ):
            states = _safe_states(self.current_focused)
            if _is_focused_state(states, self.resolver.atspi):
                focused = self.current_focused
                focused_states = states
        new_focus = focus_lost
        if focused is None:
            if apps is None:
                apps = self.resolver.target_apps()
            focused = self.resolver.find_focused(apps)
            focused_states = _safe_states(focused) if focused is not None else None
            new_focus = True
        editable, editable_states, editable_role = self.resolver.resolve_editable(
            focused, focused_states
        )
        if focused is None:
            self.current_focused = None
            self.current_editable = None
            self.current_is_large = False
            self.window_context = _UNSET
            self._write(None)
            return
        if editable is not self.current_editable or new_focus:
            self.window_context = _UNSET
        if self.window_context is _UNSET and editable is not None:
            self.window_context = self.resolver.window_context(editable)
        rect, large = self.resolver.focused_rect(
            focused,
            editable,
            editable_states,
            editable_role,
            context=self.window_context,
        )
        popup = None
        if rect is not None and editable is not None:
            popup = self.resolver.popup_rect(
                editable, editable_states, rect, self.window_context
            )
        self.current_focused = focused
        self.current_editable = editable
        self.current_is_large = large
        self._write(rect, popup)
        if popup is not None and not self._stopped:
            self._schedule_popup_poll()

    def run(self):
        self._loop = self.glib.MainLoop()
        try:
            self._loop.run()
        finally:
            self._loop = None


def _prepare_accessibility_bus():
    """Find an existing AT-SPI bus without starting services or aborting."""
    address = os.environ.get("AT_SPI_BUS_ADDRESS", "").strip()
    try:
        from gi.repository import Gio, GLib
    except Exception:
        return None

    def usable(candidate):
        if not candidate:
            return False
        try:
            conn = Gio.DBusConnection.new_for_address_sync(
                candidate,
                Gio.DBusConnectionFlags.AUTHENTICATION_CLIENT
                | Gio.DBusConnectionFlags.MESSAGE_BUS_CONNECTION,
                None,
                None,
            )
            conn.close_sync(None)
        except Exception:
            return False
        os.environ["AT_SPI_BUS_ADDRESS"] = candidate
        return True

    if address:
        return address if usable(address) else None

    candidate = None
    try:
        session = Gio.bus_get_sync(Gio.BusType.SESSION, None)
        has_owner = session.call_sync(
            "org.freedesktop.DBus",
            "/org/freedesktop/DBus",
            "org.freedesktop.DBus",
            "NameHasOwner",
            GLib.Variant("(s)", ("org.a11y.Bus",)),
            None,
            Gio.DBusCallFlags.NO_AUTO_START,
            500,
            None,
        )
        if has_owner.unpack()[0]:
            reply = session.call_sync(
                "org.a11y.Bus",
                "/org/a11y/bus",
                "org.a11y.Bus",
                "GetAddress",
                None,
                None,
                Gio.DBusCallFlags.NO_AUTO_START,
                500,
                None,
            )
            candidate = reply.unpack()[0]
    except Exception:
        candidate = None
    if usable(candidate):
        return candidate

    runtime_dir = os.environ.get("XDG_RUNTIME_DIR")
    if runtime_dir:
        for name in ("bus", "bus_0"):
            path = os.path.join(runtime_dir, "at-spi", name)
            if not os.path.exists(path):
                continue
            if usable(f"unix:path={path}"):
                return os.environ["AT_SPI_BUS_ADDRESS"]
    return None


def _load_atspi():
    try:
        import gi

        gi.require_version("Atspi", "2.0")
        gi.require_version("GLib", "2.0")
        from gi.repository import Atspi, GLib
    except Exception:
        return None, None
    return Atspi, GLib


def _stdout_emitter():
    def emit(rect):
        try:
            sys.stdout.write(format_output(rect))
            sys.stdout.flush()
        except BrokenPipeError:
            try:
                devnull = os.open(os.devnull, os.O_WRONLY)
                os.dup2(devnull, 1)
                os.close(devnull)
            except OSError:
                pass
            raise

    return emit


def _positive_int_arg(text):
    try:
        value = float(text)
    except ValueError:
        return None
    if not math.isfinite(value) or not value.is_integer():
        return None
    value = int(value)
    return value if value > 0 else None


def main(argv=None):
    args = list(sys.argv[1:] if argv is None else argv)
    usage = "usage: focus-rect.py PID WIDTH HEIGHT\n"
    if len(args) != 3:
        sys.stderr.write(usage)
        return 2
    target_pid = _positive_int_arg(args[0])
    width = _positive_int_arg(args[1])
    height = _positive_int_arg(args[2])
    if target_pid is None or width is None or height is None:
        sys.stderr.write(usage)
        return 2
    window_size = (width, height)

    emit = _stdout_emitter()
    if _prepare_accessibility_bus() is None:
        emit(None)
        return 0
    atspi, glib = _load_atspi()
    if atspi is None:
        emit(None)
        return 0
    resolver = FocusResolver(atspi, target_pid, window_size=window_size)
    try:
        apps = resolver.target_apps()
    except Exception:
        apps = []
    if not apps:
        emit(None)
        return 0

    service = FocusRectService(resolver, glib, emit)

    def on_event(event):
        return service.on_event(event)

    listener = None
    try:
        listener = atspi.EventListener.new(on_event)
        registered_focus = False
        for event_name in _EVENTS:
            try:
                ok = bool(listener.register(event_name))
            except Exception:
                ok = False
            if event_name == _FOCUS_EVENT:
                registered_focus = ok
        if not registered_focus:
            emit(None)
            return 0
    except Exception:
        emit(None)
        return 0

    def stop_handler(_signum, _frame):
        service.stop()

    for signum in (signal.SIGTERM, signal.SIGINT, signal.SIGHUP):
        try:
            signal.signal(signum, stop_handler)
        except Exception:
            pass

    try:
        service.initial(apps)
        if not service.stopped:
            service.run()
    except KeyboardInterrupt:
        service.stop()
    finally:
        service.stop()
        # Keep the listener alive until now so GC cannot drop callbacks.
        _ = listener
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
