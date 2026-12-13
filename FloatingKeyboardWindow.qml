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

    readonly property int maxLeft: Math.max(0, width - card.width)
    readonly property int maxTop: Math.max(0, height - card.height)
    readonly property int initialLeft: Math.round(maxLeft / 2)
    readonly property int initialTop: Math.max(0, maxTop - 80)
    property real offsetX: 0
    property real offsetY: 0

    function moveBy(dx, dy) {
        // Start from the clamped position so dragging back from an edge
        // never has to undo an accumulated off-screen offset.
        offsetX = Math.max(0, Math.min(maxLeft, card.x + dx)) - initialLeft;
        offsetY = Math.max(0, Math.min(maxTop, card.y + dy)) - initialTop;
    }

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

    visible: keyboardVisible
    color: "transparent"
    // Keep the grab in one coordinate space, even when the pointer outruns
    // the card. Only the card receives input; the rest passes through.
    anchors {
        top: true
        left: true
        right: true
        bottom: true
    }
    mask: Region { item: card }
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
        backend: root.backend
        pinned: true
        targetWindow: root
        availableWidth: root.availableWidth
        onPinClicked: root.unpinRequested()
        onHideClicked: root.hide()
    }
}
