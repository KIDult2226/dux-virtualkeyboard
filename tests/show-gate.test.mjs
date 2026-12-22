import test from "node:test";
import assert from "node:assert/strict";
import { loadQmlJs } from "./qmljs.mjs";

const Gate = loadQmlJs("show-gate.js", [
    "createState",
    "setAutoEnabled",
    "requestAuto",
    "requestManualOpen",
    "requestManualClose",
    "hideSignal",
    "closed",
    "noteOpened",
    "textInputActiveChanged",
    "textInputActivated",
    "retapped",
    "setKeyboardState",
    "openMode",
    "reserveActive",
    "choosePosition"
]);

function fresh(autoEnabled = true) {
    const state = Gate.createState();
    Gate.setAutoEnabled(state, autoEnabled);
    return state;
}

test("startup never opens the keyboard by itself", () => {
    const s = fresh();
    assert.equal(Gate.setKeyboardState(s, true, 0).action, "");
    assert.equal(s.open, false);
});

test("an automatic request with a keyboard attached is ignored", () => {
    const s = fresh();
    Gate.setKeyboardState(s, true, 2);
    assert.equal(Gate.requestAuto(s).action, "");
    assert.equal(s.open, false);
});

test("show then hide before the first probe cannot pop later", () => {
    const s = fresh();
    assert.equal(Gate.requestAuto(s).action, "");
    assert.equal(s.pending, true);
    Gate.hideSignal(s);
    assert.equal(s.pending, false);
    assert.equal(Gate.setKeyboardState(s, true, 0).action, "");
    assert.equal(s.open, false);
});

test("a manual close before the probe also cancels the pending show", () => {
    const s = fresh();
    Gate.requestAuto(s);
    Gate.requestManualClose(s);
    assert.equal(s.pending, false);
    assert.equal(Gate.setKeyboardState(s, true, 0).action, "");
    assert.equal(s.open, false);
});

test("a request before the probe opens once the probe reports no keyboard", () => {
    const s = fresh();
    Gate.requestAuto(s);
    const r = Gate.setKeyboardState(s, true, 0);
    assert.equal(r.action, "open");
    assert.equal(r.manual, false);
    assert.equal(s.open, true);
    assert.equal(s.manual, false);
});

test("a pending request is discarded when the probe finds a keyboard", () => {
    const s = fresh();
    Gate.requestAuto(s);
    assert.equal(Gate.setKeyboardState(s, true, 1).action, "");
    assert.equal(s.open, false);
    assert.equal(s.pending, false);
});

test("the user setting blocks automatic requests", () => {
    const s = fresh(false);
    Gate.setKeyboardState(s, true, 0);
    assert.equal(Gate.requestAuto(s).action, "");
    assert.equal(s.open, false);
});

test("turning the setting off cancels a pending request", () => {
    const s = fresh(true);
    Gate.requestAuto(s);
    Gate.setAutoEnabled(s, false);
    assert.equal(s.pending, false);
    assert.equal(Gate.setKeyboardState(s, true, 0).action, "");
});

test("connecting a keyboard closes an automatically opened board", () => {
    const s = fresh();
    Gate.setKeyboardState(s, true, 0);
    assert.equal(Gate.requestAuto(s).action, "open");
    const r = Gate.setKeyboardState(s, true, 1);
    assert.equal(r.action, "close");
    assert.equal(s.open, false);
});

test("connecting a keyboard never closes a manually opened board", () => {
    const s = fresh();
    Gate.setKeyboardState(s, true, 1);
    assert.equal(Gate.requestManualOpen(s).action, "open");
    assert.equal(Gate.setKeyboardState(s, true, 2).action, "");
    assert.equal(s.open, true);
    assert.equal(s.manual, true);
});

test("an automatic request does not take ownership of a manual board", () => {
    const s = fresh();
    Gate.setKeyboardState(s, true, 0);
    Gate.requestManualOpen(s);
    assert.equal(Gate.requestAuto(s).action, "");
    assert.equal(s.manual, true);
});

test("disconnecting only lifts the suppression", () => {
    const s = fresh();
    Gate.setKeyboardState(s, true, 1);
    assert.equal(Gate.setKeyboardState(s, true, 0).action, "");
    assert.equal(s.open, false);
});

