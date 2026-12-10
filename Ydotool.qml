import QtQuick
import Quickshell.Io

// ydotool fallback: raw Linux input events through `ydotool key`, for shells
// without the virtualkeyboard capability. Modifier/shift latch state lives in
// KeyboardBackend, which is the object the keys talk to.
Item {
    id: root

    function press(keycode) {
        spawn(keycode + ":1");
    }

    function release(keycode) {
        spawn(keycode + ":0");
    }

    function spawn(arg) {
        const proc = ydotoolProcess.createObject(root, {
            "keyArg": arg
        }) as Process;
        proc.running = true;
    }

    Component {
        id: ydotoolProcess

        Process {
            property string keyArg: ""

            command: ["ydotool", "key", keyArg]

            onExited: exitCode => {
                if (exitCode !== 0)
                    console.warn("virtualKeyboard: ydotool exited", exitCode, "-", keyArg);
                destroy();
            }
        }
    }
}
