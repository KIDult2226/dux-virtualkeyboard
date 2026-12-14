import QtQuick
import QtQuick.Window

// The first frame builds the layer. Start the curve when that frame has
// actually been submitted, not in afterAnimating (before rendering). A long
// layout or texture upload must not consume the rest of the transition.
QtObject {
    id: root

    required property Item surface
    property int duration: 180
    property real phase: 0
    property real goal: 0
    property double lastFrame: 0
    readonly property real progress: phase * phase * (3 - 2 * phase)
    readonly property bool running: watchdog.running
    signal finished()

    function moveTo(end: real, immediate: bool) {
        root.goal = end;
        if (immediate || root.phase === end) {
            root.settle();
            return;
        }
        root.lastFrame = 0;
        watchdog.restart();
        root.surface.Window.window?.update();
    }

    function settle() {
        root.phase = root.goal;
        watchdog.stop();
        root.finished();
    }

    function advance(now: double) {
        if (!root.running)
            return;
        const dt = root.lastFrame ? Math.max(1, Math.min(25, now - root.lastFrame)) : 8;
        root.lastFrame = now;
        const step = dt / root.duration;
        if (Math.abs(root.goal - root.phase) <= step) {
            root.settle();
            return;
        }
        root.phase += root.goal > root.phase ? step : -step;
        root.surface.Window.window?.update();
    }

    readonly property Connections frames: Connections {
        target: root.surface.Window.window
        enabled: root.running
        function onFrameSwapped() {
            root.advance(Date.now());
        }
    }

    // A hidden output stops sending callbacks. Never leave the keyboard
    // reserving space, holding a cached layer or waiting to finish a close.
    readonly property Timer watchdog: Timer {
        interval: 500
        onTriggered: root.settle()
    }
}