test("a second keyboard neither opens nor closes anything", () => {
    const s = fresh();
    Gate.setKeyboardState(s, true, 0);
    Gate.requestAuto(s);
    s.keyboardCount = 1;
    s.open = true;
    s.manual = false;
    assert.equal(Gate.setKeyboardState(s, true, 2).action, "");
    assert.equal(s.open, true);
    assert.equal(Gate.setKeyboardState(s, true, 1).action, "");
    assert.equal(s.open, true);
});

test("the false preedit echo never closes an open board", () => {
    const s = fresh();
    Gate.setKeyboardState(s, true, 0);
    Gate.requestAuto(s);
    assert.equal(Gate.hideSignal(s).action, "");
    assert.equal(s.open, true);
    assert.equal(s.manual, false);
});

test("a manual board survives a window close/reopen cycle through the gate", () => {
    const s = fresh();
    Gate.setKeyboardState(s, true, 1);
    Gate.requestManualOpen(s);
    Gate.closed(s);
    assert.equal(s.open, false);
    assert.equal(Gate.setKeyboardState(s, true, 1).action, "");
    assert.equal(Gate.requestManualOpen(s).action, "open");
    assert.equal(s.manual, true);
});

// --- text-input-v3 activation (new Dux signal) ------------------------------

test("first text-input activation opens without Fcitx5", () => {
    const s = fresh();
    Gate.setKeyboardState(s, true, 0);
    const r = Gate.textInputActiveChanged(s, true);
    assert.equal(r.action, "open");
    assert.equal(s.open, true);
    assert.equal(s.manual, false);
});

test("text-input activation is gated by a physical keyboard and the setting", () => {
    const withKeyboard = fresh();
    Gate.setKeyboardState(withKeyboard, true, 2);
    assert.equal(Gate.textInputActiveChanged(withKeyboard, true).action, "");
    assert.equal(withKeyboard.open, false);

    const disabled = fresh(false);
    Gate.setKeyboardState(disabled, true, 0);
    assert.equal(Gate.textInputActiveChanged(disabled, true).action, "");
    assert.equal(disabled.open, false);
});

test("focus loss closes an automatically opened board", () => {
    const s = fresh();
    Gate.setKeyboardState(s, true, 0);
    Gate.textInputActiveChanged(s, true);
    const r = Gate.textInputActiveChanged(s, false);
    assert.equal(r.action, "close");
    assert.equal(s.open, false);
});

test("focus loss never closes a manually opened board", () => {
    const s = fresh();
    Gate.setKeyboardState(s, true, 1);
    Gate.textInputActiveChanged(s, true);
    Gate.requestManualOpen(s);
    assert.equal(Gate.textInputActiveChanged(s, false).action, "");
    assert.equal(s.open, true);
    assert.equal(s.manual, true);
});

test("focus loss cancels a request still waiting for the probe", () => {
    const s = fresh();
    Gate.textInputActiveChanged(s, true);
    assert.equal(s.pending, true);
    Gate.textInputActiveChanged(s, false);
    assert.equal(Gate.setKeyboardState(s, true, 0).action, "");
    assert.equal(s.open, false);
});

test("a manually closed board is not resurrected by a repeated activation", () => {
    const s = fresh();
    Gate.setKeyboardState(s, true, 0);
    Gate.textInputActiveChanged(s, true);
    Gate.requestManualClose(s);
    assert.equal(s.open, false);
    const repeated = Gate.textInputActiveChanged(s, true);
    assert.equal(repeated.action, "");
    assert.equal(s.open, false);
});

test("a self-closed board is also treated as dismissed for that edit", () => {
    const s = fresh();
    Gate.setKeyboardState(s, true, 0);
    Gate.textInputActiveChanged(s, true);
    Gate.closed(s);
    assert.equal(s.textInputDismissed, true);
    assert.equal(Gate.textInputActiveChanged(s, true).action, "");
});

test("a new activation after focus loss can open again", () => {
    const s = fresh();
    Gate.setKeyboardState(s, true, 0);
    Gate.textInputActiveChanged(s, true);
    Gate.requestManualClose(s);
    Gate.textInputActiveChanged(s, false);
    assert.equal(Gate.textInputActiveChanged(s, true).action, "open");
    assert.equal(s.open, true);
});

