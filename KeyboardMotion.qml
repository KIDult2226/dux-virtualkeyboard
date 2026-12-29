import QtQuick
import QtQuick.Window
import "keyboard-spring.js" as Spring

// The first frame builds the layer. Start the spring when that frame has
// actually been submitted, not in afterAnimating (before rendering). A long
// layout or texture upload must not consume the rest of the transition.
QtObject {
    id: root

    required property Item surface
    property int duration: 180
    property real phase: 0
    property real goal: 0
    property real velocity: 0
    property double lastFrame: 0
    property bool running: false
    readonly property real progress: Math.max(0, Math.min(1, phase))
    signal finished()

    function moveTo(end: real, immediate: bool) {
        if (root.goal !== end) {
            root.goal = end;
            if ((end - root.phase) * root.velocity < 0)
                root.velocity = 0;
        }
        if (immediate || (root.phase === end && root.velocity === 0)) {
            root.settle();
            return;
        }
        root.lastFrame = 0;
        root.running = true;
        watchdog.restart();
        root.surface.Window.window?.update();
    }

    function settle() {
        const wasRunning = root.running;
        root.phase = root.goal;
        root.velocity = 0;
        root.lastFrame = 0;
        root.running = false;
        watchdog.stop();
        if (wasRunning)
            root.finished();
    }

    function advance(now: double) {
        if (!root.running)
            return;
        const dt = root.lastFrame ? Math.max(1, Math.min(25, now - root.lastFrame)) : 8;
        root.lastFrame = now;
        const next = Spring.step(root.phase, root.velocity, root.goal, Spring.stiffness, Spring.damping, Spring.mass,
                                 dt / 1000, Spring.positionEpsilon, Spring.velocityEpsilon);
        root.phase = next[0];
        root.velocity = next[1];
        if (next[2]) {
            root.settle();
            return;
        }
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
