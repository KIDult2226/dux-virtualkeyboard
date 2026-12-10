import QtQuick
import qs.Common
import qs.Services
import "haptics.js" as HapticsJs

// Press feedback for a touch keyboard.
//
// Linux exposes no portable haptics API, so this tries, in order:
//   1. a sysfs LED/input device with a `duration`/`level` file (aw86927 and
//      similar tablet motors), discovered once,
//   2. the shell's own haptics IPC, but only when the "haptics" capability
//      says a target really exists,
//   3. nothing at all -- no errors, no log spam, no processes.
QtObject {
    id: root

    property bool enabled: true
    property int strength: 50

    property var target: null
    property bool discovered: false
    property real lastPulseAt: 0

    readonly property bool shellSupported: HapticsJs.supportsShellHaptics(DMSService.capabilities)

    // Only directories that actually carry a writable file: a name that looks
    // like a motor is useless without `duration`/`level`.
    readonly property string discoveryCommand: "for dir in /sys/class/leds/* /sys/class/hwmon/hwmon*; do [ -e \"$dir/duration\" ] || [ -e \"$dir/level\" ] || continue; d=0; l=0; [ -e \"$dir/duration\" ] && d=1; [ -e \"$dir/level\" ] && l=1; printf '%s|%s|%s\\n' \"$dir\" \"$d\" \"$l\"; done"

    function discover() {
        Proc.runCommand("virtualKeyboard.haptics.discover", ["sh", "-c", root.discoveryCommand], (stdout, exitCode) => {
            root.discovered = true;
            root.target = exitCode === 0 ? HapticsJs.findTarget(HapticsJs.parseListing(stdout)) : null;
        }, 0, -1, root);
    }

    function pulse() {
        if (!root.enabled)
            return;
        const now = Date.now();
        // Fast typing must not fork one shell per key.
        if (now - root.lastPulseAt < 25)
            return;
        root.lastPulseAt = now;
        if (!root.target) {
            if (!root.discovered) {
                root.discover();
                return;
            }
            if (root.shellSupported) {
                DMSService.sendRequest("haptics.pulse", {
                    "strength": root.strength
                }, function () {});
            }
            return;
        }
        const command = HapticsJs.pulseCommand(root.target, root.strength);
        if (command === "")
            return;
        Proc.runCommand("virtualKeyboard.haptics.pulse", ["sh", "-c", command], function () {}, 0, -1, root);
    }

    Component.onCompleted: Qt.callLater(root.discover)
}
