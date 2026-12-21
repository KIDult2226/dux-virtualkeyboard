.pragma library

// niri -9 trusted text-input-v3 caret geometry stream (see
// niri9-text-input-stream-contract.txt). Pure framing/state helpers so the
// QML socket client and offscreen tests use exactly the same rules.
var NAMESPACE = "dms:plugins:virtualKeyboard";
var MAX_RETRIES = 6;
var RETRY_BASE_MS = 100;
var RETRY_MAX_MS = 1000;

function createState() {
    return { phase: "idle", retries: 0 };
}

function resetState() {
    return createState();
}

function beginLink() {
    // A fresh socket / fresh subscription attempt resets the retry budget.
    return { phase: "awaitingReply", retries: 0 };
}

function beginResubscribe(state) {
    // Reply error on a still-open connection: keep the bounded retry count.
    return {
        phase: "awaitingReply",
        retries: state && state.phase === "awaitingReply" ? (state.retries || 0) : 0
    };
}

function retryDelay(attempt) {
    const n = Math.max(0, Math.floor(Number(attempt) || 0));
    return Math.min(RETRY_BASE_MS * Math.pow(2, Math.min(n, 10)), RETRY_MAX_MS);
}

function subscribeRequest(namespace) {
    return { SubscribeTextInputGeometry: { namespace: namespace || NAMESPACE } };
}

function parseReply(text) {
    if (typeof text !== "string" || text.length === 0)
        return null;
    let value;
    try {
        value = JSON.parse(text);
    } catch (error) {
        return null;
    }
    if (!value || typeof value !== "object" || Array.isArray(value))
        return null;
    if (Object.prototype.hasOwnProperty.call(value, "Ok"))
        return value.Ok === "Handled" ? { kind: "ok" } : { kind: "other" };
    if (Object.prototype.hasOwnProperty.call(value, "Err") && typeof value.Err === "string")
        return { kind: "error", message: value.Err };
    return null;
}

function int(value) {
    return typeof value === "number" && isFinite(value) && Math.floor(value) === value;
}

function parseEvent(text) {
    if (typeof text !== "string" || text.length === 0)
        return null;
    let value;
    try {
        value = JSON.parse(text);
    } catch (error) {
        return null;
    }
    return parseEventValue(value);
}

function parseEventValue(value) {
    if (!value || typeof value !== "object" || Array.isArray(value))
        return null;
    const keys = Object.keys(value);
    if (keys.length !== 1)
        return null;
    if (Object.prototype.hasOwnProperty.call(value, "TextInputGeometry")) {
        const g = value.TextInputGeometry;
        if (!g || typeof g !== "object" || Array.isArray(g))
            return null;
        const gkeys = Object.keys(g);
        if (gkeys.length !== 2 || !Object.prototype.hasOwnProperty.call(g, "window_id") ||
                !Object.prototype.hasOwnProperty.call(g, "rect"))
            return null;
        if (g.window_id === null || g.rect === null) {
            // Clear/unknown is emitted as both fields null; mixed null is
            // malformed and must be ignored rather than guessed.
            if (g.window_id === null && g.rect === null)
                return { kind: "clear" };
            return null;
        }
        if (!int(g.window_id) || g.window_id <= 0 || !Array.isArray(g.rect) || g.rect.length !== 4 ||
                !g.rect.every(int))
            return null;
        return {
            kind: "geometry",
            windowId: g.window_id,
            rect: { x: g.rect[0], y: g.rect[1], w: g.rect[2], h: g.rect[3] }
        };
    }
    if (Object.prototype.hasOwnProperty.call(value, "TextInputTap")) {
        const t = value.TextInputTap;
        if (!t || typeof t !== "object" || Array.isArray(t))
            return null;
        const tkeys = Object.keys(t);
        if (tkeys.length !== 2 || !Object.prototype.hasOwnProperty.call(t, "window_id") ||
                !Object.prototype.hasOwnProperty.call(t, "point"))
            return null;
        if (!int(t.window_id) || t.window_id <= 0 || !Array.isArray(t.point) || t.point.length !== 2 ||
                !t.point.every(int))
            return null;
        return {
            kind: "tap",
            windowId: t.window_id,
            point: { x: t.point[0], y: t.point[1] }
        };
    }
    return null;
}

// Input for EditorBounds. A confirmed tap has no rect; protect only a bounded
// 1x1 logical-pixel point at the tapped content-local coordinate (no guessed
// field height, no horizontal expansion into another column). A consistent
// complete helper field or a niri caret is chosen in EditorBounds.
function tapField(point) {
    if (!point || !int(point.x) || !int(point.y))
        return null;
    return { x: point.x, y: point.y, w: 1, h: 1 };
}

// Matches focus-rect.py's large-editor threshold and 2px intersection margin:
// a large editor/document control must not displace its caret, and a helper
// field that clearly conflicts with the current niri caret/tap is stale.
var LARGE_FIELD_MIN_HEIGHT = 160;
var LARGE_FIELD_WINDOW_RATIO = 0.25;
var FIELD_MATCH_MARGIN = 2;

