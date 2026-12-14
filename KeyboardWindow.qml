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
// from a cached layer. KeyboardMotion waits for its first submitted frame.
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
    readonly property real revealProgress: reveal.progress
    property bool closing: false
    readonly property bool layerWarm: root.dragging || Math.abs(root.liftY) > 0.5 || reveal.running

    // Keep the grab in the press frame. The layer grows upwards after down;
    // its new height is not pointer travel.
    property bool dragging: false
    property point dragStartScene: Qt.point(0, 0)
    property point dragStartLift: Qt.point(0, 0)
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
    // Leave the top edge inside the surface for the first layer render.
    readonly property real cardY: Math.max(0, root.height - card.height - root.liftY + Math.min(root.rise, card.height - 1))
    // The card's top as a distance from the shared bottom edge: the gap it
    // rests above, its height and the lift of a drag in progress.
    readonly property real cardTopFromBottom: DragGeometry.cardTopFromBottom(root.gap, card.height, root.liftY)

    function show() {
        const target = CompositorService.getFocusedScreen();
        if (target)
            root.screen = target;
        if (root.keyboardVisible && !root.closing)
            return;
        const freshOpen = !root.keyboardVisible;
        root.closing = false;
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
        reveal.moveTo(1, root.reduceMotion);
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
        root.closing = true;
        reveal.moveTo(0, root.reduceMotion);
    }

    KeyboardMotion {
        id: reveal

        surface: card
        duration: root.closing ? 160 : 180
        onFinished: {
            if (!root.closing)
                return;
            root.closing = false;
            root.keyboardVisible = false;
            root.keyboardClosed();
        }
    }

    function startDrag(sceneX, sceneY) {
        root.dragStartScene = Qt.point(sceneX, sceneY);
        root.dragStartLift = Qt.point(root.liftX, root.liftY);
        root.dragging = true;
        root.detachReady = false;
    }

    function moveDrag(sceneX, sceneY) {
        if (!root.dragging)
            return;
        const dx = sceneX - root.dragStartScene.x;
        root.liftX = DragGeometry.clampCardOffset(root.dragStartLift.x + dx, root.cardRestX, card.width, root.width);
        root.liftY = DragGeometry.liftFromPress(root.dragStartLift.y, root.dragStartScene.y, sceneY);
        root.detachReady = DragGeometry.detachFromPress(root.dragStartScene.x, root.dragStartScene.y, sceneX, sceneY, 36);
    }

    function finishDrag(sceneX, sceneY) {
        if (!root.dragging)
            return;
        root.moveDrag(sceneX, sceneY);
        root.dragging = false;
        if (root.detachReady) {
            // Preserve the actual grab offset, even away from the grip centre.
            // The floating layer clamps the result to its final work area.
            root.detachRequested(root.cardX, root.cardTopFromBottom);
            return;
        }
        root.liftX = 0;
        root.liftY = 0;
    }

    function cancelDrag() {
        if (!root.dragging)
            return;
        root.dragging = false;
        root.detachReady = false;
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

        function onResizingChanged() {
            if (!card.resizing && root.keyboardVisible)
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
            if (root.dragging || root.adjusting || reveal.running || card.resizing || card.naturalHeight <= 0)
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

        blurX: cardBlur.live ? card.x : root.cardRestX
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
            interactive: !reveal.running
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
