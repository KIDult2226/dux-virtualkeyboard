import test from "node:test";
import assert from "node:assert/strict";
import { loadQmlJs } from "./qmljs.mjs";

const us = loadQmlJs("layout-us.js", ["rows"]);
const split = loadQmlJs("layout-split.js", ["rowsFor"]);
const pages = loadQmlJs("keyboard-pages.js", ["PAGES", "rowsFor"]);
const grid = loadQmlJs("layout-grid.js", [
    "compute",
    "gapFor",
    "SPLIT_GRID_UNITS",
    "FULL_GRID_UNITS"
]);

const SPLIT_SIZE = {width: 330, height: 265};
const FULL_SIZE = {width: 800, height: 295};

function computeFor(page, side, size, mode = null) {
    if (page === "letters") {
        if (side === "full") {
            return {
                geometry: grid.compute(us.rows, "full", "full", size.width, size.height),
                rows: us.rows
            };
        }
        const rows = split.rowsFor(side);
        return {
            geometry: grid.compute(rows, "split", side, size.width, size.height),
            rows
        };
    }
    const rows = pages.rowsFor(page, side);
    return {
        geometry: grid.compute(rows, "pages", side === "left" || side === "right" ? side : "full", size.width, size.height),
        rows
    };
}

function keyByLabel(geometry, label, row = null) {
    const found = geometry.keys.find(entry => entry.keyData.label === label && (row === null || entry.row === row));
    assert.ok(found, `missing key ${label}`);
    return found;
}

function assertFiniteKeys(geometry, label) {
    for (const key of geometry.keys) {
        assert.ok(Number.isFinite(key.x) && Number.isFinite(key.y), `${label}: non-finite position`);
        assert.ok(Number.isFinite(key.width) && Number.isFinite(key.height), `${label}: non-finite size`);
        assert.ok(key.width > 0 && key.height > 0, `${label}: empty key ${key.keyData.label}`);
    }
}

function assertFits(geometry, label) {
    assertFiniteKeys(geometry, label);
    const epsilon = 1e-6;
    for (const key of geometry.keys) {
        assert.ok(key.x >= -epsilon, `${label}: ${key.keyData.label} x ${key.x} < 0`);
        assert.ok(key.y >= -epsilon, `${label}: ${key.keyData.label} y ${key.y} < 0`);
        assert.ok(key.x + key.width <= geometry.width + epsilon, `${label}: ${key.keyData.label} right overflow`);
        assert.ok(key.y + key.height <= geometry.height + epsilon, `${label}: ${key.keyData.label} bottom overflow`);
    }
}

function assertNoOverlap(geometry, label) {
    const keys = geometry.keys;
    for (let i = 0; i < keys.length; ++i) {
        for (let j = i + 1; j < keys.length; ++j) {
            const a = keys[i];
            const b = keys[j];
            const overlapX = Math.min(a.x + a.width, b.x + b.width) - Math.max(a.x, b.x);
            const overlapY = Math.min(a.y + a.height, b.y + b.height) - Math.max(a.y, b.y);
            assert.ok(overlapX <= 1e-6 || overlapY <= 1e-6, `${label}: ${a.keyData.label} overlaps ${b.keyData.label}`);
        }
    }
}

function rowKeys(geometry, row) {
    return geometry.rows[row].keys;
}

test("gap shrinks with the panel and never goes negative", () => {
    assert.equal(grid.gapFor(330, 265), 6);
    assert.equal(grid.gapFor(800, 295), 6);
    assert.ok(grid.gapFor(120, 90) >= 1 && grid.gapFor(120, 90) < 6);
    assert.equal(grid.gapFor(0, 100), 0);
    assert.equal(grid.gapFor(-10, -10), 0);
});

