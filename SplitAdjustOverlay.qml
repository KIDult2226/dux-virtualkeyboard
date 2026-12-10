import QtQuick
import qs.Common
import qs.Widgets
import qs.DCommon.Widgets
import "keyboard-backend.js" as Backend
import "layout-split.js" as SplitLayout

// Visual edit mode for the key area.
//
// A frame covers the whole board with eight resize handles: left/right edges
// (and corners) change key width, top/bottom edges change key height, so the
// board grows or shrinks from whichever side you drag. Dragging the dimmed
// interior moves a floating keyboard.
//
// Split layouts additionally show the two inner edges of the thumb clusters
// and the round split grip, which adjust each half and the centre gap.
Item {
    id: root

    required property var backend
    // Floating window when the keyboard can be moved; null when docked.
    property var moveTarget: null
    property real boardWidth: 0
    property real leftWidth: 0
    property real rightWidth: 0
    property real gapWidth: 0
    property bool singleArea: false

    visible: !!root.backend && root.backend.adjustMode
    z: 200

    readonly property real handleSize: 20
    readonly property real handleHit: 36

    function applyClusterWidths(leftTarget, rightTarget) {
        if (!root.backend || root.boardWidth <= 0)
            return;
        let gapPct = Math.round((root.boardWidth - leftTarget - rightTarget) / root.boardWidth * 100);
        gapPct = Math.min(SplitLayout.GAP_MAX_PERCENT, Math.max(SplitLayout.GAP_MIN_PERCENT, gapPct));
        const gapPx = root.boardWidth * gapPct / 100;
        const offsetPct = Math.round((leftTarget - (root.boardWidth - gapPx) / 2) / root.boardWidth * 100);
        root.backend.gapPercent = gapPct;
        root.backend.splitOffsetPercent = SplitLayout.clampOffsetPercent(offsetPct);
    }

    function scaleKeyWidth(startPercent, dx) {
        if (!root.backend || root.boardWidth <= 0)
            return;
        root.backend.keyWidthPercent = Backend.clampKeyWidthPercent(startPercent + dx * startPercent / root.boardWidth);
    }

    function scaleKeyHeight(startPercent, dy) {
        if (!root.backend)
            return;
        const height = Math.max(1, root.height);
        root.backend.keyHeightPercent = Backend.clampKeyHeightPercent(startPercent + dy * startPercent / height);
    }

    Rectangle {
        anchors.fill: parent
        radius: Theme.cornerRadius
        color: Qt.rgba(0, 0, 0, 0.55)
    }

    // Interior drag: moves a floating keyboard, swallows clicks on the keys.
    MouseArea {
        id: moveArea

        anchors.fill: parent
        enabled: !!root.moveTarget
        cursorShape: enabled ? Qt.SizeAllCursor : Qt.ArrowCursor

        property real startX: 0
        property real startY: 0

        onPressed: mouse => {
            startX = mouse.x;
            startY = mouse.y;
        }
        onPositionChanged: mouse => {
            if (!pressed || !root.moveTarget)
                return;
            root.moveTarget.moveBy(mouse.x - startX, mouse.y - startY);
            startX = mouse.x;
            startY = mouse.y;
        }
    }

    // Frame outline: makes the editable area obvious, matching the grid.
    Rectangle {
        anchors.fill: parent
        anchors.margins: 2
        radius: Theme.cornerRadius - 2
        color: "transparent"
        border.width: 2
        border.color: Theme.primary
    }

    // Resize handles on all four edges and corners.
    Repeater {
        model: [
            {
                "name": "left",
                "x": 0.0,
                "y": 0.5,
                "dirX": -1,
                "dirY": 0
            },
            {
                "name": "right",
                "x": 1.0,
                "y": 0.5,
                "dirX": 1,
                "dirY": 0
            },
            {
                "name": "top",
                "x": 0.5,
                "y": 0.0,
                "dirX": 0,
                "dirY": -1
            },
            {
                "name": "bottom",
                "x": 0.5,
                "y": 1.0,
                "dirX": 0,
                "dirY": 1
            },
            {
                "name": "top-left",
                "x": 0.0,
                "y": 0.0,
                "dirX": -1,
                "dirY": -1
            },
            {
                "name": "top-right",
                "x": 1.0,
                "y": 0.0,
                "dirX": 1,
                "dirY": -1
            },
            {
                "name": "bottom-left",
                "x": 0.0,
                "y": 1.0,
                "dirX": -1,
                "dirY": 1
            },
            {
                "name": "bottom-right",
                "x": 1.0,
                "y": 1.0,
                "dirX": 1,
                "dirY": 1
            }
        ]

        delegate: Item {
            id: handle

            required property var modelData

            width: root.handleHit
            height: root.handleHit
            x: root.width * modelData.x - width / 2
            y: root.height * modelData.y - height / 2

            Rectangle {
                anchors.centerIn: parent
                width: root.handleSize
                height: root.handleSize
                radius: 4
                color: Theme.primary
                border.width: 2
                border.color: Theme.primaryText
            }

            MouseArea {
                anchors.fill: parent
                cursorShape: {
                    if (modelData.dirY === 0)
                        return Qt.SizeHorCursor;
                    if (modelData.dirX === 0)
                        return Qt.SizeVerCursor;
                    return (modelData.dirX === modelData.dirY) ? Qt.SizeFDiagCursor : Qt.SizeBDiagCursor;
                }
                preventStealing: true

                property real startX: 0
                property real startY: 0
                property int startKeyWidth: 100
                property int startKeyHeight: 100

                onPressed: mouse => {
                    startX = mouse.x;
                    startY = mouse.y;
                    if (!root.backend)
                        return;
                    startKeyWidth = root.backend.keyWidthPercent;
                    startKeyHeight = root.backend.keyHeightPercent;
                }
                onPositionChanged: mouse => {
                    if (!pressed || !root.backend)
                        return;
                    const dx = mouse.x - startX;
                    const dy = mouse.y - startY;
                    if (modelData.dirX !== 0)
                        root.scaleKeyWidth(startKeyWidth, dx * modelData.dirX);
                    if (modelData.dirY !== 0)
                        root.scaleKeyHeight(startKeyHeight, dy * modelData.dirY);
                }
            }
        }
    }

    // Split-only: inner edges of the two thumb clusters.
    Rectangle {
        id: leftBar

        visible: !root.singleArea
        x: root.leftWidth - width / 2
        anchors.verticalCenter: parent.verticalCenter
        width: 6
        height: parent.height - Theme.spacingL
        radius: 3
        color: Theme.primary

        MouseArea {
            anchors.centerIn: parent
            width: 32
            height: parent.height
            cursorShape: Qt.SizeHorCursor
            preventStealing: true

            property real startX: 0
            property real startLeft: 0
            property real startRight: 0

            onPressed: mouse => {
                startX = mouse.x;
                startLeft = root.leftWidth;
                startRight = root.rightWidth;
            }
            onPositionChanged: mouse => {
                if (!pressed)
                    return;
                root.applyClusterWidths(startLeft + (mouse.x - startX), startRight);
            }
        }
    }

    Rectangle {
        id: rightBar

        visible: !root.singleArea
        x: root.leftWidth + root.gapWidth - width / 2
        anchors.verticalCenter: parent.verticalCenter
        width: 6
        height: parent.height - Theme.spacingL
        radius: 3
        color: Theme.primary

        MouseArea {
            anchors.centerIn: parent
            width: 32
            height: parent.height
            cursorShape: Qt.SizeHorCursor
            preventStealing: true

            property real startX: 0
            property real startLeft: 0
            property real startRight: 0

            onPressed: mouse => {
                startX = mouse.x;
                startLeft = root.leftWidth;
                startRight = root.rightWidth;
            }
            onPositionChanged: mouse => {
                if (!pressed)
                    return;
                root.applyClusterWidths(startLeft, startRight - (mouse.x - startX));
            }
        }
    }

    // Split-only: move the split point / gap.
    Rectangle {
        id: grip

        visible: !root.singleArea
        x: root.leftWidth + root.gapWidth / 2 - width / 2
        y: (parent.height - height) / 2
        width: 52
        height: 52
        radius: width / 2
        color: Theme.withAlpha(Theme.surfaceText, 0.35)
        border.width: 1
        border.color: Theme.withAlpha(Theme.surfaceText, 0.35)

        StyledText {
            anchors.centerIn: parent
            text: "✥"
            font.pixelSize: 24
            color: Theme.surfaceText
        }

        MouseArea {
            anchors.fill: parent
            cursorShape: Qt.SizeAllCursor
            preventStealing: true

            property real startX: 0
            property real startY: 0
            property int startGap: 0
            property int startOffset: 0

            onPressed: mouse => {
                startX = mouse.x;
                startY = mouse.y;
                if (!root.backend)
                    return;
                startGap = root.backend.gapPercent;
                startOffset = root.backend.splitOffsetPercent;
            }
            onPositionChanged: mouse => {
                if (!pressed || !root.backend)
                    return;
                const dx = mouse.x - startX;
                const dy = mouse.y - startY;
                if (Math.abs(dx) >= Math.abs(dy))
                    root.backend.splitOffsetPercent = SplitLayout.clampOffsetPercent(startOffset + dx / Math.max(1, root.boardWidth) * 100);
                else
                    root.backend.gapPercent = SplitLayout.clampGapPercent(startGap + dy * 0.15);
            }
        }
    }

    StyledRect {
        id: resetButton

        anchors.horizontalCenter: parent.horizontalCenter
        y: Theme.spacingS
        width: Math.max(132, resetText.implicitWidth + Theme.spacingL * 2)
        height: 44
        radius: height / 2
        color: Theme.primary

        StyledText {
            id: resetText

            anchors.centerIn: parent
            text: "重置"
            font.pixelSize: Theme.fontSizeMedium
            color: Theme.primaryText
        }

        MouseArea {
            anchors.fill: parent
            onClicked: if (root.backend) root.backend.resetAdjustments()
        }
    }

    StyledRect {
        id: doneButton

        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: Theme.spacingS
        width: Math.max(132, doneText.implicitWidth + Theme.spacingL * 2)
        height: 44
        radius: height / 2
        color: Theme.primary

        StyledText {
            id: doneText

            anchors.centerIn: parent
            text: "完成"
            font.pixelSize: Theme.fontSizeMedium
            color: Theme.primaryText
        }

        MouseArea {
            anchors.fill: parent
            onClicked: if (root.backend) root.backend.adjustMode = false
        }
    }
}
