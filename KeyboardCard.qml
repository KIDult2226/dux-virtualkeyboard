pragma ComponentBehavior: Bound

import QtQuick
import qs.Common

// A single thumb panel or the merged keyboard. Both halves share the backend.
Rectangle {
    id: root

    required property var backend
    required property string side
    required property bool floating
    required property bool movable
    required property bool cached
    required property real inset
    required property real gridTop
    required property real gridHeight
    required property bool detachReady

    signal pinClicked()
    signal hideClicked()
    signal dragStarted(point origin)
    signal dragMoved(point position)
    signal dragFinished(point position)
    signal dragCanceled()

    color: Theme.readableSurface
    radius: Theme.cornerRadius
    border.width: 1
    border.color: Theme.outlineVariant
    layer.enabled: root.cached

    DragHandle {
        id: grip

        anchors.horizontalCenter: parent.horizontalCenter
        width: parent.width - 2 * root.inset
        height: toolbar.y
        enabled: root.movable
        gripColor: root.detachReady || root.floating ? Theme.primary : Theme.withAlpha(Theme.surfaceText, 0.5)
        fillColor: "transparent"
        onDragStarted: root.dragStarted(grip.scenePoint)
        onMoved: root.dragMoved(grip.scenePoint)
        onDragFinished: root.dragFinished(grip.scenePoint)
        onDragCanceled: root.dragCanceled()
    }

    CandidateBar {
        id: toolbar

        x: root.inset
        y: root.gridTop - height - 6
        width: parent.width - 2 * x
        backend: root.backend
        pinned: root.floating
        side: root.side
        onToggleDockRequested: root.pinClicked()
        onHideRequested: root.hideClicked()
    }

    Item {
        id: keys

        readonly property bool writing: root.backend.handwritingOpen && root.side !== "left"
        readonly property bool typing: !root.backend.clipboardOpen && !keys.writing
        x: root.inset
        y: root.gridTop + (1 - opacity) * 8
        width: parent.width - 2 * x
        height: root.gridHeight
        opacity: keys.typing ? 1 : 0
        visible: opacity > 0
        enabled: keys.typing
        Behavior on opacity {
            enabled: !root.backend.reduceMotion
            NumberAnimation { duration: 125; easing.type: Easing.OutCubic }
        }
        KeyboardLayout {
            anchors.fill: parent
            backend: root.backend
            side: root.side
        }
    }

    Loader {
        active: keys.writing
        x: root.inset
        y: root.gridTop
        width: keys.width
        height: root.gridHeight
        sourceComponent: HandwritingPanel {
            backend: root.backend
            onTextRecognized: text => root.backend.commitText(text)
        }
    }
}
