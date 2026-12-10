import test from "node:test";
import assert from "node:assert/strict";
import { loadQmlJs } from "./qmljs.mjs";

const candidates = loadQmlJs("candidates.js", [
    "DEFAULT_PAGE_SIZE",
    "pageSizeFor",
    "clampCursor",
    "pageCount",
    "clampPageIndex",
    "pageStart",
    "pageStartIndex",
    "selectionIndex",
    "localIndex",
    "hasPrevPage",
    "hasNextPage"
]);

test("page size mirrors the visible candidate count", () => {
    assert.equal(candidates.pageSizeFor(5), 5);
    assert.equal(candidates.pageSizeFor(0), 0);
    assert.equal(candidates.pageSizeFor(-2), 0);
    assert.equal(candidates.pageSizeFor("x"), 0);
});

test("cursor is clamped into the candidate list", () => {
    assert.equal(candidates.clampCursor(30, 7), 6);
    assert.equal(candidates.clampCursor(-1, 7), 0);
    assert.equal(candidates.clampCursor(3, 0), 0);
    assert.equal(candidates.clampCursor(0, 1), 0);
});

test("page count rounds up and handles empties", () => {
    assert.equal(candidates.pageCount(23, 5), 5);
    assert.equal(candidates.pageCount(20, 5), 4);
    assert.equal(candidates.pageCount(0, 5), 0);
    assert.equal(candidates.pageCount(10, 0), 0);
});

test("page index clamps to the last real page", () => {
    assert.equal(candidates.clampPageIndex(99, 23, 5), 4);
    assert.equal(candidates.clampPageIndex(-2, 23, 5), 0);
    assert.equal(candidates.clampPageIndex(1, 0, 5), 0);
    assert.equal(candidates.clampPageIndex(1, 23, 0), 0);
});

test("page start follows the cursor within the list", () => {
    assert.equal(candidates.pageStart(0, 5, 23), 0);
    assert.equal(candidates.pageStart(4, 5, 23), 0);
    assert.equal(candidates.pageStart(5, 5, 23), 5);
    assert.equal(candidates.pageStart(9, 5, 23), 5);
    assert.equal(candidates.pageStart(22, 5, 23), 20);
});

test("page start is clamped when the cursor outlives the list", () => {
    // The cursor can point past the end for a frame while candidates arrive.
    assert.equal(candidates.pageStart(30, 5, 7), 5);
    assert.equal(candidates.pageStart(-4, 5, 23), 0);
    assert.equal(candidates.pageStart(3, 0, 23), 0);
});

test("page start works without a known total (UI path)", () => {
    assert.equal(candidates.pageStartIndex(9, 5), 5);
    assert.equal(candidates.pageStartIndex(4, 5), 0);
    assert.equal(candidates.pageStartIndex(-3, 5), 0);
    assert.equal(candidates.pageStartIndex(9, 0), 0);
});

test("a tapped candidate maps to its global selection index", () => {
    assert.equal(candidates.selectionIndex(0, 0), 0);
    assert.equal(candidates.selectionIndex(2, 10), 12);
    assert.equal(candidates.selectionIndex(-1, 10), 10);
    assert.equal(candidates.selectionIndex(3, undefined), 3);
    // Round trip: selecting the third visible candidate on the second page
    // must be the candidate the cursor would report.
    const pageStart = candidates.pageStartIndex(candidates.clampCursor(13, 23), 5);
    assert.equal(pageStart, 10);
    assert.equal(candidates.selectionIndex(3, pageStart), 13);
    assert.equal(candidates.localIndex(13, pageStart), 3);
});

test("page arrows reflect real page boundaries", () => {
    assert.equal(candidates.hasPrevPage(0, 5), false);
    assert.equal(candidates.hasPrevPage(5, 5), true);
    assert.equal(candidates.hasNextPage(0, 5, 12), true);
    assert.equal(candidates.hasNextPage(5, 5, 10), false);
    assert.equal(candidates.hasNextPage(5, 5, 11), true);
    assert.equal(candidates.hasNextPage(0, 5, 0), false);
});
