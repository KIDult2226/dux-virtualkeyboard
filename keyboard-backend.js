.pragma library

// Backend selection for key injection.
//
// Dux Shell 2.0 advertises the "virtualkeyboard" capability: keys go through
// Wayland's zwp_virtual_keyboard_v1 and the compositor forwards them to the
// focused client, no extra daemon needed. ydotool stays as a fallback for
// shells without that capability. When neither exists the keyboard still
// loads (the UI is useful for layout work) but types nothing, and
// StartupCheck.qml says which piece is missing.

var VIRTUAL_KEYBOARD = "virtualkeyboard";
var YDOTOOL = "ydotool";
var NONE = "none";

function hasCapability(capabilities, capability) {
    if (!Array.isArray(capabilities))
        return false;
    return capabilities.indexOf(capability) !== -1;
}

// Capability wins over ydotool: it needs no socket, no daemon, and no
// ydotool binary on PATH.
function selectBackend(capabilities, ydotoolAvailable) {
    if (hasCapability(capabilities, VIRTUAL_KEYBOARD))
        return VIRTUAL_KEYBOARD;
    if (ydotoolAvailable === true)
        return YDOTOOL;
    return NONE;
}

function isAvailable(backend) {
    return backend === VIRTUAL_KEYBOARD || backend === YDOTOOL;
}

function usesVirtualKeyboard(backend) {
    return backend === VIRTUAL_KEYBOARD;
}

function requiresYdotool(backend) {
    return backend === YDOTOOL;
}

// xkb modifier mask bit for Shift_L. The optional `modifiers` field on
// virtualKeyboard.key is only sent for requests that use it; typing itself
// sends an explicit, queued Shift press/tap/release chord so a virtual
// Caps/one-shot Shift never stays held in the compositor.
var SHIFT_MASK = 1;

// Kept here so the QML side never builds a request by hand: it is the one
// place that decides when "tap" (a key that cannot be held) is used instead
// of a press/release pair.
function keyRequest(keycode, action, modifiers) {
    var request = {
        "keycode": keycode,
        "action": action || "tap"
    };
    if (typeof modifiers === "number" && modifiers > 0)
        request["modifiers"] = modifiers;
    return request;
}

// Dux dispatches requests concurrently, even on one socket. Wait for the
// previous key to complete; otherwise a release can run *before* its press.
// One FIFO per keyboard, never shared via this .pragma library.
function orderedSender(send) {
    const pending = [];
    let active = null;

    function pump() {
        if (active !== null || pending.length === 0)
            return;
        const entry = pending[0];
        active = entry;
        send(entry.request, connected => finish(entry, connected));
    }

    function finish(entry, connected) {
        if (active !== entry)
            return;
        active = null;
        if (connected === false) {
            // Never replay keystrokes in another session after a disconnect.
            pending.length = 0;
            return;
        }
        const index = pending.indexOf(entry);
        if (index !== -1)
            pending.splice(index, 1);
        pump();
    }

    function deliver(request) {
        pending.push({ request: request });
        pump();
    }

    // Drop requests that have not been handed to the shell yet. An in-flight
    // request stays first so a following releaseAll still lands after it.
    deliver.dropPending = function () {
        if (active !== null) {
            pending.length = 0;
            pending.push(active);
        } else {
            pending.length = 0;
        }
    };
    return deliver;
}

// Ordered commit queue shared by every Key delegate. A key reserves an entry
// on touch-down and resolves it on release. Deferred keys (letters, symbols,
// pages) have no start hook, so they block later keys until the finger lifts
// or the gesture is cancelled. Holdable keys (Backspace, Space, Enter, ...)
// start when they reach the head of the queue.
function createInputQueue() {
    const entries = [];
    let flushing = false;

    function flush() {
        if (flushing)
            return;
        flushing = true;
        try {
            let index = 0;
            while (index < entries.length) {
                const entry = entries[index];
                if (entry.state === "held") {
                    if (entry.started) {
                        // A holdable key already sent its press; later commits
                        // may run while it is still down (multi-touch rollover).
                        index++;
                        continue;
                    }
                    if (entry.start) {
                        entry.started = true;
                        entry.start();
                        index++;
                        continue;
                    }
                    // A deferred key still choosing its character.
                    break;
                }
                entries.splice(index, 1);
                const action = entry.action;
                entry.action = null;
                entry.state = "done";
                if (action)
                    action();
            }
        } finally {
            flushing = false;
        }
    }

    return {
        begin: function (start, stop) {
            const entry = {
                state: "held",
                started: false,
                start: start || null,
                stop: stop || null,
                action: null
            };
            entries.push(entry);
            flush();
            return entry;
        },
        resolve: function (entry, action) {
            if (!entry || entry.state === "done")
                return;
            entry.action = action || null;
            entry.state = "ready";
            flush();
        },
        cancel: function (entry) {
            if (!entry || entry.state === "done")
                return;
            const index = entries.indexOf(entry);
            if (index === -1)
                return;
            entries.splice(index, 1);
            entry.state = "done";
            entry.action = null;
            if (entry.started && entry.stop)
                entry.stop();
            flush();
        },
        cancelAll: function () {
            const pending = entries.slice();
            entries.length = 0;
            for (let i = 0; i < pending.length; ++i) {
                const entry = pending[i];
                entry.state = "done";
                entry.action = null;
                if (entry.started && entry.stop)
                    entry.stop();
            }
        },
        size: function () {
            return entries.length;
        }
    };
}

// Long-press threshold in milliseconds (section 2: 350 ms default, tunable
// 200-500 ms; fast typists can lower it, accidental holds can raise it).
var LONG_PRESS_DEFAULT_MS = 350;
var LONG_PRESS_MIN_MS = 200;
var LONG_PRESS_MAX_MS = 500;

function clampLongPressMs(milliseconds) {
    var value = Number(milliseconds);
    if (!isFinite(value))
        return LONG_PRESS_DEFAULT_MS;
    return Math.round(Math.min(LONG_PRESS_MAX_MS, Math.max(LONG_PRESS_MIN_MS, value)));
}

function describe(backend) {
    if (backend === VIRTUAL_KEYBOARD)
        return "Wayland virtual keyboard";
    if (backend === YDOTOOL)
        return "ydotool";
    return "none";
}
