import QtQuick
import qs.Common
import qs.Widgets
import qs.DCommon.Widgets
import "KeyShape.js" as KeyShape

StyledRect {
    id: root

    required property var keyData
    // KeyboardBackend: routes keys to the Wayland virtual keyboard or to the
    // ydotool fallback, and owns the shift/Caps/ordered-input state shared by
    // all keys.
    property var backend: null
    // Explicit key geometry is owned by the grid; no Layout.* dependency.
    property bool stretch: false
    readonly property int mousePointerId: -2

    readonly property string keytype: keyData && keyData.keytype ? keyData.keytype : ""
    readonly property string shape: keyData && keyData.shape ? keyData.shape : "normal"
    readonly property int keycode: keyData && keyData.keycode ? keyData.keycode : 0
    readonly property bool isLetter: KeyShape.isLetterKey(keyData)
    readonly property bool isCapsKey: root.keytype === "caps"
    readonly property bool isShiftKey: root.keytype === "modkey" && !root.isCapsKey && root.keycode > 0 && !!root.backend && root.backend.shiftKeycodes.indexOf(root.keycode) !== -1
    readonly property bool isModkey: root.keytype === "modkey" && !root.isShiftKey
    readonly property bool isPageKey: root.keytype === "page"
    readonly property bool isTextKey: root.keytype === "text"
    readonly property bool isBackspace: keyData && keyData.label === "Backspace"
    readonly property bool isEnter: keyData && keyData.label === "Enter"
    readonly property bool isSpace: root.shape === "space" || !!(keyData && keyData.label === "Space")
    readonly property bool isEmpty: root.shape === "empty" || root.keytype === "spacer"
    readonly property bool forcesShift: !root.isLetter && keyData && keyData.shift === true

    // All long-press bubbles (letters and shifted symbol/digit keys). Index 0
    // is the base key, index 1 the primary symbol, further entries slide
    // choices (K/L brackets, ...).
    readonly property var longPressOptions: KeyShape.longPressChoices(keyData)
    readonly property bool hasLongPress: root.longPressOptions.length > 1
    readonly property bool deferredPress: root.isLetter || root.hasLongPress || root.isPageKey || root.isTextKey || root.forcesShift
    readonly property bool holdableKey: root.keytype === "normal" && !root.isLetter && !root.hasLongPress && !root.forcesShift && !root.isPageKey && !root.isTextKey

    readonly property string secondaryGlyph: KeyShape.longPressGlyph(keyData)
    readonly property bool showsSecondaryLabel: root.secondaryGlyph.length > 0 && !root.isEmpty
    readonly property int effectiveShiftMode: root.backend ? KeyShape.effectiveShiftMode(keyData, root.backend.shiftMode, root.backend.shiftHeld) : 0
    readonly property bool latched: root.isCapsKey ? (!!root.backend && root.backend.shiftMode === 2)
        : root.isShiftKey ? (!!root.backend && (root.backend.shiftHeld || root.backend.shiftMode === 1))
        : (root.isModkey && root.modToggled)
    readonly property string mainLabel: {
        if (!root.keyData)
            return "";
        if (root.isShiftKey || root.isCapsKey || root.isModkey || root.isTextKey)
            return root.keyData.label || "";
        return KeyShape.labelFor(root.keyData, root.effectiveShiftMode);
    }
    readonly property string cornerLabel: {
        if (!root.showsSecondaryLabel)
            return "";
        if (root.isLetter)
            return root.secondaryGlyph;
        return root.effectiveShiftMode === 1 ? (root.keyData.label || "") : root.secondaryGlyph;
    }
    readonly property int motionMs: root.backend && root.backend.reduceMotion ? 0 : 95

    // Sticky modkeys (Ctrl/Alt) latch on the first tap and release on the
    // second, same as upstream's OskKey "modkey" branch; Caps has its own
    // virtual latch and never sends keycode 58.
    property bool modToggled: false
    property bool modPressStarted: false
    property bool isPressed: false

    // Active pointer (touch point id >= 0, mouse is -2).
    property int activePointerId: -1
    property real pointerX: 0
    property real pointerY: 0
    property var activeTicket: null
    // Last reserved commit ticket; kept after lift so visibility loss can
    // still cancel a commit waiting behind an earlier held key.
    property var queuedTicket: null
    // After a cancelled touch, ignore that point until it lifts so the same
    // finger cannot immediately start a new press.
    property int suppressedTouchId: -1
    property var blockedTouchIds: []
    // Spacebar trackpad gesture: a drag on Space walks the text caret with
    // arrow keys instead of typing a space. The step is in key-local pixels.
    readonly property real spaceSlideThreshold: 10
    readonly property real spaceSlideStep: 20
    property real spaceStartX: 0
    property real spaceStartY: 0
    property real spaceSlideAnchor: 0
    property real spaceSlideAccum: 0
    property bool spaceSliding: false
    property string spaceSlideAxis: ""

    // Long-press bubble state and geometry in the keyboard panel's space.
    property bool bubbleVisible: false
    property int bubbleSelectedIndex: 0
    property bool pointerInCorridor: true
    property real bubbleX: 0
    property real bubbleY: 0
    property real bubbleWidth: 0
    property real bubbleHeight: 0
    property real bubbleCellWidth: 0
    property real bubbleCellHeight: 0
    property real bubbleCellGap: 0
    property real bubblePadding: 0
    property real bubbleGap: 0
    property string bubblePlacement: "above"
    property var bubbleItem: null
    property var watchedPanel: null

    readonly property var bubbleOptions: root.longPressOptions
    readonly property string bubbleGlyph: {
        const options = root.bubbleOptions;
        const index = root.bubbleSelectedIndex;
        if (index >= 0 && index < options.length && options[index])
            return options[index].glyph || "";
        return "";
    }

    implicitWidth: 45 * KeyShape.widthMultiplier(root.shape)
    implicitHeight: 45 * KeyShape.heightMultiplier(root.shape)

    visible: !root.isEmpty
    enabled: !root.isEmpty
    radius: Theme.cornerRadius
    // A light accent tint rather than a neutral grey tile -- keys pick up
    // DMS's own primary color at low alpha (same family as Theme.primaryHover),
    // so the keyboard reads as part of the theme instead of a flat grid of
    // grey blocks pasted over the blurred card.
    color: root.isPressed ? Theme.primaryPressed : root.latched ? Theme.primarySelected : Theme.withAlpha(Theme.primary, 0.08)
    border.width: 1
    border.color: root.isPressed || root.latched ? Theme.primary : Theme.outlineVariant
    scale: root.isPressed ? 0.95 : 1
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

    StyledText {
        anchors.centerIn: parent
        visible: !root.isBackspace && !root.isEnter
        text: root.mainLabel
        font.pixelSize: root.shape === "fn" ? Theme.fontSizeSmall : Theme.fontSizeMedium
        color: root.latched ? Theme.primary : Theme.surfaceText
    }

    // A physical keycap shows both characters at once. Letters always show
    // their long-press symbol in the corner; digits/punctuation show their
    // shifted form, swapping when Shift is active.
    StyledText {
        anchors.top: parent.top
        anchors.right: parent.right
        anchors.margins: 3
        visible: root.showsSecondaryLabel
        text: root.cornerLabel
        font.pixelSize: Math.max(8, Theme.fontSizeSmall - 2)
        color: root.latched ? Theme.primary : Theme.surfaceVariantText
    }

    // Independent visual Caps lock indicator on the Caps key itself.
    Rectangle {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 4
        width: 5
        height: 5
        radius: 2.5
        visible: root.isCapsKey && !!root.backend && root.backend.shiftMode === 2
        color: Theme.primary
    }

    Timer {
        id: longPressTimer

        interval: root.backend ? root.backend.longPressMs : 350
        repeat: false
        onTriggered: root.triggerLongPress()
    }

    Connections {
        target: root.backend
        enabled: root.backend !== null

        function onCancelGenerationChanged() {
            root.resetFromBackend();
        }
    }

    Connections {
        target: root.watchedPanel
        enabled: root.watchedPanel !== null

        function onWidthChanged() {
            if (root.bubbleVisible)
                root.refreshBubble();
        }
        function onHeightChanged() {
            if (root.bubbleVisible)
                root.refreshBubble();
        }
    }

    Component {
        id: bubbleComponent

        Rectangle {
            id: bubbleSurface

            property var host: null

            z: 100000
            visible: false
            radius: Theme.cornerRadius
            color: Theme.surfaceContainerHighest
            border.width: 2
            border.color: Theme.primary

            Row {
                anchors.centerIn: parent
                spacing: bubbleSurface.host ? bubbleSurface.host.bubbleCellGap : 6

                Repeater {
                    model: bubbleSurface.host ? bubbleSurface.host.bubbleOptions : []

                    delegate: Rectangle {
                        id: optionCell

                        required property var modelData
                        required property int index
                        readonly property bool current: bubbleSurface.host && index === bubbleSurface.host.bubbleSelectedIndex

                        width: bubbleSurface.host ? bubbleSurface.host.bubbleCellWidth : 0
                        height: bubbleSurface.host ? bubbleSurface.host.bubbleCellHeight : 0
                        radius: Math.max(4, Theme.cornerRadius - 2)
                        color: optionCell.current ? Theme.primary : "transparent"

                        StyledText {
                            anchors.centerIn: parent
                            text: optionCell.modelData && optionCell.modelData.glyph ? optionCell.modelData.glyph : ""
                            font.pixelSize: Math.max(12, Math.round((bubbleSurface.host ? bubbleSurface.host.bubbleCellHeight : 48) * 0.48))
                            font.weight: Font.DemiBold
                            color: optionCell.current ? Theme.onPrimary : Theme.surfaceText
                        }
                    }
                }
            }
        }
    }

    // --- Geometry / bubble helpers -----------------------------------------

    function findKeyPanel() {
        let item = root.parent;
        while (item) {
            // The grid root is a generic Item that advertises isKeyPanel.
            // qmllint disable missing-property
            if (item.isKeyPanel === true)
                return item;
            // qmllint enable missing-property
            item = item.parent;
        }
        return null;
    }

    function watchPanel() {
        const panel = root.findKeyPanel();
        root.watchedPanel = panel;
    }

    function bubbleSpace() {
        const panel = root.findKeyPanel();
        if (panel) {
            const pos = root.mapToItem(panel, 0, 0);
            return {
                item: panel,
                width: panel.width,
                height: panel.height,
                keyX: pos.x,
                keyY: pos.y,
                keyW: root.width,
                keyH: root.height
            };
        }
        return {
            item: root,
            width: root.width,
            height: root.height,
            keyX: 0,
            keyY: 0,
            keyW: root.width,
            keyH: root.height
        };
    }

    function ensureBubbleItem() {
        if (root.bubbleItem)
            return root.bubbleItem;
        const space = root.bubbleSpace();
        const item = bubbleComponent.createObject(space.item, { host: root });
        root.bubbleItem = item;
        return item;
    }

    function refreshBubble() {
        if (!root.bubbleVisible) {
            if (root.bubbleItem)
                root.bubbleItem.visible = false;
            return;
        }
        const space = root.bubbleSpace();
        const geometry = KeyShape.bubbleGeometry(space.keyX, space.keyY, space.keyW, space.keyH, space.width, space.height, root.bubbleOptions.length);
        root.bubbleX = geometry.x;
        root.bubbleY = geometry.y;
        root.bubbleWidth = geometry.width;
        root.bubbleHeight = geometry.height;
        root.bubbleCellWidth = geometry.cellWidth;
        root.bubbleCellHeight = geometry.cellHeight;
        root.bubbleCellGap = geometry.cellGap;
        root.bubblePadding = geometry.padding;
        root.bubbleGap = geometry.gap;
        root.bubblePlacement = geometry.placement;
        const item = root.ensureBubbleItem();
        item.x = geometry.x;
        item.y = geometry.y;
        item.width = geometry.width;
        item.height = geometry.height;
        item.visible = true;
        item.opacity = root.pointerInCorridor ? 1 : 0.5;
    }

    function pointerInsideKey(x, y) {
        return x >= 0 && x <= root.width && y >= 0 && y <= root.height;
    }

    function panelPoint(x, y) {
        const panel = root.findKeyPanel();
        if (panel) {
            const point = root.mapToItem(panel, x, y);
            return { x: point.x, y: point.y };
        }
        return { x: x, y: y };
    }

    function updateBubbleSelection(x, y) {
        const space = root.bubbleSpace();
        const point = root.panelPoint(x, y);
        const bubble = {
            x: root.bubbleX,
            y: root.bubbleY,
            width: root.bubbleWidth,
            height: root.bubbleHeight,
            placement: root.bubblePlacement,
            padding: root.bubblePadding,
            cellWidth: root.bubbleCellWidth,
            cellGap: root.bubbleCellGap
        };
        const hit = KeyShape.bubbleHitTest(point.x, point.y, space.keyX, space.keyY, space.keyW, space.keyH, bubble, root.bubbleOptions.length);
        root.pointerInCorridor = hit.inside;
        if (hit.inside && hit.option >= 0 && hit.option < root.bubbleOptions.length)
            root.bubbleSelectedIndex = hit.option;
        if (root.bubbleItem)
            root.bubbleItem.opacity = root.pointerInCorridor ? 1 : 0.5;
    }

    function triggerLongPress() {
        if (!root.isPressed || root.isEmpty || !root.hasLongPress || root.bubbleVisible)
            return;
        if (!root.pointerInsideKey(root.pointerX, root.pointerY)) {
            root.cancelPointer(root.activePointerId);
            return;
        }
        root.pointerInCorridor = true;
        root.bubbleSelectedIndex = 1;
        root.bubbleVisible = true;
        root.watchPanel();
        root.refreshBubble();
    }

    // --- Pointer / touch state machine -------------------------------------

    function beginPointer(id, x, y) {
        if (root.isEmpty || !root.backend || !root.visible || root.activePointerId !== -1)
            return false;
        root.isPressed = true;
        root.activePointerId = id;
        root.pointerX = x;
        root.pointerY = y;
        root.pointerInCorridor = true;
        root.bubbleVisible = false;
        root.bubbleSelectedIndex = 0;
        root.activeTicket = null;
        root.queuedTicket = null;
        if (!root.backend.reduceMotion)
            ripple.trigger(x, y, true);
        root.backend.haptic();

        if (root.isShiftKey) {
            root.backend.beginShiftHold(root.keycode);
            return true;
        }
        if (root.isCapsKey)
            return true;
        if (root.isModkey) {
            root.modPressStarted = !root.modToggled;
            if (root.modPressStarted)
                root.backend.press(root.keycode);
            return true;
        }
        if (root.isSpace) {
            // Hold the space commit until lift: a drag turns into arrow keys,
            // while a plain tap still types one space.
            root.activeTicket = root.backend.beginKey();
            root.queuedTicket = root.activeTicket;
            root.spaceStartX = x;
            root.spaceStartY = y;
            root.spaceSlideAnchor = 0;
            root.spaceSlideAccum = 0;
            root.spaceSliding = false;
            root.spaceSlideAxis = "";
            return true;
        }
        if (root.isPageKey || root.isTextKey) {
            root.activeTicket = root.backend.beginKey();
            root.queuedTicket = root.activeTicket;
            return true;
        }
        if (root.isLetter || root.hasLongPress) {
            root.activeTicket = root.backend.beginKey();
            root.queuedTicket = root.activeTicket;
            longPressTimer.restart();
            return true;
        }
        if (root.forcesShift) {
            root.activeTicket = root.backend.beginKey();
            root.queuedTicket = root.activeTicket;
            return true;
        }
        const code = root.keycode;
        if (!root.holdableKey) {
            // Unknown normal descriptor: still reserve an ordered tap.
            root.activeTicket = root.backend.beginKey();
            root.queuedTicket = root.activeTicket;
            return true;
        }
        const backendRef = root.backend;
        root.activeTicket = backendRef.beginKey(function () {
            backendRef.press(code);
        }, function () {
            backendRef.release(code);
        });
        root.queuedTicket = root.activeTicket;
        return true;
    }

    function updatePointer(id, x, y) {
        if (id !== root.activePointerId || !root.isPressed)
            return;
        root.pointerX = x;
        root.pointerY = y;
        if (root.isSpace) {
            root.updateSpaceSlide(x, y);
            return;
        }
        if (root.bubbleVisible) {
            root.updateBubbleSelection(x, y);
            return;
        }
        if ((root.isLetter || root.hasLongPress) && !root.pointerInsideKey(x, y))
            root.cancelPointer(id);
    }

    function updateSpaceSlide(x, y) {
        if (!root.backend)
            return;
        const dx = x - root.spaceStartX;
        const dy = y - root.spaceStartY;
        if (!root.spaceSliding) {
            if (dx * dx + dy * dy < root.spaceSlideThreshold * root.spaceSlideThreshold)
                return;
            root.spaceSliding = true;
            root.spaceSlideAxis = Math.abs(dx) >= Math.abs(dy) ? "x" : "y";
            root.spaceSlideAnchor = root.spaceSlideAxis === "x" ? root.spaceStartX : root.spaceStartY;
            root.spaceSlideAccum = 0;
            root.backend.haptic();
        }
        const position = root.spaceSlideAxis === "x" ? x : y;
        root.spaceSlideAccum += position - root.spaceSlideAnchor;
        root.spaceSlideAnchor = position;
        const step = root.spaceSlideStep;
        if (root.spaceSlideAxis === "x") {
            while (root.spaceSlideAccum >= step) {
                root.spaceSlideAccum -= step;
                root.backend.tap(106); // KEY_RIGHT
            }
            while (root.spaceSlideAccum <= -step) {
                root.spaceSlideAccum += step;
                root.backend.tap(105); // KEY_LEFT
            }
        } else {
            while (root.spaceSlideAccum >= step) {
                root.spaceSlideAccum -= step;
                root.backend.tap(108); // KEY_DOWN
            }
            while (root.spaceSlideAccum <= -step) {
                root.spaceSlideAccum += step;
                root.backend.tap(103); // KEY_UP
            }
        }
    }

    function resolveTicket(ticket, action) {
        if (!ticket || !root.backend)
            return;
        root.backend.resolveKey(ticket, action);
    }

    function endPointer(id, x, y) {
        if (id !== root.activePointerId)
            return;
        if (!root.isPressed) {
            root.resetPressState(false);
            return;
        }
        root.pointerX = x;
        root.pointerY = y;
        const insideKey = root.pointerInsideKey(x, y);
        if (root.bubbleVisible)
            root.updateBubbleSelection(x, y);

        const ticket = root.activeTicket;
        const wasShift = root.isShiftKey;
        const wasCaps = root.isCapsKey;
        const wasMod = root.isModkey;
        const wasSpace = root.isSpace;
        const spaceSlid = root.spaceSliding;
        const backendRef = root.backend;
        let option = null;

        if (root.isLetter || root.hasLongPress) {
            if (root.bubbleVisible) {
                if (!root.pointerInCorridor) {
                    root.resetPressState(true);
                    root.queuedTicket = null;
                    if (ticket && backendRef)
                        backendRef.cancelKey(ticket);
                    return;
                }
                const index = root.bubbleSelectedIndex >= 0 && root.bubbleSelectedIndex < root.bubbleOptions.length ? root.bubbleSelectedIndex : 1;
                option = root.bubbleOptions[index];
            } else {
                if (!insideKey) {
                    root.resetPressState(true);
                    root.queuedTicket = null;
                    if (ticket && backendRef)
                        backendRef.cancelKey(ticket);
                    return;
                }
                option = root.bubbleOptions[0];
            }
        } else if (root.holdableKey && !insideKey) {
            // Holdable keys already pressed on touch-down; lifting anywhere
            // releases them (same as a physical key).
        }

        const chosen = option;
        const code = root.keycode;
        const forcesShift = root.forcesShift;
        const holdable = root.holdableKey;
        const startedAtRelease = ticket ? ticket.started === true : false;
        const keyIsPage = root.isPageKey;
        const keyIsText = root.isTextKey;
        const pageTarget = root.keyData ? root.keyData.page : null;
        const textValue = root.keyData ? (root.keyData.text || root.keyData.label) : "";
        root.resetPressState(false);
        if (!backendRef)
            return;

        if (wasShift) {
            backendRef.endShiftHold(root.keycode, false);
            return;
        }
        if (wasCaps) {
            backendRef.toggleCaps();
            return;
        }
        if (wasSpace) {
            root.resolveTicket(ticket, function () {
                if (!spaceSlid)
                    backendRef.tap(code);
            });
            return;
        }
        if (wasMod) {
            root.modToggled = !root.modToggled;
            root.modPressStarted = false;
            if (root.modToggled)
                backendRef.retainHeld(root.keycode);
            else
                backendRef.releaseHeld(root.keycode);
            return;
        }
        if (!ticket)
            return;
        root.resolveTicket(ticket, function () {
            if (keyIsPage) {
                if (pageTarget)
                    backendRef.setPage(pageTarget);
                return;
            }
            if (keyIsText) {
                backendRef.commitText(textValue);
                return;
            }
            if (chosen) {
                if (chosen.kind === "letter") {
                    backendRef.commitLetter(chosen.keycode);
                } else if (chosen.base) {
                    if (chosen.shift === true)
                        backendRef.commitExplicit(chosen.keycode, true);
                    else
                        backendRef.commitSymbol(chosen.keycode);
                } else {
                    backendRef.commitExplicit(chosen.keycode, chosen.shift === true);
                }
                return;
            }
            if (forcesShift) {
                backendRef.commitExplicit(code, true);
                return;
            }
            if (holdable) {
                if (startedAtRelease)
                    backendRef.release(code);
                else
                    backendRef.tap(code);
                return;
            }
            backendRef.tap(code);
        });
    }

    function resetPressState(stopRipple) {
        longPressTimer.stop();
        if (root.bubbleItem)
            root.bubbleItem.visible = false;
        root.bubbleVisible = false;
        root.bubbleSelectedIndex = 0;
        root.pointerInCorridor = true;
        root.isPressed = false;
        root.activePointerId = -1;
        root.activeTicket = null;
        root.watchedPanel = null;
        root.spaceSliding = false;
        root.spaceSlideAxis = "";
        root.spaceSlideAnchor = 0;
        root.spaceSlideAccum = 0;
        if (stopRipple)
            ripple.stop();
        else
            ripple.release();
    }

    function cancelPointer(id) {
        if (root.activePointerId === -1)
            return;
        if (id !== undefined && id !== root.activePointerId)
            return;
        const pointerId = root.activePointerId;
        const ticket = root.activeTicket;
        const wasPressed = root.isPressed;
        const wasShift = root.isShiftKey && wasPressed;
        const wasMod = root.isModkey && wasPressed;
        if (pointerId >= 0)
            root.suppressedTouchId = pointerId;
        root.resetPressState(true);
        if (!root.backend)
            return;
        if (wasShift)
            root.backend.endShiftHold(root.keycode, true);
        if (wasMod && root.modPressStarted)
            root.backend.release(root.keycode);
        root.modPressStarted = false;
        if (ticket)
            root.backend.cancelKey(ticket);
        root.queuedTicket = null;
    }

    function resetFromBackend() {
        if (root.activePointerId >= 0)
            root.suppressedTouchId = root.activePointerId;
        root.resetPressState(true);
        root.queuedTicket = null;
        root.modToggled = false;
        root.modPressStarted = false;
    }

    // Compatibility wrappers used by the mouse path/tests.
    function beginPress(x, y) {
        return root.beginPointer(root.mousePointerId, x, y);
    }

    function endPress() {
        root.endPointer(root.activePointerId, root.pointerX, root.pointerY);
    }

    function cancelPress() {
        root.cancelPointer(root.activePointerId);
    }

    function beginAt(id, x, y) {
        return root.beginPointer(id, x, y);
    }

    function updateAt(id, x, y) {
        root.updatePointer(id, x, y);
    }

    function endAt(id, x, y) {
        root.endPointer(id, x, y);
    }

    function cancelAt(id) {
        root.cancelPointer(id);
    }

    function addBlockedTouch(id) {
        if (root.blockedTouchIds.indexOf(id) === -1)
            root.blockedTouchIds = root.blockedTouchIds.concat([id]);
    }

    function removeBlockedTouch(id) {
        const index = root.blockedTouchIds.indexOf(id);
        if (index !== -1) {
            const next = root.blockedTouchIds.slice();
            next.splice(index, 1);
            root.blockedTouchIds = next;
        }
    }

    function touchPressed(touchPoints) {
        if (root.activePointerId !== -1) {
            for (let i = 0; i < touchPoints.length; ++i) {
                const point = touchPoints[i];
                if (point.pressed && point.pointId !== root.activePointerId)
                    root.addBlockedTouch(point.pointId);
            }
            return;
        }
        let chosen = null;
        for (let i = 0; i < touchPoints.length; ++i) {
            const point = touchPoints[i];
            if (!point.pressed)
                continue;
            if (point.pointId === root.suppressedTouchId || root.blockedTouchIds.indexOf(point.pointId) !== -1)
                continue;
            if (!chosen)
                chosen = point;
            else
                root.addBlockedTouch(point.pointId);
        }
        if (chosen) {
            root.suppressedTouchId = -1;
            root.beginPointer(chosen.pointId, chosen.x, chosen.y);
        }
    }

    function touchUpdated(touchPoints) {
        if (root.activePointerId < 0)
            return;
        for (let i = 0; i < touchPoints.length; ++i) {
            const point = touchPoints[i];
            if (point.pointId !== root.activePointerId)
                continue;
            if (point.pressed)
                root.updatePointer(point.pointId, point.x, point.y);
            else
                root.endPointer(point.pointId, point.x, point.y);
            return;
        }
    }

    function touchReleased(touchPoints) {
        for (let i = 0; i < touchPoints.length; ++i) {
            const point = touchPoints[i];
            root.removeBlockedTouch(point.pointId);
            if (root.suppressedTouchId === point.pointId)
                root.suppressedTouchId = -1;
            if (root.activePointerId === point.pointId)
                root.endPointer(point.pointId, point.x, point.y);
        }
    }

    function cancelTouches() {
        if (root.activePointerId !== -1) {
            if (root.activePointerId >= 0)
                root.addBlockedTouch(root.activePointerId);
            root.cancelPointer(root.activePointerId);
        }
        if (root.queuedTicket && root.backend) {
            root.backend.cancelKey(root.queuedTicket);
            root.queuedTicket = null;
        }
        root.blockedTouchIds = [];
    }

    onKeyDataChanged: {
        if (root.activePointerId !== -1 || root.queuedTicket)
            root.cancelTouches();
    }
    onVisibleChanged: {
        if (!root.visible) {
            if (root.activePointerId !== -1)
                root.cancelPointer(root.activePointerId);
            if (root.queuedTicket && root.backend) {
                root.backend.cancelKey(root.queuedTicket);
                root.queuedTicket = null;
            }
        }
    }
    onEnabledChanged: {
        if (!root.enabled) {
            if (root.activePointerId !== -1)
                root.cancelPointer(root.activePointerId);
            if (root.queuedTicket && root.backend) {
                root.backend.cancelKey(root.queuedTicket);
                root.queuedTicket = null;
            }
        }
    }
    onWidthChanged: {
        if (root.width <= 0 || root.height <= 0)
            root.cancelPointer(root.activePointerId);
        else if (root.bubbleVisible)
            root.refreshBubble();
    }
    onHeightChanged: {
        if (root.width <= 0 || root.height <= 0)
            root.cancelPointer(root.activePointerId);
        else if (root.bubbleVisible)
            root.refreshBubble();
    }
    onXChanged: if (root.bubbleVisible) root.refreshBubble()
    onYChanged: if (root.bubbleVisible) root.refreshBubble()

    Component.onDestruction: {
        longPressTimer.stop();
        if (root.isPressed && root.backend) {
            if (root.isShiftKey)
                root.backend.endShiftHold(root.keycode, true);
            else if (root.isModkey && root.modPressStarted)
                root.backend.release(root.keycode);
            else if (root.activeTicket)
                root.backend.cancelKey(root.activeTicket);
        }
        if (root.queuedTicket && root.backend) {
            root.backend.cancelKey(root.queuedTicket);
            root.queuedTicket = null;
        }
        if (root.bubbleItem) {
            root.bubbleItem.visible = false;
            root.bubbleItem.destroy();
            root.bubbleItem = null;
        }
    }

    // Multi-touch rollover: each Key owns its own touch area, so a left thumb
    // holding Shift (or a letter) and a right thumb pressing another key are
    // two independent press/release pairs.
    MultiPointTouchArea {
        anchors.fill: parent
        enabled: !root.isEmpty
        mouseEnabled: false
        minimumTouchPoints: 1
        maximumTouchPoints: 10

        onPressed: touchPoints => root.touchPressed(touchPoints)
        onUpdated: touchPoints => root.touchUpdated(touchPoints)
        onReleased: touchPoints => root.touchReleased(touchPoints)
        onCanceled: root.cancelTouches()
    }

    // Mouse-only fallback: mouseEnabled is false above, so touches never get
    // synthesized into clicks here and the two paths cannot double-fire.
    MouseArea {
        anchors.fill: parent
        enabled: !root.isEmpty
        acceptedButtons: Qt.LeftButton
        onPressed: mouse => root.beginPointer(root.mousePointerId, mouse.x, mouse.y)
        onPositionChanged: mouse => {
            if ((mouse.buttons & Qt.LeftButton) !== 0)
                root.updatePointer(root.mousePointerId, mouse.x, mouse.y);
        }
        onReleased: mouse => root.endPointer(root.mousePointerId, mouse.x, mouse.y)
        onCanceled: root.cancelPointer(root.mousePointerId)
    }
}
