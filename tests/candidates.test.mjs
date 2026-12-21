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
    "hasNextPage",
    "visibleBounds",
    "visibleCandidates",
    "sliceSelectionIndex",
    "sliceHighlightIndex"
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

test("side strips split one candidate page without duplicates", () => {
    const page = ["你", "尼", "呢", "泥", "拟"];
    assert.deepEqual(candidates.visibleBounds(5, "left"), { offset: 0, count: 2 });
    assert.deepEqual(candidates.visibleBounds(5, "right"), { offset: 2, count: 3 });
    assert.deepEqual(candidates.visibleBounds(5, "full"), { offset: 0, count: 5 });
    assert.deepEqual(candidates.visibleBounds(5, "bogus"), { offset: 0, count: 5 });
    assert.deepEqual(candidates.visibleBounds(0, "left"), { offset: 0, count: 0 });
    assert.deepEqual(candidates.visibleBounds(-3, "right"), { offset: 0, count: 0 });

    const left = candidates.visibleCandidates(page, "left");
    const right = candidates.visibleCandidates(page, "right");
    assert.deepEqual(left, ["你", "尼"]);
    assert.deepEqual(right, ["呢", "泥", "拟"]);
    assert.deepEqual(left.concat(right), page);
    assert.deepEqual(candidates.visibleCandidates(page, "full"), page);
    assert.deepEqual(candidates.visibleCandidates([], "left"), []);
    assert.deepEqual(candidates.visibleCandidates(null, "right"), []);

    // A page with one candidate leaves the right strip to show it.
    assert.deepEqual(candidates.visibleCandidates(["only"], "left"), []);
    assert.deepEqual(candidates.visibleCandidates(["only"], "right"), ["only"]);
});

test("side taps keep global selection indexes across pages", () => {
    // Second page of 5-candidate pages: page start 10, cursor 13.
    const pageStart = 10;
    const count = 5;
    assert.equal(candidates.sliceSelectionIndex(0, "left", count, pageStart), 10);
    assert.equal(candidates.sliceSelectionIndex(1, "left", count, pageStart), 11);
    // Right strip starts at page index 2, so its first tap is candidate 12.
    assert.equal(candidates.sliceSelectionIndex(0, "right", count, pageStart), 12);
    assert.equal(candidates.sliceSelectionIndex(2, "right", count, pageStart), 14);
    assert.equal(candidates.sliceSelectionIndex(3, "full", count, pageStart), 13);

    assert.equal(candidates.sliceHighlightIndex(13, "left", count, pageStart), 3);
    assert.equal(candidates.sliceHighlightIndex(13, "left", count, pageStart) >= candidates.visibleBounds(count, "left").count, true);
    assert.equal(candidates.sliceHighlightIndex(13, "right", count, pageStart), 1);
    assert.equal(candidates.sliceHighlightIndex(10, "left", count, pageStart), 0);
    assert.equal(candidates.sliceHighlightIndex(11, "right", count, pageStart), -1);
    assert.equal(candidates.sliceHighlightIndex(13, "full", count, pageStart), 3);

    // Round trip on the right strip: highlight index selects the same global index.
    const rightHighlight = candidates.sliceHighlightIndex(14, "right", count, pageStart);
    assert.equal(candidates.sliceSelectionIndex(rightHighlight, "right", count, pageStart), 14);
});