test("repeated activation while open does not change ownership", () => {
    const s = fresh();
    Gate.setKeyboardState(s, true, 0);
    Gate.textInputActiveChanged(s, true);
    Gate.requestManualOpen(s);
    const again = Gate.textInputActiveChanged(s, true);
    assert.equal(again.action, "");
    assert.equal(s.manual, true);
});

test("a fresh IME activation opens for an XWayland app and is auto-owned", () => {
    const s = fresh();
    Gate.setKeyboardState(s, true, 0);
    const r = Gate.textInputActivated(s);
    assert.equal(r.action, "open");
    assert.equal(r.manual, false);
    assert.equal(s.open, true);
    assert.equal(s.textInputActive, true);
    assert.equal(s.textInputDismissed, false);
});

test("a fresh IME activation can reopen a field after a manual close", () => {
    const s = fresh();
    Gate.setKeyboardState(s, true, 0);
    assert.equal(Gate.textInputActivated(s).action, "open");
    Gate.requestManualClose(s);
    assert.equal(s.open, false);
    assert.equal(s.textInputDismissed, true);
    assert.equal(Gate.textInputActivated(s).action, "open");
    assert.equal(s.open, true);
    assert.equal(s.textInputDismissed, false);
});

test("fresh IME activation still respects keyboard attachment and the setting", () => {
    const withKeyboard = fresh();
    Gate.setKeyboardState(withKeyboard, true, 1);
    assert.equal(Gate.textInputActivated(withKeyboard).action, "");
    assert.equal(withKeyboard.open, false);

    const disabled = fresh(false);
    Gate.setKeyboardState(disabled, true, 0);
    assert.equal(Gate.textInputActivated(disabled).action, "");
    assert.equal(disabled.open, false);
});

test("focus loss closes an IME-opened board", () => {
    const s = fresh();
    Gate.setKeyboardState(s, true, 0);
    Gate.textInputActivated(s);
    assert.equal(Gate.textInputActiveChanged(s, false).action, "close");
    assert.equal(s.open, false);
    assert.equal(s.textInputActive, false);
});

test("the legacy Fcitx request still works without the new signal", () => {
    const s = fresh();
    Gate.setKeyboardState(s, true, 0);
    assert.equal(Gate.requestAuto(s).action, "open");
    assert.equal(s.open, true);
});

test("the Fcitx false echo still cannot close an open board", () => {
    const s = fresh();
    Gate.setKeyboardState(s, true, 0);
    Gate.textInputActiveChanged(s, true);
    assert.equal(Gate.hideSignal(s).action, "");
    assert.equal(s.open, true);
});

test("connecting a keyboard closes a text-input-opened board", () => {
    const s = fresh();
    Gate.setKeyboardState(s, true, 0);
    Gate.textInputActiveChanged(s, true);
    assert.equal(Gate.setKeyboardState(s, true, 1).action, "close");
    assert.equal(s.open, false);
});

// --- retap of the same text field ------------------------------------------

test("retapping the same field reopens after a manual close", () => {
    const s = fresh();
    Gate.setKeyboardState(s, true, 0);
    Gate.textInputActiveChanged(s, true);
    Gate.requestManualClose(s);
    assert.equal(s.open, false);
    // Fcitx's echo does not reopen it.
    assert.equal(Gate.textInputActiveChanged(s, true).action, "");
    assert.equal(Gate.hideSignal(s).action, "");
    assert.equal(s.open, false);
    // The real retap does.
    const retap = Gate.retapped(s);
    assert.equal(retap.action, "open");
    assert.equal(retap.manual, false);
    assert.equal(s.open, true);
});

test("retap does not act while the board is already open", () => {
    const s = fresh();
    Gate.setKeyboardState(s, true, 0);
    Gate.textInputActiveChanged(s, true);
    assert.equal(Gate.retapped(s).action, "");
    assert.equal(s.open, true);
});

test("retap still respects a physical keyboard and the setting", () => {
    const withKeyboard = fresh();
    Gate.setKeyboardState(withKeyboard, true, 1);
    Gate.textInputActiveChanged(withKeyboard, true);
    Gate.requestManualClose(withKeyboard);
    assert.equal(Gate.retapped(withKeyboard).action, "");
    assert.equal(withKeyboard.open, false);

    const disabled = fresh(false);
    Gate.setKeyboardState(disabled, true, 0);
    Gate.textInputActiveChanged(disabled, true);
    Gate.requestManualClose(disabled);
    assert.equal(Gate.retapped(disabled).action, "");
    assert.equal(disabled.open, false);
});

