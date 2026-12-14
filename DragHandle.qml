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
    property bool enabled: true

    signal dragStarted
    signal moved(real dx, real dy)
    signal dragFinished

    implicitWidth: 200
    implicitHeight: 44
    opacity: root.enabled ? 1 : 0.5

    property bool _dragging: false
    property point _lastScene: Qt.point(0, 0)

    function beginAt(scenePoint) {
        if (!root.enabled || root._dragging)
            return;
        root._dragging = true;
        root._lastScene = scenePoint;
        root.dragStarted();
    }

    function updateAt(scenePoint) {
        if (!root._dragging)
            return;
        const dx = scenePoint.x - root._lastScene.x;
        const dy = scenePoint.y - root._lastScene.y;
        root._lastScene = scenePoint;
        if (dx !== 0 || dy !== 0)
            root.moved(dx, dy);
    }

    function endDrag() {
        if (!root._dragging)
            return;
        root._dragging = false;
        root.dragFinished();
    }

    Rectangle {
        anchors.fill: parent
        radius: height / 2
        color: root.fillColor
        border.width: 1
        border.color: root.gripColor
    }

    Row {
        id: dots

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

        onPressed: mouse => root.beginAt(root.mapToItem(null, mouse.x, mouse.y))
        onPositionChanged: mouse => {
            if (mouseArea.pressed)
                root.updateAt(root.mapToItem(null, mouse.x, mouse.y));
        }
        onReleased: root.endDrag()
        onCanceled: root.endDrag()
    }

    MultiPointTouchArea {
        anchors.fill: parent
        mouseEnabled: false
        minimumTouchPoints: 1
        maximumTouchPoints: 1

        onPressed: touchPoints => {
            if (touchPoints.length > 0)
                root.beginAt(root.mapToItem(null, touchPoints[0].x, touchPoints[0].y));
        }
        onUpdated: touchPoints => {
            if (touchPoints.length > 0)
                root.updateAt(root.mapToItem(null, touchPoints[0].x, touchPoints[0].y));
        }
        onReleased: root.endDrag()
        onCanceled: root.endDrag()
    }
}
