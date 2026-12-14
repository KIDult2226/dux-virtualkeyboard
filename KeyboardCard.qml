import QtQuick
import QtQuick.Layouts
import qs.Common
import qs.Widgets
import qs.DCommon.Widgets

StyledRect {
    id: root

    required property var backend
    property bool pinned: false
    // Docked cards have no move target.
    property var targetWindow: null
    // Width of the surface the card may occupy; 0 means "size to content".
    property real availableWidth: 0
    // Docked drag passed the 36px detach threshold; the grip changes its hint.
    property bool detachReady: false

    signal pinClicked
    signal hideClicked
    // Docked-grip drag, in scene coordinates. The window decides when to
    // expand the surface for a continuous preview and when to detach.
    signal dragStarted(real sceneX, real sceneY)
    signal dragMoved(real sceneX, real sceneY)
    signal dragFinished(real sceneX, real sceneY)
    signal dragCanceled

    readonly property bool reduceMotion: !!root.backend && root.backend.reduceMotion
    readonly property int motionMs: root.reduceMotion ? 0 : 150
    readonly property real controlsWidth: Theme.spacingM * 2 + 41
    readonly property real keyboardAvailWidth: root.availableWidth > 0 ? Math.max(0, root.availableWidth - root.controlsWidth - Theme.spacingL * 2) : 0
    readonly property real keyboardWidth: keyboard.targetWidth
    readonly property real contentWidth: root.keyboardWidth + root.controlsWidth
    // Target height of the card at rest. The card's height animates between
    // layouts, but the docked exclusive zone must not change every frame.
    readonly property real naturalHeight: content.implicitHeight + Theme.spacingL * 2

    radius: Theme.cornerRadius
    color: Theme.readableSurface
    border.width: 1
    border.color: Theme.outlineVariant
    width: root.availableWidth > 0 ? Math.min(root.contentWidth + Theme.spacingL * 2, root.availableWidth) : root.contentWidth + Theme.spacingL * 2
    height: root.naturalHeight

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
                label: root.targetWindow ? "拖动 · 移动键盘" : (root.detachReady ? "松开悬浮" : "拖动 · 上滑悬浮")
                fillColor: Theme.withAlpha(Theme.primary, root.detachReady ? 0.35 : 0.16)
                gripColor: Theme.withAlpha(Theme.surfaceText, 0.65)
                textColor: Theme.surfaceVariantText

                onDragStarted: {
                    if (root.targetWindow) {
                        root.targetWindow.beginDrag();
                        return;
                    }
                    root.dragStarted(grip.scenePoint.x, grip.scenePoint.y);
                }
                onMoved: (dx, dy) => {
                    if (root.targetWindow) {
                        root.targetWindow.moveBy(dx, dy);
                        return;
                    }
                    root.dragMoved(grip.scenePoint.x, grip.scenePoint.y);
                }
                onDragFinished: {
                    if (root.targetWindow) {
                        root.targetWindow.endDrag();
                        return;
                    }
                    root.dragFinished(grip.scenePoint.x, grip.scenePoint.y);
                }
                onDragCanceled: {
                    if (root.targetWindow)
                        root.targetWindow.endDrag();
                    else
                        root.dragCanceled();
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
