import QtQuick

// Keep one grab point inside the card. Moving the card (not its window)
// updates the local position for the next mouse or touch event.
MouseArea {
    id: root

    required property var moveTarget
    property point grabPoint

    anchors.fill: parent
    cursorShape: moveTarget ? Qt.SizeAllCursor : Qt.ArrowCursor
    onPressed: mouse => root.grabPoint = Qt.point(mouse.x, mouse.y)
    onPositionChanged: mouse => {
        if (root.pressed && root.moveTarget)
            root.moveTarget.moveBy(mouse.x - root.grabPoint.x, mouse.y - root.grabPoint.y);
    }
}
