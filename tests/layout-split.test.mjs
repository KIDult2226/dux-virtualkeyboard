import test from "node:test";
import assert from "node:assert/strict";
import { loadQmlJs, labels } from "./qmljs.mjs";

const split = loadQmlJs("layout-split.js", [
    "leftRows",
    "rightRows",
    "leftNumberRow",
    "rightNumberRow",
    "leftBottomRow",
    "rightBottomRow",
    "rowsFor",
    "normalizeLayoutMode"
]);

test("left letters have a Caps key directly in the A row", () => {
    assert.deepEqual(labels(split.leftRows), [
        ["q", "w", "e", "r", "t"],
        ["Caps", "a", "s", "d", "f", "g"],
        ["Shift", "z", "x", "c", "v"]
    ]);
});

test("right letters mirror the thumb cluster plus Backspace", () => {
    assert.deepEqual(labels(split.rightRows), [
        ["y", "u", "i", "o", "p"],
        ["g", "h", "j", "k", "l"],
        ["v", "b", "n", "m", "Backspace"]
    ]);
});

test("Caps is an independent key that never sends evdev 58", () => {
    const caps = split.leftRows[1][0];
    assert.deepEqual(caps, {keytype: "caps", label: "Caps", shape: "normal"});
    assert.equal(caps.keycode, undefined);
    assert.equal(split.leftRows[2][0].keytype, "modkey");
    assert.equal(split.leftRows[2][0].keycode, 42);
    assert.equal(split.leftRows[2][0].labelCaps, undefined);
});

test("g and v are duplicated on both sides with identical mapping", () => {
    const gLeft = split.leftRows[1].find(key => key.label === "g");
    const gRight = split.rightRows[1].find(key => key.label === "g");
    assert.ok(gLeft && gRight);
    assert.deepEqual(gLeft, gRight);
    assert.equal(gLeft.keycode, 34);

    const vLeft = split.leftRows[2].find(key => key.label === "v");
    const vRight = split.rightRows[2].find(key => key.label === "v");
    assert.ok(vLeft && vRight);
    assert.deepEqual(vLeft, vRight);
    assert.equal(vLeft.keycode, 47);
});

test("letter keys carry uppercase shift labels", () => {
    for (const row of split.leftRows.concat(split.rightRows)) {
        for (const key of row) {
            if (!/^[a-z]$/.test(key.label))
                continue;
            assert.equal(key.labelShift, key.label.toUpperCase(), `${key.label} has a wrong shift label`);
        }
    }
});

test("number rows cover 1-5 and 6-0 with shifted symbols", () => {
    assert.deepEqual(split.leftNumberRow.map(k => k.label), ["1", "2", "3", "4", "5"]);
    assert.deepEqual(split.leftNumberRow.map(k => k.labelShift), ["!", "@", "#", "$", "%"]);
    assert.deepEqual(split.leftNumberRow.map(k => k.keycode), [2, 3, 4, 5, 6]);
    assert.deepEqual(split.rightNumberRow.map(k => k.label), ["6", "7", "8", "9", "0"]);
    assert.deepEqual(split.rightNumberRow.map(k => k.labelShift), ["^", "&", "*", "(", ")"]);
    assert.deepEqual(split.rightNumberRow.map(k => k.keycode), [7, 8, 9, 10, 11]);
    const codes = split.leftNumberRow.concat(split.rightNumberRow).map(k => k.keycode);
    assert.deepEqual(codes, [2, 3, 4, 5, 6, 7, 8, 9, 10, 11]);
});

test("each half has its own bottom row inside the panel", () => {
    assert.deepEqual(labels([split.leftBottomRow]), [["?123", ",", ""]]);
    assert.deepEqual(labels([split.rightBottomRow]), [["", ".", "Enter"]]);
    assert.equal(split.leftBottomRow[0].keytype, "page");
    assert.equal(split.leftBottomRow[0].page, "numbers");
    assert.equal(split.leftBottomRow[1].keycode, 51);
    assert.equal(split.leftBottomRow[2].shape, "space");
    assert.equal(split.leftBottomRow[2].keycode, 57);
    assert.equal(split.leftBottomRow[2].spaceHalf, "left");
    assert.equal(split.rightBottomRow[0].shape, "space");
    assert.equal(split.rightBottomRow[0].keycode, 57);
    assert.equal(split.rightBottomRow[0].spaceHalf, "right");
    assert.equal(split.rightBottomRow[1].keycode, 52);
    assert.equal(split.rightBottomRow[2].label, "Enter");
    assert.equal(split.rightBottomRow[2].keycode, 28);
});

test("rowsFor returns five rows per side with numbers first and bottom last", () => {
    const left = split.rowsFor("left");
    const right = split.rowsFor("right");
    assert.equal(left.length, 5);
    assert.equal(right.length, 5);
    assert.equal(left[0], split.leftNumberRow);
    assert.equal(right[0], split.rightNumberRow);
    assert.deepEqual(left.slice(1, 4), split.leftRows);
    assert.deepEqual(right.slice(1, 4), split.rightRows);
    assert.equal(left[4], split.leftBottomRow);
    assert.equal(right[4], split.rightBottomRow);
    assert.deepEqual(split.rowsFor("full"), []);
    assert.deepEqual(split.rowsFor(undefined), []);
});

test("both halves together cover all 26 letters", () => {
    const letters = [];
    for (const key of split.rowsFor("left").concat(split.rowsFor("right")).flat()) {
        if (/^[a-z]$/.test(key.label))
            letters.push(key.label);
    }
    assert.deepEqual([...new Set(letters)].sort(), "abcdefghijklmnopqrstuvwxyz".split(""));
});

test("split keycodes are real Linux input-event codes and never 58", () => {
    const all = split.rowsFor("left").concat(split.rowsFor("right")).flat();
    for (const key of all) {
        if (key.keytype === "caps" || key.keytype === "page")
            continue;
        assert.ok(Number.isInteger(key.keycode) && key.keycode > 0 && key.keycode < 256, `bad keycode on ${key.label}`);
        assert.notEqual(key.keycode, 58, "Caps Lock keycode must never be emitted");
        if (/^[a-z]$/.test(key.label))
            assert.ok(key.keycode >= 16 && key.keycode <= 50, `${key.label} keycode ${key.keycode} outside the letter block`);
    }
});

test("layout mode normalisation keeps only the two known modes", () => {
    assert.equal(split.normalizeLayoutMode("split"), "split");
    assert.equal(split.normalizeLayoutMode("full"), "full");
    assert.equal(split.normalizeLayoutMode("SPLIT"), "full");
    assert.equal(split.normalizeLayoutMode(undefined), "full");
    assert.equal(split.normalizeLayoutMode(""), "full");
});
