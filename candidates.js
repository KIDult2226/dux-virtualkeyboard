.pragma library

// Candidate paging arithmetic.
//
// Fcitx5Service exposes `candidates` as the *current page* of candidates plus
// `candidateCursor` as a global index into the full candidate list, and
// `vkSelectCandidate(int)` takes a global index. So tapping candidate `i` of
// the visible page has to add back the page's offset, and the cursor has to be
// clamped when the list shrinks under it (candidates arrive asynchronously).

var DEFAULT_PAGE_SIZE = 8;

function pageSizeFor(candidateCount) {
    var count = Number(candidateCount);
    if (!isFinite(count) || count <= 0)
        return 0;
    return Math.floor(count);
}

function clampCursor(cursor, totalCount) {
    var total = Number(totalCount);
    var value = Number(cursor);
    if (!isFinite(total) || total <= 0)
        return 0;
    if (!isFinite(value) || value < 0)
        return 0;
    return Math.min(Math.floor(total) - 1, Math.floor(value));
}

function pageCount(totalCount, pageSize) {
    var size = Number(pageSize);
    var total = Number(totalCount);
    if (!isFinite(size) || size <= 0 || !isFinite(total) || total <= 0)
        return 0;
    return Math.ceil(total / size);
}

function clampPageIndex(pageIndex, totalCount, pageSize) {
    var count = pageCount(totalCount, pageSize);
    if (count <= 0)
        return 0;
    var index = Math.floor(Number(pageIndex));
    if (!isFinite(index))
        index = 0;
    return Math.min(count - 1, Math.max(0, index));
}

// First global index of the page that contains `cursor`.
function pageStart(cursor, pageSize, totalCount) {
    var size = Number(pageSize);
    if (!isFinite(size) || size <= 0)
        return 0;
    var total = Number(totalCount);
    var knownTotal = isFinite(total) && total > 0;
    var safeCursor = knownTotal ? clampCursor(cursor, total) : Math.max(0, Math.floor(Number(cursor)) || 0);
    var index = Math.floor(safeCursor / size);
    if (knownTotal)
        index = clampPageIndex(index, total, size);
    return index * size;
}

function pageStartIndex(cursor, pageSize) {
    return pageStart(cursor, pageSize, 0);
}

// Global index passed to vkSelectCandidate for a tap on visible candidate
// `localIndex`.
function selectionIndex(localIndex, pageStartValue) {
    var local = Math.floor(Number(localIndex));
    if (!isFinite(local) || local < 0)
        local = 0;
    var start = Math.floor(Number(pageStartValue));
    if (!isFinite(start) || start < 0)
        start = 0;
    return start + local;
}

function localIndex(cursor, pageStartValue) {
    var start = Math.floor(Number(pageStartValue));
    if (!isFinite(start) || start < 0)
        start = 0;
    var value = Math.floor(Number(cursor));
    if (!isFinite(value) || value < 0)
        return 0;
    return Math.max(0, value - start);
}

function hasPrevPage(cursor, pageSize) {
    return pageStartIndex(cursor, pageSize) > 0;
}

function hasNextPage(cursor, pageSize, totalCount) {
    var size = Number(pageSize);
    var total = Number(totalCount);
    if (!isFinite(size) || size <= 0 || !isFinite(total) || total <= 0)
        return false;
    return pageStartIndex(cursor, size) + size < total;
}

// Split the current IME page between the two split-keyboard candidate strips.
// Left owns the leading floor(count / 2) items and right owns the rest, so
// reading left then right reproduces the page order exactly once. The full
// strip (and an unknown/invalid side) owns the whole page.
function visibleBounds(candidateCount, side) {
    var count = Math.floor(Number(candidateCount));
    if (!isFinite(count) || count <= 0)
        return { offset: 0, count: 0 };
    if (side === "left")
        return { offset: 0, count: Math.floor(count / 2) };
    if (side === "right") {
        var leading = Math.floor(count / 2);
        return { offset: leading, count: count - leading };
    }
    return { offset: 0, count: count };
}

function visibleCandidates(list, side) {
    var result = [];
    if (!list || typeof list.length !== "number")
        return result;
    var bounds = visibleBounds(list.length, side);
    for (var i = 0; i < bounds.count; i++)
        result.push(list[bounds.offset + i]);
    return result;
}

// Global vkSelectCandidate index for a tap on visible candidate
// `localIndexInSlice` inside a side strip.
function sliceSelectionIndex(localIndexInSlice, side, candidateCount, pageStartValue) {
    var bounds = visibleBounds(candidateCount, side);
    var start = Number(pageStartValue);
    if (!isFinite(start) || start < 0)
        start = 0;
    return selectionIndex(localIndexInSlice, Math.floor(start) + bounds.offset);
}

// Index within a side strip that should be highlighted for `cursor`, or a
// value outside [0, count) when the cursor sits on the other strip.
function sliceHighlightIndex(cursor, side, candidateCount, pageStartValue) {
    var bounds = visibleBounds(candidateCount, side);
    return localIndex(cursor, pageStartValue) - bounds.offset;
}
