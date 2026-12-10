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
// virtualKeyboard.key is only sent for keys that actually need it.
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

function describe(backend) {
    if (backend === VIRTUAL_KEYBOARD)
        return "Wayland virtual keyboard";
    if (backend === YDOTOOL)
        return "ydotool";
    return "none";
}
