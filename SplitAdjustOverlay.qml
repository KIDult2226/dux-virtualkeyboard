pragma ComponentBehavior: Bound

import QtQuick
import qs.Common
import qs.Widgets
import qs.DCommon.Widgets
import "board-geometry.js" as BoardGeometry

// Full-screen editor for one keyboard group during adjust mode.
//
// The overlay owns only the transient draft preview. It never persists a
// frame and knows nothing about the backend: the host passes the current
// frame in logical screen coordinates and receives preview() for every drag
// step, resetRequested() for the recommended frame, accepted() for Done and
// canceled() for Cancel. The host decides when this item exists (only while
// editing) and handles Esc / focus loss / rotation outside.
//
// All hit targets live inside the card rectangles: the host's input mask is
// the union of the panel rectangles. Visual handles may sit on a panel edge,
// but their 48 px touch targets grow inwards. A single pointer gesture is
// tracked at a time, so a second finger cannot start another drag or jump the
// frame.
Item {
    id: root

    required property var frame
    required property bool split
    required property bool reduceMotion

    signal preview(var value)
    signal resetRequested()
    signal accepted()
    signal canceled()

    z: 200

    // Which half owns the handles. Switching sides is local and never commits.
    property string activeSide: "left"
    readonly property string currentSide: root.split ? (root.activeSide === "right" ? "right" : "left") : "full"

    readonly property var shownFrame: BoardGeometry.constrain(root.frame, root.width, root.height, root.split)
    readonly property var panelList: BoardGeometry.panels(root.shownFrame, root.split)

    readonly property var activePanel: {
        const list = root.panelList;
        for (let i = 0; i < list.length; ++i) {
            if (list[i].side === root.currentSide)
                return list[i];
        }
        return list.length > 0 ? list[0] : {
            side: root.currentSide,
            x: 0,
            y: 0,
            w: 0,
            h: 0
        };
    }

    // Layout for the active panel's handles and controls. Both painting and
    // hit testing read this one object, so they cannot drift apart.
    readonly property var controlLayout: root.buildLayout(root.activePanel)

    // Pointer session state. Exactly one pointer owns the gesture at a time.
    property string gesture: ""
    property string pointerSource: ""
    property int pointerId: -1
    property point lastPoint: Qt.point(0, 0)
    property string pressAction: ""
    property string pressSide: ""
    property string pressedTarget: ""
    property var dragStart: null
    property var dragPreview: null
    property string dragSide: ""
    property string dragHandle: ""
    property point dragOrigin: Qt.point(0, 0)
    property point hoverPoint: Qt.point(-10000, -10000)

    onSplitChanged: {
        root.abortGesture();
        if (root.split) {
            if (root.activeSide === "full")
                root.activeSide = "left";
        } else {
            root.activeSide = "full";
        }
    }
    onVisibleChanged: {
        if (!root.visible)
            root.abortGesture();
    }
    onEnabledChanged: {
        if (!root.enabled)
            root.abortGesture();
    }
    onWidthChanged: {
        if (root.gesture !== "")
            root.abortGesture();
    }
    onHeightChanged: {
        if (root.gesture !== "")
            root.abortGesture();
    }
    Component.onDestruction: root.abortGesture()

    function sameFrame(a, b) {
        return !!a && !!b && a.c === b.c && a.y === b.y && a.w === b.w && a.h === b.h && a.g === b.g;
    }

    function rectHasPoint(rect, point) {
        return !!rect && point.x >= rect.x && point.x <= rect.x + rect.w && point.y >= rect.y && point.y <= rect.y + rect.h;
    }

    function handleHitSize(panel) {
        const limit = Math.floor(Math.min(panel.w, panel.h) / 3);
        return Math.max(1, Math.min(48, limit));
    }

    function buildLayout(panel) {
        const s = root.handleHitSize(panel);
        const pad = Math.max(0, Math.min(8, Math.floor(Math.min(panel.w, panel.h) / 12)));
        const x0 = panel.x;
        const y0 = panel.y;
        const x1 = x0 + panel.w;
        const y1 = y0 + panel.h;
        const cx = x0 + panel.w / 2;
        const cy = y0 + panel.h / 2;

        // Four corners and four edge midpoints. Hit rectangles are anchored
        // inside the panel; the visual dot is centred on the panel boundary.
        const handles = [{
            handle: "nw",
            x: x0,
            y: y0,
            w: s,
            h: s,
            vx: x0,
            vy: y0
        }, {
            handle: "n",
            x: cx - s / 2,
            y: y0,
            w: s,
            h: s,
            vx: cx,
            vy: y0
        }, {
            handle: "ne",
            x: x1 - s,
            y: y0,
            w: s,
            h: s,
            vx: x1,
            vy: y0
        }, {
            handle: "e",
            x: x1 - s,
            y: cy - s / 2,
            w: s,
            h: s,
            vx: x1,
            vy: cy
        }, {
            handle: "se",
            x: x1 - s,
            y: y1 - s,
            w: s,
            h: s,
            vx: x1,
            vy: y1
        }, {
            handle: "s",
            x: cx - s / 2,
            y: y1 - s,
            w: s,
            h: s,
            vx: cx,
            vy: y1
        }, {
            handle: "sw",
            x: x0,
            y: y1 - s,
            w: s,
            h: s,
            vx: x0,
            vy: y1
        }, {
            handle: "w",
            x: x0,
            y: cy - s / 2,
            w: s,
            h: s,
            vx: x0,
            vy: cy
        }];

        // Centred row: Reset / four-way Move / Done. Sized to stay clear of
        // the left and right edge handles at the 318 px minimum panel width.
        const buttonH = Math.max(1, Math.min(48, Math.floor(panel.h / 3), Math.floor(panel.h - 2 * s)));
        const baseReset = 76;
        const baseMove = 52;
        const baseDone = 76;
        const baseGap = 6;
        const naturalRow = baseReset + baseMove + baseDone + 2 * baseGap;
        const rowAvail = Math.max(1, panel.w - 2 * s - 2);
        const scale = Math.min(1, rowAvail / naturalRow);
        const resetW = baseReset * scale;
        const moveW = baseMove * scale;
        const doneW = baseDone * scale;
        const rowGap = baseGap * scale;
        const rowWidth = resetW + moveW + doneW + 2 * rowGap;
        const rowX = cx - rowWidth / 2;
        const rowY = cy - buttonH / 2;

        const cancelBox = Math.max(1, Math.min(s, Math.floor(Math.min(panel.w, panel.h) / 2)));
        const cancelX = x1 - pad - cancelBox;
        const cancelY = Math.max(y0 + pad, Math.min(y0 + s + pad, y1 - pad - cancelBox));

        // Group grip near the top, centred and clear of Cancel / corner hits.
        const gripH = Math.max(1, Math.min(36, Math.round(buttonH * 0.75)));
        const gripW = Math.max(1, Math.min(112, panel.w - 2 * (cancelBox + 2 * pad)));
        const gripX = cx - gripW / 2;
        const gripY = Math.max(y0 + pad, Math.min(y0 + s + pad, y1 - pad - gripH));

        return {
            handles: handles,
            reset: {
                x: rowX,
                y: rowY,
                w: resetW,
                h: buttonH
            },
            move: {
                x: rowX + resetW + rowGap,
                y: rowY,
                w: moveW,
                h: buttonH
            },
            done: {
                x: rowX + resetW + rowGap + moveW + rowGap,
                y: rowY,
                w: doneW,
                h: buttonH
            },
            cancel: {
                x: cancelX,
                y: cancelY,
                w: cancelBox,
                h: cancelBox
            },
            grip: {
                x: gripX,
                y: gripY,
                w: gripW,
                h: gripH
            }
        };
    }

    function hitTest(point) {
        const layout = root.controlLayout;
        if (!layout)
            return {type: "none"};

        if (root.rectHasPoint(layout.cancel, point))
            return {type: "button", action: "cancel"};
        if (root.rectHasPoint(layout.grip, point))
            return {type: "drag", handle: "group", side: root.currentSide};
        if (root.rectHasPoint(layout.reset, point))
            return {type: "button", action: "reset"};
        if (root.rectHasPoint(layout.move, point))
            return {type: "drag", handle: "move", side: root.currentSide};
        if (root.rectHasPoint(layout.done, point))
            return {type: "button", action: "done"};

        for (let i = 0; i < layout.handles.length; ++i) {
            const handle = layout.handles[i];
            if (root.rectHasPoint(handle, point))
                return {type: "drag", handle: handle.handle, side: root.currentSide};
        }

        const list = root.panelList;
        for (let i = 0; i < list.length; ++i) {
            const panel = list[i];
            if (point.x >= panel.x && point.x <= panel.x + panel.w && point.y >= panel.y && point.y <= panel.y + panel.h) {
                if (root.split && panel.side !== root.currentSide)
                    return {type: "panel", side: panel.side};
                return {type: "none"};
            }
        }
        return {type: "none"};
    }

    function cursorForHandle(handle) {
        if (handle === "group" || handle === "move")
            return Qt.SizeAllCursor;
        if (handle === "n" || handle === "s")
            return Qt.SizeVerCursor;
        if (handle === "e" || handle === "w")
            return Qt.SizeHorCursor;
        if (handle === "nw" || handle === "se")
            return Qt.SizeFDiagCursor;
        if (handle === "ne" || handle === "sw")
            return Qt.SizeBDiagCursor;
        return Qt.ArrowCursor;
    }

    function cursorShapeFor(point) {
        if (root.gesture === "drag")
            return root.cursorForHandle(root.dragHandle);
        const hit = root.hitTest(point);
        if (hit.type === "drag")
            return root.cursorForHandle(hit.handle);
        if (hit.type === "button" || hit.type === "panel")
            return Qt.PointingHandCursor;
        return Qt.ArrowCursor;
    }

    function clearGesture() {
        root.gesture = "";
        root.pointerSource = "";
        root.pointerId = -1;
        root.pressAction = "";
        root.pressSide = "";
        root.pressedTarget = "";
        root.dragStart = null;
        root.dragPreview = null;
        root.dragSide = "";
        root.dragHandle = "";
        root.dragOrigin = Qt.point(0, 0);
    }

    function abortGesture() {
        root.clearGesture();
    }

    function startDrag(handle, side, point) {
        const f = root.shownFrame;
        if (!f)
            return false;
        // Lock the press frame and origin for the whole gesture. Each move is
        // computed from this start, never cumulatively.
        const start = {
            c: f.c,
            y: f.y,
            w: f.w,
            h: f.h,
            g: f.g
        };
        root.dragStart = start;
        root.dragPreview = start;
        root.dragSide = root.split ? (side === "left" ? "left" : "right") : "full";
        root.dragHandle = handle;
        root.dragOrigin = point;
        return true;
    }

    function updateDrag(point) {
        if (!root.dragStart)
            return;
        const dx = point.x - root.dragOrigin.x;
        const dy = point.y - root.dragOrigin.y;
        const next = BoardGeometry.drag(root.dragStart, root.dragSide, root.dragHandle, dx, dy, root.width, root.height, root.split);
        if (!root.sameFrame(next, root.dragPreview)) {
            root.dragPreview = next;
            root.preview(next);
        }
    }

    function cancelDragGesture(revert) {
        const start = root.dragStart;
        const preview = root.dragPreview;
        const changed = revert && !!start && !!preview && !root.sameFrame(start, preview);
        root.clearGesture();
        if (changed)
            root.preview(start);
    }

    function pointerDown(source, id, point) {
        if (root.gesture !== "")
            return false;
        const hit = root.hitTest(point);
        if (hit.type === "drag") {
            if (!root.startDrag(hit.handle, hit.side, point))
                return false;
            root.gesture = "drag";
            root.pointerSource = source;
            root.pointerId = id;
            root.lastPoint = point;
            return true;
        }
        if (hit.type === "button") {
            root.gesture = "button";
            root.pointerSource = source;
            root.pointerId = id;
            root.pressAction = hit.action;
            root.pressedTarget = hit.action;
            root.lastPoint = point;
            return true;
        }
        if (hit.type === "panel") {
            root.gesture = "select";
            root.pointerSource = source;
            root.pointerId = id;
            root.pressSide = hit.side;
            root.lastPoint = point;
            return true;
        }
        return false;
    }

    function pointerMove(source, id, point) {
        if (root.gesture === "" || source !== root.pointerSource || id !== root.pointerId)
            return false;
        root.lastPoint = point;
        if (root.gesture === "drag") {
            root.updateDrag(point);
            return true;
        }
        if (root.gesture === "button") {
            const hit = root.hitTest(point);
            root.pressedTarget = (hit.type === "button" && hit.action === root.pressAction) ? root.pressAction : "";
        }
        return true;
    }

    function pointerUp(source, id, point) {
        if (root.gesture === "" || source !== root.pointerSource || id !== root.pointerId)
            return false;
        root.lastPoint = point;
        if (root.gesture === "drag") {
            root.updateDrag(point);
            root.clearGesture();
            return true;
        }
        if (root.gesture === "button") {
            const hit = root.hitTest(point);
            const matched = hit.type === "button" && hit.action === root.pressAction;
            const action = root.pressAction;
            root.clearGesture();
            if (matched)
                root.triggerAction(action);
            return true;
        }
        if (root.gesture === "select") {
            const hit = root.hitTest(point);
            const side = root.pressSide;
            const matched = hit.type === "panel" && hit.side === side;
            root.clearGesture();
            if (matched)
                root.selectSide(side);
            return true;
        }
        return false;
    }

    function pointerCancel(source, id) {
        if (root.gesture === "" || source !== root.pointerSource || id !== root.pointerId)
            return false;
        if (root.gesture === "drag") {
            root.cancelDragGesture(true);
            return true;
        }
        root.clearGesture();
        return true;
    }

    function triggerAction(action) {
        if (action === "reset")
            root.resetRequested();
        else if (action === "done")
            root.accepted();
        else if (action === "cancel")
            root.canceled();
    }

    function selectSide(side) {
        if (!root.split || side === root.activeSide)
            return;
        if (side === "left" || side === "right")
            root.activeSide = side;
    }

    // --- Panel dimming and selection outlines --------------------------------
    // No full-screen dark curtain and no layer across the gap: the app stays
    // visible between split panels while the key grids underneath lose
    // contrast but keep their layout.
    Repeater {
        model: root.panelList

        delegate: Rectangle {
            required property var modelData
            readonly property bool active: modelData.side === root.currentSide

            x: modelData.x
            y: modelData.y
            width: modelData.w
            height: modelData.h
            radius: Math.max(0, Math.min(Theme.cornerRadius, modelData.w / 2, modelData.h / 2))
            color: Theme.withAlpha(Theme.surface, active ? 0.42 : 0.36)
            border.width: active ? 2 : 1
            border.color: active ? Theme.primary : Theme.withAlpha(Theme.surfaceText, 0.45)

            Behavior on color {
                ColorAnimation {
                    duration: root.reduceMotion ? 0 : 140
                    easing.type: Easing.OutCubic
                }
            }
            Behavior on border.color {
                ColorAnimation {
                    duration: root.reduceMotion ? 0 : 140
                    easing.type: Easing.OutCubic
                }
            }
        }
    }

    // --- Active side: eight resize handles ------------------------------------
    Repeater {
        model: root.controlLayout.handles

        delegate: Rectangle {
            required property var modelData

            width: 14
            height: 14
            radius: 5
            x: modelData.vx - width / 2
            y: modelData.vy - height / 2
            color: Theme.primary
            border.width: 2
            border.color: Theme.primaryText
            antialiasing: true
        }
    }

    // --- Group grip (translate both panels together) --------------------------
    Rectangle {
        id: gripControl

        readonly property bool active: root.gesture === "drag" && root.dragHandle === "group"

        x: root.controlLayout.grip.x
        y: root.controlLayout.grip.y
        width: root.controlLayout.grip.w
        height: root.controlLayout.grip.h
        radius: height / 2
        color: active ? Theme.primary : Theme.surfaceContainerHighest
        border.width: 1
        border.color: active ? Theme.primary : Theme.outlineVariant

        Row {
            anchors.centerIn: parent
            spacing: 2

            DIcon {
                name: "drag_indicator"
                size: 18
                color: gripControl.active ? Theme.primaryText : Theme.surfaceText
            }

            StyledText {
                visible: gripControl.width >= 72
                anchors.verticalCenter: parent.verticalCenter
                text: "移动"
                font.pixelSize: Theme.fontSizeSmall
                color: gripControl.active ? Theme.primaryText : Theme.surfaceText
            }
        }
    }

    // --- Reset (recommended frame) --------------------------------------------
    Rectangle {
        id: resetControl

        readonly property bool active: root.pressedTarget === "reset"

        x: root.controlLayout.reset.x
        y: root.controlLayout.reset.y
        width: root.controlLayout.reset.w
        height: root.controlLayout.reset.h
        radius: height / 2
        color: active ? Theme.withAlpha(Theme.primary, 0.24) : Theme.surfaceContainerHighest
        border.width: 1
        border.color: active ? Theme.primary : Theme.outlineVariant

        Row {
            anchors.centerIn: parent
            spacing: 4

            DIcon {
                name: "restart_alt"
                size: 18
                color: resetControl.active ? Theme.primary : Theme.surfaceText
            }

            StyledText {
                visible: resetControl.width >= 60
                anchors.verticalCenter: parent.verticalCenter
                text: "重置"
                font.pixelSize: Theme.fontSizeMedium
                color: Theme.surfaceText
            }
        }
    }

    // --- Four-way move (gap + vertical translation) ---------------------------
    Rectangle {
        id: moveControl

        readonly property bool active: root.gesture === "drag" && root.dragHandle === "move"

        x: root.controlLayout.move.x
        y: root.controlLayout.move.y
        width: root.controlLayout.move.w
        height: root.controlLayout.move.h
        radius: height / 2
        color: active ? Theme.primaryPressed : Theme.primary

        DIcon {
            anchors.centerIn: parent
            name: "open_with"
            size: 22
            color: Theme.primaryText
        }
    }

    // --- Done (accept the draft) ----------------------------------------------
    Rectangle {
        id: doneControl

        readonly property bool active: root.pressedTarget === "done"

        x: root.controlLayout.done.x
        y: root.controlLayout.done.y
        width: root.controlLayout.done.w
        height: root.controlLayout.done.h
        radius: height / 2
        color: active ? Theme.primaryPressed : Theme.primary
        border.width: 1
        border.color: Theme.primary

        Row {
            anchors.centerIn: parent
            spacing: 4

            DIcon {
                name: "check"
                size: 18
                color: Theme.primaryText
            }

            StyledText {
                visible: doneControl.width >= 60
                anchors.verticalCenter: parent.verticalCenter
                text: "完成"
                font.pixelSize: Theme.fontSizeMedium
                color: Theme.primaryText
            }
        }
    }

    // --- Cancel (discard the draft) -------------------------------------------
    Item {
        id: cancelControl

        readonly property bool active: root.pressedTarget === "cancel"

        x: root.controlLayout.cancel.x
        y: root.controlLayout.cancel.y
        width: root.controlLayout.cancel.w
        height: root.controlLayout.cancel.h

        Rectangle {
            anchors.centerIn: parent
            width: Math.max(20, parent.width - 4)
            height: width
            radius: width / 2
            color: cancelControl.active ? Theme.withAlpha(Theme.primary, 0.24) : Theme.surfaceContainerHighest
            border.width: 1
            border.color: cancelControl.active ? Theme.primary : Theme.outlineVariant

            DIcon {
                anchors.centerIn: parent
                name: "close"
                size: 20
                color: cancelControl.active ? Theme.primary : Theme.surfaceText
            }
        }
    }

    // --- Input ----------------------------------------------------------------
    // Mouse and touch use the same scene bookkeeping. These full-screen items
    // sit above every visual and swallow all presses, so no click can fall
    // through to keys, apps or the dock. The host's input mask may further
    // restrict the surface to the card rectangles; every hit target above is
    // inside one of those rectangles.
    MouseArea {
        id: pointerMouse

        anchors.fill: parent
        z: 1000
        acceptedButtons: Qt.AllButtons
        hoverEnabled: true
        preventStealing: true
        cursorShape: root.cursorShapeFor(root.hoverPoint)

        onPressed: mouse => {
            mouse.accepted = true;
            if (mouse.button !== Qt.LeftButton)
                return;
            const point = pointerMouse.mapToItem(root, mouse.x, mouse.y);
            root.hoverPoint = point;
            root.pointerDown("mouse", 0, point);
        }
        onPositionChanged: mouse => {
            const point = pointerMouse.mapToItem(root, mouse.x, mouse.y);
            root.hoverPoint = point;
            if (pointerMouse.pressed)
                root.pointerMove("mouse", 0, point);
        }
        onReleased: mouse => {
            const point = pointerMouse.mapToItem(root, mouse.x, mouse.y);
            root.hoverPoint = point;
            root.pointerUp("mouse", 0, point);
        }
        onCanceled: root.pointerCancel("mouse", 0)
        onExited: root.hoverPoint = Qt.point(-10000, -10000)
        onWheel: wheel => wheel.accepted = true
    }

    MultiPointTouchArea {
        id: pointerTouch

        anchors.fill: parent
        z: 1001
        mouseEnabled: false
        minimumTouchPoints: 1
        maximumTouchPoints: 10

        property int activeTouchId: -1

        function findPressed(points, id) {
            for (let i = 0; i < points.length; ++i) {
                const point = points[i];
                if (point.pointId === id && point.pressed)
                    return point;
            }
            return null;
        }

        function findById(points, id) {
            for (let i = 0; i < points.length; ++i) {
                const point = points[i];
                if (point.pointId === id)
                    return point;
            }
            return null;
        }

        onPressed: touchPoints => {
            if (root.gesture !== "")
                return;
            let touch = null;
            for (let i = 0; i < touchPoints.length; ++i) {
                if (touchPoints[i].pressed) {
                    touch = touchPoints[i];
                    break;
                }
            }
            if (!touch && touchPoints.length > 0)
                touch = touchPoints[0];
            if (!touch)
                return;
            const point = pointerTouch.mapToItem(root, touch.x, touch.y);
            root.hoverPoint = point;
            if (root.pointerDown("touch", touch.pointId, point))
                activeTouchId = touch.pointId;
        }
        onUpdated: touchPoints => {
            if (activeTouchId < 0)
                return;
            let touch = findPressed(touchPoints, activeTouchId);
            if (!touch)
                touch = findPressed(pointerTouch.touchPoints, activeTouchId);
            if (!touch)
                return;
            const point = pointerTouch.mapToItem(root, touch.x, touch.y);
            root.hoverPoint = point;
            root.pointerMove("touch", activeTouchId, point);
        }
        onReleased: touchPoints => {
            if (activeTouchId < 0)
                return;
            // Another finger lifting must not end the active drag.
            if (findPressed(pointerTouch.touchPoints, activeTouchId))
                return;
            const id = activeTouchId;
            activeTouchId = -1;
            let touch = findById(touchPoints, id);
            if (!touch)
                touch = findById(pointerTouch.touchPoints, id);
            const point = touch ? pointerTouch.mapToItem(root, touch.x, touch.y) : root.lastPoint;
            root.hoverPoint = Qt.point(-10000, -10000);
            root.pointerUp("touch", id, point);
        }
        onCanceled: {
            if (activeTouchId < 0)
                return;
            const id = activeTouchId;
            activeTouchId = -1;
            root.hoverPoint = Qt.point(-10000, -10000);
            root.pointerCancel("touch", id);
        }
    }
}
