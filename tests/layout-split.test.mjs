import test from "node:test";
import assert from "node:assert/strict";
import { loadQmlJs, labels } from "./qmljs.mjs";

const split = loadQmlJs("layout-split.js", [
    "leftRows",
    "rightRows",
    "leftNumberRow",
    "rightNumberRow",
    "leftClusterRows",
    "rightClusterRows",
    "rowsFor",
    "bottomRow",
    "clampGapPercent",
    "gapFraction",
    "gapWidth",
    "clusterWidth",
    "geometry",
    "clampOffsetPercent",
    "OFFSET_MIN_PERCENT",
    "OFFSET_MAX_PERCENT",
    "OFFSET_DEFAULT_PERCENT",
    "normalizeLayoutMode",
    "GAP_DEFAULT_PERCENT",
    "GAP_MIN_PERCENT",
    "GAP_MAX_PERCENT"
]);

test("split layout has two 3-row, 5-column thumb clusters", () => {
    assert.equal(split.leftRows.length, 3);
    assert.equal(split.rightRows.length, 3);
    for (const row of split.leftRows)
        assert.equal(row.length, 5, `left row ${JSON.stringify(row.map(k => k.label))} is not 5 keys`);
    for (const row of split.rightRows)
        assert.equal(row.length, 5, `right row ${JSON.stringify(row.map(k => k.label))} is not 5 keys`);
});

test("split clusters follow the reference letter order", () => {
    assert.deepEqual(labels(split.leftRows), [
        ["q", "w", "e", "r", "t"],
        ["a", "s", "d", "f", "g"],
        ["Shift", "z", "x", "c", "v"]
    ]);
    assert.deepEqual(labels(split.rightRows), [
        ["y", "u", "i", "o", "p"],
        ["g", "h", "j", "k", "l"],
        ["v", "b", "n", "m", "Backspace"]
    ]);
});

test("g and v are duplicated on both sides of the gap", () => {
    const gLeft = split.leftRows[1].find(key => key.label === "g");
    const gRight = split.rightRows[1].find(key => key.label === "g");
    assert.ok(gLeft, "g missing from the left cluster");
    assert.ok(gRight, "g missing from the right cluster");
    assert.equal(gLeft.keycode, 34);
    assert.equal(gRight.keycode, 34, "the duplicated g must send the same keycode");

    const vLeft = split.leftRows[2].find(key => key.label === "v");
    const vRight = split.rightRows[2].find(key => key.label === "v");
    assert.ok(vLeft, "v missing from the left cluster");
    assert.ok(vRight, "v missing from the right cluster");
    assert.equal(vLeft.keycode, 47);
    assert.equal(vRight.keycode, 47, "the duplicated v must send the same keycode");
});

test("split clusters shift labels are uppercase letters", () => {
    for (const row of split.leftRows.concat(split.rightRows)) {
        for (const key of row) {
            if (!/^[a-z]$/.test(key.label))
                continue;
            assert.equal(key.labelShift, key.label.toUpperCase(), `${key.label} has a wrong shift label`);
        }
    }
});

test("split bottom row carries page switch, comma, symmetric spaces, period, enter", () => {
    const row = split.bottomRow;
    assert.equal(row.length, 6);
    assert.equal(row[0].keytype, "page");
    assert.equal(row[0].page, "numbers");
    assert.equal(row[0].label, "?123");
    assert.equal(row[1].label, ",");
    assert.equal(row[1].keycode, 51);
    assert.equal(row[2].shape, "space");
    assert.equal(row[2].spaceHalf, "left");
    assert.equal(row[3].shape, "space");
    assert.equal(row[3].spaceHalf, "right");
    assert.equal(row[2].keycode, row[3].keycode, "both space halves must send Space");
    assert.equal(row[4].label, ".");
    assert.equal(row[4].keycode, 52);
    assert.equal(row[5].label, "Enter");
    assert.equal(row[5].keycode, 28);
});

test("split keycodes are real Linux input-event codes", () => {
    const codes = [];
    for (const row of split.leftRows.concat(split.rightRows))
        for (const key of row)
            codes.push(key.keycode);
    assert.ok(codes.every(code => Number.isInteger(code) && code > 0 && code < 256));
    // 1..62 are the evdev main block; letters must live there.
    for (const row of split.leftRows.concat(split.rightRows))
        for (const key of row)
            if (/^[a-z]$/.test(key.label))
                assert.ok(key.keycode >= 16 && key.keycode <= 50, `${key.label} keycode ${key.keycode} outside the letter block`);
});

test("centre gap fraction is a clamped percentage of the total width", () => {
    assert.equal(split.gapFraction(8), 0.08);
    assert.equal(split.gapFraction(2), 0.02);
    assert.equal(split.gapFraction(20), 0.2);
});

test("centre gap width follows the fraction and rounds", () => {
    assert.equal(split.gapWidth(1000, 8), 80);
    assert.equal(split.gapWidth(1280, 5), 64);
    assert.equal(split.gapWidth(999, 8), 80);
    assert.equal(split.gapWidth(0, 8), 0);
    assert.equal(split.gapWidth(-100, 8), 0);
});