test("split letter grids at 330x265 keep stable letter pitch and usable keys", () => {
    for (const side of ["left", "right"]) {
        const {geometry} = computeFor("letters", side, SPLIT_SIZE);
        assert.equal(geometry.gap, 6);
        assertFits(geometry, `split-${side}`);
        assertNoOverlap(geometry, `split-${side}`);
        assert.ok(Math.min(...geometry.keys.map(k => k.width)) >= 44, `${side}: key narrower than 44`);
        assert.ok(Math.min(...geometry.keys.map(k => k.height)) >= 44, `${side}: key shorter than 44`);

        const pitch = SPLIT_SIZE.width / grid.SPLIT_GRID_UNITS;
        const letters = ["q", "w", "e", "r", "t", "y", "u", "i", "o", "p", "a", "s", "d", "f", "g", "h", "j", "k", "l", "z", "x", "c", "v", "b", "n", "m"];
        for (const label of letters) {
            const key = geometry.keys.find(k => k.keyData.label === label);
            if (!key)
                continue;
            const normalWidth = pitch - geometry.gap;
            assert.ok(Math.abs(key.width - normalWidth) < 1e-6, `${side}/${label}: letter width ${key.width} != ${normalWidth}`);
        }
    }
});

test("left letter rows stagger A +0.3 and Z +0.5, with outward-to-inward pitch", () => {
    const {geometry} = computeFor("letters", "left", SPLIT_SIZE);
    const pitch = SPLIT_SIZE.width / grid.SPLIT_GRID_UNITS;
    const q = keyByLabel(geometry, "q", 1);
    const a = keyByLabel(geometry, "a", 2);
    const z = keyByLabel(geometry, "z", 3);
    assert.ok(Math.abs((a.x - q.x) / pitch - 0.3) < 1e-6, `A-Q stagger ${(a.x - q.x) / pitch}`);
    assert.ok(Math.abs((z.x - a.x) / pitch - 0.5) < 1e-6, `Z-A stagger ${(z.x - a.x) / pitch}`);
    const qRow = rowKeys(geometry, 1);
    assert.ok(Math.abs((qRow[1].x - qRow[0].x) - pitch) < 1e-6, "QWERT row pitch is not uniform");
    const aRow = rowKeys(geometry, 2);
    assert.ok(Math.abs((aRow[3].x - aRow[2].x) - pitch) < 1e-6, "ASDFG row pitch is not uniform");
});

test("right letter rows stagger inward by 0.3 and 0.5", () => {
    const {geometry} = computeFor("letters", "right", SPLIT_SIZE);
    const pitch = SPLIT_SIZE.width / grid.SPLIT_GRID_UNITS;
    const y = keyByLabel(geometry, "y", 1);
    const g = keyByLabel(geometry, "g", 2);
    const v = keyByLabel(geometry, "v", 3);
    assert.ok(Math.abs((g.x - y.x) / pitch + 0.3) < 1e-6, `G-Y stagger ${(g.x - y.x) / pitch}`);
    assert.ok(Math.abs((v.x - g.x) / pitch + 0.5) < 1e-6, `V-G stagger ${(v.x - g.x) / pitch}`);
    assert.ok(g.x < y.x && v.x < g.x, "right rows must move inward (left) as they descend");
});

test("independent Caps sits directly above left Shift", () => {
    const {geometry} = computeFor("letters", "left", SPLIT_SIZE);
    const caps = keyByLabel(geometry, "Caps");
    const shift = keyByLabel(geometry, "Shift");
    assert.equal(caps.keyData.keytype, "caps");
    assert.equal(caps.keyData.shape, "normal");
    assert.equal(caps.keyData.keycode, undefined);
    assert.equal(caps.row, 2);
    assert.equal(shift.row, 3);
    assert.equal(caps.column, 0);
    assert.equal(shift.column, 0);
    assert.ok(Math.abs(caps.x - shift.x) < 1e-6, "Caps must align above Shift");
    assert.ok(caps.y + caps.height < shift.y, "Caps must be directly above Shift");
});

