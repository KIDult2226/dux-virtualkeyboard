.pragma library

// Clipboard history helpers for the on-keyboard clipboard page.
//
// Dux's clipboard.search returns {entries, total} where each entry carries a
// limited preview. The page keeps only those sanitised previews in memory and
// never asks for or stores the full clipboard text. Text never reaches logs.

var DEFAULT_PAGE_LIMIT = 12;
var MAX_REFRESH_LIMIT = 120;
var PREVIEW_LIMIT = 160;
var LONG_TEXT_THRESHOLD = 200;
var CONTROL_CHARS = /[\u0000-\u001f\u007f-\u009f\u2028\u2029]+/g;
var WHITESPACE = /\s+/g;

function normalizeLimit(limit) {
    var value = Math.floor(Number(limit));
    if (!isFinite(value) || value <= 0)
        return DEFAULT_PAGE_LIMIT;
    return Math.min(MAX_REFRESH_LIMIT, value);
}

function normalizeOffset(offset) {
    var value = Math.floor(Number(offset));
    if (!isFinite(value) || value < 0)
        return 0;
    return value;
}

// Empty query/type and pinned=false: this never reads or writes the shell's
// global clipboard search or type filter.
function buildSearchParams(offset, limit) {
    return {
        "query": "",
        "type": "",
        "pinned": false,
        "offset": normalizeOffset(offset),
        "limit": normalizeLimit(limit)
    };
}

// A quiet refresh keeps the window the user already paged through, capped so
// a long-lived page cannot grow without bound.
function refreshLimit(loadedCount) {
    var loaded = Math.floor(Number(loadedCount));
    if (!isFinite(loaded) || loaded < DEFAULT_PAGE_LIMIT)
        return DEFAULT_PAGE_LIMIT;
    return Math.min(MAX_REFRESH_LIMIT, loaded);
}

function hasMoreEntries(loadedCount, total) {
    var loaded = Math.floor(Number(loadedCount));
    var all = Math.floor(Number(total));
    if (!isFinite(loaded) || loaded < 0 || !isFinite(all) || all <= 0)
        return false;
    return loaded < all;
}

function cleanPreview(raw) {
    if (raw === null || raw === undefined)
        return "";
    var text = String(raw).replace(CONTROL_CHARS, " ").replace(WHITESPACE, " ").trim();
    if (text.length > PREVIEW_LIMIT) {
        text = text.slice(0, PREVIEW_LIMIT);
        var last = text.charCodeAt(text.length - 1);
        if (last >= 0xD800 && last <= 0xDBFF)
            text = text.slice(0, -1);
    }
    return text;
}

function sanitizeId(raw) {
    if (typeof raw === "number")
        return isFinite(raw) ? raw : null;
    if (typeof raw === "string")
        return raw.trim() !== "" ? raw : null;
    return null;
}

function sanitizeEntry(raw) {
    if (!raw || typeof raw !== "object")
        return null;
    var id = sanitizeId(raw.id);
    if (id === null)
        return null;
    var isImage = raw.isImage === true;
    var size = Number(raw.size);
    var kind = isImage ? "image" : (isFinite(size) && size > LONG_TEXT_THRESHOLD ? "long_text" : "text");
    return {
        "id": id,
        "preview": cleanPreview(raw.preview),
        "kind": kind,
        "pinned": raw.pinned === true
    };
}

function parseSearchResult(result) {
    var source = [];
    var total = 0;
    if (Array.isArray(result)) {
        source = result;
        total = source.length;
    } else if (result && typeof result === "object") {
        source = Array.isArray(result.entries) ? result.entries : [];
        total = Number(result.total);
        if (!isFinite(total) || total < 0)
            total = source.length;
    }
    var entries = [];
    var seen = {};
    for (var i = 0; i < source.length; i++) {
        var entry = sanitizeEntry(source[i]);
        if (!entry)
            continue;
        var key = "e:" + String(entry.id);
        if (seen[key])
            continue;
        seen[key] = true;
        entries.push(entry);
    }
    var count = Math.floor(total);
    if (count < entries.length)
        count = entries.length;
    return {
        "entries": entries,
        "total": count
    };
}

function mergeEntries(existing, incoming) {
    var out = [];
    var seen = {};
    function addAll(list) {
        if (!Array.isArray(list))
            return;
        for (var i = 0; i < list.length; i++) {
            var entry = list[i];
            if (!entry || entry.id === undefined || entry.id === null)
                continue;
            var key = "e:" + String(entry.id);
            if (seen[key])
                continue;
            seen[key] = true;
            out.push(entry);
        }
    }
    addAll(existing);
    addAll(incoming);
    return out;
}

function removeEntry(entries, id) {
    var list = Array.isArray(entries) ? entries : [];
    if (id === null || id === undefined)
        return list;
    var key = String(id);
    var out = [];
    for (var i = 0; i < list.length; i++) {
        if (!list[i] || String(list[i].id) !== key)
            out.push(list[i]);
    }
    return out;
}

function indexOfId(entries, id) {
    var list = Array.isArray(entries) ? entries : [];
    if (id === null || id === undefined)
        return -1;
    var key = String(id);
    for (var i = 0; i < list.length; i++) {
        if (list[i] && String(list[i].id) === key)
            return i;
    }
    return -1;
}

// Split mode divides history into two columns read in order: left holds the
// leading slice, right the remainder. Full mode keeps one list.
function splitColumns(entries, split) {
    var list = Array.isArray(entries) ? entries : [];
    if (!split)
        return { "left": list, "right": [] };
    var mid = Math.ceil(list.length / 2);
    return {
        "left": list.slice(0, mid),
        "right": list.slice(mid)
    };
}

function displayList(entries, hasMore) {
    var list = Array.isArray(entries) ? entries : [];
    if (!hasMore)
        return list;
    return list.concat([{ "__loadMore": true }]);
}

function kindLabel(kind) {
    if (kind === "image")
        return "图片";
    if (kind === "long_text")
        return "长文本";
    return "文本";
}

function previewText(entry) {
    if (!entry)
        return "";
    if (entry.preview)
        return entry.preview;
    if (entry.kind === "image")
        return "图片预览";
    return "（无预览）";
}

function metaText(entry) {
    if (!entry)
        return "";
    var label = kindLabel(entry.kind);
    return entry.pinned ? label + " · 已固定" : label;
}
