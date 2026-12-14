import QtQuick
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
    // The daemon swaps the docked and floating layer surfaces.
    signal pinRequested
    // A completed docked-grip throw: the daemon opens the floating card at
    // the finger's release point.
    signal detachRequested(real x, real y)
    // Emitted when a hide starts, before the 110ms exit animation. The daemon
    // marks the manual close on the gate immediately so a retap during the
    // animation can reverse it instead of being swallowed.
    signal hideStarted(bool manual)

    // With the Wayland virtual keyboard the keys are injected into the seat,
    // so this surface must NOT take keyboard focus -- it would swallow the
    // very events it is generating. ydotool keeps the old on-demand focus
    // (Escape closes the keyboard there).
    readonly property bool usesVirtualKeyboard: !!backend && backend.usesVirtualKeyboard

    readonly property bool reduceMotion: !!root.backend && root.backend.reduceMotion
    readonly property int showMs: root.reduceMotion ? 0 : 150
    readonly property int hideMs: root.reduceMotion ? 0 : 110
    property real revealProgress: 0
    property bool closing: false

    // Docked-grip drag: expand the surface only while the finger is actually
    // moving, so the pointer keeps being delivered after it leaves the card.
    property bool detachDragActive: false
    property bool detachExpanded: false
    property bool detachPreview: false
    property point detachStartGlobal: Qt.point(0, 0)
    property point detachCurrentGlobal: Qt.point(0, 0)

    readonly property real screenX: root.screen && root.screen.x !== undefined ? root.screen.x : 0
    readonly property real screenY: root.screen && root.screen.y !== undefined ? root.screen.y : 0
    readonly property real screenH: root.screen ? root.screen.height : 0

    // Before expansion the surface sits at the physical bottom; after
    // expansion it is full-screen, so the same scene point has a different
    // window origin. Everything the drag compares is stored in global logical
    // coordinates.
    function sceneToGlobal(sceneX, sceneY) {
        if (root.detachExpanded)
            return Qt.point(root.screenX + sceneX, root.screenY + sceneY);
        return Qt.point(root.screenX + sceneX, root.screenY + root.screenH - root.height + sceneY);
    }

    function startDetachDrag(sceneX, sceneY) {
        root.detachDragActive = true;
        root.detachExpanded = false;
        root.detachPreview = false;
        root.detachStartGlobal = root.sceneToGlobal(sceneX, sceneY);
        root.detachCurrentGlobal = root.detachStartGlobal;
    }

    function updateDetachDrag(sceneX, sceneY) {
        if (!root.detachDragActive)
            return;
        root.detachCurrentGlobal = root.sceneToGlobal(sceneX, sceneY);
        const plan = DragGeometry.dragPlan(root.detachStartGlobal, root.detachCurrentGlobal, root.detachExpanded, 36);
        if (plan.expand) {
            // Grow to a full-screen overlay only for the rest of this drag;
            // the mask and exclusive zone revert on release.
            root.detachExpanded = true;
            root.detachPreview = true;
            // Keep detachCurrentGlobal, which was converted with the old
            // surface origin. The next event already uses the full-screen
            // content coordinates.
        }
    }

    function finishDetachDrag(sceneX, sceneY) {
        if (!root.detachDragActive)
            return;
        root.detachCurrentGlobal = root.sceneToGlobal(sceneX, sceneY);
        const expanded = root.detachExpanded;
        const plan = DragGeometry.dragPlan(root.detachStartGlobal, root.detachCurrentGlobal, expanded, 36);
        root.detachDragActive = false;
        if (expanded && plan.detach) {
            const point = root.detachCurrentGlobal;
            // Keep the surface expanded and the card hidden until the daemon
            // destroys it; dropping back to the dock first would flash the
            // old card.
            root.detachRequested(point.x, point.y);
            return;
        }
        root.collapseDetachDrag();
    }

    function cancelDetachDrag() {
        root.detachDragActive = false;
        root.collapseDetachDrag();
    }

    function collapseDetachDrag() {
        root.detachExpanded = false;
        root.detachPreview = false;
    }

    function show() {
        const target = CompositorService.getFocusedScreen();
        if (target)
            root.screen = target;
        if (root.keyboardVisible && !root.closing)
            return;
        root.closing = false;
        root.keyboardVisible = true;
        reveal.stop();
        reveal.from = root.revealProgress;
        reveal.to = 1;
        reveal.duration = root.showMs;
        reveal.start();
    }

    function hide(manual) {
        if (!root.keyboardVisible || root.closing)
            return;
        // Mark the close on the gate now. The animation may be reversed by a
        // retap, which then calls show() and cancels the pending keyboardClosed.
        root.hideStarted(manual !== false);
        root.detachDragActive = false;
        root.collapseDetachDrag();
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

    visible: keyboardVisible
    color: "transparent"

    // A bottom-anchored normal keyboard, or a temporary full-screen overlay
    // while a detach drag is in flight.
    anchors.bottom: true
    anchors.left: true
    anchors.right: true
    anchors.top: root.detachExpanded

    // Smithay's LayerMap arranges exclusive surfaces in order inside the
    // remaining zone, so the keyboard is placed above an already-reserved
    // bottom dock. Adding the dock thickness here would reserve it twice; the
    // surface is exactly the card plus its own padding.
    exclusiveZone: root.detachExpanded ? 0 : (root.keyboardVisible ? root.implicitHeight : 0)
    implicitWidth: root.screen ? root.screen.width : 0
    implicitHeight: card.height + Theme.spacingL * 2

    WlrLayershell.namespace: "dms:plugins:virtualKeyboard"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: (root.keyboardVisible && !root.usesVirtualKeyboard) ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None

    // Only the card receives input. The transparent padding must not cover the
    // dock or the app behind it; during a detach drag the whole surface is
    // temporarily needed to keep the pointer stream.
    Region {
        id: cardMask

        item: card
    }
    Region {
        id: fullMask

        x: 0
        y: 0
        width: root.width
        height: root.height
    }
    mask: root.detachExpanded ? fullMask : cardMask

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
        opacity: root.revealProgress * (root.detachPreview ? 0 : 1)

        blurX: card.x
        blurY: card.y
        blurWidth: (root.keyboardVisible && !root.detachPreview) ? card.width : 0
        blurHeight: (root.keyboardVisible && !root.detachPreview) ? card.height : 0
        blurRadius: Theme.cornerRadius
    }

    FocusScope {
        anchors.fill: parent
        focus: root.keyboardVisible && !root.usesVirtualKeyboard

        Keys.onEscapePressed: root.hide()

        KeyboardCard {
            id: card

            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.bottom
            anchors.bottomMargin: Theme.spacingL + Math.round((1 - root.revealProgress) * 24)
            // Once the surface expands for a detach, the card would jump to
            // the physical bottom; hide it and let the preview carry the drag.
            opacity: root.revealProgress * (root.detachPreview ? 0 : 1)
            backend: root.backend
            pinned: false
            availableWidth: Math.max(0, root.width - Theme.spacingL * 2)
            onPinClicked: root.pinRequested()
            onHideClicked: root.hide()
            onDragStarted: (sceneX, sceneY) => root.startDetachDrag(sceneX, sceneY)
            onDragMoved: (sceneX, sceneY) => root.updateDetachDrag(sceneX, sceneY)
            onDragFinished: (sceneX, sceneY) => root.finishDetachDrag(sceneX, sceneY)
            onDragCanceled: root.cancelDetachDrag()
        }
    }

    // The docked card itself stays at the bottom; this preview follows the
    // finger and shows where the detached card will land.
    Rectangle {
        id: preview

        visible: root.detachPreview
        width: Math.min(root.width - Theme.spacingL * 2, 320)
        height: 64
        radius: Theme.cornerRadius
        color: Theme.withAlpha(Theme.primary, 0.28)
        border.width: 2
        border.color: Theme.primary
        x: Math.max(0, Math.min(root.width - width, root.detachCurrentGlobal.x - root.screenX - width / 2))
        y: Math.max(0, Math.min(root.height - height, root.detachCurrentGlobal.y - root.screenY - height - 16))
        z: 100

        StyledText {
            anchors.centerIn: parent
            text: "松开悬浮"
            font.pixelSize: Theme.fontSizeMedium
            color: Theme.primaryText
        }
    }
}
