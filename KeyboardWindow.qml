import QtQuick
import QtQuick.Window
import Quickshell
import Quickshell.Wayland
import qs.Common
import qs.Services
import qs.Widgets
import "drag-geometry.js" as DragGeometry

PanelWindow {
    id: root

    required property var backend
    property bool keyboardVisible: false

    signal keyboardClosed
    signal pinRequested
    // The card was released below the detach threshold: the daemon opens the
    // floating surface at the finger's release point.
    signal detachRequested(real x, real y)
    // Emitted when a hide starts, before the exit animation. The daemon marks
    // the manual close on the gate immediately so a retap during the animation
    // can reverse it.
    signal hideStarted(bool manual)

    readonly property bool usesVirtualKeyboard: !!backend && backend.usesVirtualKeyboard

    readonly property bool reduceMotion: !!root.backend && root.backend.reduceMotion
    readonly property int showMs: root.reduceMotion ? 0 : 150
    readonly property int hideMs: root.reduceMotion ? 0 : 110
    property real revealProgress: 0
    property bool closing: false
    property bool revealPending: false

    // Docked card drag. The card itself follows the finger; there is no
    // preview overlay and no surface/anchor change during the gesture.
    property bool dragging: false
    property point dragLastScene: Qt.point(0, 0)
    property real liftX: 0
    property real liftY: 0
    property bool detachReady: false
    // The exclusive zone is held steady while the card is being resized in
    // the adjust overlay; changing it on every handle event would reflow the
    // whole workspace per frame.
    property real zoneHeight: 0

    readonly property real screenX: root.screen && root.screen.x !== undefined ? root.screen.x : 0
    readonly property real screenY: root.screen && root.screen.y !== undefined ? root.screen.y : 0
    readonly property real screenH: root.screen ? root.screen.height : 0

    // The surface is a full-screen layer in the remaining zone (above the
    // dock, below any top panel). Its global top is derivable from the screen
    // and the dock reservation without guessing about the top panel.
    readonly property real dockInset: {
        if (!root.screen)
            return 0;
        if (typeof SettingsData === "undefined" || !SettingsData.dockReservationForEdge)
            return 0;
        return Math.max(0, SettingsData.dockReservationForEdge(root.screen, "bottom"));
    }
    readonly property real surfaceTopY: root.screenY + root.screenH - root.dockInset - root.height

    function sceneToGlobal(sceneX, sceneY) {
        return Qt.point(root.screenX + sceneX, root.surfaceTopY + sceneY);
    }

    readonly property real cardDockX: Math.max(0, Math.round((root.width - card.width) / 2))
    readonly property real cardDockY: Math.max(0, root.height - card.height - Theme.spacingL)
    // Slides from below the surface (behind the dock) into place and back.
    readonly property real riseOffset: (1 - root.revealProgress) * (card.height + Theme.spacingL * 2)

    function startReveal() {
        root.revealPending = false;
        reveal.stop();
        reveal.from = root.revealProgress;
        reveal.to = 1;
        reveal.duration = root.showMs;
        reveal.start();
    }

    function maybeStartReveal() {
        if (!root.revealPending)
            return;
        root.startReveal();
    }

    function show() {
        const target = CompositorService.getFocusedScreen();
        if (target)
            root.screen = target;
        if (root.keyboardVisible && !root.closing && root.revealProgress >= 1)
            return;
        root.closing = false;
        root.keyboardVisible = true;
        if (card.naturalHeight > 0)
            root.zoneHeight = card.naturalHeight;
        if (root.showMs === 0) {
            reveal.stop();
            root.revealPending = false;
            root.revealProgress = 1;
            return;
        }
        // A normal open waits for the first mapped frame; a reversed hide
        // resumes immediately from its current progress.
        if (root.revealProgress > 0) {
            root.startReveal();
            return;
        }
        root.revealPending = true;
        revealFallback.restart();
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

    // QQuickWindow fires this after the animation step of each frame. It gives
    // the first mapped frame progress 0 instead of starting the animation
    // while the LazyLoader surface is still unexposed. The timer is only a
    // fallback for shells where the signal is not introspectable.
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

    function startDrag(sceneX, sceneY) {
        root.dragging = true;
        root.dragLastScene = Qt.point(sceneX, sceneY);
        root.detachReady = false;
        card.detachReady = false;
    }

    function moveDrag(sceneX, sceneY) {
        if (!root.dragging)
            return;
        const dx = sceneX - root.dragLastScene.x;
        const dy = sceneY - root.dragLastScene.y;
        root.dragLastScene = Qt.point(sceneX, sceneY);
        const next = DragGeometry.clampPosition(root.cardDockX + root.liftX + dx,
                                                root.cardDockY + root.liftY + dy,
                                                card.width, card.height, root.width, root.height);
        root.liftX = next.x - root.cardDockX;
        root.liftY = next.y - root.cardDockY;
        root.detachReady = DragGeometry.detachReached(root.liftX, root.liftY, 36);
        card.detachReady = root.detachReady;
    }

    function finishDrag(sceneX, sceneY) {
        if (!root.dragging)
            return;
        root.moveDrag(sceneX, sceneY);
        root.dragging = false;
        if (root.detachReady) {
            const point = root.sceneToGlobal(sceneX, sceneY);
            root.detachRequested(point.x, point.y);
            return;
        }
        root.detachReady = false;
        card.detachReady = false;
        root.liftX = 0;
        root.liftY = 0;
    }

    function cancelDrag() {
        if (!root.dragging)
            return;
        root.dragging = false;
        root.detachReady = false;
        card.detachReady = false;
        root.liftX = 0;
        root.liftY = 0;
    }

    Behavior on liftX {
        enabled: !root.dragging
        NumberAnimation {
            duration: root.reduceMotion ? 0 : 130
            easing.type: Easing.OutCubic
        }
    }
    Behavior on liftY {
        enabled: !root.dragging
        NumberAnimation {
            duration: root.reduceMotion ? 0 : 130
            easing.type: Easing.OutCubic
        }
    }

    function reclampLift() {
        if (root.dragging)
            return;
        const next = DragGeometry.clampPosition(root.cardDockX + root.liftX,
                                                root.cardDockY + root.liftY,
                                                card.width, card.height, root.width, root.height);
        root.liftX = next.x - root.cardDockX;
        root.liftY = next.y - root.cardDockY;
    }

    onWidthChanged: root.reclampLift()
    onHeightChanged: root.reclampLift()

    Connections {
        target: card

        function onNaturalHeightChanged() {
            if (root.keyboardVisible && !root.dragging && !(root.backend && root.backend.adjustMode))
                root.zoneHeight = card.naturalHeight;
        }
    }

    Connections {
        target: root.backend
        enabled: root.backend !== null
        ignoreUnknownSignals: true

        function onAdjustModeChanged() {
            if (!root.backend.adjustMode && root.keyboardVisible)
                root.zoneHeight = card.naturalHeight;
        }
    }

    visible: keyboardVisible
    color: "transparent"

    // Bottom-anchored only: Smithay's effective exclusive edge is the single
    // bottom edge, so the zone is actually reserved. A surface anchored to
    // both top and bottom has no exclusive edge (implied_exclusive_edge_for_
    // anchor returns None) and would silently stop reserving. The surface is
    // still tall enough to let the card follow the finger above the dock.
    anchors {
        bottom: true
    }
    // Exactly one reservation: the block the card occupies at the bottom of
    // this surface. Smithay places this surface above the dock's own
    // reservation, so the dock must not be added again here.
    exclusiveZone: root.keyboardVisible ? root.zoneHeight : 0
    implicitWidth: root.screen ? root.screen.width : 0
    implicitHeight: root.screen ? root.screen.height : 0

    WlrLayershell.namespace: "dms:plugins:virtualKeyboard"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: (root.keyboardVisible && !root.usesVirtualKeyboard) ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None

    Region {
        id: cardMask

        item: card
    }
    // A small halo around the moving card keeps the pointer stream alive if
    // the mask commit lags behind a fast drag. Never the whole screen.
    Region {
        id: dragMask

        x: card.x - 64
        y: card.y - 64
        width: card.width + 128
        height: card.height + 128
    }
    mask: root.dragging ? dragMask : cardMask

    onKeyboardVisibleChanged: {
        if (!keyboardVisible && backend)
            backend.releaseAllKeys();
    }
    Component.onDestruction: {
        if (backend)
            backend.releaseAllKeys();
    }

    WindowBlur {
        targetWindow: root
        opacity: root.revealProgress

        blurX: card.x
        blurY: card.y
        blurWidth: root.keyboardVisible ? card.width : 0
        blurHeight: root.keyboardVisible ? card.height : 0
        blurRadius: Theme.cornerRadius
    }

    FocusScope {
        anchors.fill: parent
        focus: root.keyboardVisible && !root.usesVirtualKeyboard

        Keys.onEscapePressed: root.hide()

        KeyboardCard {
            id: card

            x: root.cardDockX + root.liftX
            y: root.cardDockY + root.liftY + root.riseOffset
            opacity: root.revealProgress
            backend: root.backend
            pinned: false
            detachReady: root.detachReady
            availableWidth: Math.max(0, root.width - Theme.spacingL * 2)
            onPinClicked: root.pinRequested()
            onHideClicked: root.hide()
            onDragStarted: (sceneX, sceneY) => root.startDrag(sceneX, sceneY)
            onDragMoved: (sceneX, sceneY) => root.moveDrag(sceneX, sceneY)
            onDragFinished: (sceneX, sceneY) => root.finishDrag(sceneX, sceneY)
            onDragCanceled: root.cancelDrag()
        }
    }
}
