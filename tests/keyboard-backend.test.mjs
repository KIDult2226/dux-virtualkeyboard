import test from "node:test";
import assert from "node:assert/strict";
import { loadQmlJs } from "./qmljs.mjs";

const backend = loadQmlJs("keyboard-backend.js", [
    "VIRTUAL_KEYBOARD",
    "YDOTOOL",
    "NONE",
    "hasCapability",
    "selectBackend",
    "isAvailable",
    "usesVirtualKeyboard",
    "requiresYdotool",
    "keyRequest",
    "orderedSender",
    "clampKeyHeightPercent",
    "clampKeyWidthPercent",
    "KEY_WIDTH_DEFAULT_PERCENT",
    "KEY_WIDTH_MIN_PERCENT",
    "KEY_WIDTH_MAX_PERCENT",
    "KEY_HEIGHT_DEFAULT_PERCENT",
    "KEY_HEIGHT_MIN_PERCENT",
    "KEY_HEIGHT_MAX_PERCENT",
    "describe",
    "SHIFT_MASK"
]);

test("the virtualkeyboard capability wins over ydotool", () => {
    assert.equal(backend.selectBackend(["virtualkeyboard"], false), "virtualkeyboard");
    assert.equal(backend.selectBackend(["virtualkeyboard"], true), "virtualkeyboard");
    assert.equal(backend.selectBackend(["virtualkeyboard", "clipboard"], true), "virtualkeyboard");
});

test("ydotool is the fallback when the capability is absent", () => {
    assert.equal(backend.selectBackend(["clipboard"], true), "ydotool");
    assert.equal(backend.selectBackend([], true), "ydotool");
    assert.equal(backend.selectBackend(null, true), "ydotool");
    assert.equal(backend.selectBackend(undefined, true), "ydotool");
});

test("no capability and no ydotool means no backend", () => {
    assert.equal(backend.selectBackend([], false), "none");
    assert.equal(backend.selectBackend(null, false), "none");
    assert.equal(backend.selectBackend(undefined, undefined), "none");
    assert.equal(backend.selectBackend(["clipboard"], false), "none");
});

test("only real capability arrays are trusted", () => {
    assert.equal(backend.hasCapability(["virtualkeyboard"], "virtualkeyboard"), true);
    assert.equal(backend.hasCapability([], "virtualkeyboard"), false);
    assert.equal(backend.hasCapability(null, "virtualkeyboard"), false);
    assert.equal(backend.hasCapability("virtualkeyboard", "virtualkeyboard"), false);
    assert.equal(backend.selectBackend("virtualkeyboard", true), "ydotool");
});

test("backend predicates follow the selection", () => {
    assert.equal(backend.isAvailable("virtualkeyboard"), true);
    assert.equal(backend.isAvailable("ydotool"), true);
    assert.equal(backend.isAvailable("none"), false);
    assert.equal(backend.usesVirtualKeyboard("virtualkeyboard"), true);
    assert.equal(backend.usesVirtualKeyboard("ydotool"), false);
    assert.equal(backend.requiresYdotool("ydotool"), true);
    assert.equal(backend.requiresYdotool("virtualkeyboard"), false);
});

test("key requests are shaped exactly as the IPC expects", () => {
    assert.deepEqual(backend.keyRequest(30, "press"), { keycode: 30, action: "press" });
    assert.deepEqual(backend.keyRequest(30, "release"), { keycode: 30, action: "release" });
    assert.deepEqual(backend.keyRequest(30, undefined), { keycode: 30, action: "tap" });
    // Modifiers are only sent when this key actually needs one.
    assert.deepEqual(backend.keyRequest(30, "press", 0), { keycode: 30, action: "press" });
    assert.deepEqual(backend.keyRequest(30, "press", backend.SHIFT_MASK), { keycode: 30, action: "press", modifiers: 1 });
    assert.equal(backend.SHIFT_MASK, 1);
});

test("a delayed Shift press cannot be overtaken by a tap, release or close", () => {
    const sent = [];
    const deliver = backend.orderedSender((request, done) => sent.push({ request, done }));
    const chord = [backend.keyRequest(42, "press"), backend.keyRequest(2), backend.keyRequest(42, "release"), null];
    chord.forEach(deliver);
    for (const [index, request] of chord.entries()) {
        assert.equal(sent.length, index + 1);
        assert.deepEqual(sent[index].request, request);
        sent[index].done(true);
    }
});

test("a disconnected keyboard never replays pending input on the next connection", () => {
    const sent = [];
    const deliver = backend.orderedSender((request, done) => sent.push({ request, done }));
    deliver(backend.keyRequest(2));
    deliver(backend.keyRequest(3));
    sent[0].done(false);
    deliver(backend.keyRequest(4));
    assert.deepEqual(sent.map(item => item.request.keycode), [2, 4]);
});

test("backend names are human readable", () => {
    assert.equal(backend.describe("virtualkeyboard"), "Wayland virtual keyboard");
    assert.equal(backend.describe("ydotool"), "ydotool");
    assert.equal(backend.describe("none"), "none");
    assert.equal(backend.VIRTUAL_KEYBOARD, "virtualkeyboard");
    assert.equal(backend.YDOTOOL, "ydotool");
    assert.equal(backend.NONE, "none");
});

test("key height percent is clamped so a stray drag cannot hide the board", () => {
    assert.equal(backend.KEY_HEIGHT_DEFAULT_PERCENT, 100);
    assert.equal(backend.KEY_HEIGHT_MIN_PERCENT, 70);
    assert.equal(backend.KEY_HEIGHT_MAX_PERCENT, 150);
    assert.equal(backend.clampKeyHeightPercent(400), 150);
    assert.equal(backend.clampKeyHeightPercent(10), 70);
    assert.equal(backend.clampKeyHeightPercent("nonsense"), 100);
    assert.equal(backend.clampKeyHeightPercent(undefined), 100);
    assert.equal(backend.clampKeyHeightPercent(120), 120);
});

test("key width percent is clamped to the single-area range", () => {
    assert.equal(backend.KEY_WIDTH_DEFAULT_PERCENT, 100);
    assert.equal(backend.KEY_WIDTH_MIN_PERCENT, 75);
    assert.equal(backend.KEY_WIDTH_MAX_PERCENT, 120);
    assert.equal(backend.clampKeyWidthPercent(300), 120);
    assert.equal(backend.clampKeyWidthPercent(10), 75);
    assert.equal(backend.clampKeyWidthPercent("nonsense"), 100);
    assert.equal(backend.clampKeyWidthPercent(110), 110);
});
