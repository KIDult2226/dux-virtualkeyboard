.pragma library

// Visibility decisions for the on-screen keyboard.
//
// The daemon applies the returned actions; every rule lives here so the same
// code is exercised by the Node tests and by the offscreen QML harness.
//
// Terms:
// - automatic request: Fcitx5's ShowVirtualKeyboard and similar. Gated by the
//   user setting and by a physically attached keyboard.
// - manual: the user pressed the pill, used IPC, or the settings button.
//   Never gated, never closed by a keyboard connection.
// - pending: an automatic request arrived before the first probe answered.
//   It is decided by that answer, and any hide/manual close cancels it.

function createState() {
    return {
        autoEnabled: true,
        probed: false,
        keyboardCount: 0,
        open: false,
        manual: false,
        pending: false
    };
}

function result(action, manual) {
    return {
        action: action || "",
        manual: manual === true
    };
}

function setAutoEnabled(state, enabled) {
    state.autoEnabled = enabled === true;
    if (!state.autoEnabled)
        state.pending = false;
}

function requestAuto(state) {
    if (!state.autoEnabled) {
        state.pending = false;
        return result("");
    }
    if (!state.probed) {
        // Never guess "no keyboard" before the first answer.
        state.pending = true;
        return result("");
    }
    if (state.keyboardCount > 0) {
        state.pending = false;
        return result("");
    }
    state.pending = false;
    if (state.open)
        return result("");
    state.open = true;
    state.manual = false;
    return result("open", false);
}

function requestManualOpen(state) {
    state.pending = false;
    state.open = true;
    state.manual = true;
    return result("open", true);
}

function requestManualClose(state) {
    state.pending = false;
    state.open = false;
    state.manual = false;
    return result("close", false);
}

// Fcitx5 emits a visibility=false for an empty preedit right after activating
// the virtual keyboard. That echo must not close an open keyboard; it only
// cancels an automatic request that has not opened yet.
function hideSignal(state) {
    state.pending = false;
    return result("");
}

// The window closed by itself (its own hide button, a loader swap, ...).
function closed(state) {
    state.pending = false;
    state.open = false;
    state.manual = false;
}

// probed/keyboardCount come from KeyboardDevices. Returns an action when the
// new answer decides a pending request or a connection must close an
// automatically opened keyboard.
function setKeyboardState(state, probed, count) {
    var wasProbed = state.probed;
    var previousCount = state.keyboardCount;
    state.probed = probed === true;
    state.keyboardCount = Math.max(0, Number(count) || 0);
    if (!state.probed)
        return result("");

    if (state.keyboardCount > 0)
        state.pending = false;

    var action = "";
    if (state.keyboardCount > 0 && previousCount === 0 && state.open && !state.manual) {
        // Only an automatically opened keyboard steps aside for a real one.
        state.open = false;
        state.manual = false;
        action = "close";
    }

    if (!wasProbed && state.pending) {
        state.pending = false;
        if (state.autoEnabled && state.keyboardCount === 0 && !state.open) {
            state.open = true;
            state.manual = false;
            return result("open", false);
        }
    }
    return result(action);
}
