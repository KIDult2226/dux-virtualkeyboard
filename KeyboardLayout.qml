pragma ComponentBehavior: Bound

import QtQuick
import "layout-us.js" as LayoutUs
import "layout-split.js" as LayoutSplit
import "keyboard-pages.js" as Pages
import "layout-grid.js" as LayoutGrid

// One key panel: the full board (side: "full") or one half of the split board
// ("left"/"right"). The parent gives it explicit width/height via anchors.fill;
// every key is positioned explicitly from those dimensions. Nothing clips so
// long-press bubbles can paint above their key within the unclipped panel.
Item {
    id: root

    property var backend: null
    // "left" | "right" | "full"
    property string side: "full"
    readonly property bool isKeyPanel: true

    readonly property string effectiveSide: (root.side === "left" || root.side === "right") ? root.side : "full"
    readonly property string page: root.backend ? root.backend.page : "letters"
    readonly property int motionMs: root.backend && root.backend.reduceMotion ? 0 : 120

    readonly property var rowsModel: {
        if (root.page !== "letters")
            return Pages.rowsFor(root.page, root.effectiveSide);
        if (root.effectiveSide === "full")
            return LayoutUs.rows;
        return LayoutSplit.rowsFor(root.effectiveSide);
    }
    readonly property string gridKind: root.page !== "letters" ? "pages" : (root.effectiveSide === "full" ? "full" : "split")
    readonly property var grid: LayoutGrid.compute(root.rowsModel, root.gridKind, root.effectiveSide, root.width, root.height)
    // Stable key list: only page/side changes rebuild delegates. Resizing updates
    // each delegate's explicit geometry in place instead of recreating keys.
    readonly property var keyDescriptors: {
        const list = [];
        const rows = root.rowsModel;
        if (!rows)
            return list;
        for (let r = 0; r < rows.length; ++r) {
            for (let c = 0; c < rows[r].length; ++c)
                list.push(rows[r][c]);
        }
        return list;
    }

    property real contentOpacity: 1
    property real contentScale: 1

    clip: false
    opacity: root.contentOpacity
    scale: root.contentScale
    transformOrigin: Item.Top

    function cancelTransientKeys() {
        for (let i = 0; i < keyRepeater.count; ++i) {
            const key = keyRepeater.itemAt(i);
            if (!key)
                continue;
            // qmllint disable missing-property
            const cancelTouches = key["cancelTouches"];
            // qmllint enable missing-property
            if (typeof cancelTouches === "function") {
                cancelTouches.call(key);
                continue;
            }
            // qmllint disable missing-property
            const cancelPress = key["cancelPress"];
            // qmllint enable missing-property
            if (typeof cancelPress === "function")
                cancelPress.call(key);
        }
    }

    function playTransition() {
        if (root.motionMs === 0 || !root.visible) {
            fade.stop();
            pop.stop();
            root.contentOpacity = 1;
            root.contentScale = 1;
            return;
        }
        fade.restart();
        pop.restart();
    }

    NumberAnimation {
        id: fade

        target: root
        property: "contentOpacity"
        from: 0.55
        to: 1
        duration: root.motionMs
        easing.type: Easing.OutCubic
    }

    NumberAnimation {
        id: pop

        target: root
        property: "contentScale"
        from: 0.985
        to: 1
        duration: root.motionMs
        easing.type: Easing.OutCubic
    }

    Connections {
        target: root.backend
        enabled: root.backend !== null

        function onPageChanged() {
            root.cancelTransientKeys();
            Qt.callLater(root.playTransition);
        }

        function onLayoutModeChanged() {
            root.cancelTransientKeys();
        }
    }

    onVisibleChanged: {
        if (!root.visible)
            root.cancelTransientKeys();
    }

    onEffectiveSideChanged: root.cancelTransientKeys()

    Repeater {
        id: keyRepeater

        model: root.keyDescriptors

        delegate: Key {
            id: keyDelegate

            required property var modelData
            required property int index

            readonly property var entry: {
                const keys = root.grid ? root.grid.keys : [];
                return index >= 0 && index < keys.length ? keys[index] : null;
            }

            x: keyDelegate.entry ? keyDelegate.entry.x : 0
            y: keyDelegate.entry ? keyDelegate.entry.y : 0
            width: keyDelegate.entry ? keyDelegate.entry.width : 0
            height: keyDelegate.entry ? keyDelegate.entry.height : 0
            keyData: keyDelegate.modelData
            backend: root.backend
        }
    }
}