test("centre gap percent is clamped to the settings range", () => {
    assert.equal(split.GAP_DEFAULT_PERCENT, 8);
    assert.equal(split.GAP_MIN_PERCENT, 2);
    assert.equal(split.GAP_MAX_PERCENT, 20);
    assert.equal(split.clampGapPercent(50), 20);
    assert.equal(split.clampGapPercent(0), 2);
    assert.equal(split.clampGapPercent(-3), 2);
    assert.equal(split.clampGapPercent("nonsense"), 8);
    assert.equal(split.clampGapPercent(undefined), 8);
});

test("clusters plus gap exactly fill the keyboard width", () => {
    for (const width of [720, 1000, 1280, 1400]) {
        for (const percent of [2, 8, 20]) {
            const gap = split.gapWidth(width, percent);
            const cluster = split.clusterWidth(width, percent);
            assert.ok(Math.abs(cluster * 2 + gap - width) < 1e-6, `width ${width}%${percent} does not add up`);
        }
    }
    assert.equal(split.clusterWidth(1000, 8), 460);
    assert.equal(split.clusterWidth(0, 8), 0);
    assert.equal(split.clusterWidth(-1, 8), 0);
});

test("layout mode normalisation keeps only the two known modes", () => {
    assert.equal(split.normalizeLayoutMode("split"), "split");
    assert.equal(split.normalizeLayoutMode("full"), "full");
    assert.equal(split.normalizeLayoutMode("SPLIT"), "full");
    assert.equal(split.normalizeLayoutMode(undefined), "full");
    assert.equal(split.normalizeLayoutMode(""), "full");
});

test("gap offset is clamped to the settings range", () => {
    assert.equal(split.OFFSET_DEFAULT_PERCENT, 0);
    assert.equal(split.OFFSET_MIN_PERCENT, -15);
    assert.equal(split.OFFSET_MAX_PERCENT, 15);
    assert.equal(split.clampOffsetPercent(40), 15);
    assert.equal(split.clampOffsetPercent(-40), -15);
    assert.equal(split.clampOffsetPercent("nonsense"), 0);
    assert.equal(split.clampOffsetPercent(undefined), 0);
});

test("a centred geometry splits the remaining width evenly", () => {
    const g = split.geometry(1000, 8, 0);
    assert.equal(g.gap, 80);
    assert.equal(g.left, 460);
    assert.equal(g.right, 460);
});

test("moving the gap grows one cluster and shrinks the other by the same amount", () => {
    const centred = split.geometry(1000, 8, 0);
    const right = split.geometry(1000, 8, 10);
    assert.equal(right.gap, centred.gap);
    assert.equal(right.left, 560);
    assert.equal(right.right, 360);
    assert.equal(right.left + right.right + right.gap, 1000);

    const left = split.geometry(1000, 8, -10);
    assert.equal(left.left, 360);
    assert.equal(left.right, 560);
});

test("cluster widths never overlap the gap or go negative", () => {
    for (const width of [600, 1000, 1400]) {
        for (const gap of [2, 8, 20]) {
            for (const offset of [-15, 0, 15]) {
                const g = split.geometry(width, gap, offset);
                assert.ok(g.left >= 0 && g.right >= 0);
                assert.equal(g.left + g.right + g.gap, width, `width ${width} gap ${gap} offset ${offset}`);
            }
        }
    }
    assert.deepEqual(split.geometry(0, 8, 0), { gap: 0, left: 0, right: 0 });
});

// --- Gboard-style tablet number row ----------------------------------------

test("the left thumb cluster starts with 1-5 and their symbols", () => {
    assert.deepEqual(split.leftNumberRow.map(k => k.label), ["1", "2", "3", "4", "5"]);
    assert.deepEqual(split.leftNumberRow.map(k => k.labelShift), ["!", "@", "#", "$", "%"]);
    assert.deepEqual(split.leftNumberRow.map(k => k.keycode), [2, 3, 4, 5, 6]);
});

test("the right thumb cluster starts with 6-0 and their symbols", () => {
    assert.deepEqual(split.rightNumberRow.map(k => k.label), ["6", "7", "8", "9", "0"]);
    assert.deepEqual(split.rightNumberRow.map(k => k.labelShift), ["^", "&", "*", "(", ")"]);
    assert.deepEqual(split.rightNumberRow.map(k => k.keycode), [7, 8, 9, 10, 11]);
});

test("each rendered cluster has the number row above the letters", () => {
    const left = split.rowsFor("left");
    const right = split.rowsFor("right");
    assert.equal(left.length, 4);
    assert.equal(right.length, 4);
    assert.equal(left[0], split.leftNumberRow);
    assert.equal(right[0], split.rightNumberRow);
    assert.deepEqual(left.slice(1), split.leftRows);
    assert.deepEqual(right.slice(1), split.rightRows);
});

test("the two number rows cover the digits exactly once", () => {
    const codes = split.leftNumberRow.concat(split.rightNumberRow).map(k => k.keycode);
    assert.deepEqual(codes, [2, 3, 4, 5, 6, 7, 8, 9, 10, 11]);
    assert.equal(new Set(codes).size, 10);
    for (const key of split.leftNumberRow.concat(split.rightNumberRow)) {
        assert.equal(key.keytype, "normal");
        assert.equal(key.shape, "normal");
        assert.ok(key.labelShift.length > 0);
    }
});
