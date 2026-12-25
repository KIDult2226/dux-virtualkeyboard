import QtQuick
import QtTest
import ".." as VK
import qs.Services
import TestProbe

// Isolated CP192 input tests: actual Key.qml + KeyboardBackend.qml, with the
// Dux IPC/clipboard services replaced by recording stubs in tests/qmlstubs.
TestCase {
    id: testCase

    name: "KeyInput"

    VK.KeyboardBackend {
        id: backend
    }

    Window {
        id: testWindow
        width: 900
        height: 600
        visible: true

    // Stand-in for the focused client editor. Keyboard-internal actions must
    // never borrow its QML focus, move its caret or clear its selection.
    TextInput {
        id: clientField
        x: 10
        y: 10
        width: 180
        height: 32
        focus: false
        text: "hello"
    }

    VK.DragHandle {
        id: dragFixture
        x: 600
        y: 500
        width: 200
        height: 44
        label: "grip"
    }

    Item {
        id: panel

        readonly property bool isKeyPanel: true
        width: 800
        height: 400

        VK.Key {
            id: keyG
            x: 100; y: 180; width: 56; height: 56
            keyData: ({keytype: "normal", label: "g", labelShift: "G", shape: "normal", keycode: 34})
            backend: backend
        }
        VK.Key {
            id: keyG2
            x: 260; y: 260; width: 56; height: 56
            keyData: ({keytype: "normal", label: "g", labelShift: "G", shape: "normal", keycode: 34})
            backend: backend
        }
        VK.Key {
            id: keyK
            x: 180; y: 180; width: 56; height: 56
            keyData: ({keytype: "normal", label: "k", labelShift: "K", shape: "normal", keycode: 37})
            backend: backend
        }
        VK.Key {
            id: keyL
            x: 260; y: 180; width: 56; height: 56
            keyData: ({keytype: "normal", label: "l", labelShift: "L", shape: "normal", keycode: 38})
            backend: backend
        }
        VK.Key {
            id: keyKEdge
            x: 740; y: 180; width: 56; height: 56
            keyData: ({keytype: "normal", label: "k", labelShift: "K", shape: "normal", keycode: 37})
            backend: backend
        }
        VK.Key {
            id: keyKTop
            x: 380; y: 4; width: 56; height: 56
            keyData: ({keytype: "normal", label: "k", labelShift: "K", shape: "normal", keycode: 37})
            backend: backend
        }
        VK.Key {
            id: keyA
            x: 100; y: 260; width: 56; height: 56
            keyData: ({keytype: "normal", label: "a", labelShift: "A", shape: "normal", keycode: 30})
            backend: backend
        }
        VK.Key {
            id: keyB
            x: 460; y: 260; width: 56; height: 56
            keyData: ({keytype: "normal", label: "b", labelShift: "B", shape: "normal", keycode: 48})
            backend: backend
        }
        VK.Key {
            id: keyDigit1
            x: 340; y: 260; width: 56; height: 56
            keyData: ({keytype: "normal", label: "1", labelShift: "!", shape: "normal", keycode: 2})
            backend: backend
        }
        VK.Key {
            id: keyShiftLeft
            x: 20; y: 330; width: 100; height: 56
            keyData: ({keytype: "modkey", label: "Shift", labelShift: "Shift", shape: "shift", keycode: 42})
            backend: backend
        }
        VK.Key {
            id: keyShiftRight
            x: 600; y: 330; width: 100; height: 56
            keyData: ({keytype: "modkey", label: "Shift", labelShift: "Shift", shape: "shift", keycode: 54})
            backend: backend
        }
        VK.Key {
            id: keyCtrl
            x: 20; y: 280; width: 70; height: 56
            keyData: ({keytype: "modkey", label: "Ctrl", shape: "control", keycode: 29})
            backend: backend
        }
        VK.Key {
            id: keyCaps
            x: 420; y: 330; width: 80; height: 56
            // Includes 58 deliberately: Caps is virtual and must never inject it.
            keyData: ({keytype: "caps", label: "Caps", shape: "normal", keycode: 58})
            backend: backend
        }
        VK.Key {
            id: keyBackspace
            x: 520; y: 260; width: 90; height: 56
            keyData: ({keytype: "normal", label: "Backspace", shape: "expand", keycode: 14})
            backend: backend
        }
        VK.Key {
            id: keySpace
            x: 20; y: 180; width: 70; height: 56
            keyData: ({keytype: "normal", label: "", shape: "space", keycode: 57})
            backend: backend
        }
        VK.Key {
            id: keyText
            x: 620; y: 260; width: 60; height: 56
            keyData: ({keytype: "text", label: "—", text: "—", shape: "normal"})
            backend: backend
        }
        VK.Key {
            id: keyPage
            x: 700; y: 260; width: 60; height: 56
            keyData: ({keytype: "page", label: "?123", shape: "normal", page: "numbers"})
            backend: backend
        }
    }
    }

    function init() {
        DMSService.reset();
        ClipboardService.pasteCount = 0;
        backend.setPage("letters");
        backend.layoutMode = "full";
        backend.adjustMode = false;
        backend.clipboardOpen = false;
        backend.handwritingOpen = false;
        backend.releaseAllKeys();
        backend.longPressMs = 200;
        keyA.visible = true;
        keyB.visible = true;
        panel.visible = true;
        backend.hasYdotool = false;
        backend.imeSwitchWithShift = false;
        Recorder.reset();
        DMSService.requests = [];
        ClipboardService.pasteCount = 0;
    }

    function keyRequests() {
        return DMSService.requests.filter(r => r.method === "virtualKeyboard.key").map(r => r.params);
    }

    function summary() {
        return keyRequests().map(p => p.keycode + ":" + (p.action || "tap"));
    }

    function clearRequests() {
        DMSService.requests = [];
    }

    function center(key) {
        return { x: key.width / 2, y: key.height / 2 };
    }

    function tapKey(key, id) {
        const c = center(key);
        key.beginAt(id === undefined ? 0 : id, c.x, c.y);
        key.endAt(id === undefined ? 0 : id, c.x, c.y);
    }

    function bubbleCellLocal(key, index) {
        const cx = key.bubbleX + key.bubblePadding + index * (key.bubbleCellWidth + key.bubbleCellGap) + key.bubbleCellWidth / 2;
        const cy = key.bubbleY + key.bubblePadding + key.bubbleCellHeight / 2;
        const point = key.mapFromItem(panel, cx, cy);
        return { x: point.x, y: point.y };
    }

    function test_short_tap_letter_does_not_wait_for_long_press() {
        clearRequests();
        tapKey(keyG);
        compare(JSON.stringify(summary()), JSON.stringify(["34:tap"]));
        compare(keyG.isPressed, false);
        compare(keyG.bubbleVisible, false);
        compare(backend.pendingKeyCount(), 0);
    }

    function test_one_shot_shift_both_shifts_and_double_tap_caps() {
        clearRequests();
        tapKey(keyShiftLeft);
        compare(backend.shiftMode, 1);
        compare(keyA.mainLabel, "A");
        tapKey(keyA, 1);
        compare(JSON.stringify(summary()), JSON.stringify(["42:press", "30:tap", "42:release"]));
        compare(backend.shiftMode, 0);
        compare(keyA.mainLabel, "a");

        clearRequests();
        tapKey(keyShiftRight);
        compare(backend.shiftMode, 1);
        tapKey(keyA, 1);
        compare(JSON.stringify(summary()), JSON.stringify(["42:press", "30:tap", "42:release"]));
        compare(backend.shiftMode, 0);

        clearRequests();
        tapKey(keyShiftLeft);
        tapKey(keyShiftLeft);
        compare(backend.shiftMode, 2);
        compare(keyA.mainLabel, "A");
        compare(keyDigit1.mainLabel, "1");
        // Tapping Shift while Caps is locked unlocks without typing.
        tapKey(keyShiftRight);
        compare(backend.shiftMode, 0);
        compare(summary().length, 0);
    }

    function test_caps_a_digit_b_and_no_keycode_58() {
        clearRequests();
        tapKey(keyCaps);
        compare(backend.shiftMode, 2);
        compare(summary().length, 0);
        compare(keyCaps.latched, true);

        tapKey(keyA, 1);
        tapKey(keyDigit1, 2);
        const before = summary();
        compare(JSON.stringify(before), JSON.stringify(["42:press", "30:tap", "42:release", "2:tap"]));
        compare(backend.shiftMode, 2);
        compare(keyDigit1.mainLabel, "1");
        compare(keyDigit1.cornerLabel, "!");
        tapKey(keyB, 3);
        compare(JSON.stringify(summary()), JSON.stringify(["42:press", "30:tap", "42:release", "2:tap", "42:press", "48:tap", "42:release"]));
        compare(backend.shiftMode, 2);
        for (const request of keyRequests())
            verify(request.keycode !== 58, "keycode 58 must never be sent");
        tapKey(keyCaps);
        compare(backend.shiftMode, 0);
    }

    function test_held_shift_reverses_caps_and_does_not_unlock() {
        tapKey(keyCaps);
        compare(backend.shiftMode, 2);
        clearRequests();
        keyShiftLeft.beginAt(10, 50, 25);
        compare(backend.shiftHeld, true);
        compare(keyA.mainLabel, "a");
        tapKey(keyA, 11);
        compare(JSON.stringify(summary()), JSON.stringify(["30:tap"]));
        keyShiftLeft.endAt(10, 50, 25);
        compare(backend.shiftHeld, false);
        compare(backend.shiftMode, 2, "releasing a used Shift must not unlock Caps");
        compare(keyA.mainLabel, "A");
    }

    function test_hold_shift_with_letter_uses_shift_without_latching() {
        clearRequests();
        keyShiftLeft.beginAt(1, 50, 25);
        keyA.beginAt(2, 20, 20);
        keyA.endAt(2, 20, 20);
        keyShiftLeft.endAt(1, 50, 25);
        compare(JSON.stringify(summary()), JSON.stringify(["42:press", "30:tap", "42:release"]));
        compare(backend.shiftMode, 0);
        compare(backend.shiftHeld, false);
        clearRequests();
        tapKey(keyB, 3);
        compare(JSON.stringify(summary()), JSON.stringify(["48:tap"]), "Shift chord released cleanly");
    }

    function test_shift_one_shot_with_digit_and_digit_long_press_symbol() {
        clearRequests();
        tapKey(keyShiftLeft);
        tapKey(keyDigit1, 1);
        compare(JSON.stringify(summary()), JSON.stringify(["42:press", "2:tap", "42:release"]));
        compare(backend.shiftMode, 0);

        clearRequests();
        keyDigit1.beginAt(2, 30, 30);
        wait(250);
        compare(keyDigit1.bubbleVisible, true);
        compare(keyDigit1.bubbleGlyph, "!");
        keyDigit1.endAt(2, 30, 30);
        compare(JSON.stringify(summary()), JSON.stringify(["42:press", "2:tap", "42:release"]));
    }

    function test_long_press_g_selects_ampersand() {
        clearRequests();
        keyG.beginAt(4, 28, 28);
        verify(keyG.isPressed);
        wait(250);
        compare(keyG.bubbleVisible, true);
        compare(keyG.bubbleGlyph, "&");
        verify(keyG.bubbleItem !== null);
        compare(keyG.bubbleItem.visible, true);
        keyG.endAt(4, 28, 28);
        compare(JSON.stringify(summary()), JSON.stringify(["42:press", "8:tap", "42:release"]));
        compare(keyG.bubbleVisible, false);
    }

    function test_release_before_threshold_still_types_base_letter() {
        clearRequests();
        keyG.beginAt(5, 28, 28);
        wait(50);
        compare(keyG.bubbleVisible, false);
        keyG.endAt(5, 28, 28);
        compare(JSON.stringify(summary()), JSON.stringify(["34:tap"]));
    }

    function test_k_slide_to_original_letter_and_brackets() {
        clearRequests();
        keyK.beginAt(1, 28, 28);
        wait(250);
        compare(keyK.bubbleGlyph, "(");
        let cell = bubbleCellLocal(keyK, 0);
        keyK.updateAt(1, cell.x, cell.y);
        compare(keyK.bubbleSelectedIndex, 0);
        compare(keyK.bubbleGlyph, "k");
        keyK.endAt(1, cell.x, cell.y);
        compare(JSON.stringify(summary()), JSON.stringify(["37:tap"]), "slide to base letter commits the letter");

        clearRequests();
        keyK.beginAt(2, 28, 28);
        wait(250);
        cell = bubbleCellLocal(keyK, 2);
        keyK.updateAt(2, cell.x, cell.y);
        compare(keyK.bubbleGlyph, "[");
        keyK.endAt(2, cell.x, cell.y);
        compare(JSON.stringify(summary()), JSON.stringify(["26:tap"]));

        clearRequests();
        keyK.beginAt(3, 28, 28);
        wait(250);
        cell = bubbleCellLocal(keyK, 3);
        keyK.updateAt(3, cell.x, cell.y);
        compare(keyK.bubbleGlyph, "{");
        keyK.endAt(3, cell.x, cell.y);
        compare(JSON.stringify(summary()), JSON.stringify(["42:press", "26:tap", "42:release"]));
    }

    function test_l_slide_to_closing_curly_bracket() {
        clearRequests();
        keyL.beginAt(1, 28, 28);
        wait(250);
        compare(keyL.bubbleGlyph, ")");
        const cell = bubbleCellLocal(keyL, 3);
        keyL.updateAt(1, cell.x, cell.y);
        compare(keyL.bubbleGlyph, "}");
        keyL.endAt(1, cell.x, cell.y);
        compare(JSON.stringify(summary()), JSON.stringify(["42:press", "27:tap", "42:release"]));
    }

    function test_slide_outside_corridor_cancels_and_return_recovers() {
        clearRequests();
        keyG.beginAt(1, 28, 28);
        wait(250);
        compare(keyG.bubbleVisible, true);
        const far = keyG.mapFromItem(panel, 700, 380);
        keyG.updateAt(1, far.x, far.y);
        compare(keyG.pointerInCorridor, false);
        keyG.endAt(1, far.x, far.y);
        compare(summary().length, 0);
        compare(backend.pendingKeyCount(), 0);
        compare(keyG.isPressed, false);

        clearRequests();
        keyG.beginAt(2, 28, 28);
        wait(250);
        keyG.updateAt(2, far.x, far.y);
        compare(keyG.pointerInCorridor, false);
        // Returning to the key restores the pre-selected symbol.
        keyG.updateAt(2, 28, 28);
        compare(keyG.pointerInCorridor, true);
        compare(keyG.bubbleGlyph, "&");
        keyG.endAt(2, 28, 28);
        compare(JSON.stringify(summary()), JSON.stringify(["42:press", "8:tap", "42:release"]));
    }

    function test_bubble_clamps_to_panel_edge_and_flips_below_top_key() {
        clearRequests();
        keyKEdge.beginAt(1, 28, 28);
        wait(250);
        compare(keyKEdge.bubbleVisible, true);
        verify(keyKEdge.bubbleItem !== null);
        compare(keyKEdge.bubbleItem.parent, panel);
        verify(keyKEdge.bubbleX >= 4);
        verify(keyKEdge.bubbleX + keyKEdge.bubbleWidth <= 796);
        compare(keyKEdge.bubblePlacement, "above");
        keyKEdge.endAt(1, 28, 28);
        compare(JSON.stringify(summary()), JSON.stringify(["42:press", "10:tap", "42:release"]));

        clearRequests();
        keyKTop.beginAt(2, 28, 28);
        wait(250);
        compare(keyKTop.bubbleVisible, true);
        compare(keyKTop.bubblePlacement, "below");
        verify(keyKTop.bubbleY >= 4 + 56);
        keyKTop.endAt(2, 28, 28);
        compare(JSON.stringify(summary()), JSON.stringify(["42:press", "10:tap", "42:release"]));
    }

    function test_rollover_commits_in_press_order_and_waits_for_symbol_choice() {
        clearRequests();
        keyA.beginAt(1, 28, 28);
        keyB.beginAt(2, 28, 28);
        keyB.endAt(2, 28, 28);
        compare(summary().length, 0, "later finger lifting first must not overtake the held letter");
        keyA.endAt(1, 28, 28);
        compare(JSON.stringify(summary()), JSON.stringify(["30:tap", "48:tap"]));

        clearRequests();
        keyG.beginAt(1, 28, 28);
        keyG2.beginAt(2, 28, 28);
        keyG2.endAt(2, 28, 28);
        compare(summary().length, 0);
        keyG.endAt(1, 28, 28);
        compare(JSON.stringify(summary()), JSON.stringify(["34:tap", "34:tap"]), "both G keys roll over in order");
    }

    function test_backspace_hold_repeats_path_and_mode_change_cancels_holds() {
        clearRequests();
        keyBackspace.beginAt(1, 20, 20);
        compare(JSON.stringify(summary()), JSON.stringify(["14:press"]));
        tapKey(keyB, 2);
        compare(JSON.stringify(summary()), JSON.stringify(["14:press", "48:tap"]));
        keyBackspace.endAt(1, 20, 20);
        compare(JSON.stringify(summary()), JSON.stringify(["14:press", "48:tap", "14:release"]));

        tapKey(keyCaps);
        compare(backend.shiftMode, 2);
        clearRequests();
        keyBackspace.beginAt(3, 20, 20);
        compare(JSON.stringify(summary()), JSON.stringify(["14:press"]));
        backend.cancelPendingInput();
        compare(JSON.stringify(summary()), JSON.stringify(["14:press", "14:release"]));
        compare(backend.shiftMode, 2, "cancelPendingInput keeps Caps");
        compare(keyBackspace.isPressed, false);
        keyBackspace.endAt(3, 20, 20);
        compare(summary().length, 2);
    }

    function test_long_press_cancelled_by_caps_and_mode_changes() {
        tapKey(keyCaps);
        clearRequests();
        keyG.beginAt(1, 28, 28);
        wait(250);
        compare(keyG.bubbleVisible, true);
        backend.cancelPendingInput();
        compare(keyG.bubbleVisible, false);
        compare(keyG.isPressed, false);
        compare(backend.shiftMode, 2);
        keyG.endAt(1, 28, 28);
        compare(summary().length, 0);
        compare(backend.pendingKeyCount(), 0);

        // Page change cancels a held letter and preserves Caps.
        clearRequests();
        keyA.beginAt(2, 20, 20);
        backend.setPage("numbers");
        compare(keyA.isPressed, false);
        keyA.endAt(2, 20, 20);
        compare(summary().length, 0);
        compare(backend.shiftMode, 2);

        backend.setPage("letters");
        clearRequests();
        keyA.beginAt(3, 20, 20);
        backend.layoutMode = "split";
        compare(keyA.isPressed, false);
        keyA.endAt(3, 20, 20);
        compare(summary().length, 0);
        compare(backend.shiftMode, 2);
    }

    function test_visibility_loss_cancels_pressed_key() {
        clearRequests();
        keyA.beginAt(1, 20, 20);
        verify(keyA.isPressed);
        keyA.visible = false;
        compare(keyA.isPressed, false);
        compare(backend.pendingKeyCount(), 0);
        keyA.endAt(1, 20, 20);
        compare(summary().length, 0);
        keyA.visible = true;
    }

    function test_clipboard_text_never_pastes_after_focus_loss() {
        let holder = null;
        DMSService.copyResponder = function (params, callback) {
            holder = callback;
            return true;
        };
        clearRequests();
        tapKey(keyText, 1);
        verify(holder !== null, "clipboard.copy callback captured");
        let copies = DMSService.requests.filter(r => r.method === "clipboard.copy");
        compare(copies.length, 1);
        compare(copies[0].params.text, "—");
        backend.releaseAllKeys();
        holder({ ok: true });
        compare(ClipboardService.pasteCount, 0, "no paste after focus loss");

        holder = null;
        DMSService.copyResponder = function (params, callback) {
            holder = callback;
            return true;
        };
        tapKey(keyText, 2);
        verify(holder !== null);
        holder({ ok: true });
        compare(ClipboardService.pasteCount, 1);
    }

    function test_page_key_switches_page_and_cancels_later_pressed_keys() {
        clearRequests();
        keyPage.beginAt(1, 20, 20);
        keyA.beginAt(2, 20, 20);
        keyPage.endAt(1, 20, 20);
        compare(backend.page, "numbers");
        compare(keyA.isPressed, false);
        keyA.endAt(2, 20, 20);
        compare(summary().length, 0);
    }

    function test_space_tap_and_slide_move_cursor() {
        clearRequests();
        // A plain tap still types one space; the press is deferred so a drag
        // can become a caret gesture without leaving a space behind.
        tapKey(keySpace, 1);
        compare(JSON.stringify(summary()), JSON.stringify(["57:tap"]));

        clearRequests();
        keySpace.beginAt(2, 35, 28);
        compare(summary().length, 0, "space is deferred until lift");
        keySpace.updateAt(2, 43, 28);
        compare(keySpace.spaceSliding, false, "small jitter is not a slide");
        keySpace.updateAt(2, 60, 28);
        compare(keySpace.spaceSliding, true);
        compare(JSON.stringify(summary()), JSON.stringify(["106:tap"]), "right drag steps the caret right");
        keySpace.updateAt(2, 90, 28);
        compare(JSON.stringify(summary()), JSON.stringify(["106:tap", "106:tap"]));
        keySpace.endAt(2, 90, 28);
        compare(JSON.stringify(summary()), JSON.stringify(["106:tap", "106:tap"]), "slide never types a space");

        clearRequests();
        keySpace.beginAt(3, 35, 28);
        keySpace.updateAt(3, 35, 50);
        compare(JSON.stringify(summary()), JSON.stringify(["108:tap"]), "down drag steps the caret down");
        keySpace.endAt(3, 35, 50);
        compare(JSON.stringify(summary()), JSON.stringify(["108:tap"]));

        clearRequests();
        keySpace.beginAt(4, 35, 28);
        keySpace.updateAt(4, 10, 28);
        compare(JSON.stringify(summary()), JSON.stringify(["105:tap"]), "left drag steps the caret left");
        keySpace.endAt(4, 10, 28);
        compare(JSON.stringify(summary()), JSON.stringify(["105:tap"]));

        clearRequests();
        keySpace.beginAt(5, 35, 28);
        keySpace.updateAt(5, 35, 6);
        compare(JSON.stringify(summary()), JSON.stringify(["103:tap"]), "up drag steps the caret up");
        keySpace.cancelAt(5);
        compare(JSON.stringify(summary()), JSON.stringify(["103:tap"]), "cancelled slide does not add a space");
    }
    function test_clipboard_handwriting_adjust_cancel_pending_keep_caps() {
        tapKey(keyCaps);
        compare(backend.shiftMode, 2);
        clearRequests();
        keyG.beginAt(1, 28, 28);
        wait(250);
        compare(keyG.bubbleVisible, true);
        backend.clipboardOpen = true;
        compare(keyG.isPressed, false);
        compare(keyG.bubbleVisible, false);
        compare(backend.shiftMode, 2, "clipboard toggle keeps Caps");
        compare(backend.pendingKeyCount(), 0);
        keyG.endAt(1, 28, 28);
        compare(summary().length, 0);
        backend.clipboardOpen = false;

        keyA.beginAt(2, 20, 20);
        backend.handwritingOpen = true;
        compare(keyA.isPressed, false);
        compare(backend.shiftMode, 2, "handwriting toggle keeps Caps");
        keyA.endAt(2, 20, 20);
        backend.handwritingOpen = false;

        keyB.beginAt(3, 20, 20);
        backend.adjustMode = true;
        compare(keyB.isPressed, false);
        compare(backend.shiftMode, 2, "adjust toggle keeps Caps");
        keyB.endAt(3, 20, 20);
        backend.adjustMode = false;
        compare(summary().length, 0);
    }

    function test_release_all_clears_caps_and_drops_pending_input() {
        tapKey(keyCaps);
        compare(backend.shiftMode, 2);
        keyA.beginAt(1, 20, 20);
        clearRequests();
        backend.releaseAllKeys();
        compare(backend.shiftMode, 0);
        compare(keyA.isPressed, false);
        compare(backend.pendingKeyCount(), 0);
        compare(DMSService.requests.filter(r => r.method === "virtualKeyboard.releaseAll").length, 1);
        compare(keyRequests().length, 0);
        keyA.endAt(1, 20, 20);
        compare(keyRequests().length, 0);
    }

    function test_ancestor_visibility_loss_cancels_active_and_queued_commits() {
        clearRequests();
        keyA.beginAt(1, 20, 20);
        verify(keyA.isPressed);
        panel.visible = false;
        compare(keyA.isPressed, false);
        keyA.endAt(1, 20, 20);
        compare(summary().length, 0);
        panel.visible = true;

        clearRequests();
        // B lifts while A is still held: B's commit is queued behind A.
        keyA.beginAt(2, 20, 20);
        keyB.beginAt(3, 20, 20);
        keyB.endAt(3, 20, 20);
        compare(summary().length, 0);
        keyB.visible = false;
        keyA.endAt(2, 20, 20);
        compare(JSON.stringify(summary()), JSON.stringify(["30:tap"]), "hidden key's queued commit is cancelled");
        keyB.visible = true;
    }

    function test_modifier_shortcut_latch_and_cancel() {
        clearRequests();
        tapKey(keyCtrl);
        compare(keyCtrl.modToggled, true);
        compare(JSON.stringify(summary()), JSON.stringify(["29:press"]));
        tapKey(keyA, 1);
        compare(JSON.stringify(summary()), JSON.stringify(["29:press", "30:tap"]));
        tapKey(keyCtrl);
        compare(keyCtrl.modToggled, false);
        compare(JSON.stringify(summary()), JSON.stringify(["29:press", "30:tap", "29:release"]));

        clearRequests();
        keyCtrl.beginAt(2, 20, 20);
        keyCtrl.cancelAt(2);
        compare(JSON.stringify(summary()), JSON.stringify(["29:press", "29:release"]));
        compare(keyCtrl.modToggled, false);

        // Cancelling the press that would have released a latched modkey
        // leaves the latch intact.
        tapKey(keyCtrl);
        compare(keyCtrl.modToggled, true);
        clearRequests();
        keyCtrl.beginAt(3, 20, 20);
        keyCtrl.cancelAt(3);
        compare(summary().length, 0);
        compare(keyCtrl.modToggled, true);
        tapKey(keyCtrl);
        compare(keyCtrl.modToggled, false);
        compare(JSON.stringify(summary()), JSON.stringify(["29:release"]));
    }

    function test_ime_toggle_and_long_press_setting_clamp() {
        backend.imeSwitchWithShift = false;
        clearRequests();
        backend.toggleInputMethod();
        compare(JSON.stringify(summary()), JSON.stringify(["29:press", "57:press", "57:release", "29:release"]));

        backend.imeSwitchWithShift = true;
        clearRequests();
        backend.toggleInputMethod();
        compare(JSON.stringify(summary()), JSON.stringify(["42:tap"]));

        // A locked virtual Caps is independent of the standalone IME Shift tap.
        tapKey(keyCaps);
        clearRequests();
        backend.toggleInputMethod();
        compare(JSON.stringify(summary()), JSON.stringify(["42:tap"]));
        compare(backend.shiftMode, 2);

        // An armed one-shot Shift is cleared instead of injecting standalone Shift.
        tapKey(keyCaps);
        tapKey(keyShiftLeft);
        compare(backend.shiftMode, 1);
        clearRequests();
        backend.toggleInputMethod();
        compare(summary().length, 0);
        compare(backend.shiftMode, 0);

        backend.longPressMs = 100;
        compare(backend.longPressMs, 200);
        backend.longPressMs = 900;
        compare(backend.longPressMs, 500);
        backend.longPressMs = 350;
        compare(backend.longPressMs, 350);
    }

    function test_caps_held_shift_shifts_digit_and_keeps_caps() {
        tapKey(keyCaps);
        clearRequests();
        keyShiftLeft.beginAt(1, 40, 25);
        tapKey(keyDigit1, 2);
        compare(JSON.stringify(summary()), JSON.stringify(["42:press", "2:tap", "42:release"]));
        keyShiftLeft.endAt(1, 40, 25);
        compare(backend.shiftMode, 2);
    }

    function test_ydotool_fallback_uses_grouped_chords_and_releases() {
        DMSService.capabilities = [];
        backend.hasYdotool = true;
        compare(backend.backendKind, "ydotool");
        Recorder.reset();

        tapKey(keyShiftLeft);
        tapKey(keyA, 1);
        compare(Recorder.commands.length, 1);
        compare(JSON.stringify(Recorder.commands[0]), JSON.stringify(["ydotool", "key", "42:1", "30:1", "30:0", "42:0"]));
        compare(backend.shiftMode, 0);

        Recorder.reset();
        tapKey(keyG, 2);
        compare(JSON.stringify(Recorder.commands[0]), JSON.stringify(["ydotool", "key", "34:1", "34:0"]));
        compare(Recorder.commands.length, 1);

        Recorder.reset();
        keyBackspace.beginAt(3, 20, 20);
        keyBackspace.endAt(3, 20, 20);
        compare(Recorder.commands.length, 2);
        compare(JSON.stringify(Recorder.commands[0]), JSON.stringify(["ydotool", "key", "14:1"]));
        compare(JSON.stringify(Recorder.commands[1]), JSON.stringify(["ydotool", "key", "14:0"]));

        Recorder.reset();
        tapKey(keyCtrl, 4);
        compare(JSON.stringify(Recorder.commands[0]), JSON.stringify(["ydotool", "key", "29:1"]));
        Recorder.reset();
        backend.releaseAllKeys();
        const releases = Recorder.commands.map(command => command[command.length - 1]);
        verify(releases.includes("29:0"), "latched Ctrl released");
        verify(releases.includes("42:0"), "Shift_L released");
        verify(releases.includes("54:0"), "Shift_R released");
        compare(backend.heldKeycodes.length, 0);
        compare(backend.pressedKeycodes.length, 0);
    }

    function test_internal_actions_preserve_client_focus_and_selection() {
        clearRequests();
        clientField.text = "hello";
        testWindow.requestActivate();
        wait(20);
        clientField.focus = true;
        wait(20);
        compare(clientField.activeFocus, true, "window active=" + testWindow.active);
        clientField.select(1, 3);
        compare(clientField.selectedText, "el");
        const cursor = clientField.cursorPosition;

        // Toolbar/clipboard/adjust/layout/page toggles and a drag gesture are
        // internal keyboard actions: no full key reset, no injected key.
        backend.clipboardOpen = true;
        backend.adjustMode = true;
        backend.adjustMode = false;
        backend.handwritingOpen = true;
        backend.handwritingOpen = false;
        backend.layoutMode = "split";
        backend.layoutMode = "full";
        backend.setPage("numbers");
        backend.setPage("letters");
        dragFixture.beginAt(Qt.point(650, 510));
        dragFixture.updateAt(Qt.point(680, 540));
        dragFixture.endDrag(Qt.point(680, 540));
        backend.clipboardOpen = false;
        keyA.visible = false;
        keyA.visible = true;

        compare(clientField.activeFocus, true, "client editor keeps focus");
        compare(clientField.selectedText, "el", "selection is unchanged");
        compare(clientField.cursorPosition, cursor, "caret is unchanged");
        compare(DMSService.requests.filter(r => r.method === "virtualKeyboard.releaseAll").length, 0,
                "internal actions never run the focus-loss reset");
        compare(keyRequests().length, 0, "no stray key is injected");
    }

}