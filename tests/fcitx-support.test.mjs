import test from "node:test";
import assert from "node:assert/strict";
import { loadQmlJs } from "./qmljs.mjs";

const fcitx = loadQmlJs("fcitx-support.js", [
    "safeGet",
    "signalObject",
    "hasVirtualKeyboard",
    "preeditText",
    "preeditCaret",
    "candidates",
    "candidateCursor",
    "hasPrevPage",
    "hasNextPage",
    "activeIM",
    "selectCandidate",
    "prevPage",
    "nextPage",
    "setActive",
    "cycleInputMethod"
]);

function fakeService(overrides) {
    return Object.assign({
        vkActive: false,
        preeditText: "",
        candidates: [],
        candidateCursor: 0,
        hasPrevPage: false,
        hasNextPage: false,
        activeIM: ""
    }, overrides || {});
}

test("the vk service is detected only when its properties exist", () => {
    assert.equal(fcitx.hasVirtualKeyboard(null), false);
    assert.equal(fcitx.hasVirtualKeyboard(undefined), false);
    assert.equal(fcitx.hasVirtualKeyboard({}), false);
    assert.equal(fcitx.hasVirtualKeyboard({ currentIMLabel: "Pinyin" }), false);
    assert.equal(fcitx.hasVirtualKeyboard(fakeService()), true);
    assert.equal(fcitx.hasVirtualKeyboard({ vkActive: false }), true);
    assert.equal(fcitx.hasVirtualKeyboard({ preeditText: "" }), true);
    assert.equal(fcitx.hasVirtualKeyboard({ candidates: [] }), true);
});

test("a throwing getter degrades to undefined instead of breaking the keyboard", () => {
    const hostile = {
        get vkActive() {
            throw new Error("boom");
        }
    };
    assert.equal(fcitx.safeGet(hostile, "vkActive"), undefined);
    assert.equal(fcitx.hasVirtualKeyboard(hostile), false);
    assert.equal(fcitx.preeditText(hostile), "");
});

test("preedit text and caret are sanitised", () => {
    assert.equal(fcitx.preeditText(fakeService({ preeditText: "nǐ hǎo" })), "nǐ hǎo");
    assert.equal(fcitx.preeditText(fakeService({ preeditText: null })), "");
    assert.equal(fcitx.preeditCaret(fakeService({ preeditText: "nǐ hǎo", preeditCaret: 2 })), 2);
    assert.equal(fcitx.preeditCaret(fakeService({ preeditText: "abc", preeditCaret: 99 })), 3);
    assert.equal(fcitx.preeditCaret(fakeService({ preeditText: "abc" })), 3);
    assert.equal(fcitx.preeditCaret(fakeService({ preeditText: "abc", preeditCaret: -1 })), 3);
});

test("candidates are copied into a plain string array", () => {
    assert.deepEqual(fcitx.candidates(fakeService({ candidates: ["你", "尼", "呢"] })), ["你", "尼", "呢"]);
    assert.deepEqual(fcitx.candidates(fakeService({ candidates: ["a", null, 3] })), ["a", "3"]);
    assert.deepEqual(fcitx.candidates(fakeService({ candidates: null })), []);
    assert.deepEqual(fcitx.candidates(null), []);
});

test("candidate cursor and page flags survive missing members", () => {
    assert.equal(fcitx.candidateCursor(fakeService({ candidateCursor: 7 })), 7);
    assert.equal(fcitx.candidateCursor(fakeService({ candidateCursor: "x" })), 0);
    assert.equal(fcitx.candidateCursor({}), 0);
    assert.equal(fcitx.hasPrevPage(fakeService({ hasPrevPage: true })), true);
    assert.equal(fcitx.hasPrevPage({}), false);
    assert.equal(fcitx.hasNextPage(fakeService({ hasNextPage: true })), true);
    assert.equal(fcitx.hasNextPage({}), false);
});

test("IME label prefers the vk service and falls back to the tray", () => {
    assert.equal(fcitx.activeIM(fakeService({ activeIM: "Pinyin" }), fakeService({ currentIMLabel: "Tray" })), "Pinyin");
    assert.equal(fcitx.activeIM(fakeService({ activeIM: "" }), { currentIMLabel: "Tray" }), "Tray");
    assert.equal(fcitx.activeIM(fakeService(), { currentIMLabel: "Tray", currentIM: "keyboard-us" }), "Tray");
    assert.equal(fcitx.activeIM(fakeService(), { currentIM: "keyboard-us" }), "keyboard-us");
    assert.equal(fcitx.activeIM(null, null), "");
});

test("actions reach the service only when it implements them", () => {
    const calls = [];
    const service = fakeService({
        vkSelectCandidate: index => calls.push(["select", index]),
        vkPrevPage: () => calls.push(["prev"]),
        vkNextPage: () => calls.push(["next"]),
        vkSetActive: active => calls.push(["active", active]),
        cycleInputMethod: () => calls.push(["cycle"])
    });

    fcitx.selectCandidate(service, 12);
    fcitx.prevPage(service);
    fcitx.nextPage(service);
    fcitx.setActive(service, true);
    assert.deepEqual(calls, [["select", 12], ["prev"], ["next"], ["active", true]]);

    assert.equal(fcitx.cycleInputMethod(service), true);
    assert.equal(fcitx.cycleInputMethod(fakeService()), false);
    assert.deepEqual(calls[calls.length - 1], ["cycle"]);

    // Absent methods are no-ops, not exceptions.
    assert.doesNotThrow(() => {
        fcitx.selectCandidate({}, 3);
        fcitx.prevPage(null);
        fcitx.nextPage(undefined);
        fcitx.setActive({}, false);
    });
});

test("signal objects are fetched dynamically", () => {
    const signal = {
        connect: () => 1
    };
    assert.equal(fcitx.signalObject({ vkVisibilityRequested: signal }, "vkVisibilityRequested"), signal);
    assert.equal(fcitx.signalObject({}, "vkVisibilityRequested"), undefined);
    assert.equal(fcitx.signalObject(null, "vkVisibilityRequested"), undefined);
});
