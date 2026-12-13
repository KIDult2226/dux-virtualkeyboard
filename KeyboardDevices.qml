import QtQuick
import Quickshell
import Quickshell.Io
import "keyboard-devices.js" as Devices

// Tracks whether a real keyboard is attached right now.
//
// Initial state comes from /proc/bus/input/devices. Hotplug comes from
// `udevadm monitor --udev --subsystem-match=input`, a blocking stream: no
// polling, no timer walking /dev/input. Rescans are debounced so a keyboard
// that enumerates several interfaces costs one read.
Item {
    id: root
    visible: false

    property bool probed: false
    property int keyboardCount: 0
    property var keyboardNames: []
    readonly property bool hasPhysicalKeyboard: keyboardCount > 0
    property bool monitorAvailable: true
    property bool stopping: false

    signal changed()

    function rescan() {
        if (root.stopping)
            return;
        if (!scan.running)
            scan.running = true;
    }

    Component.onCompleted: root.rescan()

    Component.onDestruction: {
        root.stopping = true;
        debounce.stop();
        restartTimer.stop();
        scan.running = false;
        monitor.running = false;
    }

    Process {
        id: scan

        command: ["cat", "/proc/bus/input/devices"]
        running: false

        stdout: StdioCollector {
            onStreamFinished: {
                const info = Devices.scanDevices(text);
                const firstProbe = !root.probed;
                const previous = root.keyboardCount;
                root.probed = true;
                root.keyboardCount = info.count;
                root.keyboardNames = info.keyboards;
                // The first probe always reports, even for "no keyboards":
                // a pending automatic show request needs that answer.
                if (firstProbe || previous !== info.count)
                    root.changed();
            }
        }
    }

    // One udev event usually produces a burst (add + bind + change); wait for
    // the burst to settle, then read the authoritative device list once.
    Timer {
        id: debounce

        interval: 120
        repeat: false
        onTriggered: root.rescan()
    }

    Process {
        id: monitor

        running: true
        command: ["udevadm", "monitor", "--udev", "--subsystem-match=input"]

        stdout: SplitParser {
            splitMarker: "\n"
            onRead: data => debounce.restart()
        }

        onExited: function (exitCode) {
            if (root.stopping)
                return;
            // 126/127: not executable / not found. There is no point retrying.
            if (exitCode === 126 || exitCode === 127) {
                root.monitorAvailable = false;
                return;
            }
            if (restartTimer.restartCount < 3) {
                restartTimer.restartCount++;
                restartTimer.restart();
            }
        }
    }

    Timer {
        id: restartTimer

        property int restartCount: 0

        interval: 3000
        repeat: false
        onTriggered: {
            if (!root.stopping)
                monitor.running = true;
        }
    }
}
