pragma Singleton
import QtQuick

QtObject {
    function runCommand(id, command, callback, debounceMs, timeoutMs, owner) {
        if (callback)
            callback("", 1);
    }
}