test("split number rows sit above QWERT and YUIOP, and both G and V are reachable", () => {
    for (const side of ["left", "right"]) {
        const {geometry} = computeFor("letters", side, SPLIT_SIZE);
        const top = rowKeys(geometry, 0);
        const letters = rowKeys(geometry, 1);
        assert.equal(top.length, 5);
        assert.equal(letters.length, 5);
        for (let i = 0; i < 5; ++i) {
            assert.ok(Math.abs(top[i].x - letters[i].x) < 1e-6, `${side}: number row not aligned with letters`);
            assert.ok(Math.abs(top[i].width - letters[i].width) < 1e-6, `${side}: number row width differs`);
        }
    }
    const left = computeFor("letters", "left", SPLIT_SIZE).geometry;
    const right = computeFor("letters", "right", SPLIT_SIZE).geometry;
    assert.deepEqual(keyByLabel(left, "g", 2).keyData, keyByLabel(right, "g", 2).keyData);
    assert.deepEqual(keyByLabel(left, "v", 3).keyData, keyByLabel(right, "v", 3).keyData);
});

test("split bottom rows stay inside each half with matching space halves", () => {
    const left = computeFor("letters", "left", SPLIT_SIZE).geometry;
    const right = computeFor("letters", "right", SPLIT_SIZE).geometry;
    const leftRow = rowKeys(left, 4);
    const rightRow = rowKeys(right, 4);
    assert.deepEqual(leftRow.map(k => k.keyData.label), ["?123", ",", ""]);
    assert.deepEqual(rightRow.map(k => k.keyData.label), ["", ".", "Enter"]);
    assert.equal(leftRow[0].keyData.keytype, "page");
    assert.equal(leftRow[0].keyData.page, "numbers");
    assert.equal(rightRow[2].keyData.keycode, 28);
    assert.ok(Math.abs(leftRow[1].x - leftRow[0].x - leftRow[0].width - left.gap) < 1e-6, "left bottom gap");
    assert.ok(Math.abs(leftRow[2].width - rightRow[0].width) < 1e-6, "space halves must be equal width");
    assert.ok(Math.abs((leftRow[2].x + leftRow[2].width) - (left.width - left.gap)) < 1e-6, "left bottom row must fill the half");
    assert.ok(Math.abs((rightRow[2].x + rightRow[2].width) - (right.width - right.gap)) < 1e-6, "right bottom row must fill the half");
    assert.equal(leftRow[2].keyData.spaceHalf, "left");
    assert.equal(rightRow[0].keyData.spaceHalf, "right");
    assert.equal(leftRow[2].keyData.keycode, 57);
    assert.equal(rightRow[0].keyData.keycode, 57);
});

