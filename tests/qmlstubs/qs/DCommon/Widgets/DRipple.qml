import QtQuick

Item {
    property color rippleColor: "#6750a4"
    property real cornerRadius: 0
    property bool triggered: false
    property bool held: false

    function trigger(x, y, hold) {
        triggered = true;
        held = hold === true;
    }
    function release() {
        held = false;
    }
    function stop() {
        triggered = false;
        held = false;
    }
}
