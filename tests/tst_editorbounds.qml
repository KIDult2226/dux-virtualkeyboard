import QtQuick
import QtTest
import ".." as VK
import qs.Services
import qs.Common
import TestProbe

// Exercises the real EditorBounds overlay state machine under offscreen Qt.
// The focus helper process is replaced by the Process stub; geometry input is
// fed through update() and compositor layout events through NiriService.
TestCase {
    id: testCase

    name: "EditorBounds"
    when: windowShown
    width: 400
    height: 300

    property var fakeOutput: ({ name: "DSN-1", width: 1280, height: 853 })
    property var board: ({ c: 640, y: 464, w: 373, h: 377, g: 218 })
    property int naturalY: 34
    property int windowId: 7
    property int windowPid: 100
    property int tileX: 4

    Item {
        id: fixture

        VK.EditorBounds {
            id: editor
            tracking: true
            reserved: false
            output: testCase.fakeOutput
            board: testCase.board
            split: true
            minimumHeight: 318
            liftSupported: true
        }
    }

    Component {
        id: destroyableComponent

        VK.EditorBounds {
            tracking: true
            reserved: false
            output: testCase.fakeOutput
            board: testCase.board
            split: true
            minimumHeight: 318
            liftSupported: true
        }
    }

    Loader {
        id: destroyableLoader
        active: false
        sourceComponent: destroyableComponent
    }

    function makeWindow(id, pid, x, y, h, lift) {
        const layout = {
            tile_pos_in_workspace_view: [x, y],
            window_offset_in_tile: [0, 0],
            window_size: [634, h]
        };
        if (lift > 0)
            layout.lift_y = lift;
        return { id: id, pid: pid, is_floating: false, workspace_id: 1, is_focused: true, layout: layout };
    }

    function publish(lift, y, x, h) {
        NiriService.windows = [makeWindow(testCase.windowId, testCase.windowPid,
            x === undefined ? testCase.tileX : x,
            y === undefined ? testCase.naturalY : y,
            h === undefined ? 770 : h, lift || 0)];
    }

    function lifts() {
        return NiriService.requests.filter(r => r.SetWindowLift !== undefined).map(r => r.SetWindowLift);
    }

    function clearRequests() {
        NiriService.requests = [];
    }

    function bottomField() {
        return { x: 298, y: 696, w: 310, h: 49 };
    }

    function topField() {
        return { x: 102, y: 22, w: 310, h: 49 };
    }

    function init() {
        editor.tracking = false;
        NiriService.reset();
        CompositorService.isNiri = true;
        ShellLayout.bottomReservation = 0;
        SettingsData.dockReservation = 0;
        testCase.fakeOutput = { name: "DSN-1", width: 1280, height: 853 };
        testCase.board = { c: 640, y: 464, w: 373, h: 377, g: 218 };
        testCase.naturalY = 34;
        testCase.windowId = 7;
        testCase.windowPid = 100;
        testCase.tileX = 4;
        editor.tracking = true;
        editor.reserved = false;
        editor.split = true;
        editor.minimumHeight = 318;
        editor.liftSupported = true;
        editor.field = null;
        editor.popupField = null;
        editor.measured = false;
        editor.geometryWindowId = -1;
        editor.geometryField = null;
        editor.geometrySerial = 0;
        editor.geometryKind = "";
        editor.geometryRejectedThrough = 0;
        Recorder.reset();
    }

    function startWithWindow() {
        publish(0);
        wait(20);
        clearRequests();
    }

    function test_overlay_has_zero_inset_and_unknown_stays_put() {
        startWithWindow();
        compare(editor.inset, 0, "overlay never reserves a global edge");
        const frame = editor.plannedFrame;
        compare(frame.y, 464);
        editor.update(null);
        wait(20);
        compare(lifts().length, 0, "unknown coordinates never move or reserve");
        compare(editor.plannedFrame, frame);
        compare(editor.fieldKnown, false);
    }

    function test_top_field_never_moves_and_bottom_lifts_minimally() {
        startWithWindow();
        editor.update(topField());
        wait(20);
        compare(lifts().length, 0, "top field / address bar does not move");
        compare(editor.plannedFrame.y, 464);

        // Local bottom field becomes output y=730..779; board top=464.
        editor.update(bottomField());
        wait(20);
        let sent = lifts();
        compare(sent.length, 1);
        compare(sent[0].id, 7);
        compare(sent[0].lift, 315);
        compare(editor.plannedFrame.y, 464, "keyboard stays at bottom for a bottom field");

        // Echo from the compositor confirms; repeated geometry sends nothing.
        publish(315);
        wait(20);
        compare(editor.appliedLift, 315);
        editor.update(bottomField());
        wait(20);
        publish(315);
        wait(20);
        compare(lifts().length, 1, "no accumulation or jitter on repeated events");

        // Switching the same window to a top field restores absolute 0.
        editor.update(topField());
        wait(20);
        sent = lifts();
        compare(sent.length, 2);
        compare(sent[1].lift, 0);
        publish(0);
        wait(20);
        compare(editor.appliedLift, 0);
    }

    function test_brief_null_holds_lift_then_releases() {
        startWithWindow();
        editor.update(bottomField());
        wait(20);
        publish(315);
        wait(20);
        clearRequests();

        editor.update(null);
        wait(80);
        compare(lifts().length, 0, "transient null does not release");
        compare(editor.fieldKnown, true, "known field is held briefly");
        editor.update(bottomField());
        wait(60);
        compare(lifts().length, 0);

        editor.update(null);
        wait(320);
        compare(editor.fieldKnown, false);
        compare(lifts().length, 1, "persistent null releases the lift");
        compare(lifts()[0].lift, 0);
    }

    function test_hide_and_window_switch_release_our_own_id() {
        startWithWindow();
        editor.update(bottomField());
        wait(20);
        publish(315);
        wait(20);
        clearRequests();

        // Tracking ends (keyboard hide / close animation): clear immediately.
        editor.tracking = false;
        wait(20);
        compare(lifts().length, 1);
        compare(lifts()[0].id, 7);
        compare(lifts()[0].lift, 0);
        compare(editor.inset, 0);

        // New focused window: clear old id before any new lift.
        editor.tracking = true;
        clearRequests();
        publish(0);
        wait(20);
        editor.update(bottomField());
        wait(20);
        publish(315);
        wait(20);
        clearRequests();
        testCase.windowId = 14;
        testCase.windowPid = 101;
        publish(0);
        wait(20);
        compare(lifts().length, 1, "old window lift cleared on switch");
        compare(lifts()[0].id, 7);
        compare(lifts()[0].lift, 0);
        editor.update(bottomField());
        wait(20);
        const after = lifts();
        compare(after[after.length - 1].id, 14);
        compare(after[after.length - 1].lift, 315);
    }

    function test_user_move_auto_clear_is_not_overwritten() {
        startWithWindow();
        editor.update(bottomField());
        wait(20);
        publish(315);
        wait(20);
        clearRequests();

        // User moves the window: compositor auto-clears lift, natural x changes.
        publish(0, undefined, 120);
        wait(30);
        compare(lifts().length, 0, "no re-lift after the user moved the window");
        compare(editor.appliedLift, 0);
        // Same field again still suppressed.
        editor.update(bottomField());
        wait(20);
        compare(lifts().length, 0);
        // A genuinely different field may be avoided again.
        const wide = { x: 100, y: 650, w: 400, h: 49 };
        editor.update(wide);
        wait(20);
        compare(lifts().length, 1);
        compare(lifts()[0].id, 7);
        compare(lifts()[0].lift, Math.ceil(34 + wide.y + wide.h - 464));
    }

    function test_dock_mode_reserves_and_overlay_is_zero() {
        startWithWindow();
        editor.update(bottomField());
        wait(20);
        publish(315);
        wait(20);
        clearRequests();

        editor.reserved = true;
        wait(20);
        compare(editor.inset, 389, "explicit dedicated area reserves the bottom edge");
        compare(lifts().length, 1);
        compare(lifts()[0].lift, 0);
        clearRequests();
        editor.update(bottomField());
        wait(20);
        compare(lifts().length, 0, "dedicated reserved mode never uses the overlay lift");

        SettingsData.dockReservation = 20;
        wait(20);
        compare(editor.inset, 369, "reservation never subtracts the dock twice");

        editor.reserved = false;
        wait(20);
        compare(editor.inset, 0, "returning to regular overlay releases the edge");
        compare(lifts().length, 1, "overlay re-evaluates the current field");
        compare(lifts()[0].lift, 315);
    }

    function test_rotation_clears_old_lift_and_recomputes() {
        startWithWindow();
        editor.update(bottomField());
        wait(20);
        publish(315);
        wait(20);
        clearRequests();

        testCase.fakeOutput = { name: "DSN-1", width: 853, height: 1280 };
        testCase.board = { c: 426, y: 700, w: 280, h: 560, g: 180 };
        publish(0, 34, 4, 1200);
        wait(30);
        compare(lifts().length, 1, "rotation clears the old visual lift");
        compare(lifts()[0].lift, 0);
        clearRequests();

        // New orientation field at local y=1100: output bottom 34+1149=1183,
        // board top 700 => lift 483.
        editor.update({ x: 200, y: 1100, w: 300, h: 49 });
        wait(20);
        compare(lifts().length, 1);
        compare(lifts()[0].lift, 483);
    }

    function test_capability_missing_is_overlay_only_until_probe_succeeds() {
        startWithWindow();
        editor.liftSupported = false;
        wait(20);
        editor.update(bottomField());
        wait(20);
        compare(lifts().length, 0, "old niri without window_lift never moves the window");
        compare(editor.plannedFrame.y, 464);
        compare(editor.inset, 0);

        editor.liftSupported = true;
        wait(20);
        compare(lifts().length, 1);
        compare(lifts()[0].lift, 315);
    }

    function test_destruction_clears_and_reopen_starts_fresh() {
        editor.tracking = false;
        NiriService.reset();
        NiriService.currentOutput = "DSN-1";
        publish(0);
        destroyableLoader.active = true;
        wait(20);
        const first = destroyableLoader.item;
        compare(first !== null, true);
        clearRequests();
        first.update(bottomField());
        wait(20);
        compare(lifts().length, 1);
        compare(lifts()[0].lift, 315);
        publish(315);
        wait(20);
        clearRequests();

        // Destroying the board (hide -> finishClose) clears its lift.
        destroyableLoader.active = false;
        wait(20);
        compare(lifts().length, 1, "destruction clears the owned lift");
        compare(lifts()[0].id, 7);
        compare(lifts()[0].lift, 0);
        clearRequests();

        // Reopening creates a fresh state and lifts again from absolute zero.
        publish(0);
        destroyableLoader.active = true;
        wait(20);
        const second = destroyableLoader.item;
        compare(second !== first, true);
        second.update(bottomField());
        wait(20);
        compare(lifts().length, 1, "reopened board lifts once, no stale state");
        compare(lifts()[0].id, 7);
        compare(lifts()[0].lift, 315);
        destroyableLoader.active = false;
        wait(20);
        clearRequests();
    }

    function test_helper_argv_and_size_change() {
        startWithWindow();
        verify(Recorder.commands.length >= 1, "helper started for the focused window");
        compare(JSON.stringify(Recorder.commands[Recorder.commands.length - 1]),
                JSON.stringify(["python3", "-B", "/tmp/virtualKeyboard/focus-rect.py", "100", "634", "770"]));

        editor.update(bottomField());
        wait(20);
        publish(315);
        wait(20);
        const before = Recorder.commands.length;
        editor.update(bottomField());
        wait(20);
        publish(315);
        wait(20);
        compare(Recorder.commands.length, before, "lift echo and field updates do not restart the helper");
        clearRequests();

        // Window geometry change: old rect/lift are discarded, helper restarts
        // with the new niri logical size, and no stale lift is reused.
        publish(0, undefined, undefined, 500);
        wait(30);
        compare(editor.fieldKnown, false);
        const cleared = lifts();
        compare(cleared.length, 1, "old lift cleared on size change");
        compare(cleared[0].lift, 0);
        compare(JSON.stringify(Recorder.commands[Recorder.commands.length - 1]),
                JSON.stringify(["python3", "-B", "/tmp/virtualKeyboard/focus-rect.py", "100", "634", "500"]));

        clearRequests();
        editor.minimumHeight = 330;
        const lowered = { x: 100, y: 450, w: 400, h: 49 };
        editor.update(lowered);
        wait(20);
        const sent = lifts();
        compare(sent.length, 1);
        compare(sent[0].lift, Math.ceil(34 + lowered.y + lowered.h - 464));
    }

    function test_unknown_field_is_zero_inset_and_never_sends_actions() {
        NiriService.reset();
        editor.liftSupported = true;
        publish(0);
        wait(20);
        editor.update(null);
        wait(30);
        compare(editor.inset, 0, "unknown coordinates reserve nothing");
        compare(editor.fieldKnown, false);
        compare(editor.plannedFrame.y, editor.board.y, "board stays at its preferred position");
        compare(NiriService.requests.length, 0, "no edge, lift or resize request for unknown field");
        // An app-driven layout update with the same window/size is not a
        // helper restart or a new avoidance request.
        publish(0, 20);
        wait(30);
        compare(editor.inset, 0);
        compare(NiriService.requests.length, 0);
    }

    function test_old_niri_without_lift_is_overlay_only_without_retry() {
        NiriService.reset();
        editor.liftSupported = false;
        publish(0);
        wait(20);
        const low = { x: 100, y: 650, w: 400, h: 49 };
        editor.update(low);
        wait(30);
        compare(editor.inset, 0);
        compare(editor.appliedLift, 0);
        compare(editor.plannedFrame.y, editor.board.y, "old compositor keeps the keyboard at bottom");
        compare(NiriService.requests.length, 0, "capability absence sends no SetWindowLift/Action");
        // Repeated layout refreshes must not loop or retry unsupported actions.
        publish(0);
        wait(30);
        editor.update(low);
        wait(30);
        compare(NiriService.requests.length, 0);
        compare(editor.inset, 0);
    }

    function test_droidloom_null_and_size_churn_zero_inset_no_requests() {
        startWithWindow();
        editor.update(null);
        wait(30);
        compare(editor.inset, 0);
        compare(NiriService.requests.length, 0, "AT-SPI null never reserves or moves");
        // QQ/DroidLoom Activity relaunch resizes the tile between 770 and 437.
        publish(0, undefined, undefined, 437);
        wait(30);
        compare(editor.inset, 0);
        compare(editor.fieldKnown, false);
        compare(NiriService.requests.length, 0);
        compare(JSON.stringify(Recorder.commands[Recorder.commands.length - 1]),
                JSON.stringify(["python3", "-B", "/tmp/virtualKeyboard/focus-rect.py", "100", "634", "437"]));
        publish(0, undefined, undefined, 770);
        wait(30);
        compare(editor.inset, 0);
        compare(NiriService.requests.length, 0);
        compare(JSON.stringify(Recorder.commands[Recorder.commands.length - 1]),
                JSON.stringify(["python3", "-B", "/tmp/virtualKeyboard/focus-rect.py", "100", "634", "770"]));
        // Same-size layout churn does not restart the helper.
        const before = Recorder.commands.length;
        publish(0, 40);
        wait(30);
        compare(Recorder.commands.length, before);
        compare(NiriService.requests.length, 0);
        compare(editor.inset, 0);
    }

    function test_field_outside_window_is_unknown_not_bottom() {
        startWithWindow();
        editor.update({ x: 298, y: 760, w: 310, h: 49 });
        wait(20);
        compare(editor.fieldKnown, false);
        compare(lifts().length, 0);
        compare(editor.plannedFrame.y, 464);
    }

    function test_touching_or_small_gap_never_lifts_for_margin() {
        startWithWindow();
        // Output field bottom = board.y (464) exactly, then 1px and 8px above.
        for (const localY of [381, 380, 373]) {
            clearRequests();
            editor.update({ x: 298, y: localY, w: 310, h: 49 });
            wait(20);
            compare(lifts().length, 0, "no lift without a real intersection");
            compare(editor.plannedFrame, editor.board);
        }

        // One real pixel of overlap lifts the window 1px; the keyboard frame
        // never moves down into bottom slack.
        clearRequests();
        editor.update({ x: 298, y: 382, w: 310, h: 49 });
        wait(20);
        const onePixel = lifts();
        compare(onePixel.length, 1, "1px overlap lifts the window");
        compare(onePixel[0].lift, 1);
        compare(editor.plannedFrame, editor.board, "keyboard frame stays fixed");

        // A raised board lifts the window by the real 1px intersection.
        testCase.board = { c: 640, y: 200, w: 373, h: 377, g: 218 };
        wait(20);
        clearRequests();
        editor.update({ x: 298, y: 118, w: 310, h: 49 });
        wait(20);
        const sent = lifts();
        compare(sent.length, 1);
        compare(sent[0].lift, 1);
        compare(editor.plannedFrame, editor.board);
    }

    function test_geometry_source_and_helper_priority_clear_safely() {
        startWithWindow();
        // Geometry for the focused window alone supplies the content-local
        // bottom field when the helper has no complete field.
        editor.geometryWindowId = testCase.windowId;
        editor.geometryField = bottomField();
        editor.geometrySerial++;
        wait(20);
        let sent = lifts();
        compare(sent.length, 1, "geometry alone triggers the overlay lift");
        compare(sent[0].id, 7);
        compare(sent[0].lift, 315);
        compare(editor.fieldKnown, true);
        compare(editor.geometryUsed, true);
        publish(315);
        wait(20);
        clearRequests();

        // Matching complete helper field is the same target: no duplicate lift
        // and it becomes the avoidance field.
        editor.update(bottomField());
        wait(20);
        compare(lifts().length, 0, "matching complete helper field replaces geometry without moving");
        compare(editor.geometryUsed, false);

        // Conflicting helper field is stale: a top geometry field wins and
        // releases the old bottom lift instead of trusting the old full box.
        editor.geometryField = topField();
        editor.geometrySerial++;
        wait(20);
        sent = lifts();
        compare(sent.length, 1);
        compare(sent[0].lift, 0, "conflicting helper field does not override newer geometry");
        compare(editor.geometryUsed, true);
        publish(0);
        wait(20);
        clearRequests();

        // Helper catches up to the top field: same target, no move either way.
        editor.update(topField());
        wait(20);
        compare(lifts().length, 0);
        compare(editor.geometryUsed, false);

        // Geometry moves to the bottom while the helper still reports top:
        // conflict falls back to the newer geometry and lifts the full bottom field.
        editor.geometryField = bottomField();
        editor.geometrySerial++;
        wait(20);
        sent = lifts();
        compare(sent.length, 1);
        compare(sent[0].lift, 315, "newer bottom geometry wins over stale top helper field");
        compare(editor.geometryUsed, true);
        publish(315);
        wait(20);
        clearRequests();

        // Helper catches up again; helper loss falls back to the same geometry.
        editor.update(bottomField());
        wait(20);
        compare(lifts().length, 0);
        compare(editor.geometryUsed, false);
        editor.update(null);
        wait(300);
        compare(editor.geometryUsed, true);
        compare(lifts().length, 0);

        // Geometry clear with no helper field leaves unknown coordinates put.
        editor.geometryWindowId = -1;
        editor.geometryField = null;
        editor.geometrySerial++;
        wait(20);
        sent = lifts();
        compare(sent.length, 1);
        compare(sent[0].lift, 0);
        publish(0);
        wait(20);
        compare(editor.appliedLift, 0);
    }

    function test_complete_helper_field_beats_niri_caret_line() {
        startWithWindow();
        // Niri cursor geometry alone protects only the caret line (local
        // y716..732 -> output bottom 766, overlapping the keyboard by 302px).
        editor.geometryWindowId = testCase.windowId;
        editor.geometryField = { x: 302, y: 716, w: 0, h: 16 };
        editor.geometrySerial++;
        wait(20);
        let sent = lifts();
        compare(sent.length, 1);
        compare(sent[0].lift, 302, "caret-only fallback protects the caret line");
        compare(editor.geometryUsed, true);
        publish(302);
        wait(20);
        clearRequests();

        // The matching helper field has local bottom 745 (output 779), so the
        // residual overlap is 315px and the whole field stays visible.
        editor.update(bottomField());
        wait(20);
        sent = lifts();
        compare(sent.length, 1);
        compare(sent[0].lift, 315, "complete helper field extends avoidance beyond the caret");
        compare(editor.geometryUsed, false);
        publish(315);
        wait(20);
        clearRequests();

        // Moving the caret inside the same field does not shrink the complete
        // helper field. A caret clearly in another field marks the helper stale.
        editor.geometryField = { x: 306, y: 700, w: 0, h: 16 };
        editor.geometrySerial++;
        wait(20);
        compare(lifts().length, 0, "caret updates inside the same field keep full-field protection");
        editor.geometryField = { x: 102, y: 22, w: 0, h: 16 };
        editor.geometrySerial++;
        wait(20);
        sent = lifts();
        compare(sent.length, 1);
        compare(sent[0].lift, 0, "top caret releases the lift instead of trusting a stale bottom helper");
        compare(editor.geometryUsed, true);
    }

    function test_stale_helper_and_large_editor_prefer_niri_caret() {
        startWithWindow();
        // Helper still reports the previous top field while a new bottom caret
        // has arrived: caret and full box clearly conflict, so use the caret.
        editor.update(topField());
        wait(20);
        editor.geometryWindowId = testCase.windowId;
        editor.geometryField = { x: 302, y: 716, w: 0, h: 16 };
        editor.geometrySerial++;
        wait(20);
        let sent = lifts();
        compare(sent.length, 1);
        compare(sent[0].lift, 302, "conflicting stale helper field does not hide the niri caret");
        compare(editor.geometryUsed, true);
        publish(302);
        wait(20);
        clearRequests();

        // Helper catches up: full field is trusted for the same caret target.
        editor.update(bottomField());
        wait(20);
        sent = lifts();
        compare(sent.length, 1);
        compare(sent[0].lift, 315);
        compare(editor.geometryUsed, false);
        publish(315);
        wait(20);
        clearRequests();

        // A huge document/editor box (h=300 >= 192 for a 770px window) must
        // not push away the caret line even when the caret lies inside it.
        editor.update({ x: 100, y: 400, w: 500, h: 300 });
        wait(20);
        sent = lifts();
        compare(sent.length, 1);
        compare(sent[0].lift, 302, "large editor box yields to the caret inside it");
        compare(editor.geometryUsed, true);
        publish(302);
        wait(20);
        clearRequests();

        // Popup from a conflicting helper field is suppressed with that field.
        editor.update({ x: 298, y: 20, w: 310, h: 49,
                        popup: { x: 202, y: 100, w: 310, h: 600 } });
        wait(20);
        compare(lifts().length, 0, "stale helper popup and field are ignored");
        compare(editor.geometryUsed, true);
    }

    function test_geometry_rejects_old_window_resize_and_maps_tap() {
        startWithWindow();
        // Event for another window is not applied to the focused window.
        editor.geometryWindowId = 999;
        editor.geometryField = bottomField();
        editor.geometrySerial++;
        wait(20);
        compare(editor.fieldKnown, false);
        compare(lifts().length, 0);

        // Current window geometry lifts; a content resize invalidates the old rect
        // until a new geometry event arrives.
        editor.geometryWindowId = testCase.windowId;
        editor.geometryField = bottomField();
        editor.geometrySerial++;
        wait(20);
        compare(lifts()[0].lift, 315);
        publish(315);
        wait(20);
        clearRequests();
        publish(315, undefined, undefined, 500);
        wait(20);
        compare(editor.fieldKnown, false, "old rect is rejected after window size change");
        compare(lifts().length, 1);
        compare(lifts()[0].lift, 0);

        // Restore the tall window and feed a confirmed editor tap point (w=0,h=1).
        testCase.windowId = 7;
        publish(0, undefined, undefined, 770);
        wait(20);
        clearRequests();
        editor.geometryWindowId = testCase.windowId;
        editor.geometryField = { x: 298, y: 740, w: 0, h: 1 };
        editor.geometrySerial++;
        wait(20);
        compare(editor.fieldKnown, true);
        const sent = lifts();
        compare(sent.length, 1);
        compare(sent[0].lift, 311);
    }

    function test_popup_rect_only_joins_when_intersecting_and_disappears() {
        startWithWindow();
        const field = { x: 298, y: 20, w: 310, h: 49 };
        editor.update(field);
        wait(20);
        compare(lifts().length, 0, "field above keyboard needs no lift");
        clearRequests();

        // Actual popup rect above the keyboard panels is ignored.
        editor.popupField = { x: 202, y: 100, w: 310, h: 300 };
        wait(20);
        compare(lifts().length, 0);
        compare(editor.plannedFrame.y, 464);

        // Popup intersecting the keyboard lifts by the remaining real overlap.
        editor.popupField = { x: 202, y: 100, w: 310, h: 369 };
        wait(20);
        let sent = lifts();
        compare(sent.length, 1);
        compare(sent[0].lift, 39);
        compare(editor.plannedFrame.y, 464, "popup never moves the keyboard itself");
        clearRequests();

        // Overlong list is capped so the whole field stays above the output top
        // (field output top is 34 + 20 = 54).
        editor.popupField = { x: 202, y: 100, w: 310, h: 600 };
        wait(20);
        sent = lifts();
        compare(sent.length, 1);
        compare(sent[0].lift, 54);
        clearRequests();

        // Popup disappears: return to the field-only lift.
        editor.popupField = null;
        wait(20);
        sent = lifts();
        compare(sent.length, 1);
        compare(sent[0].lift, 0);
    }

    function test_helper_json_popup_returns_to_field_only_when_removed() {
        startWithWindow();
        const field = { x: 298, y: 20, w: 310, h: 49 };
        editor.update({ x: field.x, y: field.y, w: field.w, h: field.h, popup: { x: 202, y: 100, w: 310, h: 369 } });
        wait(20);
        let sent = lifts();
        compare(sent.length, 1, "popup from the helper JSON joins the lift");
        compare(sent[0].lift, 39);
        clearRequests();

        // Closing the list emits the same field without the optional popup.
        editor.update(field);
        wait(20);
        sent = lifts();
        compare(sent.length, 1);
        compare(sent[0].lift, 0, "popup disappearance returns to field-only lift");
        clearRequests();

        editor.update({ x: field.x, y: field.y, w: field.w, h: field.h, popup: { x: 202, y: 100, w: 310, h: 600 } });
        wait(20);
        compare(lifts()[0].lift, 54, "overlong popup capped for full field visibility");
        clearRequests();

        // A helper null clears the popup immediately while the field is held
        // through the existing brief-null guard.
        editor.update(null);
        wait(20);
        sent = lifts();
        compare(sent.length, 1);
        compare(sent[0].lift, 0);
        compare(editor.fieldKnown, true);
    }

    function test_tap_fallback_is_bounded_and_replaced_by_real_field() {
        startWithWindow();
        editor.geometryWindowId = testCase.windowId;
        editor.geometryKind = "tap";
        editor.geometryField = { x: 298, y: 740, w: 1, h: 1 };
        editor.geometrySerial++;
        wait(20);
        let sent = lifts();
        compare(sent.length, 1);
        compare(sent[0].lift, 311, "tap protects only the tapped 1x1 point");
        compare(editor.geometryUsed, true);
        publish(311);
        wait(20);
        clearRequests();

        // A real helper field replaces the tap fallback even though the tap
        // event remains the latest compositor geometry event.
        editor.update(bottomField());
        wait(20);
        sent = lifts();
        compare(sent.length, 1);
        compare(sent[0].lift, 315, "real field takes priority over tap fallback");
        compare(editor.geometryUsed, false);
    }

    function test_field_in_split_gap_lifts_like_a_panel_field() {
        startWithWindow();
        const gapField = { x: 540, y: 598, w: 90, h: 56 };
        editor.update(gapField);
        wait(20);
        let sent = lifts();
        compare(sent.length, 1, "field behind the split gap lifts the window");
        compare(sent[0].id, 7);
        compare(sent[0].lift, Math.ceil(34 + gapField.y + gapField.h - 464));
        compare(editor.plannedFrame.y, 464, "split frame and gap stay fixed");
        publish(sent[0].lift);
        wait(20);
        clearRequests();
        editor.update(topField());
        wait(20);
        sent = lifts();
        compare(sent.length, 1, "moving above the keyboard releases the gap field lift");
        compare(sent[0].lift, 0);
    }

    function test_tap_in_gap_lifts_and_above_keyboard_releases() {
        startWithWindow();
        editor.geometryWindowId = testCase.windowId;
        editor.geometryKind = "tap";
        editor.geometryField = { x: 600, y: 740, w: 1, h: 1 };
        editor.geometrySerial++;
        wait(20);
        let sent = lifts();
        compare(sent.length, 1, "tap in the split gap lifts like a panel tap");
        compare(sent[0].lift, 311);
        compare(editor.plannedFrame.y, 464);
        publish(311);
        wait(20);
        clearRequests();

        editor.geometryField = { x: 298, y: 20, w: 1, h: 1 };
        editor.geometrySerial++;
        wait(20);
        sent = lifts();
        compare(sent.length, 1, "point above the keyboard releases the lift");
        compare(sent[0].lift, 0);
        publish(0);
        wait(20);
        clearRequests();

        // A complete helper field is still used while the latest tap point
        // sits in the split gap; the field lift replaces the tap fallback.
        editor.geometryField = { x: 600, y: 740, w: 1, h: 1 };
        editor.geometrySerial++;
        wait(20);
        sent = lifts();
        compare(sent.length, 1);
        compare(sent[0].lift, 311);
        publish(311);
        wait(20);
        clearRequests();
        editor.update(bottomField());
        wait(20);
        sent = lifts();
        compare(sent.length, 1);
        compare(sent[0].lift, 315, "complete helper field drives the lift over a gap tap");
    }

    function test_popup_cap_uses_full_helper_field_behind_niri_caret() {
        startWithWindow();
        // Helper reports the full input box (output top 34+20=54) plus a long
        // popup; niri reports only the caret (output top 34+40=74).
        editor.update({ x: 298, y: 20, w: 310, h: 49, popup: { x: 202, y: 100, w: 310, h: 600 } });
        editor.geometryWindowId = testCase.windowId;
        editor.geometryField = { x: 302, y: 40, w: 0, h: 16 };
        editor.geometrySerial++;
        wait(20);
        const sent = lifts();
        compare(sent.length, 1);
        compare(sent[0].lift, 54, "cap keeps the complete helper input box visible, not only the caret");
    }

    function test_fixed_bottom_profile_without_optin_is_zero_inset_and_lifts() {
        startWithWindow();
        // Saved fixed-bottom position frame: still no exclusive area.
        testCase.board = { c: 640, y: 449, w: 356, h: 396, g: 294 };
        editor.reserved = false;
        wait(20);
        clearRequests();
        editor.update(bottomField());
        wait(20);
        compare(editor.inset, 0, "fixed position never reserves without explicit opt-in");
        const sent = lifts();
        compare(sent.length, 1);
        compare(sent[0].lift, 330);
        compare(editor.plannedFrame.y, 449);
    }
}
