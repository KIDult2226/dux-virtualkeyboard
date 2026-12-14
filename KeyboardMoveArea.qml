import QtQuick

// Move the card from a press anywhere on it. Deltas are taken in scene
// coordinates: the item itself moves under the pointer, so local coordinates
// would feed the movement back into the next event and jitter.
MouseArea {
    id: root

    required property var moveTarget
    property point lastScene: Qt.point(0, 0)

    anchors.fill: parent
    cursorShape: moveTarget ? Qt.SizeAllCursor : Qt.ArrowCursor

    onPressed: mouse => {
        root.lastScene = root.mapToItem(null, mouse.x, mouse.y);
        root.moveTarget?.beginDrag();
    }
    onReleased: root.moveTarget?.endDrag()
    onCanceled: root.moveTarget?.endDrag()
    onPositionChanged: mouse => {
        if (!root.pressed || !root.moveTarget)
            return;
        const scene = root.mapToItem(null, mouse.x, mouse.y);
        root.moveTarget.moveBy(scene.x - root.lastScene.x, scene.y - root.lastScene.y);
        root.lastScene = scene;
    }
}
