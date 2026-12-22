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
        pending: false,
        // niri text-input-v3 activation, forwarded by Dux as
        // NiriService.textInputActiveChanged (absent on older shells).
        textInputActive: false,
        textInputDismissed: false
    };
}

function result(action, manual) {
    return {
        action: action || "",
        manual: manual === true
    };
}

// Resolve how a newly opened board is positioned. Fixed-at-the-bottom and
// floating are ordinary position profiles and never reserve work area. The
// bottom exclusive area is an explicit opt-in for automatic opens only; a
// manual open with the same setting still uses the pinned position profile
// without reserving anything.
function openMode(manual, pinnedPreference, dedicatedOnAutoShow) {
    const dedicated = manual !== true && dedicatedOnAutoShow === true;
    return {
        dedicated: dedicated,
        floating: manual === true ? pinnedPreference === true : !dedicated
    };
}

// The bottom exclusive area is active only while an explicit dedicated
// session is still active and the board is at the fixed-bottom position.
// Toolbar switches, drags, adjusts and closes clear the dedicated session.
function reserveActive(dedicated, floating) {
    return dedicated === true && floating !== true;
}

// Any explicit position change (toolbar or IPC) leaves the dedicated session
// synchronously, so both regular position modes are zero-reservation.
function choosePosition(floating) {
    return {
        dedicated: false,
        floating: floating === true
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
    // The user closed the keyboard for this text-input activation; repeated
    // activation messages (or fcitx asks) must not pop it back up.
    if (state.textInputActive && state.textInputDismissed) {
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
    if (state.textInputActive)
        state.textInputDismissed = true;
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

// Dux emits this when the same text field is tapped again while it is still
// the active edit (and only for a real touch/primary tap). It is not Fcitx's
// echo: it may lift a manual dismissal for this edit and re-run the normal
// automatic gate.
function retapped(state) {
    if (state.open)
        return result("");
    state.textInputDismissed = false;
    state.pending = false;
    return requestAuto(state);
}

// The window closed by itself (its own hide button, a loader swap, ...).
function closed(state) {
    const wasOpen = state.open;
    state.pending = false;
    state.open = false;
    state.manual = false;
    // A self-close during an active edit is a user dismissal. A gate-driven
    // close (focus loss, keyboard plugged in) already set open=false, so it is
    // not mistaken for one.
    if (wasOpen && state.textInputActive)
        state.textInputDismissed = true;
}

// Called whenever a keyboard actually opens (manual, auto or a dock/float
// swap). An explicit open clears a previous dismissal; a swap must not be
// mistaken for one.
function noteOpened(state) {
    state.open = true;
    state.textInputDismissed = false;
}

// Dux forwards niri's text-input-v3 activation (first focus=true, then
// focus/lock/stream loss=false). Older shells do not emit it at all; Fcitx5's
// own request still works through requestAuto.
function textInputActiveChanged(state, active) {
    const next = active === true;
    if (next === state.textInputActive) {
        // Repeated message for the same edit: after a manual close this is
        // exactly the message that used to resurrect the keyboard.
        return result("");
    }
    state.textInputActive = next;
    if (!next) {
        // Explicit focus loss: cancel a request that has not opened, and close
        // only an automatically opened board. A manual one stays.
        state.pending = false;
        state.textInputDismissed = false;
        if (state.open && !state.manual) {
            state.open = false;
            state.manual = false;
            return result("close", false);
        }
        return result("");
    }
    // A fresh activation: the previous dismissal belongs to the old edit.
    state.textInputDismissed = false;
    return requestAuto(state);
}

// A fresh text-input activation from an IME frontend (for example Fcitx4's
// CurrentIM signal for XWayland/X11 applications like WPS). Unlike a repeated
// Wayland text-input activation, this is a new focus/activate event and may
// clear a manual dismissal for the newly focused field.
function textInputActivated(state) {
    state.textInputActive = true;
    state.textInputDismissed = false;
    return requestAuto(state);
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
