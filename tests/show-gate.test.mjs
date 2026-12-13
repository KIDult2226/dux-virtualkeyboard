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
    "setKeyboardState"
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
