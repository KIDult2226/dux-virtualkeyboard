pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs.Common
import qs.Services
import qs.Widgets
import "placement.js" as Placement
import "niri-compat.js" as NiriCompat
import "text-input-geometry.js" as TextInputGeometry

// The visible keyboard never owns the work area in regular overlay mode,
// whether its position profile is floating or fixed at the bottom. Only an
// explicit dedicated-area session (reserved=true) owns a bottom edge. In
// overlay mode a known field first lets a bottom keyboard use the remaining
// bottom slack; only a real residual intersection lifts the focused window by
// the minimum needed amount. Unknown coordinates leave everything untouched.
Item {
    id: root

    required property bool tracking
    required property bool reserved
    required property var output
    required property var board
    required property bool split
    required property int minimumHeight
    property bool liftSupported: false

    readonly property var client: root.tracking && NiriService.currentOutput === root.output?.name
                                  ? NiriService.windows.find(w => w.is_focused) : null
    readonly property string session: root.client?.pid > 0 ? `${root.client.id}:${root.client.pid}` : ""
    property var field: null
    property bool measured: false
    property int epoch: 0
    property string lastWindowSizeKey: ""
    property bool refreshQueued: false
    property var liftState: Placement.createLift()
    property var moved: null
    property bool constrained: false
    // Validated niri -9 text-input-v3 geometry/tap in client-content-local
    // coordinates. It takes priority over the AT-SPI helper while it matches
    // the focused window; stale window ids, old sizes and cleared geometry are
    // rejected so old window data is never reused.
    property int geometryWindowId: -1
    property var geometryField: null
    property int geometrySerial: 0
    property int geometryRejectedThrough: 0
    property string geometryKind: ""
    readonly property var geometryRect: {
        if (!root.tracking || !root.client || !root.geometryField)
            return null;
        if (root.geometrySerial <= root.geometryRejectedThrough)
            return null;
        if (root.geometryWindowId !== root.client.id)
            return null;
        return TextInputGeometry.sanitizeRect(root.geometryField, root.client.layout?.window_size);
    }
    // The AT-SPI helper normally reports a complete editable control (or its
    // caret for a large editor). Prefer it only when it is a valid small field
    // consistent with the current niri caret/tap (inside the field); if the
    // helper lags behind on another field, or reports a giant editor control,
    // fall back to the niri caret instead of moving by a stale box. Without a
    // current niri event, the helper field remains the only measurement.
    readonly property int windowHeight: root.client?.layout?.window_size?.[1] ?? 0
    readonly property bool helperFieldUsable: TextInputGeometry.helperFieldUsable(
        root.field, root.geometryRect, root.geometryKind, root.windowHeight)
    readonly property bool geometryUsed: root.geometryRect !== null && !root.helperFieldUsable
    readonly property var activeField: root.geometryUsed ? root.geometryRect
        : (root.helperFieldUsable ? root.field : null)
    property var popupField: null

    // Planning coordinates ignore the compositor's temporary lift_y.
    readonly property var bounds: root.client ? Placement.naturalOutputRect(root.activeField, root.client.layout) : null
    readonly property var popupBounds: root.client && root.bounds !== null && root.helperFieldUsable && root.popupField
                                        ? Placement.naturalOutputRect(root.popupField, root.client.layout) : null
    // The helper's field is the complete editable control rect; keep that
    // fully visible when popup lift is capped.
    readonly property var popupFieldCap: root.client && root.popupBounds && root.helperFieldUsable && root.field
                                          ? Placement.naturalOutputRect(root.field, root.client.layout) : null
    readonly property bool fieldKnown: root.bounds !== null
    readonly property string fieldKey: {
        const f = root.activeField;
        const p = root.popupBounds;
        if (!f)
            return "";
        const field = `${Math.round(f.x)},${Math.round(f.y)},${Math.round(f.w)},${Math.round(f.h)}`;
        if (!p)
            return field;
        const c = root.popupFieldCap;
        const cap = c ? `|${Math.round(c.x)},${Math.round(c.y)},${Math.round(c.w)},${Math.round(c.h)}` : "";
        return `${field}|${Math.round(p.x)},${Math.round(p.y)},${Math.round(p.w)},${Math.round(p.h)}${cap}`;
    }
    onGeometryFieldChanged: if (root.tracking && !root.reserved) root.scheduleRefresh()
    onGeometrySerialChanged: if (root.tracking && !root.reserved) root.scheduleRefresh()
    onHelperFieldUsableChanged: if (root.tracking && !root.reserved) root.scheduleRefresh()
    onPopupFieldChanged: if (root.tracking && !root.reserved) root.scheduleRefresh()
    onPopupFieldCapChanged: if (root.tracking && !root.reserved) root.scheduleRefresh()
    readonly property real topReservation: root.output
                                             ? Math.round(ShellLayout.edge(root.output, "top")?.reservation ?? 0) : 0
    readonly property int outputWidth: root.output?.width ?? 0
    readonly property int outputHeight: root.output?.height ?? 0
    readonly property int existingBottom: root.output ? Math.round((ShellLayout.edge(root.output, "bottom")?.reservation ?? 0)
                                                                 + SettingsData.dockReservationForEdge(root.output, "bottom")) : 0
    readonly property int capacity: root.output ? Placement.maxInset(root.board, root.outputHeight, root.existingBottom) : 0
    readonly property int inset: root.reserved ? root.capacity : 0
    readonly property var obstruction: root.bounds ?? (root.client?.is_floating ? Placement.clientRect(root.client.layout) : null)
    readonly property var overlayPlan: root.reserved ? null : Placement.overlayPlan(
        root.board, root.split, root.bounds, root.outputWidth, root.outputHeight, root.minimumHeight,
        root.popupBounds, root.topReservation, root.popupFieldCap)
    readonly property var plannedFrame: {
        if (!root.tracking)
            return root.board;
        if (root.reserved) {
            return root.constrained ? Placement.avoidField(root.board, root.split, root.obstruction,
                                                           root.outputWidth, root.outputHeight, root.minimumHeight) : root.board;
        }
        return root.overlayPlan ? root.overlayPlan.frame : root.board;
    }
    readonly property real observedLift: {
        const value = Number(root.client?.layout?.lift_y);
        return isFinite(value) && value > 0 ? value : 0;
    }
    readonly property real appliedLift: {
        const value = Number(root.liftState?.applied);
        return isFinite(value) && value > 0 ? value : 0;
    }
    readonly property string windowSizeKey: {
        const size = root.client?.layout?.window_size;
        if (!size || !(size[0] > 0 && size[1] > 0))
            return "";
        return `${Math.round(size[0])}x${Math.round(size[1])}`;
    }
    // Stable identity for the helper process. Rebuilding the Variants model
    // on unrelated window layout events would restart focus-rect.py, which
    // emits an initial null and used to trigger spurious avoidance. Size and
    // output changes are part of the key: the helper receives the client
    // logical size, and an old report must never survive a geometry change.
    readonly property string observerKey: {
        if (root.session === "" || root.windowSizeKey === "")
            return "";
        if (root.reserved && root.client?.is_floating !== true)
            return "";
        return `${root.session}@${root.windowSizeKey}#${root.outputWidth}x${root.outputHeight}`;
    }

    EdgeExclusion {
        screen: root.output
        edge: "bottom"
        layerNamespace: "dms:plugins:virtualKeyboard:inset"
        exclusionSize: root.inset
    }

    // ---- explicit dedicated exclusive-area session: old reserved behaviour ----
    function moveBy(id, dy) {
        return NiriService.send({ Action: { MoveFloatingWindow: { id: id, y: { AdjustFixed: dy } } } });
    }

    function setHeight(id, value) {
        return NiriService.send({ Action: { SetWindowHeight: { id: id, change: { SetFixed: value } } } });
    }

    function restore() {
        if (!root.moved)
            return;
        const move = root.moved;
        root.moved = null;
        const win = NiriService.windows.find(w => w.id === move.id);
        const undo = Placement.restoreAdjustment(move, win);
        if (undo?.dy)
            root.moveBy(move.id, undo.dy);
        if (undo?.height)
            root.setHeight(move.id, undo.height);
    }

    function reset() {
        settle.stop();
        root.restore();
        root.constrained = false;
    }

    function positionLegacy() {
        if (!root.client || !root.measured || !root.output)
            return;
        const win = root.client;
        if (!win.is_floating)
            return;
        const board = root.board;
        const rect = root.obstruction;
        const overlap = Placement.overlap(board, root.split, rect);
        if (!overlap)
            return;
        if (root.moved) {
            root.constrained = true;
            return;
        }
        const top = ShellLayout.edge(root.output, "top")?.reservation ?? 0;
        const move = Placement.floatingAdjustment(win, overlap, top, root.bounds !== null);
        if (!move || (move.delta && !root.moveBy(win.id, -move.delta))) {
            root.constrained = true;
            return;
        }
        root.moved = move;
        if (move.target !== move.height)
            root.setHeight(win.id, move.target);
        settle.restart();
    }

    // ---- default overlay mode: temporary visual lift of the focused window ----
    function sendLift(id, lift) {
        if (!CompositorService.isNiri || typeof NiriService.send !== "function")
            return false;
        return NiriService.send(NiriCompat.liftRequest(id, lift));
    }

    function dropLift() {
        const planned = Placement.planLift(root.liftState, null);
        for (const request of planned.requests)
            root.sendLift(request.id, request.lift);
        root.liftState = Placement.createLift();
        liftTimer.stop();
    }

    function handleObservation() {
        if (!root.client)
            return;
        const result = Placement.observeLift(root.liftState, { id: root.client.id, lift: root.observedLift });
        if (result.state !== root.liftState) {
            root.liftState = result.state;
            if (!result.state.pending)
                liftTimer.stop();
        }
    }

    function overlayTarget() {
        if (root.reserved || !root.tracking || !root.liftSupported)
            return null;
        if (!root.client || !root.output)
            return null;
        if (root.bounds === null)
            return { id: root.client.id, session: root.session, fieldKey: root.fieldKey,
                     known: false, want: 0, supported: true };
        const plan = Placement.overlayPlan(root.board, root.split, root.bounds,
                                           root.outputWidth, root.outputHeight, root.minimumHeight,
                                           root.popupBounds, root.topReservation, root.popupFieldCap);
        return { id: root.client.id, session: root.session, fieldKey: root.fieldKey,
                 known: true, want: plan.lift, supported: true };
    }

    function applyLiftPlan() {
        root.handleObservation();
        const planned = Placement.planLift(root.liftState, root.overlayTarget());
        for (const request of planned.requests) {
            if (!root.sendLift(request.id, request.lift)) {
                // The compositor connection is gone; it clears its own lift.
                root.liftState = Placement.createLift();
                liftTimer.stop();
                return;
            }
        }
        if (planned.state !== root.liftState) {
            root.liftState = planned.state;
            if (planned.state.pending)
                liftTimer.restart();
            else
                liftTimer.stop();
        }
    }

    function refresh() {
        if (root.reserved)
            root.positionLegacy();
        else
            root.applyLiftPlan();
    }

    // Coalesce overlapping binding notifications (window layout, lift echo,
    // field update) into one evaluation after all properties have settled.
    function scheduleRefresh() {
        if (root.refreshQueued)
            return;
        root.refreshQueued = true;
        Qt.callLater(root.runRefresh);
    }

    function runRefresh() {
        root.refreshQueued = false;
        root.refresh();
    }

    function update(value) {
        root.measured = true;
        if (value === null || value === undefined || typeof value !== "object") {
            // Hold a known rect through a brief null so a popup/focus echo
            // cannot drop the lift and bounce it back. A discarded popup
            // returns immediately to the field-only obstruction.
            if (root.popupField !== null) {
                root.popupField = null;
                if (root.field !== null) {
                    if (root.reserved)
                        root.refresh();
                    else
                        root.scheduleRefresh();
                }
            }
            if (root.field !== null && !unknownTimer.running)
                unknownTimer.restart();
            return;
        }
        unknownTimer.stop();
        const p = value.popup;
        root.field = { x: value.x, y: value.y, w: value.w, h: value.h };
        root.popupField = p && typeof p === "object"
            ? { x: p.x, y: p.y, w: p.w, h: p.h } : null;
        if (root.reserved)
            root.refresh();
        else
            root.scheduleRefresh();
    }

    function resetSession() {
        root.dropLift();
        unknownTimer.stop();
        root.epoch++;
        root.field = null;
        root.popupField = null;
        root.measured = false;
        root.lastWindowSizeKey = root.windowSizeKey;
        root.reset();
        if (root.reserved) {
            if (root.client?.is_floating)
                settle.restart();
        } else {
            root.scheduleRefresh();
        }
    }

    onSessionChanged: root.resetSession()
    onWindowSizeKeyChanged: {
        const previous = root.lastWindowSizeKey;
        root.lastWindowSizeKey = root.windowSizeKey;
        if (!root.tracking || !root.client || previous === "" ||
                root.windowSizeKey === "" || previous === root.windowSizeKey)
            return;
        // Geometry changed: drop the old rect and its lift before the new
        // helper instance reports in the new coordinate space.
        root.epoch++;
        root.geometryRejectedThrough = root.geometrySerial;
        unknownTimer.stop();
        root.field = null;
        root.popupField = null;
        root.measured = false;
        root.dropLift();
        if (root.reserved) {
            if (root.client?.is_floating)
                settle.restart();
        } else {
            root.liftState = Placement.createLift();
            root.scheduleRefresh();
        }
    }
    onTrackingChanged: {
        if (!root.tracking) {
            root.dropLift();
            unknownTimer.stop();
            root.popupField = null;
            root.reset();
        } else {
            root.scheduleRefresh();
        }
    }
    onBoardChanged: {
        if (root.reserved) {
            if (!root.measured)
                return;
            root.reset();
            settle.restart();
        } else {
            root.scheduleRefresh();
        }
    }
    onBoundsChanged: if (!root.reserved) root.scheduleRefresh()
    onObservedLiftChanged: {
        if (root.client && !root.reserved)
            root.scheduleRefresh();
    }
    onLiftSupportedChanged: if (!root.reserved) root.scheduleRefresh()
    onMinimumHeightChanged: if (!root.reserved) root.scheduleRefresh()
    onOutputWidthChanged: root.handleOutputChange()
    onOutputHeightChanged: root.handleOutputChange()
    function handleOutputChange() {
        if (!root.tracking)
            return;
        root.dropLift();
        root.liftState = Placement.createLift();
        unknownTimer.stop();
        root.epoch++;
        root.geometryRejectedThrough = root.geometrySerial;
        root.reset();
        // Window-local coordinates from before the rotation are not reused;
        // wait for a fresh report before moving anything again.
        root.field = null;
        root.popupField = null;
        root.measured = false;
        if (root.reserved && root.client?.is_floating)
            settle.restart();
        else if (!root.reserved)
            root.scheduleRefresh();
    }
    onReservedChanged: {
        root.dropLift();
        root.reset();
        if (root.reserved) {
            unknownTimer.stop();
            if (root.client?.is_floating)
                settle.restart();
        } else {
            root.liftState = Placement.createLift();
            root.scheduleRefresh();
        }
    }
    Component.onDestruction: {
        root.dropLift();
        root.restore();
    }

    Timer {
        id: settle
        interval: 240
        onTriggered: if (root.reserved) root.positionLegacy()
    }

    Timer {
        id: unknownTimer
        interval: 250
        repeat: false
        onTriggered: {
            root.field = null;
            root.popupField = null;
            if (root.reserved)
                root.refresh();
            else
                root.scheduleRefresh();
        }
    }

    Timer {
        id: liftTimer
        interval: 350
        repeat: false
        onTriggered: root.liftState = Placement.settleLift(root.liftState)
    }

    Variants {
        model: root.observerKey !== "" ? [root.observerKey] : []

        delegate: Process {
            id: observer

            required property string modelData
            property int bornEpoch: -1

            command: {
                const helper = PluginService.getPluginPath("virtualKeyboard") + "/focus-rect.py";
                const parts = observer.modelData.split("@");
                const pid = parts[0].split(":")[1];
                const size = (parts[1] || "").split("#")[0].split("x");
                return ["python3", "-B", helper, pid, size[0], size[1]];
            }
            running: true
            stdout: SplitParser {
                onRead: line => {
                    if (observer.modelData !== root.observerKey || observer.bornEpoch !== root.epoch)
                        return;
                    let value = null;
                    try {
                        value = JSON.parse(line);
                    } catch (error) {
                        return;
                    }
                    root.update(value);
                }
            }
            onExited: {
                if (observer.modelData === root.observerKey && observer.bornEpoch === root.epoch && !root.measured)
                    root.update(null);
            }
            Component.onCompleted: observer.bornEpoch = root.epoch
        }
    }
}
