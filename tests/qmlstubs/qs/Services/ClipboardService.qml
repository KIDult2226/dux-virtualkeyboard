pragma Singleton
import QtQuick

QtObject {
    property int pasteCount: 0

    function sendPasteKeystroke() {
        pasteCount++;
    }
}
