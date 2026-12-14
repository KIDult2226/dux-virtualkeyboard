import QtQuick
import QtQuick.Layouts
import qs.Common
import qs.Widgets
import qs.DCommon.Widgets
import "drag-geometry.js" as DragGeometry

StyledRect {
    id: root

    required property var backend
    property bool pinned: false
    // Docked cards have no move target.
    property var targetWindow: null
    // Width of the surface the card may occupy; 0 means "size to content".
    property real availableWidth: 0

    // Accumulated docked-grip drag; once it becomes an upward throw the card
    // asks the daemon to hand it over to the floating surface.
    property real detachDx: 0
    property real detachDy: 0
    property bool detachArmed: false

    signal pinClicked
    signal hideClicked
    signal detachRequested(real sceneX, real sceneY)
    signal dragStarted
    signal dragFinished

    readonly property bool reduceMotion: !!root.backend && root.backend.reduceMotion
    readonly property int motionMs: root.reduceMotion ? 0 : 150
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

    // Split <-> full, the number row and key scaling change the card size.
    // While the visual adjust overlay is open the size must track the finger
    // without lag.
    Behavior on width {
        enabled: !(root.backend && root.backend.adjustMode)
        NumberAnimation {
            duration: root.motionMs
            easing.type: Easing.OutCubic
        }
    }
    Behavior on height {
        enabled: !(root.backend && root.backend.adjustMode)
        NumberAnimation {
            duration: root.motionMs
            easing.type: Easing.OutCubic
        }
    }

    // Behind the controls so a key press never starts a move.
    KeyboardMoveArea {
        enabled: !!root.targetWindow
        moveTarget: root.targetWindow
    }

    ColumnLayout {
        id: content

        anchors.centerIn: parent
        width: root.contentWidth
        spacing: Theme.spacingM

        Item {
            Layout.fillWidth: true
            Layout.preferredHeight: 44

            DragHandle {
                id: grip

                anchors.centerIn: parent
                width: Math.min(parent.width, 260)
                height: 40
                label: root.targetWindow ? "拖动 · 移动键盘" : "拖动 · 上滑悬浮"
                fillColor: Theme.withAlpha(Theme.primary, 0.16)
                gripColor: Theme.withAlpha(Theme.surfaceText, 0.65)
                textColor: Theme.surfaceVariantText

                onDragStarted: {
                    root.detachDx = 0;
                    root.detachDy = 0;
                    root.detachArmed = false;
                    if (root.targetWindow)
                        root.targetWindow.beginDrag();
                    root.dragStarted();
                }
                onMoved: (dx, dy) => {
                    if (root.targetWindow) {
                        root.targetWindow.moveBy(dx, dy);
                        return;
                    }
                    root.detachDx += dx;
                    root.detachDy += dy;
                    if (!root.detachArmed && DragGeometry.detachReached(root.detachDx, root.detachDy, 36)) {
                        root.detachArmed = true;
                        const centre = grip.mapToItem(null, grip.width / 2, grip.height / 2);
                        root.detachRequested(centre.x, centre.y);
                    }
                }
                onDragFinished: {
                    root.detachDx = 0;
                    root.detachDy = 0;
                    root.detachArmed = false;
                    if (root.targetWindow)
                        root.targetWindow.endDrag();
                    root.dragFinished();
                }
            }
        }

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
