pragma Singleton
import QtQuick

QtObject {
    property var commands: []

    function reset() {
        commands = [];
    }

    function record(command) {
        commands = commands.concat([command]);
    }
}
