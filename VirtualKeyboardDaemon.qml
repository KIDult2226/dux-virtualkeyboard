pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs.Common
import qs.Services
import qs.Modules.Plugins
import "fcitx-support.js" as FcitxSupport
import "show-gate.js" as ShowGate
import "niri-compat.js" as NiriCompat
import "wayland-ime-apps.js" as WaylandImeApps

PluginComponent {
    id: root

    readonly property bool pinnedOnStartup: pluginService ? pluginService.loadPluginData(pluginId, "pinnedOnStartup", true) : true
    property bool pinned: pinnedOnStartup
    property bool floating: true
    property bool openRequested: false
    property bool editingText: false
    // Toolbar / pinnedOnStartup only change the position profile (floating vs
    // fixed at the bottom). The bottom exclusive area is a separate opt-in;
    // only an automatic open with dedicatedOnAutoShow=true starts a reserved
    // session, and any user move / toolbar toggle drops it for this session.
    property bool dedicatedSession: false
    readonly property bool dedicatedOnAutoShow: pluginService ? pluginService.loadPluginData(pluginId, "dedicatedOnAutoShow", false) === true : false
    readonly property bool reserveEdge: ShowGate.reserveActive(root.dedicatedSession, root.floating)
    property string lastCloseReason: ""
    property int closeSeq: 0
    property real lastCloseAt: 0
    property bool liftSupported: false
    property int boardRebuilds: 0
    property bool trustedInputSupported: false
    property bool textInputGeometrySupported: false
    property bool capsProbed: false
    property string imeFocusSubscriptionId: ""
    property string imeRetapSubscriptionId: ""
    property var waylandImeAutoShowApps: WaylandImeApps.defaultAppIds()
    property bool waylandTextInputActive: false
    property bool imeTextInputActive: false
    readonly property KeyboardWindow board: loader.item as KeyboardWindow
    readonly property bool keyboardOpen: !!root.board?.keyboardVisible
    readonly property bool blocked: NiriService.textInputBlocked === true
    readonly property int focusedId: root.openRequested ? (NiriService.windows.find(w => w.is_focused)?.id ?? -1) : -1
    readonly property string overlayScreen: root.keyboardOpen ? (root.board?.screen?.name ?? "") : ""
    onOverlayScreenChanged: PluginService.setGlobalVar(root.pluginId, "overlayScreen", root.overlayScreen)
    onBlockedChanged: {
        if (!root.blocked)
            return;
        root.waylandTextInputActive = false;
        root.imeTextInputActive = false;
        imeFocusLostTimer.stop();
        root.editingText = false;
        root.updateTouchRetapWatcher();
        if (root.openRequested)
            root.closeKeyboard("blocked");
    }
    onImeTextInputActiveChanged: root.updateTouchRetapWatcher()
    onKeyboardOpenChanged: root.updateTouchRetapWatcher()
    onOpenRequestedChanged: root.updateTouchRetapWatcher()
    onFocusedIdChanged: if (root.keyboardOpen && !root.board.closing) root.resetInput()

    Connections {
        target: root

        function onPluginServiceChanged() {
            root.loadWaylandImeAutoShowApps();
        }
    }

    Connections {
        target: root.pluginService
        enabled: root.pluginService !== null

        function onPluginDataChanged(changedPluginId) {
            if (changedPluginId === root.pluginId)
                root.loadWaylandImeAutoShowApps();
        }
    }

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
            root.applyGate(ShowGate.setKeyboardState(root.showGate, keyboardDevices.probed, keyboardDevices.keyboardCount), "keyboard_state");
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
            root.waylandTextInputActive = active === true;
            if (root.waylandTextInputActive) {
                root.editingText = true;
                root.applyGate(ShowGate.textInputActiveChanged(root.showGate, true), "text_input_active");
            } else {
                root.syncTextInputActive("text_input_inactive");
            }
        }

        // The user tapped the same text field again. This is distinct from
        // Fcitx's empty-preedit echo: it clears a manual dismissal and goes
        // back through the normal gate, so a closed board can reopen for the
        // same edit without a focus bounce.
        function onTextInputRetapped() {
            root.applyGate(ShowGate.retapped(root.showGate), "retap");
        }
    }

    function syncTextInputActive(reason) {
        const active = root.waylandTextInputActive || root.imeTextInputActive;
        if (active) {
            root.editingText = true;
            if (!root.showGate.textInputActive)
                root.applyGate(ShowGate.textInputActiveChanged(root.showGate, true), reason || "text_input_active");
            return;
        }
        root.editingText = false;
        if (root.keyboardOpen)
            root.resetInput();
        root.applyGate(ShowGate.textInputActiveChanged(root.showGate, false), reason || "text_input_inactive");
    }

    // Fcitx5's focus bridge broadcasts FocusChanged for every input context,
    // including XWayland/XIM/Fcitx4 clients such as WPS that never speak
    // Wayland text-input-v3. A short release debounce avoids closing and
    // reopening the keyboard when Fcitx5 moves focus between two fields in the
    // same focus group.
    function onImeTextInputActivated(reason) {
        imeFocusLostTimer.stop();
        root.imeTextInputActive = true;
        root.editingText = true;
        root.applyGate(ShowGate.textInputActivated(root.showGate), reason || "ime_text_input");
    }

    function onImeRetapped() {
        if (!root.imeTextInputActive)
            return;
        root.editingText = true;
        root.applyGate(ShowGate.retapped(root.showGate), "ime_retap");
    }

    function loadWaylandImeAutoShowApps() {
        const saved = root.pluginService
            ? root.pluginService.loadPluginData(root.pluginId, "waylandImeAutoShowApps", WaylandImeApps.defaultAppIds())
            : WaylandImeApps.defaultAppIds();
        root.waylandImeAutoShowApps = WaylandImeApps.normalizeAppIds(saved);
    }

    function isImeContextAllowed(frontend, program) {
        const focused = (NiriService.windows ?? []).find(window => window.is_focused);
        return WaylandImeApps.isContextAllowed(frontend, root.waylandImeAutoShowApps, program, focused?.app_id);
    }

    function touchRetapNeeded() {
        return root.imeTextInputActive && !root.keyboardOpen && !root.openRequested && !root.blocked;
    }

    function updateTouchRetapWatcher() {
        if (root.touchRetapNeeded()) {
            if (!touchRetapWatcher.running && !touchRetapRestartTimer.running)
                touchRetapWatcher.running = true;
            return;
        }
        touchRetapRestartTimer.stop();
        if (touchRetapWatcher.running)
            touchRetapWatcher.running = false;
    }

    function onImeTapRetapped() {
        if (!root.touchRetapNeeded())
            return;
        root.editingText = true;
        root.applyGate(ShowGate.retapped(root.showGate), "ime_touch_retap");
    }

    function clearImeTextInput(reason) {
        imeFocusLostTimer.stop();
        if (!root.imeTextInputActive)
            return;
        root.imeTextInputActive = false;
        root.syncTextInputActive(reason || "ime_text_input_inactive");
    }

    function scheduleImeTextInputRelease() {
        if (!root.imeTextInputActive)
            return;
        imeFocusLostTimer.restart();
    }

    function ensureImeFocusSubscription() {
        if (!DMSService.isConnected || typeof DMSService.dbusSubscribe !== "function")
            return;
        if (root.imeFocusSubscriptionId === "") {
            root.imeFocusSubscriptionId = "pending";
            DMSService.dbusSubscribe("session", "org.fcitx.Fcitx5", "",
                "org.dux.ImeFocus1", "FocusChanged", response => {
                    if (response && !response.error && response.result && response.result.subscriptionId)
                        root.imeFocusSubscriptionId = String(response.result.subscriptionId);
                    else
                        root.imeFocusSubscriptionId = "";
                });
        }
        if (root.imeRetapSubscriptionId === "") {
            root.imeRetapSubscriptionId = "pending";
            DMSService.dbusSubscribe("session", "org.fcitx.Fcitx5", "",
                "org.dux.ImeFocus1", "Retapped", response => {
                    if (response && !response.error && response.result && response.result.subscriptionId)
                        root.imeRetapSubscriptionId = String(response.result.subscriptionId);
                    else
                        root.imeRetapSubscriptionId = "";
                });
        }
    }

    function handleImeDbusSignal(subscriptionId, data) {
        if (!subscriptionId)
            return;
        if (subscriptionId === root.imeRetapSubscriptionId) {
            const retapBody = data ? data.body : null;
            const retapFrontend = Array.isArray(retapBody) ? String(retapBody[0] ?? "") : "";
            const retapProgram = Array.isArray(retapBody) ? String(retapBody[1] ?? "") : "";
            if (!root.isImeContextAllowed(retapFrontend, retapProgram)) {
                root.clearImeTextInput("ime_wayland_app_not_allowed");
                return;
            }
            root.onImeRetapped();
            return;
        }
        if (subscriptionId !== root.imeFocusSubscriptionId)
            return;
        const body = data ? data.body : null;
        const active = Array.isArray(body) ? body[0] === true : body === true;
        const frontend = Array.isArray(body) ? String(body[1] ?? "") : "";
        const program = Array.isArray(body) ? String(body[2] ?? "") : "";
        if (active && !root.isImeContextAllowed(frontend, program)) {
            root.clearImeTextInput("ime_wayland_app_not_allowed");
            return;
        }
        if (active)
            root.onImeTextInputActivated("ime_text_input");
        else if (root.isImeContextAllowed(frontend, program))
            root.scheduleImeTextInputRelease();
    }

    function handleDmsConnectionChanged() {
        if (!DMSService.isConnected) {
            root.imeFocusSubscriptionId = "";
            root.imeRetapSubscriptionId = "";
            return;
        }
        root.ensureImeFocusSubscription();
    }

    Timer {
        id: imeFocusLostTimer
        interval: 80
        repeat: false
        onTriggered: root.clearImeTextInput("ime_focus_out")
    }

    Process {
        id: touchRetapWatcher
        running: false
        command: ["python3", "-B", PluginService.getPluginPath("virtualKeyboard") + "/touch-retap.py"]
        stdout: SplitParser {
            onRead: line => {
                if (line === "tap")
                    root.onImeTapRetapped();
            }
        }
        onExited: {
            if (root.touchRetapNeeded())
                touchRetapRestartTimer.restart();
        }
    }

    Timer {
        id: touchRetapRestartTimer
        interval: 1500
        repeat: false
        onTriggered: root.updateTouchRetapWatcher()
    }

    function dropReserve() {
        if (root.dedicatedSession)
            root.dedicatedSession = false;
    }

    function setFloating(value) {
        // Choosing either regular position mode (fixed at the bottom or
        // floating) ends an exclusive-area session immediately.
        const mode = ShowGate.choosePosition(value);
        root.dedicatedSession = mode.dedicated;
        root.pinned = mode.floating;
        if (root.floating === mode.floating)
            return;
        keyboardBackend.cancelPendingInput();
        root.floating = mode.floating;
    }

    function resetInput() {
        keyboardBackend.releaseAllKeys();
        root.board?.clearInput();
        keyboardBackend.setPage("letters");
    }

    function applyGate(gateResult, reason) {
        if (!gateResult || !gateResult.action)
            return;
        if (gateResult.action === "open") {
            root.probeCapabilities();
            if (root.blocked) {
                ShowGate.requestManualClose(root.showGate);
                return;
            }
            if (!root.openRequested) {
                root.boardRebuilds = 0;
                // Historical `dockOnAutoShow` is intentionally not migrated:
                // older installs can still carry it as true and it must not
                // force the new zero-reservation overlay back into docked mode.
                // Only the explicit dedicatedOnAutoShow opt-in starts a
                // reserved edge, and only for an automatic open.
                const mode = ShowGate.openMode(gateResult.manual, root.pinned, root.dedicatedOnAutoShow);
                root.dedicatedSession = mode.dedicated;
                root.floating = mode.floating;
                root.openRequested = true;
                loader.active = true;
                PluginService.setGlobalVar(root.pluginId, "open", true);
                root.setImeActive(true);
            }
            ShowGate.noteOpened(root.showGate);
            root.board?.show();
        } else if (gateResult.action === "close") {
            root.closeKeyboardNow(reason || "gate_close");
        }
    }

    // Read-only capability probe for the two niri fork features used by the
    // default overlay: visual-only SetWindowLift and trusted non-focusable
    // keyboard input. The requests themselves only travel on the persistent
    // NiriService socket.
    function probeCapabilities() {
        if (root.capsProbed || !CompositorService.isNiri)
            return;
        root.capsProbed = true;
        Proc.runCommand("virtualKeyboard.niriCaps", ["niri", "msg", "--json", "capabilities"], (stdout, exitCode) => {
            const caps = NiriCompat.parseCapabilities(stdout, exitCode);
            root.liftSupported = caps.lift;
            root.trustedInputSupported = caps.trustedInput;
            root.textInputGeometrySupported = caps.textInputGeometry;
        }, 0, -1, root);
    }

    function requestAutoShow() {
        ShowGate.setAutoEnabled(root.showGate, root.autoShowNoKeyboard);
        root.applyGate(ShowGate.requestAuto(root.showGate), "auto_request");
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

    Connections {
        target: DMSService
        ignoreUnknownSignals: true

        function onConnectionStateChanged() {
            root.handleDmsConnectionChanged();
        }

        function onDbusSignalReceived(subscriptionId, data) {
            root.handleImeDbusSignal(subscriptionId, data);
        }
    }

    function setImeActive(value) {
        FcitxSupport.setActive(Fcitx5Service, value);
    }

    Component.onCompleted: {
        root.loadWaylandImeAutoShowApps();
        ShowGate.setAutoEnabled(root.showGate, root.autoShowNoKeyboard);
        root.probeKeyBackend();
        root.probeCapabilities();
        root.ensureImeFocusSubscription();
        // The board is created on first open: a PanelWindow built before the
        // shell window manager is ready stays unmapped when it is later shown.
    }

    Component.onDestruction: {
        imeFocusLostTimer.stop();
        touchRetapRestartTimer.stop();
        if (touchRetapWatcher.running)
            touchRetapWatcher.running = false;
        if (typeof DMSService.dbusUnsubscribe === "function") {
            if (root.imeFocusSubscriptionId !== "" &&
                    root.imeFocusSubscriptionId !== "pending")
                DMSService.dbusUnsubscribe(root.imeFocusSubscriptionId);
            if (root.imeRetapSubscriptionId !== "" &&
                    root.imeRetapSubscriptionId !== "pending")
                DMSService.dbusUnsubscribe(root.imeRetapSubscriptionId);
        }
        if (root.openRequested) {
            root.noteClose("destruction");
            keyboardBackend.releaseAllKeys();
            PluginService.setGlobalVar(root.pluginId, "overlayScreen", "");
            PluginService.setGlobalVar(root.pluginId, "open", false);
        }
        root.dedicatedSession = false;
        root.setImeActive(false);
        root.board?.clearTrustedInput();
    }

    function finishClose() {
        // Release trusted input and geometry before hiding; the window itself
        // stays loaded after its first use so reopening does not rebuild the
        // entire key grid and layer surface on the focus-change path.
        root.board?.clearTrustedInput();
        root.openRequested = false;
        root.dedicatedSession = false;
        ShowGate.closed(root.showGate);
        PluginService.setGlobalVar(root.pluginId, "open", false);
        root.setImeActive(false);
    }

    // A PanelWindow created before the shell window manager was ready never
    // maps, and later show() calls only flip its visible flag. Rebuild when
    // the first frame never arrives.
    function showLoadedBoard() {
        if (!root.openRequested)
            return;
        const board = loader.item as KeyboardWindow;
        if (board)
            board.show();
    }

    function rebuildUnmappedBoard() {
        const board = loader.item as KeyboardWindow;
        if (!root.openRequested || !board || board.layerReady || board.closing)
            return;
        if (root.boardRebuilds >= 6) {
            console.warn("virtualKeyboard: board layer did not map after retries");
            loader.active = false;
            root.finishClose();
            return;
        }
        root.boardRebuilds += 1;
        console.warn("virtualKeyboard: board layer did not map; recreating", root.boardRebuilds);
        loader.active = false;
        Qt.callLater(() => {
            if (!root.openRequested)
                return;
            loader.active = true;
            root.showLoadedBoard();
        });
    }

    Timer {
        id: boardMapWatchdog
        interval: 1500
        repeat: false
        running: root.openRequested && root.board !== null && root.board.keyboardVisible &&
                 !root.board.closing && !root.board.layerReady
        onTriggered: root.rebuildUnmappedBoard()
    }

    LazyLoader {
        id: loader
        active: false
        onItemChanged: root.showLoadedBoard()
        KeyboardWindow {
            backend: keyboardBackend
            floating: root.floating
            reserved: root.reserveEdge
            editingText: root.editingText
            liftSupported: root.liftSupported
            trustedInputSupported: root.trustedInputSupported
            textInputGeometrySupported: root.textInputGeometrySupported
            onPinRequested: root.setFloating(!root.floating)
            onReserveDropRequested: root.dropReserve()
            onDismissRequested: root.closeKeyboard("dismiss_button")
            onKeyboardClosed: root.finishClose()
        }
    }

    // Manual entry points (pill, IPC, settings): always allowed, even with a
    // physical keyboard attached, and the gate marks the board as user-owned.
    function openKeyboard() {
        root.applyGate(ShowGate.requestManualOpen(root.showGate), "manual_open");
    }

    function noteClose(reason) {
        const why = reason ? String(reason) : "unknown";
        root.lastCloseReason = why;
        root.closeSeq += 1;
        root.lastCloseAt = Date.now();
    }

    function closeKeyboard(reason) {
        ShowGate.requestManualClose(root.showGate);
        root.closeKeyboardNow(reason || "manual_close");
    }

    function closeKeyboardNow(reason) {
        if (!root.openRequested || root.board?.closing)
            return;
        root.noteClose(reason || "unknown");
        root.dedicatedSession = false;
        root.resetInput();
        if (root.keyboardOpen)
            root.board.hide();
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
                root.closeKeyboard("global_close");
        }
    }

    IpcHandler {
        target: "virtualKeyboard"

        function toggle(): string {
            if (root.openRequested) {
                root.closeKeyboard("ipc_toggle");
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
            root.setFloating(false);
            return "DOCKED";
        }

        function float(): string {
            root.setFloating(true);
            return "FLOATING";
        }

        function adjust(): string {
            if (!root.keyboardOpen)
                root.openKeyboard();
            if (!root.blocked)
                keyboardBackend.adjustMode = !keyboardBackend.adjustMode;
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
            root.closeKeyboard("ipc_close");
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
            const window = root.board;
            const floating = root.openRequested ? root.floating : root.pinned;
            const reserved = !!window?.reserved;
            const manual = root.showGate.manual === true;
            return JSON.stringify({
                pinned: root.openRequested ? root.floating : root.pinned,
                pinnedPreference: root.pinned,
                floating: floating,
                fixed: !floating,
                // Position compatibility: docked means fixed at the bottom,
                // while reserved/reserveEdge describe the exclusive-area opt-in.
                docked: !floating,
                reserved: reserved,
                mode: floating ? "floating" : "fixed",
                dedicated: root.dedicatedSession,
                reserveEdge: root.reserveEdge,
                openRequested: root.openRequested,
                keyboardOpen: root.keyboardOpen,
                keyboardVisible: !!window?.keyboardVisible,
                screen: root.overlayScreen,
                closing: !!window?.closing,
                revealRunning: !!window?.revealRunning,
                revealProgress: window?.revealProgress ?? 0,
                frame: window?.frame ?? null,
                inset: window?.workInset ?? 0,
                fieldKnown: !!window?.fieldKnown,
                lift: window?.windowLift ?? 0,
                liftSupported: root.liftSupported,
                trustedInput: !!window?.trustedInputActive,
                trustedInputSupported: root.trustedInputSupported,
                trustedInputStatus: window?.trustedInputStatus ?? "idle",
                geometrySupported: root.textInputGeometrySupported,
                geometryKnown: !!window?.geometryApplied,
                geometryKind: window?.geometryAppliedKind ?? "",
                geometryStatus: window?.geometryStatus ?? "idle",
                blur: !!window?.blurActive,
                layout: keyboardBackend.layoutMode,
                page: keyboardBackend.page,
                adjusting: keyboardBackend.adjustMode,
                clipboard: keyboardBackend.clipboardOpen,
                shift: keyboardBackend.shiftMode,
                editingText: root.editingText,
                blocked: root.blocked,
                manual: manual,
                auto: !manual,
                source: manual ? "manual" : "auto",
                showGate: {
                    open: root.showGate.open === true,
                    manual: manual,
                    textInputActive: root.showGate.textInputActive === true,
                    waylandTextInputActive: root.waylandTextInputActive === true,
                    imeTextInputActive: root.imeTextInputActive === true,
                    textInputDismissed: root.showGate.textInputDismissed === true,
                    pending: root.showGate.pending === true,
                    autoEnabled: root.showGate.autoEnabled === true,
                    probed: root.showGate.probed === true,
                    keyboardCount: root.showGate.keyboardCount,
                    editingText: root.editingText,
                    blocked: root.blocked
                },
                closeReason: root.lastCloseReason,
                lastCloseReason: root.lastCloseReason,
                closeSeq: root.closeSeq,
                closeAt: root.lastCloseAt
            });
        }
    }

}
