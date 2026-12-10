import QtQuick
import QtQuick.Layouts
import qs.Common
import qs.Widgets
import qs.DCommon.Widgets

StyledRect {
    id: root

    required property var backend
    property bool pinned: false
    // Set only by the floating window -- lets the drag handle below call
    // startSystemMove() on it. Left null when docked, where there's nothing
    // to drag (the panel is anchored to the screen edge).
    property var targetWindow: null
    // Width of the surface the card may occupy; 0 means "size to content".
    property real availableWidth: 0

    signal pinClicked
    signal hideClicked

    readonly property real controlsWidth: Theme.spacingM * 2 + 41
    readonly property real keyboardAvailWidth: root.availableWidth > 0 ? Math.max(0, root.availableWidth - root.controlsWidth - Theme.spacingL * 2) : 0
    readonly property real keyboardWidth: keyboard.targetWidth
    readonly property real contentWidth: root.keyboardWidth + root.controlsWidth

    radius: Theme.cornerRadius
    color: Theme.readableSurface
    border.width: 1
    border.color: Theme.outlineVariant
    width: root.availableWidth > 0 ? Math.min(root.contentWidth + Theme.spacingL * 2, root.availableWidth) : root.contentWidth + Theme.spacingL * 2
    height: content.implicitHeight + Theme.spacingL * 2

    // Drag handle: clicking empty card padding (anywhere the ColumnLayout below
    // doesn't cover) starts a compositor-native window move. Declared before
    // `content` so buttons and keys, painted on top, still get their own
    // clicks -- this only catches clicks that land on the gaps around them.
    MouseArea {
        anchors.fill: parent
        enabled: root.pinned && !!root.targetWindow
        cursorShape: enabled ? Qt.SizeAllCursor : Qt.ArrowCursor
        onPressed: root.targetWindow.startSystemMove()
    }

    ColumnLayout {
        id: content

        anchors.centerIn: parent
        width: root.contentWidth
        spacing: Theme.spacingM

        ClipboardPanel {
            Layout.fillWidth: true
            backend: root.backend
        }

        HandwritingPanel {
            Layout.fillWidth: true
            backend: root.backend
            onTextRecognized: text => {
                if (root.backend)
                    root.backend.commitText(text);
            }
        }

        CandidateBar {
            Layout.fillWidth: true
            backend: root.backend
            pinned: root.pinned
            onToggleDockRequested: root.pinClicked()
        }

        RowLayout {
            id: controls

            Layout.fillWidth: true
            spacing: Theme.spacingM

            ColumnLayout {
                id: buttons

                Layout.alignment: Qt.AlignTop
                spacing: Theme.spacingXS

                DActionButton {
                    buttonSize: 40
                    iconName: "keep"
                    iconColor: root.pinned ? Theme.primary : Theme.surfaceText
                    tooltipText: root.pinned ? "停靠底部" : "悬浮"
                    onClicked: root.pinClicked()
                }

                DActionButton {
                    buttonSize: 40
                    iconName: "keyboard_hide"
                    tooltipText: "隐藏"
                    onClicked: root.hideClicked()
                }
            }

            Rectangle {
                Layout.fillHeight: true
                Layout.topMargin: Theme.spacingM
                Layout.bottomMargin: Theme.spacingM
                implicitWidth: 1
                color: Theme.outlineVariant
            }

            // Host for the key grid plus the visual adjust overlay: the overlay
            // needs to sit exactly over the board, and a layout-managed child
            // cannot be anchored inside its own layout.
            Item {
                id: keyboardHost

                Layout.fillWidth: false
                Layout.preferredWidth: keyboard.targetWidth
                implicitWidth: keyboard.targetWidth
                implicitHeight: keyboard.implicitHeight

                KeyboardLayout {
                    id: keyboard

                    anchors.fill: parent
                    backend: root.backend
                    availableWidth: root.keyboardAvailWidth
                }

                SplitAdjustOverlay {
                    anchors.fill: parent
                    backend: root.backend
                    moveTarget: root.targetWindow
                    boardWidth: keyboard.targetWidth
                    leftWidth: keyboard.leftClusterWidth
                    rightWidth: keyboard.rightClusterWidth
                    gapWidth: keyboard.splitGap
                    singleArea: !keyboard.splitLetters
                }
            }
        }
    }
}
