pragma Singleton
import QtQuick

QtObject {
    property bool isConnected: true
    property var capabilities: ["virtualkeyboard", "clipboard"]
    property var requests: []
    property var copyResponder: null

    function reset() {
        requests = [];
        isConnected = true;
        capabilities = ["virtualkeyboard", "clipboard"];
        copyResponder = null;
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
