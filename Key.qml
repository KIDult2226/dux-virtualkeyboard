import QtQuick
import QtQuick.Layouts
import qs.Common
import qs.Widgets
import qs.DCommon.Widgets
import "KeyShape.js" as KeyShape

StyledRect {
    id: root

    required property var keyData
    // KeyboardBackend: routes keys to the Wayland virtual keyboard or to the
    // ydotool fallback, and owns the shift/modifier latch shared by all keys.
    property var backend: null
    // Split layouts and the numeric pages let every key share the row width.
    property bool stretch: false

    readonly property string keytype: keyData.keytype
    readonly property string shape: keyData.shape
    readonly property bool isTextKey: keytype === "text"
    readonly property bool forcesShift: keyData.shift === true
    readonly property int keycode: keyData.keycode || 0
    readonly property bool isEmpty: shape === "empty"
    readonly property bool isPageKey: keytype === "page"
    readonly property bool isShiftKey: !!backend && backend.shiftKeycodes.indexOf(keycode) !== -1
    readonly property bool isBackspace: keyData.label === "Backspace"
    readonly property bool isEnter: keyData.label === "Enter"
    readonly property bool latched: (isShiftKey && backend.shiftMode > 0) || (keytype === "modkey" && !isShiftKey && modToggled)
    readonly property bool isLetter: /^[a-zA-Z]$/.test(keyData.label)
    // Numbers/symbols carry a corner legend and type their symbol on a long
    // press, the way Gboard's tablet number row does.
    readonly property bool hasSymbol: !isLetter && !isShiftKey && !isBackspace && !isEnter && !isPageKey && !isTextKey && !!keyData.labelShift
    readonly property bool deferredPress: hasSymbol
    readonly property int motionMs: backend && backend.reduceMotion ? 0 : 95

    // Sticky modkeys (Ctrl/Alt) latch on the first tap and release on the
    // second, same as upstream's OskKey "modkey" branch.
    property bool modToggled: false
    property bool isPressed: false
    property int touchCount: 0
    property bool symbolShifted: false

    Timer {
        id: symbolTimer

        interval: 420
        repeat: false
        onTriggered: {
            if (root.isPressed && root.deferredPress)
                root.symbolShifted = true;
        }
    }

    readonly property real baseWidth: 45 * (backend ? Math.max(0.5, backend.keyWidthPercent / 100) : 1)
    readonly property real baseHeight: 45 * (backend ? Math.max(0.5, backend.keyHeightPercent / 100) : 1)

    implicitWidth: baseWidth * KeyShape.widthMultiplier(shape)
    implicitHeight: baseHeight * KeyShape.heightMultiplier(shape)
    readonly property real weight: shape === "space" ? 2.2 : 1

    Layout.fillWidth: stretch || shape === "space" || shape === "expand"
    Layout.preferredWidth: implicitWidth * weight

    visible: !isEmpty
    enabled: !isEmpty
    radius: Theme.cornerRadius
    // A light accent tint rather than a neutral grey tile -- keys pick up
    // DMS's own primary color at low alpha (same family as Theme.primaryHover),
    // so the keyboard reads as part of the theme instead of a flat grid of
    // grey blocks pasted over the blurred card.
    color: isPressed ? Theme.primaryPressed : (latched || symbolShifted) ? Theme.primarySelected : Theme.withAlpha(Theme.primary, 0.08)
    scale: isPressed ? 0.95 : 1
    Behavior on color {
        ColorAnimation {
            duration: root.motionMs
        }
    }
    Behavior on scale {
        NumberAnimation {
            duration: root.motionMs
            easing.type: Easing.OutCubic
        }
    }

    // Material press ripple, held for as long as the key is down so a slow
    // press and a fast tap look different.
    DRipple {
        id: ripple

        rippleColor: Theme.primary
        cornerRadius: root.radius
    }

    DIcon {
        anchors.centerIn: parent
        visible: root.isBackspace || root.isEnter
        name: root.isBackspace ? "backspace" : "keyboard_return"
        size: Theme.iconSize
        color: root.latched ? Theme.primary : Theme.surfaceText
    }

    // Letters skip the corner label -- shift+letter is just the uppercase
    // form, obvious without a hint. Only symbol/number keys (whose shifted
    // character isn't guessable) get one.
    readonly property bool showsSecondaryLabel: !isBackspace && !isEnter && !isShiftKey && !isLetter && !isTextKey && !!keyData.labelShift

    StyledText {
        anchors.centerIn: parent
        visible: !root.isBackspace && !root.isEnter
        text: root.symbolShifted && root.hasSymbol ? root.keyData.labelShift : root.isTextKey ? root.keyData.label : KeyShape.labelFor(root.keyData, root.backend ? root.backend.shiftMode : 0)
        font.pixelSize: root.shape === "fn" ? Theme.fontSizeSmall : Theme.fontSizeMedium
        color: root.latched ? Theme.primary : Theme.surfaceText
    }

    // A physical keycap shows both characters at once (main centered, the
    // shifted one small in the corner) rather than only revealing it once
    // shift is actually held -- otherwise there's no way to tell `1` gives
    // `!` without pressing shift first.
    StyledText {
        anchors.top: parent.top
        anchors.right: parent.right
        anchors.margins: 3
        visible: root.showsSecondaryLabel
        text: !root.backend ? "" : (root.backend.shiftMode === 0 ? (root.keyData.labelShift || "") : root.keyData.label)
        font.pixelSize: Theme.fontSizeSmall - 2
        color: root.latched ? Theme.primary : Theme.surfaceVariantText
    }

    Timer {
        id: capsLockTimer

        interval: 300
        property bool hasStarted: false
        property bool canCaps: false

        onTriggered: canCaps = false

        function startWaiting() {
            hasStarted = true;
            canCaps = true;
            restart();
        }
    }

    Connections {
        target: root.backend

        function onShiftModeChanged() {
            if (root.backend && root.backend.shiftMode === 0)
                capsLockTimer.hasStarted = false;
        }
    }

    function beginPress(x, y) {
        if (root.isEmpty || root.isPressed || !root.backend)
            return;
        root.isPressed = true;
        root.symbolShifted = false;
        ripple.trigger(x, y, true);
        root.backend.haptic();
        if (root.isPageKey || root.isTextKey)
            return;
        // Numbers and symbols decide between tap and long-press on release,
        // so the unshifted key is not sent before the finger has settled.
        if (root.deferredPress) {
            symbolTimer.restart();
            return;
        }
        if (root.forcesShift)
            root.backend.press(42);
        root.backend.press(root.keycode);
        if (root.isShiftKey && root.backend.shiftMode === 0)
            root.backend.shiftMode = 1;
    }

    function endPress() {
        if (!root.isPressed)
            return;
        root.isPressed = false;
        symbolTimer.stop();
        ripple.release();
        const shifted = root.symbolShifted;
        root.symbolShifted = false;
        if (!root.backend)
            return;
        if (root.isPageKey) {
            if (root.keyData.page)
                root.backend.page = root.keyData.page;
            return;
        }
        if (root.isTextKey) {
            root.backend.commitText(root.keyData.text || root.keyData.label);
            return;
        }
        if (shifted && root.hasSymbol) {
            root.backend.commitText(root.keyData.labelShift);
            if (root.backend.shiftMode === 1)
                root.backend.releaseShiftKeys();
            return;
        }
        if (root.deferredPress) {
            // A short tap: the key was withheld at press time, send it now as
            // a press/release pair that still honours the shift latch.
            if (root.forcesShift)
                root.backend.press(42);
            root.backend.press(root.keycode);
            root.backend.release(root.keycode);
            if (root.forcesShift)
                root.backend.release(42);
            if (root.backend.shiftMode === 1)
                root.backend.releaseShiftKeys();
            return;
        }
        if (root.keytype === "normal") {
            root.backend.release(root.keycode);
            if (root.forcesShift)
                root.backend.release(42);
            if (root.backend.shiftMode === 1)
                root.backend.releaseShiftKeys();
        } else if (root.isShiftKey) {
            if (root.backend.shiftMode === 1) {
                if (!capsLockTimer.hasStarted)
                    capsLockTimer.startWaiting();
                else if (capsLockTimer.canCaps)
                    root.backend.shiftMode = 2;
                else
                    root.backend.releaseShiftKeys();
            } else if (root.backend.shiftMode === 2) {
                root.backend.releaseShiftKeys();
            }
        } else if (root.keytype === "modkey") {
            root.modToggled = !root.modToggled;
            if (root.modToggled)
                root.backend.retainHeld(root.keycode);
            else
                root.backend.releaseHeld(root.keycode);
        }
    }

    // Press interrupted (window hidden, gesture stolen): never leave a
    // keycode held down.
    function cancelPress() {
        if (!root.isPressed)
            return;
        root.isPressed = false;
        symbolTimer.stop();
        root.symbolShifted = false;
        ripple.stop();
        if (!root.backend || root.isPageKey || root.isTextKey)
            return;
        if (root.deferredPress)
            return;
        root.backend.release(root.keycode);
        if (root.forcesShift)
            root.backend.release(42);
        if (root.backend.shiftMode === 1)
            root.backend.releaseShiftKeys();
    }

    // Multi-touch rollover: each Key owns its own touch area, so a left thumb
    // holding Shift (or a letter) and a right thumb pressing another key are
    // two independent press/release pairs. Without this a single MouseArea
    // would serialize them and drop the second finger.
    function trackTouches(touchPoints) {
        var down = 0;
        var first = null;
        for (let i = 0; i < touchPoints.length; ++i) {
            const point = touchPoints[i];
            if (!point.pressed)
                continue;
            down++;
            if (!first)
                first = point;
        }
        if (down > 0 && root.touchCount === 0 && first)
            root.beginPress(first.x, first.y);
        root.touchCount = down;
        if (down === 0)
            root.endPress();
    }

    function cancelTouches() {
        root.touchCount = 0;
        root.cancelPress();
    }

    MultiPointTouchArea {
        anchors.fill: parent
        enabled: !root.isEmpty
        mouseEnabled: false
        minimumTouchPoints: 1
        maximumTouchPoints: 10

        onPressed: touchPoints => root.trackTouches(touchPoints)
        onUpdated: touchPoints => root.trackTouches(touchPoints)
        onReleased: touchPoints => root.trackTouches(touchPoints)
        onCanceled: root.cancelTouches()
    }

    // Mouse-only fallback: mouseEnabled is false above, so touches never get
    // synthesized into clicks here and the two paths cannot double-fire.
    MouseArea {
        anchors.fill: parent
        enabled: !root.isEmpty
        acceptedButtons: Qt.LeftButton
        onPressed: mouse => root.beginPress(mouse.x, mouse.y)
        onReleased: root.endPress()
        onCanceled: root.cancelPress()
    }
}
