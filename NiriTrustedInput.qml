pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs.DCommon.Common as DCommon
import "niri-compat.js" as NiriCompat
import "text-input-geometry.js" as Tg

// Minimal same-process IPC connection whose only purpose is to register this
// layer namespace as a trusted local input surface and read niri's real reply.
// NiriService.send is one-way and cannot tell Ok from Err. Trust is owned by
// this connection: closing it (hide/destroy/link loss) clears the compositor
// entry; a rejection fails closed and is not retried in a loop.
Item {
    id: root

    property bool active: false
    property string socketPath: ""
    readonly property string namespace: NiriCompat.TRUSTED_INPUT_NAMESPACE
    property bool trusted: false
    property bool rejected: false
    property bool awaitingReply: false
    property string status: "idle"
    property int socketEpoch: 0

    function closeSocket() {
        root.socketEpoch++;
        root.awaitingReply = false;
        if (root.trusted || root.status !== "idle") {
            root.trusted = false;
        }
        if (socket)
            socket.connected = false;
        root.status = "idle";
    }

    function openFreshSocket() {
        root.socketEpoch++;
        const epoch = root.socketEpoch;
        root.awaitingReply = false;
        if (!root.active || root.rejected || root.socketPath.length === 0) {
            root.status = "unavailable";
            return;
        }
        root.status = "connecting";
        socket.connected = false;
        Qt.callLater(() => {
            if (!root.active || root.rejected || epoch !== root.socketEpoch)
                return;
            // A real local unix connect can complete synchronously inside this
            // assignment (linkUp -> sendTrust); set the transitional status
            // before connecting so it never overwrites awaitingReply.
            root.status = "connecting";
            socket.connected = true;
        });
    }

    function sendTrust() {
        if (!root.active || root.rejected || !socket.linkUp)
            return;
        root.awaitingReply = true;
        socket.send(NiriCompat.trustedInputRequest(true));
        root.status = "awaitingReply";
    }

    function handleLink(up) {
        if (!root.active || root.rejected) {
            root.trusted = false;
            root.awaitingReply = false;
            return;
        }
        if (up) {
            root.sendTrust();
            return;
        }
        root.trusted = false;
        root.awaitingReply = false;
        root.status = "disconnected";
    }

    function handleLine(line) {
        if (!root.active || root.rejected || !line || line.length === 0)
            return;
        // Gate on the explicit pending-reply flag, not the transitional status
        // text: synchronous linkUp during socket.connected must not drop Ok.
        if (!root.awaitingReply)
            return;
        root.awaitingReply = false;
        const reply = Tg.parseReply(line);
        if (reply && reply.kind === "ok") {
            root.trusted = true;
            root.status = "trusted";
            return;
        }
        // Err or an unexpected/invalid reply: fail closed and stop this
        // connection. A later keyboard show may try once again; no loop.
        root.trusted = false;
        root.rejected = true;
        root.status = reply && reply.kind === "error" ? "rejected" : "error";
        if (socket)
            socket.connected = false;
    }

    function reassert() {
        if (!root.active || root.rejected)
            return;
        if (root.status === "disconnected" || root.status === "unavailable")
            root.openFreshSocket();
    }

    onActiveChanged: {
        if (root.active) {
            root.rejected = false;
            root.trusted = false;
            root.openFreshSocket();
        } else {
            root.rejected = false;
            root.closeSocket();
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
}
