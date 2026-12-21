import test from "node:test";
import assert from "node:assert/strict";
import { loadQmlJs } from "./qmljs.mjs";

const shape = loadQmlJs("KeyShape.js", [
    "LETTER_LONG_PRESS",
    "US_KEYCODES",
    "isLetterKey",
    "glyphKey",
    "longPressGlyph",
    "longPressChoices",
    "effectiveShiftMode",
    "bubbleGeometry",
    "bubbleHitTest",
    "labelFor"
]);

const PRIMARY = {
    q: "1", w: "2", e: "3", r: "4", t: "5", y: "6", u: "7", i: "8", o: "9", p: "0",
    a: "@", s: "#", d: "$", f: "_", g: "&", h: "-", j: "+", k: "(", l: ")",
    z: "*", x: "\"", c: "'", v: ":", b: ";", n: "!", m: "?"
};

function letter(label, keycode) {
    return { keytype: "normal", label, labelShift: label.toUpperCase(), shape: "normal", keycode };
}

test("all 26 letters have the CP192 long-press primary symbol", () => {
    assert.equal(Object.keys(shape.LETTER_LONG_PRESS).length, 26);
    for (const [label, symbol] of Object.entries(PRIMARY)) {
        assert.equal(shape.longPressGlyph(letter(label)), symbol, `${label} long-press primary`);
    }
});

test("K and L slide through square and curly brackets with US keycodes", () => {
    const k = shape.longPressChoices(letter("k", 37));
    assert.deepEqual(k.map(option => option.glyph), ["k", "(", "[", "{"]);
    assert.deepEqual(k.slice(1).map(option => [option.keycode, option.shift]), [[10, true], [26, false], [26, true]]);
    const l = shape.longPressChoices(letter("l", 38));
    assert.deepEqual(l.map(option => option.glyph), ["l", ")", "]", "}"]);
    assert.deepEqual(l.slice(1).map(option => [option.keycode, option.shift]), [[11, true], [27, false], [27, true]]);
});

test("every letter long-press choice is a real US keycode path, not text", () => {
    for (const label of Object.keys(PRIMARY)) {
        const options = shape.longPressChoices(letter(label));
        assert.equal(options[0].kind, "letter");
        assert.equal(options[0].base, true);
        for (const option of options.slice(1)) {
            assert.equal(option.kind, "glyph");
            assert.ok(Number.isInteger(option.keycode) && option.keycode > 0);
            assert.ok(shape.glyphKey(option.glyph), `${label} symbol ${option.glyph} missing US mapping`);
        }
    }
});

test("shifted digit keys long-press their US Shift symbol and short-tap their base", () => {
    const one = { keytype: "normal", label: "1", labelShift: "!", shape: "normal", keycode: 2 };
    const options = shape.longPressChoices(one);
    assert.deepEqual(options.map(option => option.glyph), ["1", "!"]);
    assert.deepEqual([options[1].keycode, options[1].shift], [2, true]);
});

test("special and modifier keys have no letter long-press options", () => {
    for (const key of [
        { keytype: "modkey", label: "Shift", labelShift: "Shift", shape: "shift", keycode: 42 },
        { keytype: "caps", label: "Caps", shape: "normal" },
        { keytype: "normal", label: "Backspace", shape: "expand", keycode: 14 },
        { keytype: "normal", label: "Space", shape: "space", keycode: 57 },
        { keytype: "page", label: "?123", shape: "normal", page: "numbers" },
        { keytype: "normal", label: "！", shape: "normal", keycode: 2, shift: true }
    ]) {
        assert.deepEqual(shape.longPressChoices(key), []);
        assert.equal(shape.longPressGlyph(key), "");
    }
});

