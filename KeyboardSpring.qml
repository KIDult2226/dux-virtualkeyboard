import QtQuick
import QtQuick.Window
import "keyboard-spring.js" as Spring

// One damped spring axis driven by frame swaps. Used for the keyboard's
// position so drag return and profile changes share the reveal spring.
QtObject {
    id: root

    required property Item surface
    property real value: 0
    property real target: value
    property real velocity: 0
    property real stiffness: Spring.stiffness
    property real damping: Spring.damping
    property real mass: Spring.mass
    property real positionEpsilon: Spring.positionEpsilon
    property real velocityEpsilon: Spring.velocityEpsilon
    property bool running: false
    property double lastFrame: 0
    signal finished()

    function snapTo(v: real) {
        const wasRunning = root.running;
        root.value = v;
        root.target = v;
        root.velocity = 0;
        root.lastFrame = 0;
        root.running = false;
        watchdog.stop();
        if (wasRunning)
            root.finished();
    }

    function settle() {
        const wasRunning = root.running;
        root.value = root.target;
        root.velocity = 0;
        root.lastFrame = 0;
        root.running = false;
        watchdog.stop();
        if (wasRunning)
            root.finished();
    }

    function retarget(v: real, initialVelocity) {
        root.target = v;
        root.velocity = initialVelocity !== undefined && isFinite(initialVelocity) ? initialVelocity : 0;
        if (Math.abs(root.target - root.value) <= root.positionEpsilon && Math.abs(root.velocity) <= root.velocityEpsilon) {
            root.snapTo(root.target);
            return;
        }
        root.lastFrame = 0;
        if (!root.running) {
            root.running = true;
            watchdog.restart();
        } else {
            watchdog.restart();
        }
        root.surface.Window.window?.update();
    }

    function advance(now: double) {
        if (!root.running)
            return;
        const dt = root.lastFrame ? Math.max(1, Math.min(25, now - root.lastFrame)) : 8;
        root.lastFrame = now;
        const next = Spring.step(root.value, root.velocity, root.target, root.stiffness, root.damping, root.mass,
                                 dt / 1000, root.positionEpsilon, root.velocityEpsilon);
        root.value = next[0];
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

    readonly property Timer watchdog: Timer {
        interval: 500
        onTriggered: root.settle()
    }
}
