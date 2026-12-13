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
    // Pin clicked while docked: this window has no way to become a
    // FloatingWindow itself (different Quickshell window class entirely),
    // so it asks the daemon to close this one and open the floating variant.
    signal pinRequested

    // With the Wayland virtual keyboard the keys are injected into the seat,
    // so this surface must NOT take keyboard focus -- it would swallow the
    // very events it is generating. ydotool keeps the old on-demand focus
    // (Escape closes the keyboard there).
    readonly property bool usesVirtualKeyboard: !!backend && backend.usesVirtualKeyboard

    function show() {
        const target = CompositorService.getFocusedScreen();
        if (target)
            root.screen = target;
        keyboardVisible = true;
    }

    function hide() {
        if (!keyboardVisible)
            return;
        keyboardVisible = false;
        keyboardClosed();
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
    implicitHeight: card.height + Theme.spacingL * 2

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
            anchors.bottomMargin: Theme.spacingL
            backend: root.backend
            pinned: false
            availableWidth: Math.max(0, root.width - Theme.spacingL * 2)
            onPinClicked: root.pinRequested()
            onHideClicked: root.hide()
        }
    }
}
