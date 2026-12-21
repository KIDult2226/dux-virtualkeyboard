pragma ComponentBehavior: Bound

import QtQuick
import qs.Common
import qs.Services
import qs.Widgets
import qs.DCommon.Widgets
import "clipboard-view.js" as ClipView

// Equal-height clipboard page for the key area.
//
// Main mounts one instance over the key grids and drives opacity, visibility
// and enabled with the keyboard transition. `gapWidth` is the real split gap:
// 0 renders one full-width card, otherwise two cards fill the left and right
// key areas and leave the centre gap completely empty (no background card and
// no pointer handler there). History is read with Dux's `clipboard.search`
// using an empty query so the shell's global clipboard search filter is never
// touched. Entries keep only the service's limited preview; full clipboard
// text is never requested, stored or logged.
Item {
    id: root

    property var backend: null
    property real gapWidth: 0

    readonly property bool split: root.gapWidth > 0.5
    readonly property bool open: !!root.backend && root.backend.clipboardOpen === true
    readonly property bool active: root.open && root.visible && root.enabled
    readonly property bool connected: DMSService.isConnected === true
    readonly property bool clipboardCapable: {
        const caps = DMSService.capabilities || [];
        return caps.length === 0 || caps.indexOf("clipboard") !== -1;
    }
    readonly property bool serviceAvailable: root.connected && root.clipboardCapable
    readonly property bool canPaste: root.serviceAvailable && ClipboardService.pasteAvailable === true

    readonly property real leftWidth: root.split ? Math.max(0, (root.width - root.gapWidth) / 2) : root.width
    readonly property real rightWidth: root.leftWidth
    readonly property int rowHeight: 40
    readonly property int rowSpacing: 4
    readonly property int headerHeight: 30
    readonly property int cardPadding: Theme.spacingS
    readonly property int cardRadius: Theme.cornerRadius

    // Local history view. Kept across full <-> split switches and ordinary
    // close/reopen; Main calls clearHistoryView() on focus loss, lock or exit.
    property var entries: []
    property int total: 0
    property bool loaded: false
    property bool loading: false
    property bool loadingMore: false
    property bool deleting: false
    property var deletingId: null
    property var pendingActionId: null
    property string errorMessage: ""
    property string notice: ""
    property bool _refreshing: false
    property bool _dirty: false
    property var _topEntryId: null
    property bool _alive: true
    property int _requestSeq: 0
    property int _actionSeq: 0
    property int _deleteSeq: 0
    property int _pendingPasteToken: 0

    readonly property var entryColumns: ClipView.splitColumns(root.entries, root.split)
    readonly property bool hasMore: root.serviceAvailable && root.loaded && root.entries.length > 0 && root.entries.length < root.total
    readonly property bool leftHasFooter: root.hasMore && (!root.split || root.entryColumns.right.length === 0)
    readonly property bool rightHasFooter: root.hasMore && root.split && root.entryColumns.right.length > 0
    readonly property var leftModel: ClipView.displayList(root.split ? root.entryColumns.left : root.entries, root.leftHasFooter)
    readonly property var rightModel: root.split ? ClipView.displayList(root.entryColumns.right, root.rightHasFooter) : []

    readonly property bool showPlaceholder: !root.serviceAvailable || root.entries.length === 0
    readonly property string statusText: {
        if (!root.connected)
            return "剪贴板服务未连接";
        if (!root.clipboardCapable)
            return "剪贴板不可用";
        if (root.loading)
            return "正在加载…";
        if (root.errorMessage !== "")
            return root.errorMessage;
        if (root.loaded && root.entries.length === 0)
            return "剪贴板为空";
        return "";
    }
    readonly property string hintText: {
        if (!root.serviceAvailable)
            return "";
        if (root.errorMessage !== "")
            return root.errorMessage;
        if (root.notice !== "")
            return root.notice;
        if (!root.loaded)
            return "";
        return root.canPaste ? "轻触粘贴" : "轻触复制";
    }
    readonly property color hintColor: root.errorMessage !== "" ? Theme.error : root.notice !== "" ? Theme.primary : Theme.surfaceVariantText

    implicitWidth: root.split ? 990 : 780
    implicitHeight: 270
    // The root itself is empty: only the side cards (and their rows) paint or
    // take pointer input.
    clip: false

    onActiveChanged: {
        if (root.active)
            root.enterView();
        else
            root.leaveView();
    }

    onServiceAvailableChanged: {
        if (root.serviceAvailable) {
            if (root.active) {
                root.refreshPasteSupport();
                if (!root.loaded || root._dirty)
                    root.refresh();
            }
        } else {
            root.invalidatePending();
        }
    }

    onSplitChanged: {
        // Layout switched while the page stayed open: keep every loaded entry
        // and cached preview, and re-reveal the entry the user was looking at
        // in the new column layout without asking the service again.
        const anchor = root._topEntryId;
        Qt.callLater(function () {
            if (!root._alive)
                return;
            if (anchor !== null && anchor !== undefined)
                root.restoreAnchor(anchor);
            else {
                leftList.contentY = 0;
                rightList.contentY = 0;
            }
        });
    }

    Component.onCompleted: {
        root._alive = true;
        if (root.active)
            Qt.callLater(root.enterView);
    }

    Component.onDestruction: {
        root._alive = false;
        root._requestSeq++;
        root._actionSeq++;
        root._deleteSeq++;
        pasteTimer.stop();
        historyTimer.stop();
        noticeTimer.stop();
    }

    Connections {
        target: DMSService
        enabled: root._alive

        function onClipboardStateUpdate(data) {
            root.historyChanged();
        }
    }

    function enterView() {
        if (!root._alive)
            return;
        root.refreshPasteSupport();
        if (!root.serviceAvailable)
            return;
        if (!root.loaded || root._dirty)
            root.refresh();
    }

    function leaveView() {
        root.cancelPendingAction();
        historyTimer.stop();
        if (root._refreshing || root.loadingMore) {
            // Abandon the in-flight page read; the next activation asks again.
            root._requestSeq++;
            root._refreshing = false;
            root.loading = false;
            root.loadingMore = false;
            root._dirty = true;
        }
    }

    function refreshPasteSupport() {
        if (!root._alive || !root.serviceAvailable)
            return;
        if (typeof ClipboardService.refreshPasteSupport === "function")
            ClipboardService.refreshPasteSupport();
    }

    function invalidatePending() {
        root._requestSeq++;
        root._actionSeq++;
        root._deleteSeq++;
        root._pendingPasteToken = 0;
        root._refreshing = false;
        root.loading = false;
        root.loadingMore = false;
        root.deleting = false;
        root.deletingId = null;
        root.pendingActionId = null;
        root._dirty = true;
        pasteTimer.stop();
        historyTimer.stop();
    }

    function historyChanged() {
        if (!root._alive)
            return;
        if (!root.active || !root.serviceAvailable) {
            root._dirty = true;
            return;
        }
        if (!root.loaded)
            return;
        root._dirty = true;
        historyTimer.restart();
    }

    function refresh(anchorOverride) {
        if (!root._alive)
            return;
        if (!root.serviceAvailable || !root.open || !root.visible || !root.enabled) {
            root._dirty = true;
            return;
        }
        root._dirty = false;
        const seq = ++root._requestSeq;
        const hadEntries = root.entries.length > 0;
        const captureAtResponse = anchorOverride === undefined;
        const keepAnchor = captureAtResponse ? null : anchorOverride;
        root._refreshing = true;
        root.loading = !hadEntries;
        root.loadingMore = false;
        root.errorMessage = "";
        root.notice = "";
        const limit = ClipView.refreshLimit(root.entries.length);
        DMSService.sendRequest("clipboard.search", ClipView.buildSearchParams(0, limit), function (response) {
            if (!root._alive || seq !== root._requestSeq)
                return;
            root._refreshing = false;
            root.loading = false;
            if (!root.serviceAvailable)
                return;
            if (!response || response.error) {
                root.errorMessage = "读取剪贴板失败";
                return;
            }
            const parsed = ClipView.parseSearchResult(response.result);
            const anchor = captureAtResponse ? root.topVisibleEntryId() : keepAnchor;
            root.entries = parsed.entries;
            root.total = parsed.total;
            root.loaded = true;
            root.errorMessage = "";
            if (anchor !== null && anchor !== undefined)
                root.restoreAnchor(anchor);
        });
    }

    function loadMore() {
        if (!root._alive || !root.active || !root.serviceAvailable)
            return;
        if (root.loading || root.loadingMore || root._refreshing)
            return;
        if (!root.loaded || root.entries.length >= root.total)
            return;
        const seq = ++root._requestSeq;
        const offset = root.entries.length;
        root.loadingMore = true;
        root.errorMessage = "";
        root.notice = "";
        DMSService.sendRequest("clipboard.search", ClipView.buildSearchParams(offset, ClipView.DEFAULT_PAGE_LIMIT), function (response) {
            if (!root._alive || seq !== root._requestSeq)
                return;
            root.loadingMore = false;
            if (!response || response.error) {
                if (root.active)
                    root.errorMessage = "加载更多失败";
                return;
            }
            const parsed = ClipView.parseSearchResult(response.result);
            const merged = ClipView.mergeEntries(root.entries, parsed.entries);
            root.entries = merged;
            root.total = Math.max(parsed.total, merged.length);
            root.errorMessage = "";
        });
    }

    function removeEntry(entry) {
        if (!root._alive || !root.active || !root.serviceAvailable)
            return;
        if (!entry || entry.id === undefined || entry.id === null)
            return;
        if (root.deleting)
            return;
        const id = entry.id;
        const seq = ++root._deleteSeq;
        root.cancelPendingAction();
        root.deleting = true;
        root.deletingId = id;
        root.errorMessage = "";
        root.notice = "";
        DMSService.sendRequest("clipboard.deleteEntry", {"id": id}, function (response) {
            if (!root._alive || seq !== root._deleteSeq)
                return;
            root.deleting = false;
            root.deletingId = null;
            if (!response || response.error) {
                if (root.active)
                    root.errorMessage = "删除失败";
                return;
            }
            const anchor = root.topVisibleEntryId();
            const keepAnchor = (anchor !== null && String(anchor) === String(id)) ? null : anchor;
            root.entries = ClipView.removeEntry(root.entries, id);
            root.total = Math.max(root.entries.length, root.total - 1);
            if (root.active && root.open && root.visible && root.enabled && root.serviceAvailable)
                root.refresh(keepAnchor);
            else
                root._dirty = true;
            if (keepAnchor !== null && keepAnchor !== undefined)
                root.restoreAnchor(keepAnchor);
        });
    }

    function activateEntry(entry) {
        if (!root._alive || !root.active || !root.serviceAvailable)
            return;
        if (!entry || entry.id === undefined || entry.id === null)
            return;
        // Ignore a second tap on the same entry while its paste is settling.
        if (root.pendingActionId !== null && root._pendingPasteToken !== 0 && String(root.pendingActionId) === String(entry.id))
            return;
        const token = ++root._actionSeq;
        pasteTimer.stop();
        root._pendingPasteToken = 0;
        root.pendingActionId = entry.id;
        root.errorMessage = "";
        root.notice = "";
        const wantsPaste = root.canPaste;
        DMSService.sendRequest("clipboard.copyEntry", {"id": entry.id}, function (response) {
            if (!root._alive || token !== root._actionSeq)
                return;
            if (!response || response.error) {
                root.pendingActionId = null;
                if (root.active)
                    root.errorMessage = "复制失败";
                return;
            }
            if (!wantsPaste) {
                root.pendingActionId = null;
                if (root.active)
                    root.showNotice("已复制");
                return;
            }
            if (!root.pasteReady()) {
                root.pendingActionId = null;
                return;
            }
            root._pendingPasteToken = token;
            pasteTimer.restart();
        });
    }

    function pasteReady() {
        return root._alive && root.active && root.serviceAvailable && root.canPaste;
    }

    function sendPendingPaste() {
        const token = root._pendingPasteToken;
        root._pendingPasteToken = 0;
        if (token === 0 || !root.pasteReady()) {
            root.pendingActionId = null;
            return;
        }
        let shift = false;
        try {
            if (typeof ClipboardService.isTerminalFocused === "function")
                shift = ClipboardService.isTerminalFocused() === true;
        } catch (error) {
            shift = false;
        }
        DMSService.sendRequest("clipboard.sendPaste", {"shift": shift}, function (response) {
            if (!root._alive || token !== root._actionSeq)
                return;
            root.pendingActionId = null;
            if (response && response.error) {
                if (root.active)
                    root.errorMessage = "粘贴失败";
                return;
            }
            if (root.active)
                root.showNotice("已粘贴");
        });
    }

    function cancelPendingAction() {
        root._actionSeq++;
        root._pendingPasteToken = 0;
        root.pendingActionId = null;
        pasteTimer.stop();
    }

    function showNotice(text) {
        root.notice = text;
        noticeTimer.restart();
    }

    function returnToKeys() {
        root.cancelPendingAction();
        if (root.backend)
            root.backend.clipboardOpen = false;
    }

    // Called by Main on focus loss, lock or exit: drop cached previews and
    // ignore every in-flight reply without touching the real clipboard history.
    function clearHistoryView() {
        root._requestSeq++;
        root._actionSeq++;
        root._deleteSeq++;
        root._pendingPasteToken = 0;
        root._refreshing = false;
        root._dirty = false;
        root.loaded = false;
        root.loading = false;
        root.loadingMore = false;
        root.deleting = false;
        root.deletingId = null;
        root.pendingActionId = null;
        root.entries = [];
        root.total = 0;
        root.errorMessage = "";
        root.notice = "";
        root._topEntryId = null;
        pasteTimer.stop();
        historyTimer.stop();
        noticeTimer.stop();
    }

    function rowPreview(entry) {
        return ClipView.previewText(entry);
    }

    function rowMeta(entry) {
        return ClipView.metaText(entry);
    }

    function modelEntriesFor(which) {
        if (which === "right")
            return root.split ? root.entryColumns.right : [];
        return root.split ? root.entryColumns.left : root.entries;
    }

    function topVisibleIdIn(view, which) {
        if (!view || view.count === 0)
            return null;
        const list = root.modelEntriesFor(which);
        if (!list || list.length === 0)
            return null;
        let index = view.contentY > 1 ? view.indexAt(0, view.contentY + 1) : 0;
        if (index < 0)
            index = 0;
        if (index >= list.length)
            index = list.length - 1;
        for (let i = index; i >= 0; i--) {
            const entry = list[i];
            if (entry && entry.id !== undefined && entry.id !== null)
                return entry.id;
        }
        return null;
    }

    function topVisibleEntryId() {
        if (!root.split)
            return root.topVisibleIdIn(leftList, "left");
        const leftId = root.topVisibleIdIn(leftList, "left");
        if (leftId !== null)
            return leftId;
        return root.topVisibleIdIn(rightList, "right");
    }

    function restoreAnchor(anchorId) {
        if (anchorId === null || anchorId === undefined)
            return;
        const immediate = ClipView.indexOfId(root.entries, anchorId);
        if (immediate < 0)
            return;
        Qt.callLater(function () {
            if (!root._alive)
                return;
            const entries = root.entries;
            const index = ClipView.indexOfId(entries, anchorId);
            if (index < 0)
                return;
            const split = root.split;
            const mid = Math.ceil(entries.length / 2);
            const inRight = split && index >= mid;
            const view = inRight ? rightList : leftList;
            const target = inRight ? index - mid : index;
            if (view && target >= 0 && target < view.count)
                view.positionViewAtIndex(target, ListView.Beginning);
        });
    }

    Timer {
        id: pasteTimer

        interval: Timing.settle
        repeat: false
        onTriggered: root.sendPendingPaste()
    }

    Timer {
        id: historyTimer

        interval: 140
        repeat: false
        onTriggered: {
            if (!root._alive || !root.active || !root.serviceAvailable)
                return;
            if (root.loaded)
                root.refresh();
        }
    }

    Timer {
        id: noticeTimer

        interval: 1400
        repeat: false
        onTriggered: root.notice = ""
    }

    // Left card: full-width in merged mode, left key area in split mode.
    Rectangle {
        id: leftCard

        x: 0
        y: 0
        width: root.leftWidth
        height: root.height
        radius: root.cardRadius
        color: Theme.surfaceContainerHigh
        border.width: 1
        border.color: Theme.outlineVariant
        clip: true

        Item {
            id: leftHeader

            x: root.cardPadding
            y: 0
            width: Math.max(0, leftCard.width - root.cardPadding * 2)
            height: root.headerHeight

            StyledText {
                id: titleText

                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                text: "剪贴板"
                textFormat: Text.PlainText
                font.pixelSize: Theme.fontSizeMedium
                font.weight: Theme.fontWeightMedium
                color: Theme.surfaceText
            }

            StyledText {
                anchors.left: titleText.right
                anchors.leftMargin: Theme.spacingS
                anchors.right: parent.right
                anchors.rightMargin: root.split ? 0 : headerControls.width + Theme.spacingS
                anchors.verticalCenter: parent.verticalCenter
                visible: root.serviceAvailable && root.hintText !== ""
                text: root.hintText
                textFormat: Text.PlainText
                elide: Text.ElideRight
                maximumLineCount: 1
                font.pixelSize: Theme.fontSizeSmall
                color: root.hintColor
            }
        }

        ListView {
            id: leftList

            visible: !root.showPlaceholder
            x: root.cardPadding
            y: root.headerHeight
            width: Math.max(0, leftCard.width - root.cardPadding * 2)
            height: Math.max(0, leftCard.height - root.headerHeight - root.cardPadding)
            clip: true
            spacing: root.rowSpacing
            boundsBehavior: Flickable.StopAtBounds
            model: root.leftModel
            delegate: rowDelegate
            onMovementEnded: root._topEntryId = root.topVisibleEntryId()
        }

        Item {
            id: placeholder

            visible: root.showPlaceholder
            x: root.cardPadding
            y: root.headerHeight
            width: Math.max(0, leftCard.width - root.cardPadding * 2)
            height: Math.max(0, leftCard.height - root.headerHeight - root.cardPadding)

            Column {
                anchors.centerIn: parent
                width: Math.min(280, parent.width)
                spacing: Theme.spacingS

                StyledText {
                    id: placeholderText

                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.WordWrap
                    text: root.statusText
                    textFormat: Text.PlainText
                    font.pixelSize: Theme.fontSizeSmall
                    color: root.serviceAvailable && root.errorMessage !== "" ? Theme.error : Theme.surfaceVariantText
                }

                StyledRect {
                    visible: root.serviceAvailable && root.errorMessage !== "" && !root.loading && root.active
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: retryLabel.implicitWidth + 24
                    height: 28
                    radius: Theme.cornerRadiusXS
                    color: retryMouse.pressed ? Theme.primaryPressed : retryMouse.containsMouse ? Theme.primaryHover : Theme.withAlpha(Theme.primary, 0.12)

                    StyledText {
                        id: retryLabel

                        anchors.centerIn: parent
                        text: "重试"
                        textFormat: Text.PlainText
                        font.pixelSize: Theme.fontSizeSmall
                        color: Theme.primary
                    }

                    MouseArea {
                        id: retryMouse

                        anchors.fill: parent
                        acceptedButtons: Qt.LeftButton
                        hoverEnabled: true
                        onClicked: root.refresh()
                    }
                }
            }
        }
    }

    // Right card: only in split mode, over the right key area.
    Rectangle {
        id: rightCard

        visible: root.split
        x: root.width - root.rightWidth
        y: 0
        width: root.rightWidth
        height: root.height
        radius: root.cardRadius
        color: Theme.surfaceContainerHigh
        border.width: 1
        border.color: Theme.outlineVariant
        clip: true

        ListView {
            id: rightList

            visible: root.split && !root.showPlaceholder
            x: root.cardPadding
            y: root.headerHeight
            width: Math.max(0, rightCard.width - root.cardPadding * 2)
            height: Math.max(0, rightCard.height - root.headerHeight - root.cardPadding)
            clip: true
            spacing: root.rowSpacing
            boundsBehavior: Flickable.StopAtBounds
            model: root.rightModel
            delegate: rowDelegate
            onMovementEnded: root._topEntryId = root.topVisibleEntryId()
        }
    }

    // Header controls sit once at the card's top-right edge: inside the full
    // card in merged mode, inside the right card in split mode.
    Row {
        id: headerControls

        x: (root.split ? root.width - root.rightWidth : root.width) - root.cardPadding - width
        y: (root.headerHeight - height) / 2
        width: implicitWidth
        height: 28
        spacing: Theme.spacingXS
        z: 2

        DActionButton {
            id: refreshButton

            buttonSize: 28
            iconName: "refresh"
            iconSize: Math.max(14, Theme.iconSize - 8)
            iconColor: Theme.onSurfaceVariant
            enabled: root.serviceAvailable && root.active && !root.loading && !root.loadingMore && !root._refreshing
            tooltipText: "刷新剪贴板历史"
            onClicked: root.refresh()
        }

        StyledRect {
            id: returnButton

            width: returnLabel.implicitWidth + 20
            height: 28
            radius: Theme.cornerRadiusXS
            color: returnMouse.pressed ? Theme.primaryPressed : returnMouse.containsMouse ? Theme.primaryHover : Theme.withAlpha(Theme.surfaceText, 0.06)

            StyledText {
                id: returnLabel

                anchors.centerIn: parent
                text: "返回"
                textFormat: Text.PlainText
                font.pixelSize: Theme.fontSizeSmall
                color: Theme.surfaceText
            }

            MouseArea {
                id: returnMouse

                anchors.fill: parent
                acceptedButtons: Qt.LeftButton
                hoverEnabled: true
                onClicked: root.returnToKeys()
            }
        }
    }

    Component {
        id: rowDelegate

        Item {
            id: rowItem

            required property var modelData
            required property int index

            readonly property bool loadMoreRow: !!rowItem.modelData && rowItem.modelData.__loadMore === true
            readonly property var entry: rowItem.loadMoreRow ? null : rowItem.modelData
            readonly property bool pending: rowItem.entry !== null && root.pendingActionId !== null && String(root.pendingActionId) === String(rowItem.entry.id)
            readonly property bool deletingRow: rowItem.entry !== null && root.deletingId !== null && String(root.deletingId) === String(rowItem.entry.id)

            width: ListView.view ? ListView.view.width : 0
            height: root.rowHeight
            opacity: rowItem.deletingRow ? 0.5 : 1

            StyledRect {
                anchors.fill: parent
                radius: Theme.cornerRadiusXS
                color: rowItem.loadMoreRow
                       ? (rowMouse.containsMouse ? Theme.primaryHover : "transparent")
                       : (rowItem.pending ? Theme.primarySelected
                          : rowMouse.pressed ? Theme.primaryPressed
                          : rowMouse.containsMouse ? Theme.primaryHover
                          : Theme.withAlpha(Theme.surfaceText, 0.06))
            }

            DRipple {
                id: rowRipple

                rippleColor: Theme.primary
                cornerRadius: Theme.cornerRadiusXS
            }

            MouseArea {
                id: rowMouse

                anchors.fill: parent
                acceptedButtons: Qt.LeftButton
                hoverEnabled: true
                onPressed: mouse => {
                    if (!root.backend?.reduceMotion)
                        rowRipple.trigger(mouse.x, mouse.y);
                }
                onCanceled: rowRipple.stop()
                onReleased: rowRipple.release()
                onClicked: {
                    if (rowItem.loadMoreRow) {
                        if (!root.loadingMore)
                            root.loadMore();
                        return;
                    }
                    if (!rowItem.deletingRow)
                        root.activateEntry(rowItem.entry);
                }
            }

            StyledText {
                visible: rowItem.loadMoreRow
                anchors.centerIn: parent
                text: root.loadingMore ? "正在加载…" : (root.errorMessage !== "" ? "加载失败，点按重试" : "加载更多")
                textFormat: Text.PlainText
                font.pixelSize: Theme.fontSizeSmall
                font.weight: Theme.fontWeightMedium
                color: Theme.primary
            }

            Column {
                visible: !rowItem.loadMoreRow
                anchors.left: parent.left
                anchors.leftMargin: 10
                anchors.right: rowHint.left
                anchors.rightMargin: 6
                anchors.verticalCenter: parent.verticalCenter
                spacing: 1

                StyledText {
                    width: parent.width
                    text: root.rowPreview(rowItem.entry)
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                    maximumLineCount: 1
                    font.pixelSize: Theme.fontSizeSmall
                    color: Theme.surfaceText
                }

                StyledText {
                    width: parent.width
                    text: root.rowMeta(rowItem.entry)
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                    maximumLineCount: 1
                    font.pixelSize: Math.max(9, Theme.fontSizeSmall - 2)
                    color: Theme.surfaceVariantText
                }
            }

            StyledText {
                id: rowHint

                visible: !rowItem.loadMoreRow
                anchors.right: deleteButton.left
                anchors.rightMargin: 2
                anchors.verticalCenter: parent.verticalCenter
                text: root.canPaste ? "粘贴" : "复制"
                textFormat: Text.PlainText
                font.pixelSize: Math.max(9, Theme.fontSizeSmall - 1)
                font.weight: Theme.fontWeightMedium
                color: Theme.primary
            }

            DActionButton {
                id: deleteButton

                visible: !rowItem.loadMoreRow
                anchors.right: parent.right
                anchors.rightMargin: 2
                anchors.verticalCenter: parent.verticalCenter
                buttonSize: 28
                iconName: "delete"
                iconSize: Math.max(14, Theme.iconSize - 8)
                iconColor: Theme.onSurfaceVariant
                tooltipText: "删除此项"
                enabled: !root.deleting
                onClicked: root.removeEntry(rowItem.entry)
            }
        }
    }
}
