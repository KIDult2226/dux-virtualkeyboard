pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs.Common
import qs.Services
import qs.Modules.Plugins
import "fcitx-support.js" as FcitxSupport

PluginComponent {
    id: root

    readonly property bool pinnedOnStartup: pluginService ? pluginService.loadPluginData(pluginId, "pinnedOnStartup", false) : false
    property bool pinned: pinnedOnStartup

    // Typed views onto the LazyLoader payloads: `item` is a plain QObject, so
    // these casts are what let show()/hide()/keyboardVisible type-check.
    readonly property KeyboardWindow dockedWindow: dockedLoader.item as KeyboardWindow
    readonly property FloatingKeyboardWindow floatingWindow: floatingLoader.item as FloatingKeyboardWindow
    readonly property bool keyboardOpen: !!(root.dockedWindow && root.dockedWindow.keyboardVisible) || !!(root.floatingWindow && root.floatingWindow.keyboardVisible)

    property var imeConnection: null

    KeyboardBackend {
        id: keyboardBackend

        pluginService: root.pluginService
        pluginId: root.pluginId
    }

    // ydotool is only a fallback; probing it does not load anything.
    function probeKeyBackend() {
        Proc.runCommand("virtualKeyboard.ydotoolCheck", ["sh", "-c", "command -v ydotool"], (stdout, exitCode) => {
            keyboardBackend.hasYdotool = exitCode === 0;
        }, 0, -1, root);
    }

    // The shell's virtual-keyboard API lands independently of this plugin, so
    // the signal is attached dynamically and simply never connects on an
    // older shell (candidate bar hidden, keys still work through ydotool).
    function connectIme() {
        if (root.imeConnection)
            return;
        const signal = FcitxSupport.signalObject(Fcitx5Service, "vkVisibilityRequested");
        if (!signal || typeof signal.connect !== "function")
            return;
        root.imeConnection = signal.connect(function (visible) {
            if (visible)
                root.openKeyboard();
            else
                root.closeKeyboard();
        });
    }

    function setImeActive(value) {
        FcitxSupport.setActive(Fcitx5Service, value);
    }

    Component.onCompleted: {
        root.probeKeyBackend();
        root.connectIme();
    }

    Component.onDestruction: {
        if (root.imeConnection)
            root.imeConnection.disconnect();
        root.setImeActive(false);
    }

    LazyLoader {
        id: dockedLoader

        active: false

        KeyboardWindow {
            backend: keyboardBackend
            onPinRequested: {
                root.pinned = true;
                Qt.callLater(root.switchWindowMode);
            }
            onKeyboardClosed: {
                PluginService.setGlobalVar(root.pluginId, "open", false);
                keyboardBackend.releaseAllKeys();
                root.setImeActive(false);
                Qt.callLater(root.releaseIdleWindows);
            }
        }
    }

    LazyLoader {
        id: floatingLoader

        active: false

        FloatingKeyboardWindow {
            backend: keyboardBackend
            onUnpinRequested: {
                root.pinned = false;
                Qt.callLater(root.switchWindowMode);
            }
            onKeyboardClosed: {
                PluginService.setGlobalVar(root.pluginId, "open", false);
                keyboardBackend.releaseAllKeys();
                root.setImeActive(false);
                Qt.callLater(root.releaseIdleWindows);
            }
        }
    }

    // Pin/unpin swaps which window class is showing the keyboard (docked
    // PanelWindow vs floating FloatingWindow -- two different Quickshell
    // window types, not a property toggle on one window). Unloading the
    // loader that owns the window currently running *its own* pinRequested/
    // unpinRequested handler needs to happen after that handler returns, not
    // from inside it -- hence the Qt.callLater at each call site landing
    // here rather than touching the loaders directly.
    function switchWindowMode() {
        // The window carrying the latched-modifier buttons is about to be
        // destroyed, so anything it is holding down has to come up first.
        keyboardBackend.releaseAllKeys();
        dockedLoader.active = false;
        floatingLoader.active = false;
        openKeyboard();
    }

    // Closing frees the window, but only once it is certain nothing reopened
    // it in the meantime -- this runs a tick after keyboardClosed, and a
    // toggle-spam or close-then-open in that gap would otherwise destroy the
    // window that was just created.
    function releaseIdleWindows() {
        if (root.keyboardOpen)
            return;
        dockedLoader.active = false;
        floatingLoader.active = false;
    }

    function openKeyboard() {
        if (root.pinned) {
            floatingLoader.active = true;
            if (root.floatingWindow)
                root.floatingWindow.show();
        } else {
            dockedLoader.active = true;
            if (root.dockedWindow)
                root.dockedWindow.show();
        }
        PluginService.setGlobalVar(root.pluginId, "open", true);
        root.setImeActive(true);
    }

    function closeKeyboard() {
        if (root.dockedWindow)
            root.dockedWindow.hide();
        if (root.floatingWindow)
            root.floatingWindow.hide();
        root.setImeActive(false);
    }

    Connections {
        target: PluginService

        function onGlobalVarChanged(pluginId, varName) {
            if (pluginId !== root.pluginId || varName !== "open")
                return;
            const wantOpen = PluginService.getGlobalVar(root.pluginId, "open", false);
            if (wantOpen && !root.keyboardOpen)
                root.openKeyboard();
            else if (!wantOpen && root.keyboardOpen)
                root.closeKeyboard();
        }
    }

    IpcHandler {
        target: "virtualKeyboard"

        function toggle(): string {
            if (root.keyboardOpen) {
                root.closeKeyboard();
                return "VIRTUALKEYBOARD_CLOSED";
            }
            root.openKeyboard();
            return "VIRTUALKEYBOARD_OPENED";
        }

        function open(): string {
            root.openKeyboard();
            return "VIRTUALKEYBOARD_OPENED";
        }

        function close(): string {
            root.closeKeyboard();
            return "VIRTUALKEYBOARD_CLOSED";
        }

        // Full <-> split without opening the settings page.
        function layout(mode: string): string {
            if (mode === "full" || mode === "split")
                keyboardBackend.layoutMode = mode;
            else
                keyboardBackend.toggleLayoutMode();
            return keyboardBackend.layoutMode.toUpperCase();
        }
    }
}
