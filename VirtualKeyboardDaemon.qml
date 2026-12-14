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
    // Incremented whenever a pending dock/float swap is cancelled or replaced.
    // A late timer/callLater from an older swap must never open a new surface.
    property int modeSwitchSerial: 0
    // Detach seed and remembered home, both in the frame the two keyboard
    // windows share: x from the window's left edge, y is the card's top as a
    // distance from the window's bottom edge (the Dock's top). A negative y
    // means "nothing remembered".
    property point floatingSeed: Qt.point(0, -1)
    property point floatingHome: Qt.point(-1, -1)

    // Typed views onto the LazyLoader payloads: `item` is a plain QObject, so
    // these casts are what let show()/hide()/keyboardVisible type-check.
    readonly property KeyboardWindow dockedWindow: dockedLoader.item as KeyboardWindow
    readonly property FloatingKeyboardWindow floatingWindow: floatingLoader.item as FloatingKeyboardWindow
    readonly property bool keyboardOpen: !!(root.dockedWindow && root.dockedWindow.keyboardVisible) || !!(root.floatingWindow && root.floatingWindow.keyboardVisible)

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

        // The user tapped the same text field again. This is distinct from
        // Fcitx's empty-preedit echo: it clears a manual dismissal and goes
        // back through the normal gate, so a closed board can reopen for the
        // same edit without a focus bounce.
        function onTextInputRetapped() {
            root.applyGate(ShowGate.retapped(root.showGate));
        }
    }

    function detachToFloat(left, topFromBottom) {
        root.floatingSeed = Qt.point(left, topFromBottom);
        root.pinned = true;
        if (root.keyboardOpen)
            Qt.callLater(root.switchWindowMode);
        else
            root.openKeyboardNow(true);
    }

    function applyGate(gateResult) {
        if (!gateResult || !gateResult.action)
            return;
        if (gateResult.action === "open") {
            // A second open can claim a visible board, not add another surface.
            // A board that is playing its hide animation is revived in place:
            // a retap right after a manual close must not be swallowed by the
            // short exit transition.
            if (root.openRequested) {
                if (root.dockedWindow?.closing) {
                    root.dockedWindow.show();
                    // A close reversed into an open must land in the mode
                    // the user has since requested (dock/float may have been
                    // issued during the exit).
                    if (root.pinned)
                        Qt.callLater(root.switchWindowMode);
                } else if (root.floatingWindow?.closing) {
                    root.floatingWindow.show();
                    if (!root.pinned)
                        Qt.callLater(root.switchWindowMode);
                }
                return;
            }
            const dock = !gateResult.manual && root.pluginService?.loadPluginData(root.pluginId, "dockOnAutoShow", false);
            root.openKeyboardNow(root.pinned && !dock);
        } else if (gateResult.action === "close") {
            root.closeKeyboardNow();
        }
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

    Connections {
        target: Fcitx5Service
        ignoreUnknownSignals: true

        function onVkVisibilityRequested(visible) {
            if (visible)
                root.requestAutoShow();
            else
                ShowGate.hideSignal(root.showGate);
        }
    }

    function setImeActive(value) {
        FcitxSupport.setActive(Fcitx5Service, value);
    }

    Component.onCompleted: {
        ShowGate.setAutoEnabled(root.showGate, root.autoShowNoKeyboard);
        root.probeKeyBackend();
    }

    Component.onDestruction: {
        if (root.openRequested)
            keyboardBackend.releaseAllKeys();
        root.setImeActive(false);
    }

    function finishClose() {
        // A late signal from the previous window must not close its replacement.
        if (root.keyboardOpen)
            return;
        root.openRequested = false;
        ShowGate.closed(root.showGate);
        PluginService.setGlobalVar(root.pluginId, "open", false);
        keyboardBackend.releaseAllKeys();
        root.setImeActive(false);
        Qt.callLater(root.releaseIdleWindows);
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
            onDetachRequested: (left, topFromBottom) => root.detachToFloat(left, topFromBottom)
            onHideStarted: (manual) => {
                root.cancelModeSwitch();
                if (manual)
                    ShowGate.requestManualClose(root.showGate);
            }
            onKeyboardClosed: root.finishClose()
        }
    }

    LazyLoader {
        id: floatingLoader

        active: false
        onItemChanged: if (root.openRequested && root.floatingWindow) root.floatingWindow.show()

        FloatingKeyboardWindow {
            backend: keyboardBackend
            seedPoint: root.floatingSeed
            homePoint: root.floatingHome
            onPositionSettled: (x, y) => {
                root.floatingHome = Qt.point(x, y);
                root.floatingSeed = Qt.point(0, -1);
            }
            onUnpinRequested: {
                root.pinned = false;
                Qt.callLater(root.switchWindowMode);
            }
            onHideStarted: (manual) => {
                root.cancelModeSwitch();
                if (manual)
                    ShowGate.requestManualClose(root.showGate);
            }
            onKeyboardClosed: root.finishClose()
        }
    }

    function isWindowClosing() {
        return !!(root.dockedWindow?.closing || root.floatingWindow?.closing)
    }

    // Stop a pending swap and restore the docked reservation if that swap had
    // already dropped it. This is safe while a window is merely closing.
    function cancelModeSwitch() {
        root.modeSwitchSerial += 1;
        modeSwapTimer.stop();
        const docked = root.dockedWindow;
        if (docked && docked.releaseZone && !docked.closing)
            docked.restoreReservation();
    }

    // Defer the swap until the emitting surface's pin handler has returned.
    function switchWindowMode() {
        // A swap is a transition between two visible surfaces. If a close
        // started (or the window is already closing), never resurrect it: the
        // close owns the exit and a later open chooses the current mode fresh.
        if (!root.openRequested || root.isWindowClosing())
            return;
        const wantFloating = root.pinned;
        const dockedOpen = !!(root.dockedWindow && root.dockedWindow.keyboardVisible
                              && !root.dockedWindow.closing);
        const floatingOpen = !!(root.floatingWindow && root.floatingWindow.keyboardVisible
                                && !root.floatingWindow.closing);
        // Reversing dock/float before the callLater/timer runs must cancel the
        // older swap, not tear down the surface that is already the target.
        root.cancelModeSwitch();
        if ((wantFloating && floatingOpen && !dockedOpen)
                || (!wantFloating && dockedOpen && !floatingOpen))
            return;
        const serial = root.modeSwitchSerial;
        // The window carrying the latched-modifier buttons is about to be
        // destroyed, so anything it is holding down has to come up first.
        keyboardBackend.releaseAllKeys();
        if (root.floatingWindow)
            root.floatingWindow.reportSettled();
        // Towards the floating surface the docked reservation has to be gone
        // *before* the replacement maps. Smithay arranges the work area on the
        // commit that changes the zone, so this drops the zone and lets one
        // frame pass: the card is still on screen the whole time, and the
        // seeded position is measured against the Dock's edge, not against the
        // still-reserved one.
        if (wantFloating && root.dockedWindow) {
            root.dockedWindow.releaseReservation();
            modeSwapTimer.serial = serial;
            modeSwapTimer.restart();
            return;
        }
        root.finishWindowModeSwitch(serial);
    }

    function finishWindowModeSwitch(serial) {
        if (serial !== undefined && serial !== root.modeSwitchSerial)
            return;
        if (!root.openRequested || root.isWindowClosing())
            return;
        dockedLoader.active = false;
        floatingLoader.active = false;
        root.openKeyboardNow(root.pinned);
    }

    // One compositor frame: long enough for the zone commit to be arranged,
    // short enough that the released card is still where the finger left it.
    Timer {
        id: modeSwapTimer

        property int serial: 0

        interval: 32
        repeat: false
        onTriggered: root.finishWindowModeSwitch(modeSwapTimer.serial)
    }

    // Closing frees the window, but only once it is certain nothing reopened
    // it in the meantime -- this runs a tick after keyboardClosed, and a
    // toggle-spam or close-then-open in that gap would otherwise destroy the
    // window that was just created.
    function releaseIdleWindows() {
        if (root.openRequested)
            return;
        dockedLoader.active = false;
        floatingLoader.active = false;
    }

    // Manual entry points (pill, IPC, settings): always allowed, even with a
    // physical keyboard attached, and the gate marks the board as user-owned.
    function openKeyboard() {
        root.applyGate(ShowGate.requestManualOpen(root.showGate));
    }

    function closeKeyboard() {
        ShowGate.requestManualClose(root.showGate);
        root.closeKeyboardNow();
    }

    // Applying a gate decision. These never change the gate's ownership.
    function openKeyboardNow(floating: bool) {
        ShowGate.noteOpened(root.showGate);
        root.openRequested = true;
        if (floating) {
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
        // Programmatic closes pass manual=false: the gate has already been
        // updated by whatever asked for the close (focus loss, hotplug, or the
        // manual IPC path). Only a hide started by the card's own button /
        // Escape marks an extra manual dismissal.
        // A close supersedes any pending dock/float swap; otherwise the 32ms
        // timer (or a queued callLater) can fire while the exit animation is
        // still running and call openKeyboardNow() again.
        root.cancelModeSwitch();
        if (root.dockedWindow?.keyboardVisible)
            root.dockedWindow.hide(false);
        else if (root.floatingWindow?.keyboardVisible)
            root.floatingWindow.hide(false);
        else
            root.finishClose();
    }

    Connections {
        target: PluginService

        function onGlobalVarChanged(pluginId, varName) {
            if (pluginId !== root.pluginId || varName !== "open")
                return;
            const wantOpen = PluginService.getGlobalVar(root.pluginId, "open", false);
            if (wantOpen && !root.keyboardOpen && !root.openRequested)
                root.openKeyboard();
            else if (!wantOpen && root.openRequested)
                root.closeKeyboard();
        }
    }

    IpcHandler {
        target: "virtualKeyboard"

        function toggle(): string {
            if (root.openRequested) {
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
                root.openKeyboard();
            return keyboardBackend.adjustMode ? "ADJUST_ON" : "ADJUST_OFF";
        }

        function rescanKeyboards(): string {
            keyboardDevices.rescan();
            return "RESCAN_REQUESTED";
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
                pinned: root.openRequested ? floatingLoader.active : root.pinned,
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
