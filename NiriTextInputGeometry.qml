pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs.DCommon.Common as DCommon
import "niri-compat.js" as NiriCompat
import "text-input-geometry.js" as Tg

// Dedicated, per-visibility connection to niri -9's trusted text-input-v3
// geometry stream. It is independent of the persistent NiriService socket;
// closing this socket (hide/destroy/revoke reconnect) ends the subscription
// compositor-side. The first event after Ok is the authoritative snapshot.
Item {
    id: root

    property bool active: false
    property string socketPath: ""
    readonly property string namespace: NiriCompat.TRUSTED_INPUT_NAMESPACE
    property string status: "idle"
    property var streamState: Tg.createState()
    property int socketEpoch: 0
    property bool retryPending: false

    signal event(var ev)

    function emitClear() {
        root.event({ kind: "clear" });
    }

    function sendSubscribe() {
        if (!root.active || !socket.linkUp)
            return;
        socket.send(NiriCompat.subscribeTextInputGeometry(root.namespace));
        root.status = "subscribing";
    }

    function handleLink(up) {
        if (!root.active) {
            retryTimer.stop();
            root.retryPending = false;
            root.streamState = Tg.resetState();
            root.status = "idle";
            return;
        }
        if (up) {
            retryTimer.stop();
            root.retryPending = false;
            root.streamState = Tg.beginLink();
            root.sendSubscribe();
            return;
        }
        retryTimer.stop();
        root.retryPending = false;
        if (root.streamState.phase === "reconnecting") {
            root.status = "reconnecting";
            return;
        }
        if (root.streamState.phase === "initial" || root.streamState.phase === "live")
            root.emitClear();
        root.streamState = Tg.resetState();
        root.status = "disconnected";
    }

    function openFreshSocket() {
        root.socketEpoch++;
        const epoch = root.socketEpoch;
        root.retryPending = false;
        socket.connected = false;
        Qt.callLater(() => {
            if (!root.active || epoch !== root.socketEpoch)
                return;
            // Set transitional status before connecting; a synchronous local
            // linkUp may already have sent Subscribe and moved status forward.
            root.status = "connecting";
            socket.connected = true;
        });
    }

    function closeSocket() {
        root.socketEpoch++;
        retryTimer.stop();
        root.retryPending = false;
        if (socket)
            socket.connected = false;
        root.streamState = Tg.resetState();
        root.status = "idle";
    }

    function handleLine(line) {
        if (!root.active || !line || line.length === 0)
            return;
        const result = Tg.processLine(root.streamState, line);
        root.streamState = result.state;
        if (result.event)
            root.event(result.event);
        if (result.action === "retry") {
            root.status = "retrying";
            root.retryPending = true;
            retryTimer.interval = Math.max(1, Number(result.delayMs) || 100);
            retryTimer.restart();
        } else if (result.action === "reconnect") {
            root.retryPending = false;
            root.status = "reconnecting";
            root.openFreshSocket();
        } else if (result.action === "exhausted") {
            root.retryPending = false;
            root.status = "exhausted";
        } else if (result.state.phase === "initial") {
            root.status = "initial";
        } else if (result.state.phase === "live") {
            root.status = "live";
        }
    }

    // Called when NiriService re-registers trust after a request-socket
    // reconnect; restart an exhausted/scheduled retry without disturbing a
    // live stream or a request already in flight.
    function reassert() {
        if (!root.active)
            return;
        const phase = root.streamState.phase;
        if (phase === "exhausted" ||
                (phase === "awaitingReply" && root.retryPending)) {
            retryTimer.stop();
            root.retryPending = false;
            root.streamState = Tg.beginLink();
            if (socket.linkUp)
                root.sendSubscribe();
            else
                root.openFreshSocket();
        } else if (phase === "reconnecting") {
            retryTimer.stop();
            root.retryPending = false;
            root.openFreshSocket();
        }
    }

    onActiveChanged: {
        if (root.active) {
            if (root.socketPath.length === 0) {
                root.status = "unavailable";
                return;
            }
            retryTimer.stop();
            root.emitClear();
            root.streamState = Tg.resetState();
            root.openFreshSocket();
        } else {
            root.closeSocket();
            root.emitClear();
        }
    }

    Component.onDestruction: root.closeSocket()

    DCommon.DSocket {
        id: socket
        path: root.socketPath
        connected: false
        reconnectBaseMs: 200
        reconnectMaxMs: 2000

        onConnectionStateChanged: root.handleLink(socket.linkUp)

        parser: SplitParser {
            onRead: line => root.handleLine(line)
        }
    }

    Timer {
        id: retryTimer
        repeat: false
        onTriggered: {
            if (!root.active)
                return;
            if (!socket.linkUp) {
                root.retryPending = false;
                root.status = "disconnected";
                return;
            }
            root.retryPending = false;
            root.streamState = Tg.beginResubscribe(root.streamState);
            root.sendSubscribe();
        }
    }
}
