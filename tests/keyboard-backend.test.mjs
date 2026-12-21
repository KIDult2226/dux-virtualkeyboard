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
    "createInputQueue",
    "LONG_PRESS_DEFAULT_MS",
    "LONG_PRESS_MIN_MS",
    "LONG_PRESS_MAX_MS",
    "clampLongPressMs",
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

test("dropPending keeps the in-flight request but drops queued keystrokes", () => {
    const sent = [];
    const deliver = backend.orderedSender((request, done) => sent.push({ request, done }));
    deliver(backend.keyRequest(2));
    deliver(backend.keyRequest(3));
    deliver(backend.keyRequest(4));
    assert.deepEqual(sent.map(item => item.request.keycode), [2]);
    deliver.dropPending();
    // The queued keystrokes are gone; releaseAll can be queued behind the
    // in-flight one without any of the dropped keys being sent.
    deliver(null);
    sent[0].done(true);
    assert.deepEqual(sent.map(item => item.request), [backend.keyRequest(2), null]);
    sent[1].done(true);
    assert.equal(sent.length, 2);
});

test("backend names are human readable", () => {
    assert.equal(backend.describe("virtualkeyboard"), "Wayland virtual keyboard");
    assert.equal(backend.describe("ydotool"), "ydotool");
    assert.equal(backend.describe("none"), "none");
    assert.equal(backend.VIRTUAL_KEYBOARD, "virtualkeyboard");
    assert.equal(backend.YDOTOOL, "ydotool");
    assert.equal(backend.NONE, "none");
});

test("long-press threshold defaults to 350 ms and clamps to 200-500 ms", () => {
    assert.equal(backend.LONG_PRESS_DEFAULT_MS, 350);
    assert.equal(backend.LONG_PRESS_MIN_MS, 200);
    assert.equal(backend.LONG_PRESS_MAX_MS, 500);
    assert.equal(backend.clampLongPressMs(350), 350);
    assert.equal(backend.clampLongPressMs(100), 200);
    assert.equal(backend.clampLongPressMs(900), 500);
    assert.equal(backend.clampLongPressMs("250"), 250);
    assert.equal(backend.clampLongPressMs("nonsense"), 350);
    assert.equal(backend.clampLongPressMs(undefined), 350);
    assert.equal(backend.clampLongPressMs(NaN), 350);
});

// --- Ordered input tickets ------------------------------------------------

function ticketHarness() {
    const events = [];
    const queue = backend.createInputQueue();
    const start = id => () => events.push(`down:${id}`);
    const stop = id => () => events.push(`cancel:${id}`);
    return { events, queue, start, stop };
}

test("a deferred key blocks later commits even if the later finger lifts first", () => {
    const { events, queue } = ticketHarness();
    const a = queue.begin();
    const b = queue.begin();
    queue.resolve(b, () => events.push("commit:b"));
    assert.deepEqual(events, []);
    queue.resolve(a, () => events.push("commit:a"));
    assert.deepEqual(events, ["commit:a", "commit:b"]);
    assert.equal(queue.size(), 0);
});

test("an unresolved symbol choice never lets the next key commit early", () => {
    const { events, queue } = ticketHarness();
    const g = queue.begin();
    const k = queue.begin();
    queue.resolve(k, () => events.push("commit:k"));
    queue.resolve(g, () => events.push("commit:&"));
    assert.deepEqual(events, ["commit:&", "commit:k"]);
});

test("cancelling a blocked key skips its commit and releases the next one", () => {
    const { events, queue } = ticketHarness();
    const a = queue.begin();
    const b = queue.begin();
    queue.resolve(b, () => events.push("commit:b"));
    queue.cancel(a);
    assert.deepEqual(events, ["commit:b"]);
    assert.equal(queue.size(), 0);
});

test("holdable keys press on touch-down and release in order", () => {
    const { events, queue, start, stop } = ticketHarness();
    const space = queue.begin(start("space"), stop("space"));
    assert.deepEqual(events, ["down:space"]);
    const letter = queue.begin();
    queue.resolve(letter, () => events.push("commit:letter"));
    assert.deepEqual(events, ["down:space", "commit:letter"]);
    queue.resolve(space, () => events.push("up:space"));
    assert.deepEqual(events, ["down:space", "commit:letter", "up:space"]);
    assert.equal(queue.size(), 0);
})

test("a direct key blocked behind a deferred key starts only after it resolves", () => {
    const { events, queue, start, stop } = ticketHarness();
    const letter = queue.begin();
    const backspace = queue.begin(start("backspace"), stop("backspace"));
    assert.deepEqual(events, []);
    queue.resolve(letter, () => events.push("commit:letter"));
    assert.deepEqual(events, ["commit:letter", "down:backspace"]);
    queue.cancel(backspace);
    assert.deepEqual(events, ["commit:letter", "down:backspace", "cancel:backspace"]);
    assert.equal(queue.size(), 0);
});

test("cancelAll releases started holds and drops pending commits", () => {
    const { events, queue } = ticketHarness();
    const letter = queue.begin();
    const backspace = queue.begin(() => events.push("down:backspace"), () => events.push("cancel:backspace"));
    queue.resolve(letter, () => events.push("commit:letter"));
    assert.deepEqual(events, ["commit:letter", "down:backspace"]);
    const pending = queue.begin();
    queue.cancelAll();
    assert.deepEqual(events, ["commit:letter", "down:backspace", "cancel:backspace"]);
    queue.resolve(pending, () => events.push("stale"));
    assert.deepEqual(events, ["commit:letter", "down:backspace", "cancel:backspace"]);
    assert.equal(queue.size(), 0);
});
