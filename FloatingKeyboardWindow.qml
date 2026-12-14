import QtQuick
import QtQuick.Window
import Quickshell
import Quickshell.Wayland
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
    // Global logical point the card was detached from (or -1,-1).
    property point seedPoint: Qt.point(-1, -1)
    // Last card top-left from a previous open; used when this is a normal
    // floating open rather than a fresh detach.
    property point restorePoint: Qt.point(-1, -1)

    signal keyboardClosed
    signal hideStarted(bool manual)
    // Card top-left in global logical coordinates, after a snap, a seed, a
    // restore or a rotation clamp. The daemon remembers it for the next open.
    signal positionSettled(real x, real y)
    signal seedConsumed()
    // Pin clicked while floating: hand back to the daemon to close this
    // window and reopen the docked PanelWindow variant.
    signal unpinRequested

    readonly property bool reduceMotion: !!root.backend && root.backend.reduceMotion
    readonly property int showMs: root.reduceMotion ? 0 : 150
    readonly property int hideMs: root.reduceMotion ? 0 : 110
    property real revealProgress: 0
    property bool closing: false
    property bool revealPending: false
    // While a finger holds the grip a card-sized halo accepts input, so the
    // pointer can leave the card without the motion stream being cut off.
    property bool dragging: false

    readonly property int maxLeft: Math.max(0, width - card.width)
    readonly property int maxTop: Math.max(0, height - card.height)
    readonly property int initialLeft: Math.round(maxLeft / 2)
    readonly property int initialTop: Math.max(0, maxTop - 80)
    property real offsetX: 0
    property real offsetY: 0
    property bool seedPending: false
    property bool restorePending: false

    readonly property real screenX: root.screen && root.screen.x !== undefined ? root.screen.x : 0
    readonly property real screenY: root.screen && root.screen.y !== undefined ? root.screen.y : 0

    function reportSettled() {
        if (root.dragging || !root.keyboardVisible || card.width <= 0 || root.seedPending || root.restorePending)
            return;
        root.positionSettled(root.screenX + card.x, root.screenY + card.y);
    }

    function beginDrag() {
        root.dragging = true;
    }

    function endDrag() {
        root.dragging = false;
        root.finishDrag();
    }

    function moveBy(dx, dy) {
        const next = DragGeometry.clampPosition(card.x + dx, card.y + dy, card.width, card.height, root.width, root.height);
        root.offsetX = next.x - root.initialLeft;
        root.offsetY = next.y - root.initialTop;
    }

    function finishDrag() {
        const snapped = DragGeometry.snapToEdges(card.x, card.y, card.width, card.height, root.width, root.height, 24);
        root.offsetX = snapped.x - root.initialLeft;
        root.offsetY = snapped.y - root.initialTop;
        root.reportSettled();
    }

    // Rotation, split/full and the number row all change the usable area.
    function reclamp() {
        const next = DragGeometry.clampPosition(card.x, card.y, card.width, card.height, root.width, root.height);
        root.offsetX = next.x - root.initialLeft;
        root.offsetY = next.y - root.initialTop;
        root.reportSettled();
    }

    function applySeedIfReady() {
        if (!root.seedPending || card.width <= 0 || root.seedPoint.x < 0 || root.seedPoint.y < 0)
            return;
        root.seedPending = false;
        // The seed is in global logical coordinates; the card lives in the
        // panel's screen-local space.
        const screenX = root.screen && root.screen.x !== undefined ? root.screen.x : 0;
        const screenY = root.screen && root.screen.y !== undefined ? root.screen.y : 0;
        const seeded = DragGeometry.seededPosition(root.seedPoint.x - screenX, root.seedPoint.y - screenY,
                                                   card.width, card.height, root.width, root.height, 22);
        root.offsetX = seeded.x - root.initialLeft;
        root.offsetY = seeded.y - root.initialTop;
        root.seedConsumed();
        root.reportSettled();
    }

    function applyRestoreIfReady() {
        if (!root.restorePending || card.width <= 0 || root.restorePoint.x < 0 || root.restorePoint.y < 0)
            return;
        root.restorePending = false;
        const restored = DragGeometry.clampPosition(root.restorePoint.x - root.screenX, root.restorePoint.y - root.screenY,
                                                    card.width, card.height, root.width, root.height);
        root.offsetX = restored.x - root.initialLeft;
        root.offsetY = restored.y - root.initialTop;
        root.reportSettled();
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
        if (freshOpen) {
            // Mark pending before becoming visible so an early width change
            // cannot report a default position and overwrite the memory.
            if (root.seedPoint.x >= 0 && root.seedPoint.y >= 0)
                root.seedPending = true;
            else if (root.restorePoint.x >= 0 && root.restorePoint.y >= 0)
                root.restorePending = true;
        }
        root.closing = false;
        root.keyboardVisible = true;
        if (root.showMs === 0) {
            reveal.stop();
            root.revealPending = false;
            root.revealProgress = 1;
        } else if (!freshOpen || root.revealProgress > 0) {
            root.startReveal();
        } else {
            root.revealPending = true;
            revealFallback.restart();
        }
        if (freshOpen) {
            root.applySeedIfReady();
            root.applyRestoreIfReady();
        }
    }

    function hide(manual) {
        if (!root.keyboardVisible || root.closing)
            return;
        root.hideStarted(manual !== false);
        root.revealPending = false;
        revealFallback.stop();
        root.closing = true;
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
        }
        function onAfterRendering() {
            root.maybeStartReveal();
        }
    }

    Timer {
        id: revealFallback

        interval: 40
        repeat: false
        onTriggered: root.maybeStartReveal()
    }

    NumberAnimation {
        id: reveal

        target: root
        property: "revealProgress"
        easing.type: Easing.OutCubic

        onFinished: {
            if (!root.closing)
                return;
            root.closing = false;
            root.keyboardVisible = false;
            root.keyboardClosed();
        }
    }

    onMaxLeftChanged: root.reclamp()
    onMaxTopChanged: root.reclamp()
    onWidthChanged: {
        root.reclamp();
        root.applySeedIfReady();
        root.applyRestoreIfReady();
    }
    onHeightChanged: {
        root.reclamp();
        root.applySeedIfReady();
        root.applyRestoreIfReady();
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

    // Split and numeric layouts stretch to most of the screen; the full
    // QWERTY table ignores this and keeps its natural width.
    readonly property real availableWidth: root.screen ? Math.min(root.screen.width * 0.9, 1400) : 0

    KeyboardCard {
        id: card

        x: Math.max(0, Math.min(root.maxLeft, root.initialLeft + root.offsetX))
        y: Math.max(0, Math.min(root.maxTop, root.initialTop + root.offsetY))
        opacity: root.revealProgress
        scale: 0.96 + 0.04 * root.revealProgress
        transformOrigin: Item.Center
        backend: root.backend
        pinned: true
        targetWindow: root
        availableWidth: root.availableWidth
        onPinClicked: root.unpinRequested()
        onHideClicked: root.hide()
    }
}
