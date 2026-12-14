import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.Common
import qs.Services
import qs.Widgets

PanelWindow {
    id: root

    required property var backend
    property bool keyboardVisible: false

    signal keyboardClosed
    // The daemon swaps the docked and floating layer surfaces.
    signal pinRequested
    // The grip was thrown upwards: hand the card to the floating surface.
    signal detachRequested(real x, real y)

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

    // A persistent DMS dock occupies the bottom strip. Sit above it and
    // include it in the reserved zone once, so the app loses exactly the
    // keyboard plus the dock -- never a double gap. An auto-hidden dock has
    // no reservation and therefore adds nothing.
    readonly property real dockInset: {
        if (!root.keyboardVisible || !root.screen)
            return 0;
        if (typeof SettingsData === "undefined" || !SettingsData.dockReservationForEdge)
            return 0;
        return Math.max(0, SettingsData.dockReservationForEdge(root.screen, "bottom"));
    }

    function globalX(sceneX) {
        return (root.screen && root.screen.x !== undefined ? root.screen.x : 0) + sceneX;
    }

    // The surface is bottom-anchored and full-width: its top is the screen
    // bottom minus its height, which already includes the dock inset.
    function globalY(sceneY) {
        const screenY = root.screen && root.screen.y !== undefined ? root.screen.y : 0;
        const screenH = root.screen ? root.screen.height : 0;
        return screenY + screenH - root.height + sceneY;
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

    function hide() {
        if (!root.keyboardVisible || root.closing)
            return;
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

    anchors {
        bottom: true
        left: true
        right: true
    }

    // Docked keyboard reserves the bottom strip in the compositor's layout:
    // niri shrinks the tiled area so the focused input line is not covered.
    // The floating variant keeps exclusiveZone 0 -- it is an overlay a user
    // placed, not a reserved screen edge.
    exclusiveZone: root.keyboardVisible ? root.implicitHeight : 0
    // Both edges are anchored. The card fits this panel, never the reverse.
    implicitWidth: root.screen ? root.screen.width : 0
    implicitHeight: card.height + Theme.spacingL * 2 + root.dockInset

    WlrLayershell.namespace: "dms:plugins:virtualKeyboard"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: (root.keyboardVisible && !root.usesVirtualKeyboard) ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None

    // Closing, being swapped for the floating window, or losing its surface:
    // never leave a keycode held at the seat.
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

            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.bottom
            anchors.bottomMargin: Theme.spacingL + root.dockInset + Math.round((1 - root.revealProgress) * 24)
            opacity: root.revealProgress
            backend: root.backend
            pinned: false
            availableWidth: Math.max(0, root.width - Theme.spacingL * 2)
            onPinClicked: root.pinRequested()
            onHideClicked: root.hide()
            onDetachRequested: (sceneX, sceneY) => root.detachRequested(root.globalX(sceneX), root.globalY(sceneY))
        }
    }
}
