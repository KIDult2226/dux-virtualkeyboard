pragma Singleton
import QtQuick

QtObject {
    function getPluginPath(id) {
        return "/tmp/virtualKeyboard";
    }
}
