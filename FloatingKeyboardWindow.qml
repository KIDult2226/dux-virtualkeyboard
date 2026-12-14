import QtQuick
import QtQuick.Window
import Quickshell
import Quickshell.Wayland
import qs.Common
import qs.Services
import "drag-geometry.js" as DragGeometry

// A layer surface rather than a FloatingWindow: an xdg toplevel takes keyboard
// focus when it appears, and then the virtual-keyboard keys this surface
// injects are delivered back to itself instead of the focused app. Layer
// surfaces can opt out of keyboard focus while still receiving pointer input.
PanelWindow {
    id: root

    required property var backend
    property bool keyboardVisible: false
    // Where the card goes, on the edge both keyboard windows share: x from
    // the window's left edge, y is the distance from its *bottom* edge to the
    // card's top. This window's bottom edge is the Dock's top edge, the same
    // edge the docked card is measured from, so the handoff stays put when the
    // work area is reconfigured (the docked reservation going away).
    property point seedPoint: Qt.point(-1, -1)
    property point homePoint: Qt.point(-1, -1)
    // Card top-left while the user drags it. Top-down, inside this surface.
    property point draggedPoint: Qt.point(-1, -1)

    signal keyboardClosed
    signal hideStarted(bool manual)
    // The settled card, in the shared frame above. Only a settled position is
    // reported, never a provisional layer size.
    signal positionSettled(real left, real topFromBottom)
    // Pin clicked while floating: hand back to the daemon to close this
    // window and reopen the docked PanelWindow variant.
    signal unpinRequested

    readonly property bool reduceMotion: !!root.backend && root.backend.reduceMotion
    readonly property int showMs: root.reduceMotion ? 0 : 180
    readonly property int hideMs: root.reduceMotion ? 0 : 160
    property real revealProgress: 0
    property bool closing: false
    property bool revealPending: false
    // Same one-frame wait as the docked exit: the parked card has to be in its
    // layer before the first exit frame.
    property bool hidePending: false
    readonly property bool revealRunning: reveal.running || root.revealPending || root.hidePending
    // While a finger holds the grip a card-sized halo accepts input, so the
    // pointer can leave the card without the motion stream being cut off.
    property bool dragging: false

    readonly property int maxLeft: Math.max(0, root.width - card.width)
    readonly property int maxTop: Math.max(0, root.height - card.height)
    // Seed and remembered home are bottom-referenced; a drag is top-down.
    // A negative y is "nothing remembered": the seed default is (0, -1).
    readonly property bool seeded: root.seedPoint.y >= 0
    readonly property bool homed: root.homePoint.y >= 0
    readonly property real cardLeft: root.draggedPoint.x >= 0 ? root.draggedPoint.x
                                     : root.seeded ? root.seedPoint.x
                                     : root.homed ? root.homePoint.x
                                     : Math.round((root.width - card.width) / 2)
    readonly property real cardTop: root.draggedPoint.x >= 0 ? root.draggedPoint.y
                                    : root.seeded ? root.height - root.seedPoint.y
                                    : root.homed ? root.height - root.homePoint.y
                                    : root.height - card.height - 80

    function reportSettled() {
        if (root.keyboardVisible && card.width > 0 && card.height > 0 && root.height > 0)
            root.positionSettled(card.x, root.height - card.y);
    }

    function beginDrag() {
        snap.stop();
        root.dragging = true;
    }

    function endDrag() {
        root.dragging = false;
        root.finishDrag();
    }

    function moveBy(dx, dy) {
        const next = DragGeometry.clampPosition(card.x + dx, card.y + dy, card.width, card.height, root.width, root.height);
        root.draggedPoint = Qt.point(next.x, next.y);
    }

    function finishDrag() {
        const target = DragGeometry.snapToEdges(card.x, card.y, card.width, card.height, root.width, root.height, 24);
        const point = Qt.point(target.x, target.y);
        if (root.reduceMotion || (target.x === card.x && target.y === card.y)) {
            root.draggedPoint = point;
            root.reportSettled();
            return;
        }
        snap.from = Qt.point(card.x, card.y);
        snap.to = point;
        snap.start();
    }

    // Animate only the short glide after release, never the finger's motion
    // or the compositor's initial work-area configure.
    PropertyAnimation {
        id: snap

        target: root
        property: "draggedPoint"
        duration: 110
        easing.type: Easing.OutCubic
        onFinished: root.reportSettled()
    }

    function startReveal() {
        root.revealPending = false;
        reveal.stop();
        reveal.from = root.revealProgress;
        reveal.to = 1;
        reveal.duration = root.showMs;
        reveal.start();
    }

    function maybeStartReveal() {
        if (root.revealPending)
            root.startReveal();
    }

    function show() {
        const target = CompositorService.getFocusedScreen() ?? Quickshell.screens[0];
        if (target)
            root.screen = target;
        if (root.keyboardVisible && !root.closing && root.revealProgress >= 1)
            return;
        const freshOpen = !root.keyboardVisible;
        if (freshOpen)
            root.draggedPoint = Qt.point(-1, -1);
        root.closing = false;
        root.keyboardVisible = true;
        // A dragged card is already visible. Replaying the entrance here
        // makes it blink out and regrow under the released finger.
        root.hidePending = false;
        hideFallback.stop();
        if (root.showMs === 0 || (freshOpen && root.seeded)) {
            reveal.stop();
            root.revealPending = false;
            root.revealProgress = 1;
        } else if (!freshOpen || root.revealProgress > 0) {
            root.startReveal();
        } else {
            // Invisible, but already inside the surface: the first frame then
            // renders the card into the layer the fade animates.
            root.revealProgress = 0.01;
            root.revealPending = true;
            revealFallback.restart();
        }
    }

    function hide(manual) {
        if (!root.keyboardVisible || root.closing)
            return;
        snap.stop();
        root.reportSettled();
        root.hideStarted(manual !== false);
        root.revealPending = false;
        revealFallback.stop();
        root.closing = true;
        // Reduced motion has no exit animation; do not hold the floating card
        // for the layer warm-up frame.
        if (root.hideMs === 0) {
            root.hidePending = false;
            reveal.stop();
            root.revealProgress = 0;
            root.closing = false;
            root.keyboardVisible = false;
            root.keyboardClosed();
            return;
        }
        root.hidePending = true;
        hideFallback.restart();
    }

    function startHide() {
        if (!root.hidePending)
            return;
        root.hidePending = false;
        reveal.stop();
        reveal.from = root.revealProgress;
        reveal.to = 0;
        reveal.duration = root.hideMs;
        reveal.start();
    }

    Connections {
        target: root.contentItem ? root.contentItem.Window.window : null
        enabled: target !== null
        ignoreUnknownSignals: true

        function onAfterAnimating() {
            root.maybeStartReveal();
            root.startHide();
        }
        function onAfterRendering() {
            root.maybeStartReveal();
            root.startHide();
        }
    }

    Timer {
        id: revealFallback

        interval: 16
        repeat: false
        onTriggered: root.maybeStartReveal()
    }

    Timer {
        id: hideFallback

        interval: 16
        repeat: false
        onTriggered: root.startHide()
    }

    NumberAnimation {
        id: reveal

        target: root
        property: "revealProgress"
        easing.type: Easing.InOutQuad

        onFinished: {
            if (!root.closing)
                return;
            root.closing = false;
            root.keyboardVisible = false;
            root.keyboardClosed();
        }
    }

    visible: keyboardVisible
    color: "transparent"
    // Keep the grab in one coordinate space, even when the pointer outruns
    // the card. Pass-through is preserved: only the card is input-active
    // unless a drag is actually in progress.
    anchors {
        top: true
        left: true
        right: true
        bottom: true
    }
    Region {
        id: cardMask

        item: card
    }
    Region {
        id: dragMask

        x: card.x - 64
        y: card.y - 64
        width: card.width + 128
        height: card.height + 128
    }
    mask: root.dragging ? dragMask : cardMask
    implicitWidth: card.width
    implicitHeight: card.height
    exclusiveZone: 0

    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    WlrLayershell.namespace: "dms:plugins:virtualKeyboard:floating"

    // Same expression as the docked window, so detaching keeps the card's
    // width instead of re-clamping it to a second rule.
    readonly property real availableWidth: root.screen ? Math.max(0, root.screen.width - Theme.spacingL * 2) : 0

    KeyboardCard {
        id: card

        x: Math.max(0, Math.min(root.maxLeft, Math.round(root.cardLeft)))
        y: Math.max(0, Math.min(root.maxTop, Math.round(root.cardTop)))
        opacity: root.revealProgress
        scale: 0.96 + 0.04 * root.revealProgress
        transformOrigin: Item.Center
        backend: root.backend
        pinned: true
        targetWindow: root
        cached: root.revealRunning
        interactive: !root.revealRunning
        availableWidth: root.availableWidth
        onPinClicked: root.unpinRequested()
        onHideClicked: root.hide()
    }
}