test("full US grid at 800x295 has usable keys, proper Caps/Shift stagger and desktop keys", () => {
    const {geometry} = computeFor("letters", "full", FULL_SIZE);
    assert.equal(geometry.gap, 6);
    assertFits(geometry, "full");
    assertNoOverlap(geometry, "full");
    assert.equal(geometry.rows.length, 6);
    const pitch = FULL_SIZE.width / grid.FULL_GRID_UNITS;
    assert.ok(Math.abs(pitch - 800 / 15) < 1e-6);

    for (const key of geometry.keys) {
        const isFunctionRow = key.row === 0;
        assert.ok(key.width >= 44, `full key ${key.keyData.label} narrower than 44: ${key.width}`);
        if (!isFunctionRow)
            assert.ok(key.height >= 44, `full key ${key.keyData.label} shorter than 44: ${key.height}`);
        else
            assert.ok(key.height >= 28, `function key ${key.keyData.label} too short: ${key.height}`);
        assert.notEqual(key.keyData.keycode, 58, `${key.keyData.label} must never send Caps Lock`);
    }

    const caps = keyByLabel(geometry, "Caps");
    const leftShift = geometry.keys.find(k => k.keyData.keycode === 42);
    assert.equal(caps.keyData.keytype, "caps");
    assert.equal(caps.row, 3);
    assert.equal(leftShift.row, 4);
    assert.ok(Math.abs(caps.x - leftShift.x) < 1e-6, "full Caps must align above left Shift");
    assert.ok(caps.y + caps.height < leftShift.y);

    const q = keyByLabel(geometry, "q", 2);
    const a = keyByLabel(geometry, "a", 3);
    const z = keyByLabel(geometry, "z", 4);
    const aStagger = (a.x - q.x) / pitch;
    assert.ok(aStagger > 0.2 && aStagger < 0.35, `full A-Q stagger ${aStagger}`);
    const zStagger = (z.x - a.x) / pitch;
    assert.ok(zStagger > 0.45 && zStagger < 0.55, `full Z-A stagger ${zStagger}`);

    assert.equal(rowKeys(geometry, 0).length, 15);
    assert.equal(rowKeys(geometry, 1).length, 14);
    assert.equal(rowKeys(geometry, 2).length, 14);
    assert.equal(rowKeys(geometry, 3).length, 13);
    assert.equal(rowKeys(geometry, 4).length, 12);
    assert.equal(rowKeys(geometry, 5).length, 6);
    assert.equal(rowKeys(geometry, 1)[0].keyData.label, "`");
    assert.equal(rowKeys(geometry, 1)[13].keyData.label, "Backspace");
    assert.equal(rowKeys(geometry, 2)[0].keyData.label, "Tab");
    assert.ok(Math.abs(rowKeys(geometry, 2)[1].x - rowKeys(geometry, 2)[0].width - rowKeys(geometry, 2)[0].x - geometry.gap) < 1e-6);
    assert.equal(rowKeys(geometry, 5)[2].keyData.label, "Space");
    assert.ok(Math.abs((rowKeys(geometry, 5)[5].x + rowKeys(geometry, 5)[5].width) - (geometry.width - geometry.gap)) < 1e-6);
    assert.ok(rowKeys(geometry, 0)[0].height < rowKeys(geometry, 1)[0].height, "function row should be shorter");
});

test("all non-letter pages fit full width and split halves without loss", () => {
    for (const page of pages.PAGES) {
        if (page === "letters")
            continue;
        const full = computeFor(page, "full", FULL_SIZE);
        assertFits(full.geometry, `${page}-full`);
        assertNoOverlap(full.geometry, `${page}-full`);
        assert.ok(Math.min(...full.geometry.keys.map(k => k.width)) >= 44, `${page}: full key too narrow`);
        assert.ok(Math.min(...full.geometry.keys.map(k => k.height)) >= 44, `${page}: full key too short`);

        const left = computeFor(page, "left", SPLIT_SIZE);
        const right = computeFor(page, "right", SPLIT_SIZE);
        assertFits(left.geometry, `${page}-left`);
        assertFits(right.geometry, `${page}-right`);
        assertNoOverlap(left.geometry, `${page}-left`);
        assertNoOverlap(right.geometry, `${page}-right`);
        for (const side of [left, right]) {
            assert.ok(Math.min(...side.geometry.keys.map(k => k.width)) >= 44, `${page}: split key too narrow`);
            assert.ok(Math.min(...side.geometry.keys.map(k => k.height)) >= 44, `${page}: split key too short`);
        }

        // Every full key is present once across the two halves, except Space
        // which is split into one half on each side.
        const fullNonSpace = full.geometry.keys.filter(k => k.keyData.shape !== "space").map(k => k.keyData);
        const splitNonSpace = left.geometry.keys.concat(right.geometry.keys)
            .filter(k => k.keyData.shape !== "space").map(k => k.keyData);
        assert.equal(splitNonSpace.length, fullNonSpace.length, `${page}: split key count differs`);
        const signature = key => [key.keytype, key.label, key.keycode || 0, key.page || "", key.text || "", key.labelShift || "", key.shift === true].join("|");
        assert.deepEqual(splitNonSpace.map(signature).sort(), fullNonSpace.map(signature).sort(), `${page}: split keys lost or duplicated`);

        for (const side of [left, right]) {
            const spaces = side.geometry.keys.filter(k => k.keyData.shape === "space");
            assert.equal(spaces.length, 1, `${page}: ${side === left ? "left" : "right"} needs one space half`);
            assert.equal(spaces[0].keyData.keycode, 57);
            const fromLetters = side.geometry.keys.some(k => k.keyData.keytype === "page" && k.keyData.page === "letters");
            if (side === left) {
                assert.ok(fromLetters, `${page}: left must be able to return to letters`);
                assert.ok(side.geometry.keys.some(k => k.keyData.keytype === "page" && k.keyData.page === pages.PAGES[(pages.PAGES.indexOf(page) + 1) % pages.PAGES.length]));
            }
        }
    }
});

