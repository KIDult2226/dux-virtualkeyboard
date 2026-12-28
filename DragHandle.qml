import QtQuick

// A visible, deliberately large grab bar for the keyboard card.
//
// Touch and mouse use the same delta bookkeeping (the repo's keys are built
// the same way): a MultiPointTouchArea for fingers and a MouseArea for a
// pointer, both reporting scene coordinates. Scene coordinates do not change
// when the card moves under the finger, so the drag cannot feed back into
// itself and jitter.
Item {
    id: root

    property color fillColor: "#33000000"
    property color gripColor: "#99ffffff"
    property color textColor: "#ccffffff"
    property string label: ""

    signal dragStarted
    signal moved(real dx, real dy)
    signal dragFinished
    signal dragCanceled

    implicitWidth: 200
    implicitHeight: 44
    opacity: root.enabled ? 1 : 0.5

    property bool _dragging: false
    // Which input delivered the current gesture. Touch coordinates stay in the
    // surface origin from touch-down even after the layer surface moves.
    property bool draggingWithTouch: false
    property point _lastScene: Qt.point(0, 0)
    // Latest pointer position in scene coordinates; the release point is what
    // the detach uses, so a stationary finger still lands where it is.
    property point scenePoint: Qt.point(0, 0)

    function beginAt(point, touch) {
        if (!root.enabled || root._dragging)
            return;
        root._dragging = true;
        root.draggingWithTouch = touch === true;
        root._lastScene = point;
        root.scenePoint = point;
        root.dragStarted();
    }

    function updateAt(point) {
        if (!root._dragging)
            return;
        root.scenePoint = point;
        const dx = point.x - root._lastScene.x;
        const dy = point.y - root._lastScene.y;
        root._lastScene = point;
        if (dx !== 0 || dy !== 0)
            root.moved(dx, dy);
    }

    function endDrag(point) {
        if (!root._dragging)
            return;
        if (point !== undefined)
            root.updateAt(point);
        root._dragging = false;
        root.dragFinished();
    }

    function cancelDrag() {
        if (!root._dragging)
            return;
        root._dragging = false;
        root.dragCanceled();
    }

    Rectangle {
        anchors.centerIn: parent
        width: 64
        height: 5
        radius: height / 2
        color: root._dragging ? root.gripColor : root.fillColor
        border.color: root.gripColor
        border.width: 1
        visible: !root.label
    }

    Row {
        id: dots

        visible: root.label !== ""
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        anchors.topMargin: parent.height / 2 - height / 2 - (root.label ? 5 : 0)
        spacing: 4

        Repeater {
            model: 6

            delegate: Rectangle {
                width: 5
                height: 5
                radius: 2.5
                color: root.gripColor
            }
        }
    }

    Text {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 3
        visible: root.label !== ""
        text: root.label
        color: root.textColor
        font.pixelSize: 10
    }

    MouseArea {
        id: mouseArea

        anchors.fill: parent
        acceptedButtons: Qt.LeftButton
        preventStealing: true
        cursorShape: Qt.SizeAllCursor

        onPressed: mouse => root.beginAt(root.mapToItem(null, mouse.x, mouse.y), false)
        onPositionChanged: mouse => {
            if (mouseArea.pressed)
                root.updateAt(root.mapToItem(null, mouse.x, mouse.y));
        }
        onReleased: mouse => root.endDrag(root.mapToItem(null, mouse.x, mouse.y))
        onCanceled: root.cancelDrag()
    }

    MultiPointTouchArea {
        anchors.fill: parent
        mouseEnabled: false
        minimumTouchPoints: 1
        maximumTouchPoints: 1

        onPressed: touchPoints => {
            if (touchPoints.length > 0)
                root.beginAt(root.mapToItem(null, touchPoints[0].x, touchPoints[0].y), true);
        }
        onUpdated: touchPoints => {
            if (touchPoints.length > 0)
                root.updateAt(root.mapToItem(null, touchPoints[0].x, touchPoints[0].y));
        }
        onReleased: touchPoints => {
            if (touchPoints.length > 0)
                root.endDrag(root.mapToItem(null, touchPoints[0].x, touchPoints[0].y));
            else
                root.endDrag();
        }
        onCanceled: root.cancelDrag()
    }
}
