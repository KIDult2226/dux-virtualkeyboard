import QtQuick
import qs.Common
import qs.Services
import "keyboard-backend.js" as Backend
import "keyboard-pages.js" as Pages
import "layout-split.js" as SplitLayout

// One object owned by the daemon and handed to whichever window is showing.
//
// It is the facade the windows and keys talk to, so neither has to know which
// injection backend is in use (Wayland virtual keyboard vs ydotool) and the
// layout/page state survives a dock <-> float swap, which destroys and
// recreates the window.
Item {
    id: root

    property var pluginService: null
    property string pluginId: "virtualKeyboard"

    // Probed once by the daemon with `command -v ydotool`; false until then.
    property bool hasYdotool: false

    readonly property var capabilities: DMSService.capabilities
    readonly property string backendKind: Backend.selectBackend(capabilities, root.hasYdotool)
    readonly property bool available: Backend.isAvailable(backendKind)
    readonly property bool usesVirtualKeyboard: Backend.usesVirtualKeyboard(backendKind)

    // 0 = plain, 1 = one-shot Shift armed, 2 = virtual Caps Lock latched.
    // Caps never presses the system Caps Lock key and never shifts digits.
    property int shiftMode: 0
    readonly property var shiftKeycodes: [42, 54]
    readonly property bool capsLocked: root.shiftMode === 2
    readonly property bool oneShotShift: root.shiftMode === 1
    // Shift keys physically held with another finger. Each entry is
    // {key: owner, used: bool}; holding Shift with Caps locked reverses case.
    property var shiftHolds: []
    readonly property bool shiftHeld: root.shiftHolds.length > 0
    property bool shiftTapWindowOpen: false
    // Keycodes held by a latched mod key (Ctrl/Alt). Kept here rather than on
    // the keys because the window owning them is destroyed on close and on a
    // pin/unpin swap.
    property var heldKeycodes: []
    // Raw key-down events currently tracked for cancellation/releaseAll.
    property var pressedKeycodes: []

    property string layoutMode: "full"
    property bool imeSwitchWithShift: false
    property string page: "letters"
    // Long-press threshold in ms (200-500, default 350).
    property int longPressMs: Backend.LONG_PRESS_DEFAULT_MS
    // Visual key-area edit mode (bars, grip, reset/done).
    property bool adjustMode: false
    // Clipboard history strip, owned here so a dock <-> float swap keeps it.
    property bool clipboardOpen: false
    // Handwriting strip (draw + optional recognizer hook).
    property bool handwritingOpen: false

    // --- WowType NPU voice input (D-Bus org.wowtype.Input) ---
    property bool voiceOpen: false
    // 0 idle, 1 listening, 2 recognizing, 3 done, 4 error
    property int voicePhase: 0
    property int voiceLevel: 0
    property string voiceText: ""
    property string voiceError: ""
    property string voiceBackend: ""
    property int voiceModel: 0

    property bool hapticsEnabled: true
    property int hapticsStrength: 50
    // Real intermediate frames unless the user asks for reduced motion.
    property bool animationsEnabled: true
    readonly property bool reduceMotion: !root.animationsEnabled || Theme.reduceMotion

    // Incremented whenever transient input is cancelled so live Key delegates
    // drop timers/bubbles/pressed visuals. inputEpoch also aborts paste work
    // started before a focus loss.
    property int cancelGeneration: 0
    property int inputEpoch: 0

    readonly property string pageLabel: Pages.switchLabel(page)
    readonly property string backendLabel: Backend.describe(backendKind)

    property bool settingsLoaded: false
    property bool applyingSettings: false

    // Ordered keystroke commits, shared by all Key delegates. Entries are
    // reserved on press and executed when their position in press order is
    // reached (see createInputQueue in keyboard-backend.js).
    property var inputQueue: Backend.createInputQueue()

    function haptic() {
        haptics.pulse();
    }

    function modifiersFor(keycode) {
        if (shiftMode === 0)
            return 0;
        // Never announce Shift while pressing Shift itself.
        if (shiftKeycodes.indexOf(keycode) !== -1)
            return 0;
        return Backend.SHIFT_MASK;
    }

    readonly property var sendNative: Backend.orderedSender((request, done) => {
        const method = request ? "virtualKeyboard.key" : "virtualKeyboard.releaseAll";
        DMSService.sendRequest(method, request, response => {
            if (response && response.error)
                console.warn("virtualKeyboard:", method, response.error);
            done(DMSService.isConnected);
        });
    })

    function sendNativeKey(keycode, action) {
        if (!keycode || keycode <= 0)
            return;
        if (root.backendKind === Backend.VIRTUAL_KEYBOARD) {
            root.sendNative(Backend.keyRequest(keycode, action));
        } else if (root.backendKind === Backend.YDOTOOL) {
            if (action === "press")
                ydotool.press(keycode);
            else if (action === "release")
                ydotool.release(keycode);
            else
                ydotool.tap(keycode);
        }
    }

    // Compatibility entry point for raw key actions (IPC, IME switch, direct
    // holds). Modifier combinations for typed characters use typeKey/commit*.
    function sendKey(keycode, action) {
        root.sendNativeKey(keycode, action);
    }

    function trackRawPress(keycode) {
        root.pressedKeycodes = root.pressedKeycodes.concat([keycode]);
    }

    function untrackRawPress(keycode) {
        const index = root.pressedKeycodes.indexOf(keycode);
        if (index !== -1) {
            const next = root.pressedKeycodes.slice();
            next.splice(index, 1);
            root.pressedKeycodes = next;
        }
    }

    // Holdable keys (Backspace, Enter, Space, Ctrl/Alt, ...): press on
    // touch-down, release on lift/cancel so target repeats and shortcuts work.
    function press(keycode) {
        if (!keycode || keycode <= 0)
            return;
        root.trackRawPress(keycode);
        root.sendNativeKey(keycode, "press");
    }

    function release(keycode) {
        if (!keycode || keycode <= 0)
            return;
        root.untrackRawPress(keycode);
        root.sendNativeKey(keycode, "release");
    }

    function tap(keycode) {
        root.sendNativeKey(keycode, "tap");
    }

    // Type one committed key. Shift is sent as an explicit queued chord
    // (Shift press, target tap, Shift release) so a virtual Caps/one-shot
    // Shift is never left held in the compositor and cannot leak to the next
    // key; ydotool sends the same chord in one invocation.
    function typeKey(keycode, shift) {
        if (!keycode || keycode <= 0)
            return;
        const wantShift = shift === true && keycode !== 42 && keycode !== 54;
        if (root.backendKind === Backend.VIRTUAL_KEYBOARD) {
            if (wantShift) {
                root.sendNative(Backend.keyRequest(42, "press"));
                root.sendNative(Backend.keyRequest(keycode, "tap"));
                root.sendNative(Backend.keyRequest(42, "release"));
            } else {
                root.sendNative(Backend.keyRequest(keycode, "tap"));
            }
        } else if (root.backendKind === Backend.YDOTOOL) {
            if (wantShift)
                ydotool.chord(keycode);
            else
                ydotool.tap(keycode);
        }
    }

    // --- Ordered input tickets ---------------------------------------------

    function beginKey(start, stop) {
        return root.inputQueue.begin(start, stop);
    }

    function resolveKey(ticket, action) {
        root.inputQueue.resolve(ticket, action);
    }

    function cancelKey(ticket) {
        root.inputQueue.cancel(ticket);
    }

    function pendingKeyCount() {
        return root.inputQueue.size();
    }

    // --- Shift / Caps state -------------------------------------------------

    function clearShiftTapWindow() {
        root.shiftTapWindowOpen = false;
        shiftTapTimer.stop();
    }

    function letterUppercase() {
        if (root.capsLocked)
            return !root.shiftHeld;
        return root.shiftHeld || root.shiftMode === 1;
    }

    function symbolShifted() {
        return root.shiftHeld || root.shiftMode === 1;
    }

    function consumeShiftUse() {
        if (root.shiftMode === 1) {
            root.shiftMode = 0;
            root.clearShiftTapWindow();
        }
        if (root.shiftHolds.length > 0) {
            const next = [];
            for (let i = 0; i < root.shiftHolds.length; ++i)
                next.push({ key: root.shiftHolds[i].key, used: true });
            root.shiftHolds = next;
        }
    }

    function commitLetter(keycode) {
        root.typeKey(keycode, root.letterUppercase());
        root.consumeShiftUse();
    }

    function commitSymbol(keycode) {
        const shifted = root.symbolShifted();
        root.typeKey(keycode, shifted);
        if (shifted || root.shiftHeld)
            root.consumeShiftUse();
    }

    // Explicit US-layout symbol (long-press/forced-shift): the option's own
    // Shift decision is exact; the key still counts as the next applicable key.
    function commitExplicit(keycode, shift) {
        root.typeKey(keycode, shift === true);
        root.consumeShiftUse();
    }

    function beginShiftHold(owner) {
        for (let i = 0; i < root.shiftHolds.length; ++i) {
            if (root.shiftHolds[i].key === owner)
                return;
        }
        root.shiftHolds = root.shiftHolds.concat([{ key: owner, used: false }]);
    }

    function endShiftHold(owner, cancelled) {
        let hold = null;
        const next = [];
        for (let i = 0; i < root.shiftHolds.length; ++i) {
            const entry = root.shiftHolds[i];
            if (entry.key === owner)
                hold = entry;
            else
                next.push(entry);
        }
        if (!hold)
            return;
        root.shiftHolds = next;
        if (next.length > 0)
            return;
        if (cancelled !== true && !hold.used)
            root.tapShift();
    }

    function tapShift() {
        if (root.shiftMode === 2) {
            root.shiftMode = 0;
            root.clearShiftTapWindow();
            return;
        }
        if (root.shiftMode === 1) {
            if (root.shiftTapWindowOpen)
                root.shiftMode = 2;
            else
                root.shiftMode = 0;
            root.clearShiftTapWindow();
            return;
        }
        root.shiftMode = 1;
        root.shiftTapWindowOpen = true;
        shiftTapTimer.restart();
    }

    function toggleCaps() {
        root.clearShiftTapWindow();
        root.shiftMode = root.shiftMode === 2 ? 0 : 2;
    }

    function releaseShiftKeys() {
        root.shiftMode = 0;
        root.shiftHolds = [];
        root.clearShiftTapWindow();
        const codes = [];
        for (let i = 0; i < root.shiftKeycodes.length; ++i) {
            if (root.pressedKeycodes.indexOf(root.shiftKeycodes[i]) !== -1)
                codes.push(root.shiftKeycodes[i]);
        }
        for (let i = 0; i < codes.length; ++i)
            root.release(codes[i]);
    }

    // --- Modifiers and cancellation ----------------------------------------

    function retainHeld(keycode) {
        if (root.heldKeycodes.indexOf(keycode) === -1)
            root.heldKeycodes = root.heldKeycodes.concat([keycode]);
    }

    function releaseHeld(keycode) {
        root.release(keycode);
        root.heldKeycodes = root.heldKeycodes.filter(k => k !== keycode);
    }

    function releaseTrackedKeys(includeShiftKeycodes) {
        const codes = [];
        function add(code) {
            if (code > 0 && codes.indexOf(code) === -1)
                codes.push(code);
        }
        for (let i = 0; i < root.pressedKeycodes.length; ++i)
            add(root.pressedKeycodes[i]);
        for (let i = 0; i < root.heldKeycodes.length; ++i)
            add(root.heldKeycodes[i]);
        if (includeShiftKeycodes === true) {
            for (let i = 0; i < root.shiftKeycodes.length; ++i)
                add(root.shiftKeycodes[i]);
        }
        root.pressedKeycodes = [];
        root.heldKeycodes = [];
        for (let i = 0; i < codes.length; ++i)
            root.sendNativeKey(codes[i], "release");
    }

    // Mode/page/clipboard/adjust changes and visibility loss: cancel every
    // pending or held transient key, keep Caps Lock latched. One-shot Shift
    // and latched Ctrl/Alt are transient and are released.
    function cancelPendingInput() {
        root.inputQueue.cancelAll();
        root.releaseTrackedKeys(false);
        if (root.shiftMode === 1)
            root.shiftMode = 0;
        root.shiftHolds = [];
        root.clearShiftTapWindow();
        root.inputEpoch++;
        root.cancelGeneration++;
    }

    // Focus loss, lock, hide/destroy: drop everything including Caps Lock and
    // any queued native keystrokes that have not been sent yet.
    function releaseAllKeys() {
        if (root.voiceOpen || root.voicePhase !== 0) {
            root.wowtypeVoiceCall("VoiceCancel");
            root.voiceOpen = false;
            root.voicePhase = 0;
            root.voiceLevel = 0;
            root.voiceText = "";
            root.voiceError = "";
            voiceAutoCloseTimer.stop();
        }
        if (root.backendKind === Backend.YDOTOOL)
            ydotool.dropPending();
        root.inputQueue.cancelAll();
        if (root.usesVirtualKeyboard) {
            root.sendNative.dropPending();
            root.sendNative(null);
            root.pressedKeycodes = [];
            root.heldKeycodes = [];
        } else if (root.backendKind === Backend.YDOTOOL) {
            root.releaseTrackedKeys(true);
        } else {
            root.pressedKeycodes = [];
            root.heldKeycodes = [];
        }
        root.shiftMode = 0;
        root.shiftHolds = [];
        root.clearShiftTapWindow();
        root.inputEpoch++;
        root.cancelGeneration++;
    }

    // Unicode keys (emoji, math) cannot be expressed as keycodes: put the text
    // on the clipboard and send the shell's paste chord. The clipboard copy is
    // asynchronous; never paste if focus was lost or input was cancelled in
    // between, and never log the clipboard text.
    function commitText(text) {
        if (!text)
            return;
        const epoch = root.inputEpoch;
        const capabilities = DMSService.capabilities || [];
        const clipboardAvailable = DMSService.isConnected && (capabilities.length === 0 || capabilities.includes("clipboard"));
        if (!clipboardAvailable) {
            console.warn("virtualKeyboard: clipboard unavailable, cannot type text");
            return;
        }
        DMSService.sendRequest("clipboard.copy", {
            "text": text
        }, function (response) {
            if (epoch !== root.inputEpoch || !DMSService.isConnected)
                return;
            if (response && response.error) {
                console.warn("virtualKeyboard: clipboard.copy failed", response.error);
                return;
            }
            ClipboardService.sendPasteKeystroke();
        });
    }

    function toggleInputMethod() {
        // A latched virtual Shift is for uppercase typing. An IME toggle
        // needs a standalone press and release, like a physical switch key.
        if (root.imeSwitchWithShift) {
            if (root.shiftMode === 1 || root.shiftHeld) {
                if (root.shiftMode === 1) {
                    root.shiftMode = 0;
                    root.clearShiftTapWindow();
                }
                root.shiftHolds = [];
            } else {
                root.tap(42);
            }
            return;
        }
        root.press(29);
        root.press(57);
        root.release(57);
        root.release(29);
    }

    function setPage(value) {
        root.page = Pages.normalizePage(value);
    }

    // --- WowType voice control (D-Bus over the shell's dbus bridge) ----------

    function wowtypeVoiceCall(method, callback) {
        if (typeof DMSService === "undefined" || !DMSService.isConnected) {
            if (callback)
                callback(null, "桌面服务未连接");
            return;
        }
        DMSService.dbusCall("session", "org.wowtype.Input", "/org/wowtype/Input",
                            "org.wowtype.Input1", method, [], function (response) {
            if (!response || response.error) {
                if (callback)
                    callback(null, response && response.error ? response.error : "语音服务不可用");
                return;
            }
            const raw = response.result && response.result.values ? response.result.values[0] : null;
            let data = null;
            if (typeof raw === "string") {
                try {
                    data = JSON.parse(raw);
                } catch (e) {
                    data = null;
                }
            } else if (raw && typeof raw === "object") {
                data = raw;
            }
            if (data)
                root.applyVoiceState(data);
            if (callback)
                callback(data, "");
        });
    }

    function applyVoiceState(data) {
        if (!data)
            return;
        const previous = root.voicePhase;
        const phase = Number(data.phase) || 0;
        root.voicePhase = phase;
        root.voiceLevel = Math.max(0, Math.min(100, Number(data.level) || 0));
        root.voiceText = String(data.text !== undefined && data.text !== null ? data.text : "");
        root.voiceError = String(data.error !== undefined && data.error !== null ? data.error : "");
        root.voiceBackend = String(data.backend !== undefined && data.backend !== null ? data.backend : "");
        root.voiceModel = Number(data.model) || 0;
        if (phase === 0 && root.voiceOpen && previous !== 0) {
            root.closeVoicePanel();
            return;
        }
        if (phase === 3) {
            if (previous !== 3)
                voiceAutoCloseTimer.restart();
        } else {
            voiceAutoCloseTimer.stop();
        }
    }

    function startVoice() {
        if (root.voicePhase === 1 || root.voicePhase === 2)
            return;
        root.clipboardOpen = false;
        root.handwritingOpen = false;
        root.voiceOpen = true;
        root.voicePhase = 1;
        root.voiceLevel = 0;
        root.voiceText = "";
        root.voiceError = "";
        root.haptic();
        root.wowtypeVoiceCall("VoiceStart", function (data, error) {
            if (error) {
                root.voicePhase = 4;
                root.voiceError = String(error);
            }
        });
    }

    function stopVoice() {
        if (root.voicePhase !== 1 && root.voicePhase !== 2)
            return;
        root.voicePhase = 2;
        root.voiceLevel = 0;
        root.wowtypeVoiceCall("VoiceStop");
    }

    function cancelVoice() {
        root.wowtypeVoiceCall("VoiceCancel");
        root.closeVoicePanel();
    }

    function closeVoicePanel() {
        root.voiceOpen = false;
        root.voicePhase = 0;
        root.voiceLevel = 0;
        root.voiceText = "";
        root.voiceError = "";
        voiceAutoCloseTimer.stop();
    }

    function refreshVoice() {
        if (root.voiceOpen)
            root.wowtypeVoiceCall("VoiceStatus");
    }

    function cyclePage() {
        root.page = Pages.nextPage(root.page);
    }

    signal layoutUserChanged()

    function toggleLayoutMode() {
        root.layoutMode = root.layoutMode === "split" ? "full" : "split";
        root.layoutUserChanged();
    }

    function loadSettings() {
        if (!pluginService)
            return;
        applyingSettings = true;
        root.layoutMode = SplitLayout.normalizeLayoutMode(pluginService.loadPluginData(pluginId, "layoutMode", "full"));
        root.imeSwitchWithShift = pluginService.loadPluginData(pluginId, "imeSwitchWithShift", false) === true;
        root.longPressMs = Backend.clampLongPressMs(pluginService.loadPluginData(pluginId, "longPressMs", Backend.LONG_PRESS_DEFAULT_MS));
        root.hapticsEnabled = pluginService.loadPluginData(pluginId, "haptics", true) !== false;
        root.hapticsStrength = Number(pluginService.loadPluginData(pluginId, "hapticsStrength", 50));
        root.animationsEnabled = pluginService.loadPluginData(pluginId, "animations", true) !== false;
        applyingSettings = false;
        settingsLoaded = true;
    }

    function persist(key, value) {
        if (!pluginService || applyingSettings || !settingsLoaded)
            return;
        pluginService.savePluginData(pluginId, key, value);
    }

    // One auxiliary strip at a time: the board is already tall, and both strips
    // need the same space above the keys.
    onClipboardOpenChanged: {
        if (root.clipboardOpen && root.handwritingOpen)
            root.handwritingOpen = false;
        if (root.clipboardOpen && root.voiceOpen)
            root.cancelVoice();
        root.cancelPendingInput();
    }
    onHandwritingOpenChanged: {
        if (root.handwritingOpen && root.clipboardOpen)
            root.clipboardOpen = false;
        if (root.handwritingOpen && root.voiceOpen)
            root.cancelVoice();
        root.cancelPendingInput();
    }
    onAdjustModeChanged: root.cancelPendingInput()
    onPageChanged: root.cancelPendingInput()
    onShiftModeChanged: {
        if (root.shiftMode !== 1)
            root.clearShiftTapWindow();
    }

    onLayoutModeChanged: {
        const normalized = SplitLayout.normalizeLayoutMode(root.layoutMode);
        if (normalized !== root.layoutMode) {
            root.layoutMode = normalized;
            return;
        }
        root.cancelPendingInput();
        root.persist("layoutMode", root.layoutMode);
    }
    onLongPressMsChanged: {
        const clamped = Backend.clampLongPressMs(root.longPressMs);
        if (clamped !== root.longPressMs) {
            root.longPressMs = clamped;
            return;
        }
        root.persist("longPressMs", root.longPressMs);
    }
    onHapticsEnabledChanged: root.persist("haptics", root.hapticsEnabled)
    onHapticsStrengthChanged: root.persist("hapticsStrength", root.hapticsStrength)
    onAnimationsEnabledChanged: root.persist("animations", root.animationsEnabled)

    onPluginServiceChanged: root.loadSettings()
    Component.onCompleted: Qt.callLater(root.loadSettings)

    Timer {
        id: shiftTapTimer

        interval: 300
        repeat: false
        onTriggered: root.shiftTapWindowOpen = false
    }

    Timer {
        id: voicePollTimer

        interval: 100
        repeat: true
        running: root.voiceOpen && root.voicePhase <= 2
        onTriggered: root.refreshVoice()
    }

    Timer {
        id: voiceAutoCloseTimer

        interval: 1200
        repeat: false
        onTriggered: {
            if (root.voiceOpen && root.voicePhase === 3)
                root.closeVoicePanel();
        }
    }

    Connections {
        target: root.pluginService
        enabled: root.pluginService !== null

        function onPluginDataChanged(changedPluginId) {
            if (changedPluginId !== root.pluginId || root.applyingSettings)
                return
            root.loadSettings()
        }
    }

    Haptics {
        id: haptics

        enabled: root.hapticsEnabled
        strength: root.hapticsStrength
    }

    Ydotool {
        id: ydotool
    }
}
