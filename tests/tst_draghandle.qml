import QtQuick
import QtTest
import ".." as VK

// Synthetic pointer events are not delivered under the offscreen/minimal Qt
// platforms available here, so this exercises the same beginAt/updateAt/
// endDrag bookkeeping that both the MouseArea and the MultiPointTouchArea
// call, with scene coordinates. Actual finger delivery is verified on the
// tablet by the owner.
TestCase {
    id: testCase

    name: "DragHandle"
    when: windowShown
    width: 420
    height: 300

    property int started: 0
    property int finished: 0
    property int canceled: 0
    property real totalDx: 0
    property real totalDy: 0

    VK.DragHandle {
        id: handle
        anchors.centerIn: parent
        width: 240
        height: 44
        label: "grip"
        onDragStarted: testCase.started++
        onDragFinished: testCase.finished++
        onDragCanceled: testCase.canceled++
        onMoved: (dx, dy) => {
            testCase.totalDx += dx;
            testCase.totalDy += dy;
        }
    }

    function init() {
        testCase.started = 0;
        testCase.finished = 0;
        testCase.canceled = 0;
        testCase.totalDx = 0;
        testCase.totalDy = 0;
        handle.enabled = true;
    }

    function test_dragSequenceMovesBySceneDelta() {
        handle.beginAt(Qt.point(100, 100));
        compare(testCase.started, 1);
        handle.updateAt(Qt.point(136, 100));
        handle.updateAt(Qt.point(168, 108));
        compare(testCase.totalDx, 68);
        compare(testCase.totalDy, 8);
        handle.endDrag();
        compare(testCase.finished, 1);
    }

    function test_duplicateBeginDoesNotRestart() {
        handle.beginAt(Qt.point(10, 10));
        handle.beginAt(Qt.point(50, 10));
        compare(testCase.started, 1);
        handle.endDrag();
    }

    function test_updateWithoutBeginIsIgnored() {
        handle.updateAt(Qt.point(50, 50));
        compare(testCase.started, 0);
        compare(testCase.totalDx, 0);
        handle.endDrag();
        compare(testCase.finished, 0);
    }

    function test_releaseUsesTheFinalPointerPoint() {
        handle.beginAt(Qt.point(10, 10));
        handle.updateAt(Qt.point(30, 20));
        handle.endDrag(Qt.point(40, 30));
        compare(handle.scenePoint.x, 40);
        compare(handle.scenePoint.y, 30);
        compare(testCase.totalDx, 30);
        compare(testCase.totalDy, 20);
        compare(testCase.finished, 1);
    }

    function test_cancelDoesNotFinish() {
        handle.beginAt(Qt.point(10, 10));
        handle.cancelDrag();
        compare(testCase.started, 1);
        compare(testCase.finished, 0);
        compare(testCase.canceled, 1);
    }

    function test_disabledHandleIgnoresDrag() {
        handle.enabled = false;
        handle.beginAt(Qt.point(10, 10));
        handle.updateAt(Qt.point(60, 10));
        handle.endDrag();
        compare(testCase.started, 0);
        compare(testCase.finished, 0);
    }
}
