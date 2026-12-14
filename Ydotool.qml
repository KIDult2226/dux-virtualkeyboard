import QtQuick
import Quickshell.Io
import "keyboard-backend.js" as Backend

// ydotool fallback: raw Linux input events through `ydotool key`, for shells
// without the virtualkeyboard capability. Modifier/shift latch state lives in
// KeyboardBackend, which is the object the keys talk to.
Item {
    id: root

    function press(keycode) {
        root.enqueue([keycode + ":1"]);
    }

    function release(keycode) {
        root.enqueue([keycode + ":0"]);
    }

    function tap(keycode) {
        root.enqueue([keycode + ":1", keycode + ":0"]);
    }

    readonly property var enqueue: Backend.orderedSender((args, done) => {
        const proc = ydotoolProcess.createObject(root, {
            command: ["ydotool", "key"].concat(args),
            finished: done
        }) as Process;
        proc.running = true;
    })

    Component {
        id: ydotoolProcess

        Process {
            required property var finished

            onExited: exitCode => {
                if (exitCode !== 0)
                    console.warn("virtualKeyboard: ydotool exited", exitCode);
                finished();
                destroy();
            }
        }
    }
}
