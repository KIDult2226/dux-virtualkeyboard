pragma Singleton
import QtQuick

QtObject {
    property string currentOutput: "DSN-1"
    property string socketPath: "/tmp/fake-niri.sock"
    property var windows: []
    property bool connected: true
    property var requests: []

    function reset() {
        currentOutput = "DSN-1";
        windows = [];
        connected = true;
        requests = [];
    }

    function send(request) {
        if (!connected)
            return false;
        requests = requests.concat([request]);
        return true;
    }
}
