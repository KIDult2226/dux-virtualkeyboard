import test from "node:test";
import assert from "node:assert/strict";
import { loadQmlJs } from "./qmljs.mjs";

const view = loadQmlJs("clipboard-view.js", [
    "DEFAULT_PAGE_LIMIT",
    "MAX_REFRESH_LIMIT",
    "PREVIEW_LIMIT",
    "LONG_TEXT_THRESHOLD",
    "buildSearchParams",
    "refreshLimit",
    "hasMoreEntries",
    "cleanPreview",
    "sanitizeEntry",
    "parseSearchResult",
    "mergeEntries",
    "removeEntry",
    "indexOfId",
    "splitColumns",
    "displayList",
    "kindLabel",
    "previewText",
    "metaText"
]);

test("search requests stay local and never touch global search", () => {
    const params = view.buildSearchParams(20, 12);
    assert.deepEqual(params, {
        query: "",
        type: "",
        pinned: false,
        offset: 20,
        limit: 12
    });
    assert.equal(view.buildSearchParams(-5, 0).offset, 0);
    assert.equal(view.buildSearchParams("x", "bad").limit, view.DEFAULT_PAGE_LIMIT);
    assert.equal(view.buildSearchParams(0, 5000).limit, view.MAX_REFRESH_LIMIT);
    assert.equal(view.buildSearchParams(undefined, undefined).limit, view.DEFAULT_PAGE_LIMIT);
});

test("quiet refresh keeps the paged window inside the cap", () => {
    assert.equal(view.refreshLimit(0), view.DEFAULT_PAGE_LIMIT);
    assert.equal(view.refreshLimit(3), view.DEFAULT_PAGE_LIMIT);
    assert.equal(view.refreshLimit(24), 24);
    assert.equal(view.refreshLimit(9999), view.MAX_REFRESH_LIMIT);
    assert.equal(view.refreshLimit("x"), view.DEFAULT_PAGE_LIMIT);
});

test("hasMoreEntries only reports a real next page", () => {
    assert.equal(view.hasMoreEntries(12, 20), true);
    assert.equal(view.hasMoreEntries(20, 20), false);
    assert.equal(view.hasMoreEntries(0, 20), true);
    assert.equal(view.hasMoreEntries(0, 0), false);
    assert.equal(view.hasMoreEntries(-1, 5), false);
});

test("previews collapse whitespace, drop control characters and stay limited", () => {
    assert.equal(view.cleanPreview("  a\n\tb\u0000c  "), "a b c");
    assert.equal(view.cleanPreview("line1\u2028line2"), "line1 line2");
    assert.equal(view.cleanPreview(null), "");
    assert.equal(view.cleanPreview(undefined), "");
    const long = "x".repeat(view.PREVIEW_LIMIT + 40);
    assert.equal(view.cleanPreview(long).length, view.PREVIEW_LIMIT);
    // Do not leave half of a surrogate pair at the cut.
    const emoji = "😀";
    const almost = "a".repeat(view.PREVIEW_LIMIT - 1) + emoji;
    const cleaned = view.cleanPreview(almost);
    assert.equal(cleaned.length, view.PREVIEW_LIMIT - 1);
    assert.equal(cleaned, "a".repeat(view.PREVIEW_LIMIT - 1));
});

test("entries are reduced to a limited preview and no full payload", () => {
    const text = view.sanitizeEntry({ id: 7, preview: " hello ", mimeType: "text/plain", text: "full private payload", size: 5, pinned: true });
    assert.deepEqual(text, { id: 7, preview: "hello", kind: "text", pinned: true });
    assert.equal("text" in text, false);

    const long = view.sanitizeEntry({ id: 8, preview: "long", size: view.LONG_TEXT_THRESHOLD + 1 });
    assert.equal(long.kind, "long_text");

    const image = view.sanitizeEntry({ id: 9, preview: "", isImage: true });
    assert.equal(image.kind, "image");
    assert.equal(image.pinned, false);

    assert.equal(view.sanitizeEntry(null), null);
    assert.equal(view.sanitizeEntry({}), null);
    assert.equal(view.sanitizeEntry({ id: Number.NaN }), null);
    assert.equal(view.sanitizeEntry({ id: "   " }), null);
    assert.deepEqual(view.sanitizeEntry({ id: "abc", preview: "ok" }), { id: "abc", preview: "ok", kind: "text", pinned: false });
});

