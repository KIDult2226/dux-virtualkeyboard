import test from "node:test";
import assert from "node:assert/strict";
import { loadQmlJs, labels } from "./qmljs.mjs";

const pages = loadQmlJs("keyboard-pages.js", [
    "PAGES",
    "PAGE_LABELS",
    "nextPage",
    "normalizePage",
    "pageLabel",
    "switchLabel",
    "rowsFor",
    "pageRows"
]);

const NON_LETTER_PAGES = ["numbers", "symbols", "cjk", "math", "emoji"];

function collectKeys(rows) {
    return rows.reduce((all, row) => all.concat(row), []);
}

function signature(key) {
    return JSON.stringify([
        key.keytype,
        key.label,
        key.keycode || 0,
        key.page || "",
        key.text || "",
        key.labelShift || "",
        key.shift === true
    ]);
}

test("page cycle reaches every page and comes back to letters", () => {
    assert.deepEqual(pages.PAGES, ["letters", "numbers", "symbols", "cjk", "math", "emoji"]);
    assert.equal(pages.nextPage("letters"), "numbers");
    assert.equal(pages.nextPage("numbers"), "symbols");
    assert.equal(pages.nextPage("symbols"), "cjk");
    assert.equal(pages.nextPage("cjk"), "math");
    assert.equal(pages.nextPage("math"), "emoji");
    assert.equal(pages.nextPage("emoji"), "letters");
});

test("unknown page names fall back to letters", () => {
    assert.equal(pages.normalizePage("handwriting"), "letters");
    assert.equal(pages.normalizePage(undefined), "letters");
    assert.equal(pages.normalizePage("emoji"), "emoji");
    assert.equal(pages.nextPage("handwriting"), "numbers");
});

test("page switch keys advertise the page they open", () => {
    assert.equal(pages.switchLabel("letters"), "?123");
    assert.equal(pages.switchLabel("numbers"), "#+=");
    assert.equal(pages.switchLabel("symbols"), "，。");
    assert.equal(pages.switchLabel("cjk"), "∑");
    assert.equal(pages.switchLabel("math"), "😊");
    assert.equal(pages.switchLabel("emoji"), "ABC");
    assert.equal(pages.pageLabel("letters"), "ABC");
    assert.equal(pages.pageLabel("cjk"), "，。");
});

test("full pages are independent of the letters layout", () => {
    for (const page of NON_LETTER_PAGES) {
        const full = pages.pageRows(page, "full");
        assert.deepEqual(labels(full), labels(pages.rowsFor(page)));
        assert.deepEqual(labels(pages.rowsFor(page, "full")), labels(full));
        assert.deepEqual(labels(pages.pageRows(page, "split")), []);
        assert.deepEqual(labels(pages.pageRows(page, "split", "full")), []);
    }
    assert.deepEqual(labels(pages.pageRows("numbers", "full"))[0], ["1", "2", "3", "4", "5", "6", "7", "8", "9", "0"]);
    assert.deepEqual(labels(pages.pageRows("symbols", "full"))[0], ["1", "2", "3", "4", "5", "6", "7", "8", "9", "0"]);
    assert.equal(pages.rowsFor("symbols")[0][1].labelShift, "@");
});

test("letters page is owned by the layout mode, not by the page table", () => {
    assert.deepEqual(pages.rowsFor("letters"), []);
    assert.deepEqual(pages.rowsFor("letters", "left"), []);
    assert.deepEqual(pages.rowsFor("letters", "right"), []);
    assert.deepEqual(pages.pageRows("letters", "full"), []);
    assert.deepEqual(pages.pageRows("letters", "split", "left"), []);
    assert.deepEqual(pages.pageRows("numbers", "tablet"), []);
});

test("split pages divide every row between sides with no key lost or reordered", () => {
    for (const page of NON_LETTER_PAGES) {
        const full = pages.pageRows(page, "full");
        const left = pages.pageRows(page, "split", "left");
        const right = pages.pageRows(page, "split", "right");
        assert.equal(left.length, full.length, `${page}: left row count`);
        assert.equal(right.length, full.length, `${page}: right row count`);

        for (let r = 0; r < full.length - 1; ++r) {
            assert.deepEqual(
                left[r].concat(right[r]).map(key => key.label),
                full[r].map(key => key.label),
                `${page} row ${r} split order`
            );
            assert.deepEqual(
                left[r].map(signature).concat(right[r].map(signature)),
                full[r].map(signature),
                `${page} row ${r} split descriptors`
            );
            assert.ok(left[r].length > 0 && right[r].length > 0, `${page} row ${r} missing a side`);
        }

        // Bottom row: page keys + comma on the left, space half on both
        // sides, period/backspace/enter on the right.
        const fullBottom = full[full.length - 1];
        const leftBottom = left[left.length - 1];
        const rightBottom = right[right.length - 1];
        assert.deepEqual(leftBottom.map(signature), [
            fullBottom[0], fullBottom[1], fullBottom[2]
        ].map(signature).concat([leftBottom[3]].map(signature)));
        assert.deepEqual(rightBottom.slice(1).map(signature), [
            fullBottom[4], fullBottom[5], fullBottom[6]
        ].map(signature));
        assert.equal(leftBottom[3].shape, "space");
        assert.equal(leftBottom[3].keycode, 57);
        assert.equal(leftBottom[3].spaceHalf, "left");
        assert.equal(rightBottom[0].shape, "space");
        assert.equal(rightBottom[0].keycode, 57);
        assert.equal(rightBottom[0].spaceHalf, "right");
        assert.equal(leftBottom.length + rightBottom.length, fullBottom.length + 1, "one extra space half");
    }
});

