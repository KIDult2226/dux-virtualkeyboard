import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.Services

// A layer surface rather than a FloatingWindow: an xdg toplevel takes keyboard
// focus when it appears, and then the virtual-keyboard keys this surface
// injects are delivered back to itself instead of the focused app. Layer
// surfaces can opt out of keyboard focus while still receiving pointer input.
PanelWindow {
    id: root

    required property var backend
    property bool keyboardVisible: false

    signal keyboardClosed
    // Pin clicked while floating: hand back to the daemon to close this
    // window and reopen the docked PanelWindow variant.
    signal unpinRequested

    function show() {
        const target = CompositorService.getFocusedScreen() ?? Quickshell.screens[0];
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

    // Layer surfaces have no compositor-native window move. The drag handle
    // is a no-op here; the pin button switches to the docked variant.
    function startSystemMove() {}

    visible: keyboardVisible
    color: "transparent"
    anchors {
        top: true
        left: true
    }
    margins {
        top: root.screen ? Math.round(root.screen.height - root.implicitHeight - 80) : 0
        left: root.screen ? Math.round((root.screen.width - root.implicitWidth) / 2) : 0
    }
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

        anchors.centerIn: parent
        backend: root.backend
        pinned: true
        targetWindow: root
        availableWidth: root.availableWidth
        onPinClicked: root.unpinRequested()
        onHideClicked: root.hide()
    }
}
