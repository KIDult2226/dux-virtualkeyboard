pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs.Common
import qs.Services
import qs.Modules.Plugins
import "fcitx-support.js" as FcitxSupport
import "show-gate.js" as ShowGate

PluginComponent {
    id: root

    readonly property bool pinnedOnStartup: pluginService ? pluginService.loadPluginData(pluginId, "pinnedOnStartup", false) : false
    property bool pinned: pinnedOnStartup
    property bool openRequested: false

    // Typed views onto the LazyLoader payloads: `item` is a plain QObject, so
    // these casts are what let show()/hide()/keyboardVisible type-check.
    readonly property KeyboardWindow dockedWindow: dockedLoader.item as KeyboardWindow
    readonly property FloatingKeyboardWindow floatingWindow: floatingLoader.item as FloatingKeyboardWindow
    readonly property bool keyboardOpen: !!(root.dockedWindow && root.dockedWindow.keyboardVisible) || !!(root.floatingWindow && root.floatingWindow.keyboardVisible)

    property var imeConnection: null
    // Every visibility decision goes through show-gate.js: automatic requests
    // are gated by the setting and by a physically attached keyboard; manual
    // ones never are. Keeping the rules in one JS module is what lets the Node
    // tests and the offscreen QML harness drive the exact code used here.
    readonly property bool autoShowNoKeyboard: pluginService ? pluginService.loadPluginData(pluginId, "autoShowNoKeyboard", true) !== false : true
    readonly property var showGate: ShowGate.createState()

    readonly property bool hasPhysicalKeyboard: keyboardDevices.hasPhysicalKeyboard
    readonly property bool keyboardProbed: keyboardDevices.probed

    KeyboardDevices {
        id: keyboardDevices
    }

    // Hotplug: connecting a keyboard suppresses automatic opens and closes a
    // keyboard that was opened automatically. A manual one stays. Disconnecting
    // only lifts the suppression; it never pops the keyboard by itself.
    Connections {
        target: keyboardDevices

        function onChanged() {
            ShowGate.setAutoEnabled(root.showGate, root.autoShowNoKeyboard);
            root.applyGate(ShowGate.setKeyboardState(root.showGate, keyboardDevices.probed, keyboardDevices.keyboardCount));
        }
    }

    onAutoShowNoKeyboardChanged: ShowGate.setAutoEnabled(root.showGate, root.autoShowNoKeyboard)

    // niri's text-input-v3 activation, forwarded by newer Dux. Unknown on
    // older shells: ignoreUnknownSignals keeps the fallback (Fcitx5 requests)
    // working and avoids a dynamic connection that could leak.
    Connections {
        target: NiriService
        ignoreUnknownSignals: true

        function onTextInputActiveChanged(active) {
            root.applyGate(ShowGate.textInputActiveChanged(root.showGate, active));
        }
    }

    function applyGate(gateResult) {
        if (!gateResult || !gateResult.action)
            return;
        if (gateResult.action === "open")
            root.openKeyboardNow(gateResult.manual === true);
        else if (gateResult.action === "close")
            root.closeKeyboardNow();
    }

    function requestAutoShow() {
        ShowGate.setAutoEnabled(root.showGate, root.autoShowNoKeyboard);
        root.applyGate(ShowGate.requestAuto(root.showGate));
    }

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
            if (!root)
                return;
            if (visible) {
                root.requestAutoShow();
                return;
            }
            // A false report arrives as soon as vkSetActive(true) reaches
            // fcitx5 with no preedit yet. It may cancel an automatic open that
            // has not happened yet, but it must never close an open keyboard.
            ShowGate.hideSignal(root.showGate);
        });
    }

    function setImeActive(value) {
        FcitxSupport.setActive(Fcitx5Service, value);
    }

    Component.onCompleted: {
        // Keyboard state is probed by KeyboardDevices; nothing opens the
        // keyboard at startup. Automatic opens only follow an explicit
        // request (Fcitx5) and only with no physical keyboard attached.
        ShowGate.setAutoEnabled(root.showGate, root.autoShowNoKeyboard);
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
        onItemChanged: if (root.openRequested && root.dockedWindow) root.dockedWindow.show()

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
                // A dock<->float swap destroys the old window after the new one
                // opened; a late close from it must not clear the live intent.
                if (!root.keyboardOpen) {
                    root.openRequested = false;
                    ShowGate.closed(root.showGate);
                }
                Qt.callLater(root.releaseIdleWindows);
            }
        }
    }

    LazyLoader {
        id: floatingLoader

        active: false
        onItemChanged: if (root.openRequested && root.floatingWindow) root.floatingWindow.show()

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
                // A dock<->float swap destroys the old window after the new one
                // opened; a late close from it must not clear the live intent.
                if (!root.keyboardOpen) {
                    root.openRequested = false;
                    ShowGate.closed(root.showGate);
                }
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
        openKeyboardNow(root.showGate.manual);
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

    // Manual entry points (pill, IPC, settings): always allowed, even with a
    // physical keyboard attached, and the gate marks the board as user-owned.
    function openKeyboard(manual) {
        root.applyGate(ShowGate.requestManualOpen(root.showGate));
    }

    function closeKeyboard() {
        ShowGate.requestManualClose(root.showGate);
        root.closeKeyboardNow();
    }

    // Applying a gate decision. These never change the gate's ownership.
    function openKeyboardNow(manual) {
        ShowGate.noteOpened(root.showGate);
        root.openRequested = true;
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

    function closeKeyboardNow() {
        root.openRequested = false;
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
            if (wantOpen && !root.keyboardOpen && !root.openRequested)
                root.openKeyboard(true);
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
            root.openKeyboard(true);
            return "VIRTUALKEYBOARD_OPENED";
        }

        function open(): string {
            root.openKeyboard(true);
            return "VIRTUALKEYBOARD_OPENED";
        }

        function dock(): string {
            root.pinned = false;
            if (root.keyboardOpen)
                Qt.callLater(root.switchWindowMode);
            return "DOCKED";
        }

        function float(): string {
            root.pinned = true;
            if (root.keyboardOpen)
                Qt.callLater(root.switchWindowMode);
            return "FLOATING";
        }

        function adjust(): string {
            keyboardBackend.adjustMode = !keyboardBackend.adjustMode;
            if (!root.keyboardOpen)
                root.openKeyboard(true);
            return keyboardBackend.adjustMode ? "ADJUST_ON" : "ADJUST_OFF";
        }

        function physicalKeyboard(): string {
            if (!root.keyboardProbed)
                return "UNKNOWN";
            return root.hasPhysicalKeyboard ? "YES" : "NO";
        }

        function keyboardCount(): string {
            return String(keyboardDevices.keyboardCount);
        }

        function keyboardNames(): string {
            return JSON.stringify(keyboardDevices.keyboardNames);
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

        function key(code: int): string {
            keyboardBackend.tap(code);
            return "TAPPED";
        }

        function select(index: int): string {
            FcitxSupport.selectCandidate(Fcitx5Service, index);
            return "SELECTED";
        }

        function state(): string {
            const fw = root.floatingWindow;
            const dw = root.dockedWindow;
            return JSON.stringify({
                pinned: root.pinned,
                openRequested: root.openRequested,
                keyboardOpen: root.keyboardOpen,
                dockedActive: dockedLoader.active,
                dockedItem: !!dockedLoader.item,
                dockedExists: !!dw,
                dockedVisible: dw ? dw.visible : null,
                dockedScreen: dw && dw.screen ? dw.screen.name : null,
                dockedW: dw ? dw.width : null,
                dockedH: dw ? dw.height : null,
                floatingActive: floatingLoader.active,
                floatingItem: !!floatingLoader.item,
                floatingExists: !!fw,
                floatingVisible: fw ? fw.visible : null,
                floatingScreen: fw && fw.screen ? fw.screen.name : null,
                floatingW: fw ? fw.width : null,
                floatingH: fw ? fw.height : null,
                floatingImplicitW: fw ? fw.implicitWidth : null,
                floatingImplicitH: fw ? fw.implicitHeight : null
            });
        }
    }

}