test("every split page stays usable and escapable from either half", () => {
    for (const page of NON_LETTER_PAGES) {
        for (const side of ["left", "right"]) {
            const rows = pages.pageRows(page, "split", side);
            assert.ok(rows.length > 0, `${page} page missing in ${side} half`);
            const keys = collectKeys(rows);
            assert.ok(keys.some(key => key.shape === "space" && key.keycode === 57), `${page}/${side} lost Space`);
        }
        const combined = collectKeys(pages.pageRows(page, "split", "left").concat(pages.pageRows(page, "split", "right")));
        assert.ok(combined.some(key => key.keytype === "page" && key.page === "letters"), `${page} split has no way back to letters`);
        assert.ok(combined.some(key => key.keytype === "page" && key.page === pages.nextPage(page)), `${page} split cannot reach the next page`);
        assert.ok(combined.some(key => key.label === "Backspace"), `${page} split lost Backspace`);
        assert.ok(combined.some(key => key.label === "Enter"), `${page} split lost Enter`);
        const back = combined.find(key => key.keytype === "page" && key.page === "letters");
        assert.equal(back.label, "ABC");
        const next = combined.find(key => key.keytype === "page" && key.page === pages.nextPage(page));
        assert.ok(next, `${page} split lost next-page key`);
    }
});

test("every key is either a real keycode, a text key, or a page target", () => {
    for (const page of NON_LETTER_PAGES) {
        const variants = [
            pages.rowsFor(page),
            pages.rowsFor(page, "full"),
            pages.rowsFor(page, "left"),
            pages.rowsFor(page, "right")
        ];
        for (const variant of variants) {
            for (const key of collectKeys(variant)) {
                if (key.keytype === "page") {
                    assert.ok(pages.PAGES.includes(key.page), `page key target ${key.page} is not a page`);
                    continue;
                }
                if (key.keytype === "text") {
                    assert.ok(typeof key.text === "string" && key.text.length > 0, `text key ${key.label} has no text`);
                    continue;
                }
                assert.ok(Number.isInteger(key.keycode) && key.keycode > 0 && key.keycode < 256, `bad keycode on ${key.label}`);
                assert.notEqual(key.keycode, 58);
            }
        }
    }
});

test("numeric page keys carry usable keycodes and labels", () => {
    for (const key of collectKeys(pages.rowsFor("numbers"))) {
        if (key.keytype === "page")
            continue;
        assert.ok(Number.isInteger(key.keycode) && key.keycode > 0 && key.keycode < 256, `bad keycode on ${key.label}`);
    }
});

test("symbol page keeps the shifted glyph on every key", () => {
    for (const key of collectKeys(pages.rowsFor("symbols"))) {
        if (key.keytype === "page")
            continue;
        assert.ok(Number.isInteger(key.keycode) && key.keycode > 0, `bad keycode on ${key.label}`);
        assert.ok(typeof key.label === "string" && (key.label.length > 0 || key.shape === "space"), "symbol key without a label");
    }
});

test("CJK page sends fullwidth punctuation through real keystrokes", () => {
    const keys = collectKeys(pages.rowsFor("cjk"));
    const labelsInPage = keys.map(key => key.label);
    for (const glyph of ["，", "。", "？", "！", "、", "；", "：", "“", "”", "（", "）", "《", "》"])
        assert.ok(labelsInPage.includes(glyph), `CJK page is missing ${glyph}`);
    const bang = keys.find(key => key.label === "！");
    assert.equal(bang.shift, true);
    assert.equal(bang.keycode, 2);
    const comma = keys.find(key => key.label === "，");
    assert.equal(comma.shift, undefined);
    assert.equal(comma.keycode, 51);
});

test("math page mixes keymap keys with unicode text keys", () => {
    const keys = collectKeys(pages.rowsFor("math"));
    assert.ok(keys.some(key => key.keytype === "normal" && key.label === "-"));
    assert.ok(keys.some(key => key.keytype === "normal" && key.label === "/"));
    for (const glyph of ["±", "≠", "≤", "≥", "∞", "√", "π", "∑", "∫", "≈", "°", "µ"]) {
        const key = keys.find(item => item.label === glyph);
        assert.ok(key, `math page is missing ${glyph}`);
        assert.equal(key.keytype, "text");
        assert.equal(key.text, glyph);
    }
});

test("emoji page is a grid of text keys", () => {
    const rows = pages.rowsFor("emoji");
    assert.equal(rows.length, 4);
    for (const row of rows.slice(0, 3)) {
        assert.equal(row.length, 8);
        for (const key of row) {
            assert.equal(key.keytype, "text");
            assert.equal(key.text, key.label);
            assert.ok(key.label.length > 0);
        }
    }
    const all = rows.slice(0, 3).flat().map(key => key.label);
    for (const glyph of ["😀", "👍", "❤️", "🔥", "🎉"])
        assert.ok(all.includes(glyph), `emoji page is missing ${glyph}`);
});
