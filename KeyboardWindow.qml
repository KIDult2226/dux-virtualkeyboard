import QtQuick
import QtQuick.Window
import Quickshell
import Quickshell.Wayland
import qs.Common
import qs.Services
import qs.Widgets
import "drag-geometry.js" as DragGeometry

// Docked keyboard.
//
// The surface is exactly the card's block and never leaves the output: a layer
// that is moved fully off screen stops receiving frame callbacks, which freezes
// the Qt animation clock, and a margin-only change carries no buffer damage. So
// the surface stays put (constant margin, constant reservation) and the card
// moves inside it, clipped by the surface's bottom edge, which is where the
// reveal comes from.
//
// Moving the card still dirties the card's whole area, and re-rastering that
// area (~200 draw calls at 2.5x) costs 60-100 ms on the TB522FU. So while the
// contents cannot change - the reveal, the exit, a drag - the card is drawn
// from a cached layer and each frame is one composited quad. The layer has to
// be rendered before the first animated frame, otherwise the animation clock
// spends its whole duration inside that one render; hence the one-frame pending
// phases on both ends.
PanelWindow {
    id: root

    required property var backend
    property bool keyboardVisible: false

    signal keyboardClosed
    signal pinRequested
    // Where the released card is, on the edge both keyboard windows share:
    // `left` from the window's left edge and `topFromBottom` up from its
    // bottom edge. The floating window places the card in the same frame, so
    // a work-area change cannot mirror the handoff.
    signal detachRequested(real left, real topFromBottom)
    // Emitted when a hide starts, before the exit animation. The daemon marks
    // the manual close on the gate immediately so a retap during the animation
    // can reverse it.
    signal hideStarted(bool manual)

    readonly property bool usesVirtualKeyboard: !!backend && backend.usesVirtualKeyboard

    readonly property bool reduceMotion: !!root.backend && root.backend.reduceMotion
    readonly property int showMs: root.reduceMotion ? 0 : 180
    readonly property int hideMs: root.reduceMotion ? 0 : 160
    property real revealProgress: 0
    property bool closing: false
    property bool revealPending: false
    // The warm-up pose: the card sits at its resting place, transparent, for
    // the one frame that renders it into the layer. Without it the first
    // animated frame pays for that render and the animation is already over.
    property bool warmPose: false
    // Same one-frame wait on the way out: the parked card has to be in its
    // layer before the first exit frame, or the whole exit runs inside the
    // frame that renders it.
    property bool hidePending: false
    readonly property bool revealRunning: reveal.running || root.revealPending || root.hidePending
    // The card is drawn from a cached layer whenever its contents cannot
    // change: the reveal, the exit, and a drag. A card-sized scene re-raster
    // costs 60-100 ms here, so a frame that only moves the card must be one
    // composited quad instead. With motion off there is no frame to save.
    readonly property bool layerWarm: root.dragging || Math.abs(root.liftY) > 0.5 || (root.revealRunning && root.showMs > 0)

    // Docked drag. x slides the card inside a surface that does not move
    // sideways. y is read in the card's own frame, which survives the surface
    // growing under the press and the card being lifted with it.
    property bool dragging: false
    property point dragPressCard: Qt.point(0, 0)
    property point dragStartScene: Qt.point(0, 0)
    property real dragLastX: 0
    property real liftX: 0
    property real liftY: 0
    property bool detachReady: false

    // Reserved card block. It is held steady across a card height animation:
    // following every frame would reflow the workspace on every frame.
    property real zoneHeight: 0
    // Set while the daemon hands the card to the floating window: the
    // reservation has to be gone before the replacement surface maps, or the
    // floating card would be seeded against the still-reserved work area.
    property bool releaseZone: false
    // Height of the surface. It takes the larger of the card's target and
    // current height, so a layout switch animates inside one surface instead
    // of reconfiguring it on every frame, and drops back once the card
    // settles.
    property real surfaceHeight: 0

    readonly property real gap: Theme.spacingL
    readonly property bool adjusting: !!root.backend && root.backend.adjustMode
    // A lift or the adjust overlay needs room above the card to move/grow
    // into. It is entered by a press or a toolbar tap, never by the reveal, so
    // the reveal always runs on the small surface.
    readonly property bool tallSurface: root.adjusting || root.dragging || Math.abs(root.liftY) > 0.5

    // The card's top starts on the surface's bottom edge, so it is clipped
    // away by the surface rather than the surface leaving the output, and the
    // exposed height grows from the first frame of the curve.
    readonly property real rise: root.reduceMotion ? 0
                              : DragGeometry.riseOffset(card.height, root.revealProgress)
    readonly property real cardRestX: Math.max(0, Math.round((root.width - card.width) / 2))
    readonly property real cardX: root.cardRestX + root.liftX
    // The warm-up pose is the resting pose; the reveal curve then takes over.
    // Both warm-up frames need real damage, or the window renders nothing and
    // the layer is paid for inside the first animated frame instead: the open
    // shows one pixel of the card's top edge, the exit shifts by half a pixel.
    readonly property real cardNudge: root.hidePending ? 0.5 : 0
    readonly property real cardY: root.height - (root.warmPose ? 1 : card.height) - root.liftY + (root.warmPose ? 0 : root.rise) - root.cardNudge
    // The card's top as a distance from the shared bottom edge: the gap it
    // rests above, its height and the lift of a drag in progress.
    readonly property real cardTopFromBottom: DragGeometry.cardTopFromBottom(root.gap, card.height, root.liftY)
    // The card can be lifted until its top reaches the top of the work area.
    readonly property real maxLiftY: Math.max(0, root.gap + card.height)

    function startReveal() {
        root.revealPending = false;
        root.warmPose = false;
        reveal.stop();
        reveal.from = root.revealProgress;
        reveal.to = 1;
        reveal.duration = root.showMs;
        reveal.start();
    }

    function maybeStartReveal() {
        if (!root.revealPending)
            return;
        root.startReveal();
    }

    function show() {
        const target = CompositorService.getFocusedScreen();
        if (target)
            root.screen = target;
        if (root.keyboardVisible && !root.closing && root.revealProgress >= 1)
            return;
        const freshOpen = !root.keyboardVisible;
        root.closing = false;
        root.hidePending = false;
        hideFallback.stop();
        root.releaseZone = false;
        root.keyboardVisible = true;
        // The reveal runs on the small surface. Never drop a gesture that is
        // still holding the grip.
        if (!root.dragging) {
            root.liftX = 0;
            root.liftY = 0;
        }
        // Only a fresh open may shrink the surface: the card is glued to the
        // surface's bottom edge, so changing its height mid-reveal would move
        // the card.
        if (freshOpen && card.naturalHeight > 0)
            root.surfaceHeight = card.naturalHeight;
        if (root.zoneHeight <= 0 && card.naturalHeight > 0)
            root.zoneHeight = card.naturalHeight;
        if (root.showMs === 0) {
            reveal.stop();
            root.revealPending = false;
            root.warmPose = false;
            root.revealProgress = 1;
            return;
        }
        // A normal open waits for the first mapped frame; a reversed hide
        // resumes immediately from its current progress.
        if (root.revealProgress > 0) {
            root.startReveal();
            return;
        }
        root.revealPending = true;
        root.warmPose = true;
        revealFallback.restart();
    }

    function releaseReservation() {
        root.releaseZone = true;
    }

    function restoreReservation() {
        root.releaseZone = false;
    }

    function hide(manual) {
        if (!root.keyboardVisible || root.closing)
            return;
        // The gate must know immediately, a retap during the exit reverses it.
        root.hideStarted(manual !== false);
        root.revealPending = false;
        root.warmPose = false;
        revealFallback.stop();
        root.closing = true;
        // Reduced motion has no exit animation: close on the same turn instead
        // of holding the card for the one-frame layer warm-up.
        if (root.hideMs === 0) {
            root.hidePending = false;
            reveal.stop();
            root.revealProgress = 0;
            root.closing = false;
            root.keyboardVisible = false;
            root.keyboardClosed();
            return;
        }
        // The exit is card-sized. Park the settled card in its layer first:
        // starting the curve now would spend the whole 160 ms inside the one
        // frame that renders that layer.
        root.hidePending = true;
        hideFallback.restart();
    }

    function startHide() {
        if (!root.hidePending)
            return;
        root.hidePending = false;
        reveal.stop();
        reveal.from = root.revealProgress;
        reveal.to = 0;
        reveal.duration = root.hideMs;
        reveal.start();
    }

    NumberAnimation {
        id: reveal

        target: root
        property: "revealProgress"
        // Symmetric, and fast enough at both ends that a 180 ms open reads as
        // one gesture even when the board renders it in a handful of frames.
        easing.type: Easing.InOutQuad

        onFinished: {
            if (!root.closing)
                return;
            root.closing = false;
            root.keyboardVisible = false;
            root.keyboardClosed();
        }
    }

    // QQuickWindow fires this after the animation step of each frame. It gives
    // the first mapped frame progress 0 instead of starting the animation
    // while the LazyLoader surface is still unexposed. The timer is only a
    // fallback for shells where the signal is not introspectable.
    Connections {
        target: root.contentItem ? root.contentItem.Window.window : null
        enabled: target !== null
        ignoreUnknownSignals: true

        function onAfterAnimating() {
            root.maybeStartReveal();
            root.startHide();
        }
        function onAfterRendering() {
            root.maybeStartReveal();
            root.startHide();
        }
    }

    Timer {
        id: revealFallback

        interval: 16
        repeat: false
        onTriggered: root.maybeStartReveal()
    }

    Timer {
        id: hideFallback

        // One frame, not two-and-a-half. The render signal starts the exit;
        // this fallback only covers shells where it is not introspectable, and
        // a 40 ms fallback visibly held the first close frame.
        interval: 16
        repeat: false
        onTriggered: root.startHide()
    }

    function startDrag(sceneX, sceneY) {
        root.dragging = true;
        root.dragStartScene = Qt.point(sceneX, sceneY);
        root.dragLastX = sceneX;
        // Card-local: the surface may grow under this press, and the card's
        // own y then changes with it, so this frame is the invariant one.
        root.dragPressCard = Qt.point(sceneX - card.x, sceneY - card.y);
        root.detachReady = false;
        card.detachReady = false;
    }

    function moveDrag(sceneX, sceneY) {
        if (!root.dragging)
            return;
        // x stays in the surface frame, which does not move sideways.
        const dx = sceneX - root.dragLastX;
        root.dragLastX = sceneX;
        root.liftX = DragGeometry.clampCardOffset(root.liftX + dx, root.cardRestX, card.width, root.width);
        // y moves the card inside the surface; the card-local delta already
        // contains the applied lift, so subtracting it back is exact.
        root.liftY = DragGeometry.liftFromPress(root.dragPressCard.y, sceneY - card.y, root.liftY, 0, root.maxLiftY);
        root.detachReady = DragGeometry.detachFromPress(root.dragStartScene.x, root.dragStartScene.y, sceneX, sceneY, 36);
        card.detachReady = root.detachReady;
    }

    function finishDrag(sceneX, sceneY) {
        if (!root.dragging)
            return;
        root.moveDrag(sceneX, sceneY);
        root.dragging = false;
        if (root.detachReady) {
            const seed = DragGeometry.detachSeed(sceneX, sceneY, card.width,
                                                 root.height + root.gap, card.gripHalf);
            root.detachRequested(seed.left, seed.topFromBottom);
            return;
        }
        root.detachReady = false;
        card.detachReady = false;
        root.liftX = 0;
        root.liftY = 0;
    }

    function cancelDrag() {
        if (!root.dragging)
            return;
        root.dragging = false;
        root.detachReady = false;
        card.detachReady = false;
        root.liftX = 0;
        root.liftY = 0;
    }

    Behavior on liftX {
        enabled: !root.dragging
        NumberAnimation {
            duration: root.reduceMotion ? 0 : 130
            easing.type: Easing.OutCubic
        }
    }
    Behavior on liftY {
        enabled: !root.dragging
        NumberAnimation {
            duration: root.reduceMotion ? 0 : 130
            easing.type: Easing.OutCubic
        }
    }

    Connections {
        target: card

        function onNaturalHeightChanged() {
            root.surfaceHeight = Math.max(root.surfaceHeight, card.naturalHeight, card.height);
            // First resolve: the reservation must be in place before the
            // reveal starts. Later changes animate; wait for them to settle.
            if (root.zoneHeight <= 0) {
                root.zoneHeight = card.naturalHeight;
                return;
            }
            zoneSettle.restart();
        }

        // A shrink animates inside the surface that is already tall enough;
        // a grow asked for its target height in onNaturalHeightChanged.
        function onHeightChanged() {
            root.surfaceHeight = Math.max(root.surfaceHeight, card.height);
            if (root.zoneHeight <= 0)
                root.zoneHeight = card.height;
        }
    }

    Timer {
        id: zoneSettle

        interval: 180
        repeat: false
        onTriggered: {
            if (root.dragging || root.adjusting || root.revealRunning || card.naturalHeight <= 0)
                return;
            root.zoneHeight = card.naturalHeight;
            root.surfaceHeight = card.naturalHeight;
        }
    }

    Connections {
        target: root.backend
        enabled: root.backend !== null
        ignoreUnknownSignals: true

        function onAdjustModeChanged() {
            if (root.backend.adjustMode || !root.keyboardVisible)
                return;
            root.zoneHeight = card.naturalHeight;
            root.surfaceHeight = card.naturalHeight;
            root.clampLift();
        }
    }

    function clampLift() {
        if (root.dragging)
            return;
        root.liftX = DragGeometry.clampCardOffset(root.liftX, root.cardRestX, card.width, root.width);
        root.liftY = Math.min(root.liftY, root.maxLiftY);
    }

    onWidthChanged: root.clampLift()

    visible: keyboardVisible
    color: "transparent"

    // Left and right are anchored so the width tracks the workspace and the
    // card's own width animation never resizes the surface. With bottom as the
    // third anchor Smithay derives the bottom exclusive edge from the missing
    // top anchor. The margin never animates: the surface stays fully on the
    // output, or it would stop receiving frame callbacks.
    anchors {
        left: true
        right: true
        bottom: true
    }
    margins.bottom: Math.round(root.gap)
    // Exactly one reservation: the block the card occupies at the bottom of
    // this surface. Smithay places this surface above the dock's own
    // reservation, so the dock must not be added again here.
    exclusiveZone: (root.keyboardVisible && !root.releaseZone) ? Math.round(root.zoneHeight) : 0
    implicitWidth: 0
    implicitHeight: root.tallSurface ? (root.screen ? root.screen.height : 0) : root.surfaceHeight

    WlrLayershell.namespace: "dms:plugins:virtualKeyboard"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: (root.keyboardVisible && !root.usesVirtualKeyboard) ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None

    // The resting card block. It never changes during a reveal, so a frame is
    // a content change, not a new input region.
    Region {
        id: restMask

        x: root.cardRestX
        y: 0
        width: card.width
        height: card.height
    }
    // The card's actual rect. A tall surface (adjust mode, a lift) glues the
    // card to the bottom edge, so the resting block above would leave the
    // lower part of the card, including the adjust handles and the done
    // button, outside the input region.
    Region {
        id: cardMask

        x: card.x
        y: card.y
        width: card.width
        height: card.height
    }
    // A small halo around the moving card keeps the pointer stream alive if
    // the mask commit lags behind a fast drag. Never the whole screen.
    Region {
        id: dragMask

        x: card.x - 64
        y: card.y - 64
        width: card.width + 128
        height: card.height + 128
    }
    mask: root.dragging ? dragMask : (root.tallSurface ? cardMask : restMask)

    // The blur follows the card, so the visible part of a rising card is the
    // only blurred area. It is clipped to the window by the component.
    WindowBlur {
        id: cardBlur

        targetWindow: root
        surfaceColor: card.color
        // An opaque card (popupTransparency 1.0) asks for no blur at all. A
        // region that follows the card every frame would dirty a card-sized
        // area on each reveal frame for nothing, so its geometry only tracks
        // the card when the theme actually makes the card translucent.
        readonly property bool live: card.color.a < 1

        blurX: root.cardRestX
        blurY: cardBlur.live ? card.y : 0
        blurWidth: root.keyboardVisible && cardBlur.live ? card.width : 0
        blurHeight: cardBlur.live ? card.height : 0
        blurRadius: Theme.cornerRadius
    }

    FocusScope {
        anchors.fill: parent
        focus: root.keyboardVisible && !root.usesVirtualKeyboard

        Keys.onEscapePressed: root.hide()

        KeyboardCard {
            id: card

            x: root.cardX
            // Glued to the surface's bottom edge for the whole reveal: the
            // card travels inside the surface and is clipped by its bottom
            // edge, one gap above the Dock. The warm-up frame leaves one
            // pixel of the card's top edge inside the surface so the layer is
            // rendered before the curve starts; that sliver is invisible at
            // the bottom edge and is where the rise begins anyway.
            y: root.cardY
            backend: root.backend
            pinned: false
            detachReady: root.detachReady
            cached: root.layerWarm
            interactive: !root.revealRunning
            availableWidth: Math.max(0, root.width - Theme.spacingL * 2)
            onPinClicked: root.pinRequested()
            onHideClicked: root.hide()
            onDragStarted: (sceneX, sceneY) => root.startDrag(sceneX, sceneY)
            onDragMoved: (sceneX, sceneY) => root.moveDrag(sceneX, sceneY)
            onDragFinished: (sceneX, sceneY) => root.finishDrag(sceneX, sceneY)
            onDragCanceled: root.cancelDrag()
        }
    }
}
