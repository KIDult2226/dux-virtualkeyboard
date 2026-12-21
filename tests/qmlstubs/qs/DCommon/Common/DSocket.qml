import QtQuick
import TestProbe

Item {
    id: root

    property string path: ""
    property var parser: null
    property bool connected: false
    property bool linkUp: false
    property real reconnectBaseMs: 400
    property real reconnectMaxMs: 15000
    property bool syncConnect: false
    property int connectCount: 0
    property var sent: []

    signal connectionStateChanged()

    function send(data) {
        const json = typeof data === "string" ? data : JSON.stringify(data);
        root.sent = root.sent.concat([json]);
        Recorder.record(["geometry-send", json]);
    }

    function feed(line) {
        if (root.parser)
            root.parser.read(line);
    }

    function setLink(up) {
        if (root.linkUp === up)
            return;
        root.linkUp = up;
        root.connectionStateChanged();
    }

    onConnectedChanged: {
        if (root.connected) {
            root.connectCount++;
            const epoch = root.connectCount;
            if (root.syncConnect) {
                root.setLink(true);
            } else {
                Qt.callLater(() => {
                    if (root.connected && root.connectCount === epoch)
                        root.setLink(true);
                });
            }
        } else {
            root.setLink(false);
        }
    }
}
