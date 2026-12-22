pragma Singleton
import QtQuick

QtObject {
    property bool isConnected: true
    property var capabilities: ["virtualkeyboard", "clipboard"]
    property var requests: []
    property var copyResponder: null
    property var dbusCallResponder: null
    property var dbusSubscriptions: []
    property int dbusSubscriptionSeq: 0
    signal connectionStateChanged
    signal dbusSignalReceived(string subscriptionId, var data)

    function reset() {
        requests = [];
        isConnected = true;
        capabilities = ["virtualkeyboard", "clipboard"];
        copyResponder = null;
        dbusCallResponder = null;
        dbusSubscriptions = [];
        dbusSubscriptionSeq = 0;
    }

    function dbusSubscribe(bus, sender, path, iface, member, callback) {
        dbusSubscriptionSeq += 1;
        const subscriptionId = "stub-" + dbusSubscriptionSeq;
        dbusSubscriptions = dbusSubscriptions.concat([{
            subscriptionId: subscriptionId,
            bus: bus,
            sender: sender || "",
            path: path || "",
            interface: iface || "",
            member: member || ""
        }]);
        if (callback) {
            callback({
                ok: true,
                result: { subscriptionId: subscriptionId }
            });
        }
    }

    function dbusUnsubscribe(subscriptionId, callback) {
        dbusSubscriptions = dbusSubscriptions.filter(s => s.subscriptionId !== subscriptionId);
        if (callback)
            callback({ ok: true });
    }

    function dbusCall(bus, dest, path, iface, method, args, callback) {
        requests = requests.concat([{
            method: "dbus.call",
            params: { bus: bus, dest: dest, path: path, interface: iface, method: method, args: args }
        }]);
        let response = { ok: true, result: { values: [] } };
        if (typeof dbusCallResponder === "function")
            response = dbusCallResponder(bus, dest, path, iface, method, args) || response;
        if (callback)
            callback(response);
    }

    function sendRequest(method, params, callback) {
        requests = requests.concat([{ method: method, params: params }]);
        let response = { ok: true };
        if (method === "clipboard.copy" && copyResponder) {
            const handled = copyResponder(params, callback);
            if (handled === true)
                return;
            response = handled || response;
        }
        if (callback)
            callback(response);
    }
}
