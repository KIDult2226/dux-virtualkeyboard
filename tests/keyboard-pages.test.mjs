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

function collectKeys(rows) {
    return rows.reduce((all, row) => all.concat(row), []);
}

test("page cycle reaches numbers, symbols, and comes back", () => {
    assert.deepEqual(pages.PAGES, ["letters", "numbers", "symbols"]);
    assert.equal(pages.nextPage("letters"), "numbers");
    assert.equal(pages.nextPage("numbers"), "symbols");
    assert.equal(pages.nextPage("symbols"), "letters");
});

test("unknown page names fall back to letters", () => {
    assert.equal(pages.normalizePage("emoji"), "letters");
    assert.equal(pages.normalizePage(undefined), "letters");
    assert.equal(pages.nextPage("emoji"), "numbers");
});

test("page switch keys advertise the page they open", () => {
    assert.equal(pages.switchLabel("letters"), "?123");
    assert.equal(pages.switchLabel("numbers"), "#+=");
    assert.equal(pages.switchLabel("symbols"), "ABC");
    assert.equal(pages.pageLabel("letters"), "ABC");
});

test("the numeric page exists and is reachable from both layout modes", () => {
    const full = pages.pageRows("numbers", "full");
    const split = pages.pageRows("numbers", "split");
    assert.ok(full.length > 0);
    assert.equal(full.length, split.length, "numeric page must not depend on the letters layout");
    assert.deepEqual(labels(full), labels(split));
    assert.deepEqual(labels(full)[0], ["1", "2", "3", "4", "5", "6", "7", "8", "9", "0"]);
});

test("the symbol page exists and is reachable from both layout modes", () => {
    for (const mode of ["full", "split"])
        assert.ok(pages.pageRows("symbols", mode).length > 0, `symbols page missing in ${mode} mode`);
    assert.deepEqual(labels(pages.pageRows("symbols", "full"))[0], ["1", "2", "3", "4", "5", "6", "7", "8", "9", "0"]);
    assert.equal(pages.rowsFor("symbols")[0][1].labelShift, "@");
});

test("letters page is owned by the layout mode, not by the page table", () => {
    assert.deepEqual(pages.rowsFor("letters"), []);
    assert.deepEqual(pages.pageRows("letters", "full"), []);
    assert.deepEqual(pages.pageRows("letters", "split"), []);
    assert.deepEqual(pages.pageRows("numbers", "tablet"), []);
});

test("every numeric/symbol page can return to letters", () => {
    for (const page of ["numbers", "symbols"]) {
        const rows = pages.rowsFor(page);
        const keys = collectKeys(rows);
        const back = keys.find(key => key.keytype === "page" && key.page === "letters");
        assert.ok(back, `${page} page has no way back to letters`);
        assert.equal(back.label, "ABC");
        assert.ok(keys.some(key => key.keytype === "page" && key.page === pages.nextPage(page)), `${page} page cannot reach the next page`);
    }
});

test("numeric page keys carry usable keycodes and labels", () => {
    const keys = collectKeys(pages.rowsFor("numbers"));
    for (const key of keys) {
        if (key.keytype === "page") {
            assert.ok(pages.PAGES.includes(key.page), `page key target ${key.page} is not a page`);
            continue;
        }
        assert.ok(Number.isInteger(key.keycode) && key.keycode > 0 && key.keycode < 256, `bad keycode on ${key.label}`);
    }
    const labelsInPage = keys.map(key => key.label);
    assert.ok(labelsInPage.includes("Backspace"));
    assert.ok(labelsInPage.includes("Enter"));
});

test("every symbol key has a keycode and the shifted glyph is documented", () => {
    for (const key of collectKeys(pages.rowsFor("symbols"))) {
        if (key.keytype === "page")
            continue;
        assert.ok(Number.isInteger(key.keycode) && key.keycode > 0, `bad keycode on ${key.label}`);
        assert.ok(typeof key.label === "string" && (key.label.length > 0 || key.shape === "space"), "symbol key without a label");
    }
});