test("search results are parsed, deduped by id and total is clamped", () => {
    const parsed = view.parseSearchResult({
        entries: [
            { id: 1, preview: " first " },
            { id: 2, preview: "<b>not html</b>", size: 400 },
            { id: 1, preview: "duplicate" },
            { id: null, preview: "bad" }
        ],
        total: 1
    });
    assert.deepEqual(parsed.entries, [
        { id: 1, preview: "first", kind: "text", pinned: false },
        { id: 2, preview: "<b>not html</b>", kind: "long_text", pinned: false }
    ]);
    assert.equal(parsed.total, 2);

    const empty = view.parseSearchResult(null);
    assert.deepEqual(empty, { entries: [], total: 0 });

    const missingTotal = view.parseSearchResult({ entries: [{ id: 3, preview: "x" }] });
    assert.equal(missingTotal.total, 1);
});

test("merging load-more pages keeps order without duplicate ids", () => {
    const page1 = [{ id: 1 }, { id: 2 }];
    const page2 = [{ id: 2 }, { id: 3 }, { id: 1 }, null];
    assert.deepEqual(view.mergeEntries(page1, page2).map(e => e.id), [1, 2, 3]);
    assert.deepEqual(view.mergeEntries(null, page1).map(e => e.id), [1, 2]);
});

test("removing an entry only drops that id", () => {
    const list = [{ id: 1 }, { id: "2" }, { id: 3 }];
    assert.deepEqual(view.removeEntry(list, 2).map(e => e.id), [1, 3]);
    assert.deepEqual(view.removeEntry(list, 99).map(e => e.id), [1, "2", 3]);
    assert.deepEqual(view.removeEntry(null, 1), []);
    assert.equal(view.indexOfId(list, 3), 2);
    assert.equal(view.indexOfId(list, 9), -1);
    assert.equal(view.indexOfId(list, null), -1);
});

test("split columns preserve list order and never duplicate entries", () => {
    const entries = [1, 2, 3, 4, 5].map(id => ({ id, preview: String(id), kind: "text", pinned: false }));
    const full = view.splitColumns(entries, false);
    assert.deepEqual(full.left.map(e => e.id), [1, 2, 3, 4, 5]);
    assert.deepEqual(full.right, []);

    const split = view.splitColumns(entries, true);
    assert.deepEqual(split.left.map(e => e.id), [1, 2, 3]);
    assert.deepEqual(split.right.map(e => e.id), [4, 5]);
    assert.deepEqual(split.left.concat(split.right).map(e => e.id), entries.map(e => e.id));

    const even = view.splitColumns(entries.slice(0, 4), true);
    assert.deepEqual(even.left.map(e => e.id), [1, 2]);
    assert.deepEqual(even.right.map(e => e.id), [3, 4]);

    assert.deepEqual(view.splitColumns([], true), { left: [], right: [] });
});

test("display list appends one load-more marker only when asked", () => {
    const entries = [{ id: 1 }];
    assert.equal(view.displayList(entries, false).length, 1);
    const withFooter = view.displayList(entries, true);
    assert.equal(withFooter.length, 2);
    assert.equal(withFooter[0].id, 1);
    assert.equal(withFooter[1].__loadMore, true);
    assert.equal(view.displayList(entries, true)[0], entries[0]);
});

test("preview and meta labels never invent content", () => {
    assert.equal(view.kindLabel("image"), "图片");
    assert.equal(view.kindLabel("long_text"), "长文本");
    assert.equal(view.kindLabel("text"), "文本");
    assert.equal(view.previewText({ preview: "abc", kind: "text" }), "abc");
    assert.equal(view.previewText({ preview: "", kind: "image" }), "图片预览");
    assert.equal(view.previewText({ preview: "", kind: "text" }), "（无预览）");
    assert.equal(view.metaText({ kind: "text", pinned: false }), "文本");
    assert.equal(view.metaText({ kind: "long_text", pinned: true }), "长文本 · 已固定");
    assert.equal(view.previewText(null), "");
    assert.equal(view.metaText(null), "");
});