test("caps lock uppercases letters but never shifts digits; held Shift reverses under Caps", () => {
    const a = letter("a", 30);
    const one = { keytype: "normal", label: "1", labelShift: "!", shape: "normal", keycode: 2 };
    assert.equal(shape.effectiveShiftMode(a, 0, false), 0);
    assert.equal(shape.effectiveShiftMode(a, 1, false), 1);
    assert.equal(shape.effectiveShiftMode(a, 2, false), 2);
    assert.equal(shape.effectiveShiftMode(a, 2, true), 0);
    assert.equal(shape.effectiveShiftMode(a, 0, true), 1);
    assert.equal(shape.effectiveShiftMode(one, 2, false), 0);
    assert.equal(shape.effectiveShiftMode(one, 1, false), 1);
    assert.equal(shape.effectiveShiftMode(one, 2, true), 1);
    assert.equal(shape.labelFor(a, shape.effectiveShiftMode(a, 2, false)), "A");
    assert.equal(shape.labelFor(a, shape.effectiveShiftMode(a, 2, true)), "a");
    assert.equal(shape.labelFor(one, shape.effectiveShiftMode(one, 2, false)), "1");
});

function near(actual, expected, message) {
    assert.ok(Math.abs(actual - expected) <= 1, `${message}: ${actual} != ${expected}`);
}

test("bubble centers above the key", () => {
    const b = shape.bubbleGeometry(100, 100, 50, 50, 800, 400, 2);
    assert.equal(b.placement, "above");
    near(b.x + b.width / 2, 125, "centered");
    assert.ok(b.y + b.height <= 100 - b.gap);
    assert.ok(b.y >= 4);
});

test("bubble slides inward at the left and right panel edges", () => {
    const left = shape.bubbleGeometry(0, 100, 50, 50, 800, 400, 2);
    assert.ok(left.x >= 4, "left edge clamped inside panel");
    const right = shape.bubbleGeometry(750, 100, 50, 50, 800, 400, 2);
    assert.ok(right.x + right.width <= 796, "right edge clamped inside panel");
});

test("bubble flips below when there is no room above", () => {
    const b = shape.bubbleGeometry(100, 6, 50, 50, 800, 400, 2);
    assert.equal(b.placement, "below");
    assert.ok(b.y >= 6 + 50 + b.gap);
    assert.ok(b.y + b.height <= 396);
});

test("bubble shrinks its option row for a narrow split panel", () => {
    const options = shape.longPressChoices(letter("k", 37));
    const b = shape.bubbleGeometry(10, 100, 60, 60, 240, 400, options.length);
    assert.ok(b.x >= 4);
    assert.ok(b.x + b.width <= 236, `bubble ${b.width} wider than panel`);
    assert.ok(b.cellWidth >= 32);
});

test("slide hit test selects key primary, bubble options and base letter; outside cancels", () => {
    const key = { x: 100, y: 200, width: 50, height: 50 };
    const options = shape.longPressChoices(letter("k", 37));
    const bubble = shape.bubbleGeometry(key.x, key.y, key.width, key.height, 800, 400, options.length);
    // Finger resting on the key picks the primary symbol.
    assert.deepEqual(shape.bubbleHitTest(125, 225, key.x, key.y, key.width, key.height, bubble, options.length), { inside: true, option: 1 });
    // Original letter cell inside the bubble reverts to the letter.
    const left = bubble.x + bubble.padding;
    const top = bubble.y + bubble.padding;
    const cellHit = (i) => shape.bubbleHitTest(left + i * (bubble.cellWidth + bubble.cellGap) + bubble.cellWidth / 2, top + bubble.cellHeight / 2, key.x, key.y, key.width, key.height, bubble, options.length);
    assert.equal(cellHit(0).option, 0);
    assert.equal(cellHit(1).option, 1);
    assert.equal(cellHit(2).option, 2);
    assert.equal(cellHit(3).option, 3);
    // Gap between key and bubble is part of the corridor and keeps the choice.
    assert.equal(shape.bubbleHitTest(125, key.y - bubble.gap / 2, key.x, key.y, key.width, key.height, bubble, options.length).inside, true);
    // Outside the key+bubble corridor releases as cancel.
    assert.equal(shape.bubbleHitTest(400, 225, key.x, key.y, key.width, key.height, bubble, options.length).inside, false);
    assert.equal(shape.bubbleHitTest(125, 380, key.x, key.y, key.width, key.height, bubble, options.length).inside, false);
});
