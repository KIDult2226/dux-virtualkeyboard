pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.Common
import qs.Services
import "board-geometry.js" as Board
import "drag-geometry.js" as Drag
import "keyboard-spring.js" as Spring
import "placement.js" as Placement
import "text-input-geometry.js" as TextInputGeometry

// Fixed-bottom and floating positions use the same output coordinates,
// surface, touch grab and app focus. Neither reserves work area; only an
// explicit dedicated-area session (reserved) owns a bottom edge.
PanelWindow {
    id: root

    required property var backend
    required property bool floating
    // Explicit exclusive-area session only (dedicatedOnAutoShow auto open).
    // Position fixed/floating never reserves the work area by itself.
    property bool reserved: false
    required property bool editingText
    property bool liftSupported: false
    property bool trustedInputSupported: false
    property bool textInputGeometrySupported: false
    property bool trustedInputActive: false
    property bool keyboardVisible: false
    property bool closing: false
    // True after the visible layer window has committed its first frame, so a
    // geometry subscription cannot race ahead of the compositor mapping the
    // trusted input surface.
    property bool layerReady: false
    property int geometryWindowId: -1
    property var geometryField: null
    property int geometrySerial: 0
    property string geometryKind: ""
    readonly property string geometryStatus: textInputGeometry.status
    signal keyboardClosed()
    signal pinRequested()
    signal reserveDropRequested()
    signal dismissRequested()

    Connections {
        target: root.backend
        function onLayoutUserChanged() {
            if (root.reserved)
                root.reserveDropRequested();
        }
    }

    color: "transparent"
    visible: root.keyboardVisible
    // The layer surface is sized to the painted keyboard bounds instead of
    // covering the whole output. A full-screen transparent overlay still makes
    // niri composite a full-resolution surface every frame while it is mapped.
    anchors { top: true; left: true }
    margins.left: root.surfaceX
    margins.top: root.surfaceY
    implicitWidth: root.surfaceWidth
    implicitHeight: root.surfaceHeight
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.namespace: "dms:plugins:virtualKeyboard"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

    readonly property bool split: root.backend.layoutMode === "split"
    readonly property bool adjusting: root.backend.adjustMode
    readonly property bool reduceMotion: root.backend.reduceMotion
    // Frame profiles and placement always use logical output coordinates.
    readonly property real screenWidth: root.screen ? root.screen.width : Screen.width
    readonly property real screenHeight: root.screen ? root.screen.height : Screen.height
    readonly property int surfacePad: 8
    readonly property real revealDrop: Math.min(80, root.frame.h)
    readonly property real compactSurfaceX: Math.max(0, Math.floor(root.left - root.surfacePad))
    readonly property real compactSurfaceY: Math.max(0, Math.floor(Math.min(root.homeY, root.frame.y) - root.surfacePad))
    readonly property real compactSurfaceWidth: Math.max(1, Math.min(root.screenWidth, Math.ceil(root.left + root.span + root.surfacePad)) - root.compactSurfaceX)
    readonly property real compactSurfaceHeight: Math.max(1, Math.min(root.screenHeight, Math.ceil(Math.max(root.homeY, root.frame.y) + root.frame.h + root.revealDrop + root.surfacePad)) - root.compactSurfaceY)
    // A moving layer surface changes the surface-local origin of the next
    // pointer event before the compositor has applied our new margins. Mapping
    // that event with the live compact origin feeds the drag back into itself
    // and sends the keyboard to the screen edge. Keep the surface fixed at
    // (0, 0) over the output for the short time a drag or adjust gesture needs
    // to move it, so touch coordinates stay output coordinates.
    readonly property bool expandedSurface: root.dragging || root.adjusting
    property bool surfaceSettled: true
    property int surfaceSettleFrames: 0
    readonly property real surfaceX: root.expandedSurface ? 0 : root.compactSurfaceX
    readonly property real surfaceY: root.expandedSurface ? 0 : root.compactSurfaceY
    readonly property real surfaceWidth: root.expandedSurface ? root.screenWidth : root.compactSurfaceWidth
    readonly property real surfaceHeight: root.expandedSurface ? root.screenHeight : root.compactSurfaceHeight
    readonly property string profile: "board_" + (screenWidth >= screenHeight ? "landscape" : "portrait") + "_" +
                                      (split ? "split" : "full") + (floating ? "_float" : "_dock")
    readonly property var recommended: Board.defaults(screenWidth, screenHeight, split, floating)
    readonly property var preferred: {
        const plugin = root.backend.pluginId;
        const saved = PluginService.loadPluginData(plugin, root.profile, null);
        if (saved)
            return Board.unpack(saved, root.screenWidth, root.screenHeight, root.split);
        const initial = Placement.initialFrame(root.recommended, root.screenWidth, root.screenHeight, root.split,
                                                PluginService.loadPluginData(plugin, "keyWidthPercent", 0),
                                                PluginService.loadPluginData(plugin, "keyHeightPercent", 0),
                                                PluginService.loadPluginData(plugin, "gapPercent", 0));
        return Board.constrain(initial, root.screenWidth, root.screenHeight, root.split);
    }
    property var draft: null
    property var dragStart: null
    property var dragSamples: []
    property bool springsReady: false
    property point pressPoint
    // Touch grabs keep reporting coordinates in the surface origin from
    // touch-down even after the layer surface is expanded full-screen.
    property bool dragFromTouch: false
    property real dragMapX: 0
    property real dragMapY: 0
    property int owner: -1
    readonly property bool dragging: root.owner >= 0
    property bool detachReady: false
    readonly property var resting: editor.plannedFrame
    readonly property var frame: root.draft ?? root.resting
    readonly property real visualC: frameSpringX.value
    readonly property real visualY: frameSpringY.value
    readonly property real span: root.split ? 2 * frame.w + frame.g : frame.w
    readonly property real left: root.visualC - root.span / 2
    readonly property real right: root.visualC + frame.g / 2
    readonly property int inset: 10
    readonly property int gridTop: 84
    readonly property real gridHeight: Math.max(0, root.frame.h - root.gridTop - 6)
    readonly property real homeY: root.visualY
    readonly property real panelY: root.homeY + Drag.riseOffset(root.revealDrop, reveal.progress)
    readonly property bool blurActive: root.keyboardVisible && BlurService.enabled && BlurService.available && Theme.readableSurface.a < 1
    readonly property int workInset: editor.inset
    readonly property bool fieldKnown: editor.fieldKnown
    readonly property bool geometryApplied: editor.geometryUsed
    readonly property string geometryAppliedKind: editor.geometryUsed ? editor.geometryKind : ""
    readonly property real windowLift: editor.appliedLift
    readonly property bool revealRunning: reveal.running
    readonly property real revealProgress: reveal.progress

    EditorBounds {
        id: editor
        tracking: root.keyboardVisible && root.editingText && !root.closing
        output: root.screen
        board: root.preferred
        split: root.split
        minimumHeight: root.split ? Board.MIN_SPLIT_HEIGHT : Board.MIN_FULL_HEIGHT
        // Only the explicit dedicated-area session may reserve an edge.
        reserved: root.reserved && root.keyboardVisible && !root.closing
        liftSupported: root.liftSupported
        geometryWindowId: root.geometryWindowId
        geometryField: root.geometryField
        geometrySerial: root.geometrySerial
        geometryKind: root.geometryKind
    }

    NiriTextInputGeometry {
        id: textInputGeometry
        socketPath: NiriService.socketPath || ""
        active: root.textInputGeometrySupported && root.trustedInputSupported &&
                root.trustedInputActive && root.keyboardVisible && !root.closing &&
                root.layerReady
        onEvent: ev => root.applyGeometryEvent(ev)
    }

    NiriTrustedInput {
        id: trustedInput
        socketPath: NiriService.socketPath || ""
        active: root.trustedInputSupported && root.keyboardVisible && !root.closing
        onTrustedChanged: root.trustedInputActive = trustedInput.trusted
    }

    readonly property string trustedInputStatus: trustedInput.status

    // QQuickWindow emits frameSwapped after the first committed Wayland buffer
    // of this layer surface. Do not gate on backingWindowVisible: Dux sets it
    // before the compositor configures and maps the layer. Retry on a real IPC
    // error remains the fallback if the compositor processes the subscription
    // before that commit.
    Connections {
        target: root.contentItem ? root.contentItem.Window.window : null
        enabled: target !== null
        ignoreUnknownSignals: true
        function onFrameSwapped() {
            if (root.keyboardVisible && !root.closing)
                root.layerReady = true;
            if (root.expandedSurface && !root.surfaceSettled) {
                root.surfaceSettleFrames += 1;
                if (root.surfaceSettleFrames >= 3)
                    root.surfaceSettled = true;
                else if (root.contentItem)
                    root.contentItem.Window.window?.update();
            }
        }
    }

    function clearGeometry() {
        if (root.geometryField === null && root.geometryWindowId === -1 && root.geometryKind === "")
            return;
        root.geometryWindowId = -1;
        root.geometryField = null;
        root.geometryKind = "";
        root.geometrySerial++;
    }

    function applyGeometryEvent(ev) {
        if (!ev || typeof ev !== "object")
            return;
        if (ev.kind === "clear") {
            root.clearGeometry();
            return;
        }
        if (ev.kind === "geometry") {
            if (typeof ev.windowId !== "number" || !ev.rect)
                return;
            root.geometryWindowId = ev.windowId;
            root.geometryField = ev.rect;
            root.geometryKind = "geometry";
            root.geometrySerial++;
            return;
        }
        if (ev.kind === "tap") {
            if (typeof ev.windowId !== "number" || !ev.point)
                return;
            const field = TextInputGeometry.tapField(ev.point);
            if (!field)
                return;
            root.geometryWindowId = ev.windowId;
            root.geometryField = field;
            root.geometryKind = "tap";
            root.geometrySerial++;
        }
    }

    // Trusted input lets clicks on this non-focusable overlay keep the app's
    // text focus and open xdg popups (password/autofill candidates). It uses a
    // minimal same-process connection and reads the real reply so a refused or
    // lost connection is never reported as trusted; hiding/destroy closes it.
    function clearTrustedInput() {
        if (trustedInput)
            trustedInput.closeSocket();
        root.trustedInputActive = false;
    }

    function show() {
        if (root.keyboardVisible && !root.closing)
            return;
        if (!root.keyboardVisible) {
            root.layerReady = false;
            const target = CompositorService.getFocusedScreen() ?? Quickshell.screens[0];
            if (target)
                root.screen = target;
        }
        root.closing = false;
        root.clearGeometry();
        root.keyboardVisible = true;
        reveal.moveTo(1, root.reduceMotion);
    }

    function hide() {
        if (!root.keyboardVisible || root.closing)
            return;
        root.closing = true;
        root.clearGeometry();
        reveal.moveTo(0, root.reduceMotion);
    }

    function finishHide() {
        if (!root.closing || reveal.running)
            return;
        root.clearGeometry();
        root.layerReady = false;
        root.clearTrustedInput();
        root.keyboardVisible = false;
        root.keyboardClosed();
    }

    function clearInput() {
        root.cancelInteraction();
        root.backend.clipboardOpen = false;
        root.backend.handwritingOpen = false;
        if (root.backend.voiceOpen)
            root.backend.cancelVoice();
        clipboard.clearHistoryView();
    }

    function cancelInteraction() {
        root.owner = -1;
        root.detachReady = false;
        root.dragStart = null;
        root.backend.adjustMode = false;
        root.draft = null;
    }

    function commitFrame(profile, value) {
        root.backend.persist(profile, Board.pack(value, root.screenWidth, root.screenHeight));
    }

    function screenPoint(point) {
        return Qt.point(point.x + root.surfaceX, point.y + root.surfaceY);
    }

    function dragScreenPoint(point) {
        if (root.dragFromTouch)
            return Qt.point(point.x + root.dragMapX, point.y + root.dragMapY);
        return root.screenPoint(point);
    }

    onExpandedSurfaceChanged: {
        if (root.expandedSurface) {
            root.surfaceSettled = false;
            root.surfaceSettleFrames = 0;
            if (root.contentItem)
                root.contentItem.Window.window?.update();
        } else {
            root.surfaceSettled = true;
            root.surfaceSettleFrames = 0;
        }
    }

    function syncFrameSpring(immediate, velocityX = 0, velocityY = 0) {
        if (!root.frame || !root.springsReady)
            return;
        if (immediate || root.reduceMotion) {
            frameSpringX.snapTo(root.frame.c);
            frameSpringY.snapTo(root.frame.y);
            return;
        }
        frameSpringX.retarget(root.frame.c, velocityX);
        frameSpringY.retarget(root.frame.y, velocityY);
    }

    function sampleDrag(x, y) {
        const now = Date.now();
        const samples = root.dragSamples.filter(sample => now - sample.time < Spring.velocityWindowMs);
        samples.push({ "x": x, "y": y, "time": now });
        root.dragSamples = samples;
    }

    onFrameChanged: {
        if (!root.springsReady || root.dragging)
            return;
        root.syncFrameSpring(root.adjusting);
    }

    Component.onCompleted: {
        root.springsReady = true;
        root.syncFrameSpring(true);
    }

    function beginDrag(index, origin, touch) {
        if (root.dragging || root.adjusting || root.closing)
            return;
        if (root.reserved)
            root.reserveDropRequested();
        root.backend.cancelPendingInput();
        root.dragFromTouch = touch === true;
        root.dragMapX = root.surfaceX;
        root.dragMapY = root.surfaceY;
        root.pressPoint = origin;
        root.dragStart = root.frame;
        root.owner = index;
        root.dragSamples = [];
        root.sampleDrag(root.frame.c, root.frame.y);
        root.syncFrameSpring(true);
    }

    function moveDrag(index, position) {
        if (root.owner !== index || !root.surfaceSettled)
            return;
        const dx = position.x - root.pressPoint.x;
        const dy = position.y - root.pressPoint.y;
        root.detachReady = !root.floating && Drag.detachFromPress(root.pressPoint.x, root.pressPoint.y, position.x, position.y, 36);
        root.draft = Board.drag(root.dragStart, "full", "group", dx, dy, root.screenWidth, root.screenHeight, root.split);
        root.syncFrameSpring(true);
        root.sampleDrag(root.draft.c, root.draft.y);
    }

    function endDrag(index, position) {
        if (root.owner !== index)
            return;
        root.moveDrag(index, position);
        const frame = root.frame;
        const detaching = root.detachReady;
        const velocity = Spring.dragVelocity(root.dragSamples, Date.now(), Spring.velocityWindowMs);
        root.dragSamples = [];
        if (detaching) {
            // Persist the release position in the floating slot only.
            const nextProfile = root.profile.replace(/_dock$/, "_float");
            root.commitFrame(nextProfile, frame);
            root.pinRequested();
        } else if (root.floating && frame !== root.dragStart) {
            const snap = Drag.snapToEdges(root.left, frame.y, root.span, frame.h, root.screenWidth, root.screenHeight, 24);
            root.commitFrame(root.profile, { c: snap.x + root.span / 2, y: snap.y, w: frame.w, h: frame.h, g: frame.g });
        }
        root.cancelInteraction();
        if (detaching)
            root.syncFrameSpring(true);
        else
            root.syncFrameSpring(false, velocity.x, velocity.y);
    }

    onProfileChanged: if (root.keyboardVisible) root.cancelInteraction()
    onScreenWidthChanged: if (root.dragging || root.adjusting) root.cancelInteraction()
    onScreenHeightChanged: if (root.dragging || root.adjusting) root.cancelInteraction()
    onAdjustingChanged: {
        if (root.adjusting) {
            if (root.reserved)
                root.reserveDropRequested();
            root.backend.clipboardOpen = false;
            root.backend.handwritingOpen = false;
            if (root.backend.voiceOpen)
                root.backend.cancelVoice();
            root.draft = root.preferred;
        } else {
            root.draft = null;
        }
    }

    Component.onDestruction: {
        root.clearGeometry();
        root.clearTrustedInput();
    }

    KeyboardMotion {
        id: reveal
        surface: stage
        duration: root.closing ? 145 : 170
        onFinished: {
            // Some clients disable and re-enable text input before the
            // first swap. Let a reversal keep the original layer and blur.
            if (root.closing)
                Qt.callLater(root.finishHide);
        }
    }

    KeyboardSpring {
        id: frameSpringX
        surface: stage
    }

    KeyboardSpring {
        id: frameSpringY
        surface: stage
    }

    // Both compositing and hit testing use exactly the painted rounded
    // rectangles. The center gap never swallows the application's touches.
    mask: Region {
        id: panels
        Region {
            x: root.left - root.surfaceX
            y: root.panelY - root.surfaceY
            width: root.frame.w
            height: root.frame.h
            radius: Theme.cornerRadius
        }
        Region {
            x: root.right - root.surfaceX
            y: root.panelY - root.surfaceY
            width: root.split ? root.frame.w : 0
            height: root.split ? root.frame.h : 0
            radius: root.split ? Theme.cornerRadius : 0
        }
        Region {
            x: root.left + root.inset - root.surfaceX
            y: root.panelY + root.gridTop - root.surfaceY
            width: root.backend.handwritingOpen ? root.span - 2 * root.inset : 0
            height: root.backend.handwritingOpen ? root.gridHeight : 0
            radius: Theme.cornerRadius
        }
        Region {
            x: root.left + root.inset - root.surfaceX
            y: root.panelY + root.gridTop - 54 - root.surfaceY
            width: root.backend.voiceOpen ? root.span - 2 * root.inset : 0
            height: root.backend.voiceOpen ? 48 : 0
            radius: Theme.cornerRadiusS
        }
    }
    BackgroundEffect.blurRegion: root.blurActive ? panels : null

    Item {
        id: stage
        x: -root.surfaceX
        y: -root.surfaceY
        width: root.screenWidth
        height: root.screenHeight
        enabled: !root.closing
        opacity: reveal.progress

        Repeater {
            model: root.split ? 2 : 1
            delegate: KeyboardCard {
                required property int index
                x: index === 0 ? root.left : root.right
                y: root.panelY
                width: root.frame.w
                height: root.frame.h
                backend: root.backend
                side: root.split ? (index === 0 ? "left" : "right") : "full"
                floating: root.floating
                movable: !reveal.running && !root.adjusting && (!root.dragging || root.owner === index)
                cached: reveal.running || root.dragging
                detachReady: root.detachReady
                inset: root.inset
                gridTop: root.gridTop
                gridHeight: root.gridHeight
                enabled: !root.adjusting
                onPinClicked: root.pinRequested()
                onHideClicked: root.dismissRequested()
                onDragStarted: (origin, touch) => root.beginDrag(index, root.screenPoint(origin), touch)
                onDragMoved: position => root.moveDrag(index, root.dragScreenPoint(position))
                onDragFinished: position => root.endDrag(index, root.dragScreenPoint(position))
                onDragCanceled: if (root.owner === index) root.cancelInteraction()
            }
        }

        ClipboardPanel {
            id: clipboard
            x: root.left + root.inset
            y: root.panelY + root.gridTop + (1 - opacity) * 8
            width: root.span - 2 * root.inset
            height: root.gridHeight
            backend: root.backend
            gapWidth: root.split ? root.frame.g + 2 * root.inset : 0
            opacity: root.backend.clipboardOpen ? 1 : 0
            enabled: root.backend.clipboardOpen && !root.adjusting && !root.closing
            visible: root.backend.clipboardOpen || opacity > 0
            Behavior on opacity {
                enabled: !root.reduceMotion
                NumberAnimation { duration: 125; easing.type: Easing.OutCubic }
            }
        }

        Loader {
            id: handwritingPanelLoader
            active: root.backend.handwritingOpen
            x: root.left + root.inset
            y: root.panelY + root.gridTop
            width: root.span - 2 * root.inset
            height: root.gridHeight
            enabled: root.backend.handwritingOpen && !root.adjusting && !root.closing
            sourceComponent: HandwritingPanel {
                backend: root.backend
                onTextRecognized: text => root.backend.commitText(text)
            }
        }

        VoicePanel {
            id: voicePanel
            x: root.left + root.inset
            y: root.panelY + root.gridTop - height - 6
            width: root.span - 2 * root.inset
            height: 48
            backend: root.backend
            visible: root.backend.voiceOpen
            enabled: root.backend.voiceOpen && !root.adjusting && !root.closing
        }

        Loader {
            anchors.fill: parent
            active: root.adjusting
            enabled: root.surfaceSettled
            sourceComponent: SplitAdjustOverlay {
                frame: root.frame
                split: root.split
                reduceMotion: root.reduceMotion
                onPreview: value => { if (root.adjusting) root.draft = value; }
                onResetRequested: root.draft = root.recommended
                onAccepted: {
                    root.commitFrame(root.profile, root.frame);
                    root.cancelInteraction();
                }
                onCanceled: root.cancelInteraction()
            }
        }
    }
}