function rectsIntersectWithMargin(a, b, margin) {
    if (!a || !b || !int(a.x) || !int(a.y) || !int(a.w) || !int(a.h) ||
            !int(b.x) || !int(b.y) || !int(b.w) || !int(b.h))
        return false;
    if (!(a.w >= 0 && a.h > 0 && b.w >= 0 && b.h > 0))
        return false;
    const m = margin === undefined ? FIELD_MATCH_MARGIN : margin;
    return a.x < b.x + b.w + m && a.x + a.w > b.x - m &&
           a.y < b.y + b.h + m && a.y + a.h > b.y - m;
}

function isLargeField(field, windowHeight) {
    if (!field || !int(field.h) || field.h <= 0)
        return false;
    const h = Number(windowHeight);
    const threshold = Math.max(
        LARGE_FIELD_MIN_HEIGHT,
        isFinite(h) && h > 0 ? Math.floor(h * LARGE_FIELD_WINDOW_RATIO) : 0
    );
    return field.h >= threshold;
}

// A helper field is usable as the avoidance target when it is valid and either
// there is no competing niri geometry, or it is a small/same-target field that
// intersects the current niri caret/tap. A clearly conflicting or large-editor
// helper report falls back to the niri caret rather than moving by a stale box.
function helperFieldUsable(field, geometry, kind, windowHeight) {
    if (!field || !int(field.x) || !int(field.y) || !int(field.w) || !int(field.h) ||
            field.w < 0 || field.h <= 0)
        return false;
    if (!geometry)
        return true;
    if (isLargeField(field, windowHeight))
        return false;
    return rectsIntersectWithMargin(geometry, field, FIELD_MATCH_MARGIN);
}

function sanitizeRect(rect, windowSize) {
    if (!rect || !windowSize || !Array.isArray(windowSize) || windowSize.length !== 2)
        return null;
    const maxW = windowSize[0];
    const maxH = windowSize[1];
    if (!int(maxW) || !int(maxH) || maxW <= 0 || maxH <= 0)
        return null;
    if (!int(rect.x) || !int(rect.y) || !int(rect.w) || !int(rect.h))
        return null;
    if (rect.w < 0 || rect.h <= 0 || rect.x < 0 || rect.y < 0)
        return null;
    if (rect.x + rect.w > maxW || rect.y + rect.h > maxH)
        return null;
    return { x: rect.x, y: rect.y, w: rect.w, h: rect.h };
}

// Process one newline-delimited line from the dedicated geometry socket.
// Returns the next state, an optional action and an optional normalized
// event. The first event after Ok is the authoritative initial snapshot: an
// initial clear is normal, not a close/error and not a reconnect trigger.
function processLine(state, line) {
    const current = state && typeof state === "object" ? state : createState();
    if (current.phase === "awaitingReply") {
        const reply = parseReply(line);
        if (!reply)
            return { state: current, action: "none" };
        if (reply.kind === "ok")
            return { state: { phase: "initial", retries: 0 }, action: "none" };
        if (reply.kind === "error") {
            const attempts = (current.retries || 0) + 1;
            if (attempts > MAX_RETRIES)
                return { state: { phase: "exhausted", retries: attempts }, action: "exhausted" };
            const delayMs = retryDelay(attempts - 1);
            return {
                state: { phase: "awaitingReply", retries: attempts },
                action: "retry",
                delayMs: delayMs
            };
        }
        return { state: current, action: "none" };
    }
    if (current.phase === "initial") {
        const event = parseEvent(line);
        if (!event)
            return { state: current, action: "none" };
        // The initial event is authoritative even when it is clear.
        return { state: { phase: "live", retries: 0 }, action: "emit", event: event };
    }
    if (current.phase === "live") {
        const event = parseEvent(line);
        if (!event)
            return { state: current, action: "none" };
        if (event.kind === "clear") {
            // A clear after the initial snapshot may also be a compositor
            // revocation (trust/layer unmap). Reconnect for a fresh snapshot
            // instead of keeping a dead stream. A normal lock/focus clear is
            // harmless to reconnect (protocol allows reconnect across lock).
            return {
                state: { phase: "reconnecting", retries: 0 },
                action: "reconnect",
                event: event
            };
        }
        return { state: current, action: "emit", event: event };
    }
    return { state: current, action: "none" };
}

// Reassert after NiriService trust registration changes. If the previous
// stream was exhausted or is waiting to retry, permit a fresh bounded attempt.
function reassert(state) {
    const current = state && typeof state === "object" ? state : createState();
    if (current.phase === "exhausted" || current.phase === "reconnecting")
        return { state: { phase: "awaitingReply", retries: 0 }, action: "subscribe" };
    if (current.phase === "awaitingReply" && (current.retries || 0) > 0)
        return { state: { phase: "awaitingReply", retries: 0 }, action: "subscribe" };
    return { state: current, action: "none" };
}
