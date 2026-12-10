import QtQuick
import qs.Common
import qs.Services
import "keyboard-backend.js" as Backend

// The plugin loads when *either* backend exists: the shell's virtualkeyboard
// capability (no ydotool involved at all) or a ydotool binary on PATH. Only
// when neither is present is this a real error.
QtObject {
    function check(done) {
        const capabilities = DMSService.capabilities || [];
        if (Backend.hasCapability(capabilities, Backend.VIRTUAL_KEYBOARD)) {
            done(null);
            return;
        }
        Proc.runCommand("virtualKeyboard.depCheck", ["sh", "-c", "command -v ydotool"], (stdout, exitCode) => {
            if (exitCode === 0) {
                done(null);
                return;
            }
            done({
                "title": "No keyboard backend",
                "details": "virtualKeyboard types by injecting key events, and this shell offers neither backend:\n\n- This Dux Shell build does not advertise the \"virtualkeyboard\" capability (Wayland zwp_virtual_keyboard_v1), and\n- ydotool is not on your PATH.\n\nUpdate Dux Shell to a build with the virtualkeyboard capability, or install ydotool and make sure its ydotoold service is enabled and running, then re-enable this plugin."
            });
        });
    }
}
