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

test("numeric and symbol pages exist and do not depend on the letters layout", () => {
    for (const page of ["numbers", "symbols"]) {
        const full = pages.pageRows(page, "full");
        const split = pages.pageRows(page, "split");
        assert.ok(full.length > 0, `${page} page missing in full mode`);
        assert.equal(full.length, split.length, `${page} page must not depend on the letters layout`);
        assert.deepEqual(labels(full), labels(split));
    }
    assert.deepEqual(labels(pages.pageRows("numbers", "full"))[0], ["1", "2", "3", "4", "5", "6", "7", "8", "9", "0"]);
    assert.deepEqual(labels(pages.pageRows("symbols", "full"))[0], ["1", "2", "3", "4", "5", "6", "7", "8", "9", "0"]);
    assert.equal(pages.rowsFor("symbols")[0][1].labelShift, "@");
});

test("letters page is owned by the layout mode, not by the page table", () => {
    assert.deepEqual(pages.rowsFor("letters"), []);
    assert.deepEqual(pages.pageRows("letters", "full"), []);
    assert.deepEqual(pages.pageRows("letters", "split"), []);
    assert.deepEqual(pages.pageRows("numbers", "tablet"), []);
});

test("every non-letter page can return to letters and step to the next page", () => {
    for (const page of NON_LETTER_PAGES) {
        for (const mode of ["full", "split"]) {
            const rows = pages.pageRows(page, mode);
            assert.ok(rows.length > 0, `${page} page missing in ${mode} mode`);
            const keys = collectKeys(rows);
            const back = keys.find(key => key.keytype === "page" && key.page === "letters");
            assert.ok(back, `${page} page has no way back to letters`);
            assert.equal(back.label, "ABC");
            assert.ok(keys.some(key => key.keytype === "page" && key.page === pages.nextPage(page)), `${page} page cannot reach the next page`);
            assert.ok(keys.some(key => key.label === "Backspace"));
            assert.ok(keys.some(key => key.label === "Enter"));
        }
    }
});

test("every key is either a real keycode, a text key, or a page target", () => {
    for (const page of NON_LETTER_PAGES) {
        for (const key of collectKeys(pages.rowsFor(page))) {
            if (key.keytype === "page") {
                assert.ok(pages.PAGES.includes(key.page), `page key target ${key.page} is not a page`);
                continue;
            }
            if (key.keytype === "text") {
                assert.ok(typeof key.text === "string" && key.text.length > 0, `text key ${key.label} has no text`);
                continue;
            }
            assert.ok(Number.isInteger(key.keycode) && key.keycode > 0 && key.keycode < 256, `bad keycode on ${key.label}`);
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
    // Glyphs a US keymap only produces with Shift must say so; the plain ones
    // must not hold Shift, or the IME would receive the wrong punctuation.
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
