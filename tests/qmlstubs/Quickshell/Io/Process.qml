import QtQuick
import TestProbe

Item {
    id: root

    property var command: []
    property bool running: false
    property int exitCode: 0
    property var stdout: null
    property bool _handled: false
    property bool _ready: false
    signal exited(int exitCode)

    function run() {
        if (!root._ready || root._handled)
            return;
        root._handled = true;
        Recorder.record(root.command);
        root.running = false;
        if (root.stdout)
            root.stdout.read("null");
        root.exited(root.exitCode);
    }

    onRunningChanged: {
        if (root.running)
            root.run();
    }

    Component.onCompleted: {
        root._ready = true;
        if (root.running)
            Qt.callLater(root.run);
    }
}
