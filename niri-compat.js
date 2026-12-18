.pragma library

// Capabilities and narrow fork IPC requests owned by this plugin. Requests go
// over Dux's persistent NiriService request socket so their lifetime matches
// the Quickshell process that owns the layer surface.
var TRUSTED_INPUT_NAMESPACE = "dms:plugins:virtualKeyboard";

function parseCapabilities(text, exitCode) {
    const result = { lift: false, trustedInput: false, textInputGeometry: false };
    if (exitCode !== 0 || typeof text !== "string")
        return result;
    try {
        const parsed = JSON.parse(text);
        // `niri msg --json capabilities` prints the Capabilities struct
        // directly; accept a wrapped Response too for older/alternate CLIs.
        const caps = parsed && typeof parsed === "object"
            ? (parsed.Capabilities && typeof parsed.Capabilities === "object" ? parsed.Capabilities : parsed)
            : null;
        if (!caps || Array.isArray(caps) || typeof caps !== "object")
            return result;
        result.lift = caps.window_lift === true;
        result.trustedInput = caps.trusted_input_layer === true;
        result.textInputGeometry = caps.text_input_geometry === true;
    } catch (error) {
        return result;
    }
    return result;
}

function liftRequest(id, lift) {
    return { SetWindowLift: { id: id, lift: lift } };
}

function trustedInputRequest(active) {
    return { SetTrustedInputLayer: { namespace: active === true ? TRUSTED_INPUT_NAMESPACE : null } };
}

function subscribeTextInputGeometry(namespace) {
    return { SubscribeTextInputGeometry: { namespace: namespace || TRUSTED_INPUT_NAMESPACE } };
}
