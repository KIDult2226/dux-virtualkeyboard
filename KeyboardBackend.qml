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

    // 0 = plain, 1 = shift held (released after the next normal key or a
    // second shift tap outside the caps-lock window), 2 = caps lock latched.
    property int shiftMode: 0
    readonly property var shiftKeycodes: [42, 54]
    // Keycodes still held by a latched mod key. Kept here rather than on the
    // keys because the window owning them is destroyed on close and on a
    // pin/unpin swap.
    property var heldKeycodes: []

    property string layoutMode: "full"
    property bool imeSwitchWithShift: false
    property string page: "letters"
    property int gapPercent: 8
    // Signed offset of the split gap as a percentage of the keyboard width.
    property int splitOffsetPercent: 0
    // 100 = 45px keys; scales the board height (split and full alike).
    property int keyHeightPercent: 100
    // Scales key width for the single-area layouts (full QWERTY and pages).
    property int keyWidthPercent: 100
    // Visual key-area edit mode (bars, grip, reset/done).
    property bool adjustMode: false
    // Clipboard history strip, owned here so a dock <-> float swap keeps it.
    property bool clipboardOpen: false
    // Handwriting strip (draw + optional recognizer hook).
    property bool handwritingOpen: false

    property bool hapticsEnabled: true
    property int hapticsStrength: 50
    // Real intermediate frames unless the user asks for reduced motion.
    property bool animationsEnabled: true
    readonly property bool reduceMotion: !root.animationsEnabled || Theme.reduceMotion

    readonly property string pageLabel: Pages.switchLabel(page)
    readonly property string backendLabel: Backend.describe(backendKind)

    property bool settingsLoaded: false
    property bool applyingSettings: false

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

    function sendKey(keycode, action) {
        DMSService.sendRequest("virtualKeyboard.key", Backend.keyRequest(keycode, action, modifiersFor(keycode)), function (response) {
            if (response && response.error)
                console.warn("virtualKeyboard: virtualKeyboard.key failed", response.error);
        });
    }

    function press(keycode) {
        if (backendKind === Backend.VIRTUAL_KEYBOARD)
            root.sendKey(keycode, "press");
        else if (backendKind === Backend.YDOTOOL)
            ydotool.press(keycode);
    }

    function release(keycode) {
        if (backendKind === Backend.VIRTUAL_KEYBOARD)
            root.sendKey(keycode, "release");
        else if (backendKind === Backend.YDOTOOL)
            ydotool.release(keycode);
    }

    // Only for keys that cannot be held (page switches, toolbar actions).
    function tap(keycode) {
        if (backendKind === Backend.VIRTUAL_KEYBOARD) {
            root.sendKey(keycode, "tap");
            return;
        }
        if (backendKind === Backend.YDOTOOL) {
            ydotool.press(keycode);
            ydotool.release(keycode);
        }
    }

    function retainHeld(keycode) {
        if (heldKeycodes.indexOf(keycode) === -1)
            heldKeycodes = heldKeycodes.concat([keycode]);
    }

    function releaseHeld(keycode) {
        root.release(keycode);
        heldKeycodes = heldKeycodes.filter(k => k !== keycode);
    }

    function releaseShiftKeys() {
        root.shiftMode = 0;
        for (let i = 0; i < shiftKeycodes.length; i++)
            root.release(shiftKeycodes[i]);
    }

    function releaseAllKeys() {
        root.releaseShiftKeys();
        for (let i = 0; i < heldKeycodes.length; i++)
            root.release(heldKeycodes[i]);
        heldKeycodes = [];
        root.shiftMode = 0;
        if (backendKind === Backend.VIRTUAL_KEYBOARD) {
            DMSService.sendRequest("virtualKeyboard.releaseAll", {}, function (response) {
                if (response && response.error)
                    console.warn("virtualKeyboard: releaseAll failed", response.error);
            });
        }
    }

    // Unicode keys (emoji, math) cannot be expressed as keycodes: put the text
    // on the clipboard and send the shell's paste chord, then leave it there
    // (no way to restore the previous clipboard without racing the paste).
    function commitText(text) {
        if (!text)
            return;
        const capabilities = DMSService.capabilities || [];
        const clipboardAvailable = DMSService.isConnected && (capabilities.length === 0 || capabilities.includes("clipboard"));
        if (!clipboardAvailable) {
            console.warn("virtualKeyboard: clipboard unavailable, cannot type", text);
            return;
        }
        DMSService.sendRequest("clipboard.copy", {
            "text": text
        }, function (response) {
            if (response && response.error) {
                console.warn("virtualKeyboard: clipboard.copy failed", response.error);
                return;
            }
            ClipboardService.sendPasteKeystroke();
        });
    }

    function toggleInputMethod() {
        // A latched Shift is for uppercase typing. An IME toggle needs a
        // standalone press and release, like a physical language-switch key.
        if (root.imeSwitchWithShift) {
            if (root.shiftMode !== 0)
                root.releaseShiftKeys();
            else
                root.tap(42);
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

    function cyclePage() {
        root.page = Pages.nextPage(root.page);
    }

    function resetAdjustments() {
        root.gapPercent = SplitLayout.GAP_DEFAULT_PERCENT;
        root.splitOffsetPercent = SplitLayout.OFFSET_DEFAULT_PERCENT;
        root.keyWidthPercent = Backend.KEY_WIDTH_DEFAULT_PERCENT;
        root.keyHeightPercent = Backend.KEY_HEIGHT_DEFAULT_PERCENT;
    }

    function toggleLayoutMode() {
        root.layoutMode = root.layoutMode === "split" ? "full" : "split";
    }

    function loadSettings() {
        if (!pluginService)
            return;
        applyingSettings = true;
        root.layoutMode = SplitLayout.normalizeLayoutMode(pluginService.loadPluginData(pluginId, "layoutMode", "full"));
        root.imeSwitchWithShift = pluginService.loadPluginData(pluginId, "imeSwitchWithShift", false) === true;
        root.gapPercent = SplitLayout.clampGapPercent(pluginService.loadPluginData(pluginId, "gapPercent", SplitLayout.GAP_DEFAULT_PERCENT));
        root.splitOffsetPercent = SplitLayout.clampOffsetPercent(pluginService.loadPluginData(pluginId, "splitOffsetPercent", SplitLayout.OFFSET_DEFAULT_PERCENT));
        root.keyHeightPercent = Backend.clampKeyHeightPercent(pluginService.loadPluginData(pluginId, "keyHeightPercent", Backend.KEY_HEIGHT_DEFAULT_PERCENT));
        root.keyWidthPercent = Backend.clampKeyWidthPercent(pluginService.loadPluginData(pluginId, "keyWidthPercent", Backend.KEY_WIDTH_DEFAULT_PERCENT));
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
    onClipboardOpenChanged: if (root.clipboardOpen) root.handwritingOpen = false
    onHandwritingOpenChanged: if (root.handwritingOpen) root.clipboardOpen = false

    onLayoutModeChanged: root.persist("layoutMode", root.layoutMode)
    onGapPercentChanged: root.persist("gapPercent", root.gapPercent)
    onSplitOffsetPercentChanged: root.persist("splitOffsetPercent", root.splitOffsetPercent)
    onKeyHeightPercentChanged: root.persist("keyHeightPercent", root.keyHeightPercent)
    onKeyWidthPercentChanged: root.persist("keyWidthPercent", root.keyWidthPercent)
    onHapticsEnabledChanged: root.persist("haptics", root.hapticsEnabled)
    onHapticsStrengthChanged: root.persist("hapticsStrength", root.hapticsStrength)
    onAnimationsEnabledChanged: root.persist("animations", root.animationsEnabled)

    onPluginServiceChanged: root.loadSettings()
    Component.onCompleted: Qt.callLater(root.loadSettings)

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
