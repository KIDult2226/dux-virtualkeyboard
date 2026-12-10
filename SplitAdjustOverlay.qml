import QtQuick
import qs.Common
import qs.Widgets
import qs.DCommon.Widgets
import "keyboard-backend.js" as Backend
import "layout-split.js" as SplitLayout

// Visual edit mode for the key area.
//
// Split: the two inner edges (teal bars) shrink or grow their thumb cluster,
// and the round grip moves the split point; dragging it vertically changes the
// gap. Full/paged layouts are one area: the grip scales key width (horizontal)
// and height (vertical). Everything writes straight into KeyboardBackend, so
// the live layout and the persisted settings are the same numbers.
Item {
    id: root

    required property var backend
    property real boardWidth: 0
    property real leftWidth: 0
    property real rightWidth: 0
    property real gapWidth: 0
    property bool singleArea: false

    visible: !!root.backend && root.backend.adjustMode
    z: 200

    readonly property real minGap: root.boardWidth * SplitLayout.GAP_MIN_PERCENT / 100
    readonly property real maxGap: root.boardWidth * SplitLayout.GAP_MAX_PERCENT / 100

    // Keep the requested cluster widths while clamping the gap and offset to
    // their settings ranges. Rounding to whole percent matches how the values
    // are persisted and reloaded.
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

    Rectangle {
        anchors.fill: parent
        radius: Theme.cornerRadius
        color: Qt.rgba(0, 0, 0, 0.55)
    }

    // Swallow everything that lands on the dimmed keys.
    MouseArea {
        anchors.fill: parent
    }

    // Inner edge of the left cluster: dragging right grows the left half.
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

    // Inner edge of the right cluster: dragging right shrinks the right half.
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

    // Round grip: split moves the split point (horizontal) and gap (vertical);
    // single-area scales key width (horizontal) and height (vertical).
    Rectangle {
        id: grip

        x: root.singleArea ? (parent.width - width) / 2 : root.leftWidth + root.gapWidth / 2 - width / 2
        y: (parent.height - height) / 2
        width: 56
        height: 56
        radius: width / 2
        color: Theme.withAlpha(Theme.surfaceText, 0.35)
        border.width: 1
        border.color: Theme.withAlpha(Theme.surfaceText, 0.35)

        StyledText {
            anchors.centerIn: parent
            text: "✥"
            font.pixelSize: 26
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
            property int startKeyWidth: 100
            property int startKeyHeight: 100

            onPressed: mouse => {
                startX = mouse.x;
                startY = mouse.y;
                if (!root.backend)
                    return;
                startGap = root.backend.gapPercent;
                startOffset = root.backend.splitOffsetPercent;
                startKeyWidth = root.backend.keyWidthPercent;
                startKeyHeight = root.backend.keyHeightPercent;
            }
            onPositionChanged: mouse => {
                if (!pressed || !root.backend)
                    return;
                const dx = mouse.x - startX;
                const dy = mouse.y - startY;
                if (root.singleArea) {
                    const width = Math.max(1, root.boardWidth);
                    root.backend.keyWidthPercent = Backend.clampKeyWidthPercent(startKeyWidth + dx / width * 200);
                    root.backend.keyHeightPercent = Backend.clampKeyHeightPercent(startKeyHeight + dy / Math.max(1, root.height) * 100);
                    return;
                }
                if (Math.abs(dx) >= Math.abs(dy)) {
                    root.backend.splitOffsetPercent = SplitLayout.clampOffsetPercent(startOffset + dx / Math.max(1, root.boardWidth) * 100);
                } else {
                    root.backend.gapPercent = SplitLayout.clampGapPercent(startGap + dy * 0.15);
                }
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
