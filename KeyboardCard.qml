import QtQuick
import QtQuick.Layouts
import qs.Common
import qs.Widgets
import qs.DCommon.Widgets

// The surface owns opacity. StyledRect would animate it a second time,
// including a slow fade when the keyboard's motion setting is off.
Rectangle {
    id: root

    required property var backend
    property bool pinned: false
    // Docked cards have no move target.
    property var targetWindow: null
    // Width of the surface the card may occupy; 0 means "size to content".
    property real availableWidth: 0
    // Docked drag passed the 36px detach threshold; the grip changes its hint.
    property bool detachReady: false
    // The window is animating the card as a whole. The contents do not change
    // during a reveal, so render them once into a texture and animate a quad
    // instead of re-rasterising every key on every frame.
    property bool cached: false
    // A card that is mid-reveal sits on a moving surface: a grip drag would
    // read the reveal's own slide as finger travel, so moving waits until the
    // card has settled. Keys stay live.
    property bool interactive: true
    // The DragHandle grip centre is half its height below the card top. The
    // floating handoff needs this to put the grip under the released finger.
    readonly property real gripHalf: grip ? grip.height / 2 : 0

    signal pinClicked
    signal hideClicked
    // Keep the original surface and touch grab until the user lets go.
    signal dragStarted(real sceneX, real sceneY)
    signal dragMoved(real sceneX, real sceneY)
    signal dragFinished(real sceneX, real sceneY)
    signal dragCanceled

    readonly property bool reduceMotion: !!root.backend && root.backend.reduceMotion
    // A split/full/page change re-lays out every key and moves the whole
    // grid, which costs a card-sized scene re-raster (60-100 ms) per frame if
    // it is drawn live. The card is therefore drawn from its layer while the
    // frame animates, exactly like the reveal, and the glyphs stay.
    readonly property int resizeMs: root.reduceMotion ? 0 : 150
    readonly property bool resizing: widthMotion.running || heightMotion.running
    readonly property real controlsWidth: Theme.spacingM * 2 + 41
    readonly property real keyboardAvailWidth: root.availableWidth > 0 ? Math.max(0, root.availableWidth - root.controlsWidth - Theme.spacingL * 2) : 0
    readonly property real keyboardWidth: keyboard.targetWidth
    readonly property real contentWidth: root.keyboardWidth + root.controlsWidth
    // Target height of the card at rest. The card's height animates between
    // layouts, but the docked exclusive zone must not change every frame.
    readonly property real naturalHeight: content.implicitHeight + Theme.spacingL * 2

    radius: Theme.cornerRadius
    color: Theme.readableSurface
    layer.enabled: root.cached || (root.resizing && !root.reduceMotion)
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
            id: widthMotion

            duration: root.resizeMs
            // Even steps: a front-loaded curve would spend the first frame
            // past 90% of the distance and leave nothing to show afterwards.
            easing.type: Easing.InOutCubic
        }
    }
    Behavior on height {
        enabled: !(root.backend && root.backend.adjustMode)
        NumberAnimation {
            id: heightMotion

            duration: root.resizeMs
            // Even steps: a front-loaded curve would spend the first frame
            // past 90% of the distance and leave nothing to show afterwards.
            easing.type: Easing.InOutCubic
        }
    }

    // Behind the controls so a key press never starts a move.
    KeyboardMoveArea {
        enabled: root.interactive && !!root.targetWindow
        moveTarget: root.targetWindow
    }

    ColumnLayout {
        id: content

        anchors.centerIn: parent
        width: root.contentWidth
        // The grid keeps its settled layout while the frame animates around
        // it; fit it into the frame instead of letting it paint outside, and
        // let the layer draw it as one scaled quad.
        scale: root.resizing ? Math.min(1, (root.width - Theme.spacingL * 2) / Math.max(1, root.contentWidth), (root.height - Theme.spacingL * 2) / Math.max(1, content.implicitHeight)) : 1
        spacing: Theme.spacingM

        Item {
            Layout.fillWidth: true
            Layout.preferredHeight: 44

            DragHandle {
                id: grip

                enabled: root.interactive
                // A mid-reveal grip is inert for a moment; dimming it here
                // would flash, so keep the resting look.
                opacity: 1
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
                    // The adjust overlay fades in above the keys; caching the
                    // grid turns those frames into one composited quad
                    // instead of a full key-grid repaint.
                    layer.enabled: !!root.backend && root.backend.adjustMode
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