test("split page rows keep every row within panel bounds at both sides", () => {
    for (const page of pages.PAGES) {
        if (page === "letters")
            continue;
        for (const side of ["left", "right"]) {
            const {geometry, rows} = computeFor(page, side, SPLIT_SIZE);
            assert.equal(geometry.rows.length, rows.length);
            for (let r = 0; r < rows.length; ++r) {
                const keys = geometry.rows[r].keys;
                assert.equal(keys.length, rows[r].length);
                assert.ok(keys.length > 0 && keys.length <= 6, `${page}/${side} row ${r} count ${keys.length}`);
                assert.ok(Math.abs(keys[keys.length - 1].x + keys[keys.length - 1].width - (geometry.width - geometry.gap)) < 1e-6, `${page}/${side} row ${r} must fill half`);
            }
        }
    }
});

test("degenerate and extreme sizes stay finite and inside the panel", () => {
    const rows = pages.rowsFor("numbers", "full");
    for (const size of [
        {width: 0, height: 0},
        {width: 1, height: 1},
        {width: 120, height: 90},
        {width: 1280, height: 400}
    ]) {
        const geometry = grid.compute(rows, "pages", "full", size.width, size.height);
        assert.equal(geometry.width, size.width);
        assert.equal(geometry.height, size.height);
        if (size.width === 0 || size.height === 0) {
            assert.deepEqual(geometry.keys, []);
            continue;
        }
        assert.ok(geometry.keys.length > 0);
        for (const key of geometry.keys) {
            assert.ok(Number.isFinite(key.x) && Number.isFinite(key.y));
            assert.ok(Number.isFinite(key.width) && Number.isFinite(key.height));
            assert.ok(key.width > 0 && key.height > 0);
        }
        if (size.width >= 120)
            assertFits(geometry, `size ${size.width}x${size.height}`);
    }
    assert.deepEqual(grid.compute([], "full", "full", 800, 295).keys, []);
    assert.deepEqual(grid.compute(null, "full", "full", 800, 295).keys, []);
    assert.equal(grid.compute(us.rows, "full", "full", NaN, 295).keys.length, 0);
    assert.equal(grid.compute(us.rows, "full", "full", 800, -1).keys.length, 0);
    assert.equal(grid.compute(rows, "pages", "full", 0, 0).gap, 0);
});

test("no layout ever sends Caps Lock code 58", () => {
    const all = [];
    for (const row of us.rows)
        all.push(...row);
    for (const side of ["left", "right"])
        for (const row of split.rowsFor(side))
            all.push(...row);
    for (const page of pages.PAGES) {
        if (page === "letters")
            continue;
        for (const side of ["full", "left", "right"])
            for (const row of pages.rowsFor(page, side))
                all.push(...row);
    }
    assert.ok(all.some(key => key.keytype === "caps"), "Caps descriptor missing");
    for (const key of all)
        assert.notEqual(key.keycode, 58, `${key.label} uses Caps Lock keycode`);
});
