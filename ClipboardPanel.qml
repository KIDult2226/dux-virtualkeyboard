import QtQuick
import QtQuick.Layouts
import qs.Common
import qs.Services
import qs.Widgets
import qs.DCommon.Widgets

// Clipboard history strip above the keys. Backed by the shell's clipboard
// service (clipboard.getHistory / copyEntry / deleteEntry), so it shows the
// same entries DMS's own clipboard launcher does, newest first. Tapping a row
// copies it and sends the paste chord; the keyboard stays open so several
// entries can be pasted in a row.
StyledRect {
    id: root

    property var backend: null
    property var entries: []
    property bool loading: false

    readonly property bool open: !!root.backend && root.backend.clipboardOpen
    readonly property int rowCount: 4

    visible: root.open
    Layout.fillWidth: true
    implicitHeight: root.open ? heading.height + list.height + Theme.spacingS * 2 : 0
    radius: Theme.cornerRadius
    color: Theme.withAlpha(Theme.surfaceText, 0.05)
    border.width: 1
    border.color: Theme.outlineVariant

    onOpenChanged: {
        if (root.open)
            root.refresh();
    }

    function refresh() {
        if (!DMSService.isConnected)
            return;
        root.loading = true;
        DMSService.sendRequest("clipboard.getHistory", {}, function (response) {
            root.loading = false;
            if (!response || response.error) {
                console.warn("virtualKeyboard: clipboard.getHistory failed", response ? response.error : "no response");
                return;
            }
            const result = response.result;
            root.entries = Array.isArray(result) ? result : [];
        });
    }

    function previewOf(entry) {
        if (!entry)
            return "";
        if (entry.preview)
            return String(entry.preview).replace(/\s+/g, " ").trim();
        if (entry.isImage)
            return "图片";
        return "Entry " + entry.id;
    }

    function paste(entry) {
        if (!entry || !entry.id)
            return;
        ClipboardService.pasteEntry(entry, function () {
            if (root.backend)
                root.backend.clipboardOpen = false;
        });
    }

    function remove(entry) {
        if (!entry || !entry.id)
            return;
        DMSService.sendRequest("clipboard.deleteEntry", {
            "id": entry.id
        }, function () {
            root.refresh();
        });
    }

    RowLayout {
        id: heading

        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.margins: Theme.spacingS
        height: 28
        spacing: Theme.spacingS

        StyledText {
            Layout.fillWidth: true
            text: "剪贴板历史"
            font.pixelSize: Theme.fontSizeSmall
            color: Theme.surfaceVariantText
        }

        DActionButton {
            buttonSize: 28
            iconName: "refresh"
            iconSize: Theme.iconSize - 6
            tooltipText: "刷新"
            onClicked: root.refresh()
        }

        DActionButton {
            buttonSize: 28
            iconName: "close"
            iconSize: Theme.iconSize - 6
            tooltipText: "关闭"
            onClicked: if (root.backend) root.backend.clipboardOpen = false
        }
    }

    ListView {
        id: list

        anchors.top: heading.bottom
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.margins: Theme.spacingS
        height: root.rowCount * 40 + Math.max(0, root.rowCount - 1) * 2
        clip: true
        spacing: 2
        model: root.entries
        boundsBehavior: Flickable.StopAtBounds

        delegate: StyledRect {
            id: row

            required property var modelData

            width: list.width
            height: 40
            radius: Theme.cornerRadius - 2
            color: rowMouse.pressed ? Theme.primaryPressed : Theme.withAlpha(Theme.surfaceText, 0.06)

            DRipple {
                id: rowRipple

                rippleColor: Theme.primary
                cornerRadius: row.radius
            }

            MouseArea {
                id: rowMouse

                anchors.fill: parent
                acceptedButtons: Qt.LeftButton
                onPressed: mouse => {
                    if (!root.backend?.reduceMotion)
                        rowRipple.trigger(mouse.x, mouse.y);
                }
                onReleased: rowRipple.release()
                onCanceled: rowRipple.stop()
                onClicked: root.paste(row.modelData)
            }

            Column {
                anchors.left: parent.left
                anchors.leftMargin: Theme.spacingS
                anchors.right: deleteButton.left
                anchors.rightMargin: Theme.spacingS
                anchors.verticalCenter: parent.verticalCenter
                spacing: 1

                StyledText {
                    width: parent.width
                    text: root.previewOf(row.modelData)
                    elide: Text.ElideRight
                    maximumLineCount: 1
                    font.pixelSize: Theme.fontSizeSmall
                    color: Theme.surfaceText
                }

                StyledText {
                    width: parent.width
                    text: {
                        const mime = row.modelData && row.modelData.mimeType ? String(row.modelData.mimeType) : "text/plain";
                        return row.modelData && row.modelData.isImage ? "image" : mime;
                    }
                    elide: Text.ElideRight
                    font.pixelSize: Theme.fontSizeSmall - 3
                    color: Theme.surfaceVariantText
                }
            }

            DActionButton {
                id: deleteButton

                anchors.right: parent.right
                anchors.rightMargin: 2
                anchors.verticalCenter: parent.verticalCenter
                buttonSize: 30
                iconName: "delete"
                iconColor: Theme.surfaceVariantText
                tooltipText: "删除此项"
                onClicked: root.remove(row.modelData)
            }
        }

        StyledText {
            anchors.centerIn: parent
            visible: !root.loading && root.entries.length === 0
            text: root.loading ? "加载中…" : "剪贴板为空"
            font.pixelSize: Theme.fontSizeSmall
            color: Theme.surfaceVariantText
        }
    }
}