test("retap waits for the first probe instead of guessing", () => {
    const s = fresh();
    Gate.textInputActiveChanged(s, true);
    Gate.requestManualClose(s);
    assert.equal(Gate.retapped(s).action, "");
    assert.equal(s.pending, true);
    assert.equal(Gate.setKeyboardState(s, true, 0).action, "open");
});

test("retap works without the new text-input signal (old shell)", () => {
    const s = fresh();
    Gate.setKeyboardState(s, true, 0);
    assert.equal(Gate.retapped(s).action, "open");
    assert.equal(s.open, true);
});



test("focus loss closes an automatic board and the next activation opens once cleanly", () => {
    const s = fresh();
    Gate.setKeyboardState(s, true, 0);
    assert.equal(Gate.textInputActiveChanged(s, true).action, "open");
    assert.equal(Gate.textInputActiveChanged(s, false).action, "close");
    assert.equal(s.open, false);
    assert.equal(Gate.textInputActiveChanged(s, true).action, "open");
    assert.equal(s.open, true);
    assert.equal(s.manual, false);
    assert.equal(Gate.textInputActiveChanged(s, true).action, "");
    assert.equal(s.open, true);
});

test("a duplicate false after the board already closed cannot close a new open", () => {
    const s = fresh();
    Gate.setKeyboardState(s, true, 0);
    Gate.textInputActiveChanged(s, true);
    Gate.textInputActiveChanged(s, false);
    Gate.retapped(s);
    assert.equal(s.open, true);
    // The retap happened while textInputActive was already false, so a late
    // duplicate false is a no-op rather than a second close.
    const late = Gate.textInputActiveChanged(s, false);
    assert.equal(late.action, "");
    assert.equal(s.open, true);
});

test("automatic and manual opens use position profiles without reserving by default", () => {
    // Automatic open, default settings: movable floating overlay, no reserve.
    let mode = Gate.openMode(false, true, false);
    assert.deepEqual(mode, { dedicated: false, floating: true });
    assert.equal(Gate.reserveActive(mode.dedicated, mode.floating), false);

    // Manual open with pinnedOnStartup=false: fixed at the bottom, still no
    // exclusive area and no window resize.
    mode = Gate.openMode(true, false, false);
    assert.deepEqual(mode, { dedicated: false, floating: false });
    assert.equal(Gate.reserveActive(mode.dedicated, mode.floating), false);

    mode = Gate.openMode(true, true, false);
    assert.deepEqual(mode, { dedicated: false, floating: true });

    // Manual open never reserves even when the auto-dedicated opt-in is on.
    mode = Gate.openMode(true, false, true);
    assert.deepEqual(mode, { dedicated: false, floating: false });
    assert.equal(Gate.reserveActive(mode.dedicated, mode.floating), false);
});

test("only the explicit automatic dedicated opt-in may reserve a bottom edge", () => {
    const mode = Gate.openMode(false, true, true);
    assert.deepEqual(mode, { dedicated: true, floating: false });
    assert.equal(Gate.reserveActive(mode.dedicated, mode.floating), true);
    // The explicit session is fixed at the bottom; if it were ever floating
    // the reservation is still inactive.
    assert.equal(Gate.reserveActive(true, true), false);
});

test("toolbar or drag switches clear the dedicated session synchronously", () => {
    const mode = Gate.openMode(false, true, true);
    assert.equal(Gate.reserveActive(mode.dedicated, mode.floating), true);
    for (const nextFloating of [true, false]) {
        const chosen = Gate.choosePosition(nextFloating);
        assert.deepEqual(chosen, { dedicated: false, floating: nextFloating });
        assert.equal(Gate.reserveActive(chosen.dedicated, chosen.floating), false,
            "both regular position modes are zero-reservation after a switch");
    }
    // Closing/opening a fresh auto session starts from openMode again; a
    // closed board cannot leave a reservation behind.
    assert.equal(Gate.reserveActive(false, false), false);
});
