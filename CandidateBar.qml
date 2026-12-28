pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.Common
import qs.Services
import qs.Widgets
import qs.DCommon.Widgets
import "candidates.js" as CandidatePage
import "fcitx-support.js" as FcitxSupport

// Tool and candidate strip above one key area.
//
// `side` is "full" for the merged board or "left"/"right" for the split
// thumb clusters. Tools are divided between the two side bars without
// duplication: the left bar owns pin/adjust/layout/page and the right bar
// owns IME/clipboard/handwriting/hide. The full bar shows both groups.
//
// The strip is always visible, so keyboard tools work without Fcitx5. While
// composing, the preedit and the side's slice of the current candidate page
// take priority: in split mode the side bars drop their tool buttons and show
// candidates only. The left strip owns the leading candidates of the page and
// the right strip the remainder, so candidates read left to right exactly
// once and taps still select the global candidate index across pages.
StyledRect {
    id: root

    property var backend: null
    property bool pinned: false
    property string side: "full"

    signal toggleDockRequested
    signal hideRequested

    readonly property string normalizedSide: root.side === "left" || root.side === "right" ? root.side : "full"
    readonly property bool splitSide: root.normalizedSide !== "full"
    readonly property int barHeight: 48

    readonly property bool imeAvailable: FcitxSupport.hasVirtualKeyboard(Fcitx5Service)
    readonly property var candidateList: FcitxSupport.candidates(Fcitx5Service)
    readonly property string preedit: FcitxSupport.preeditText(Fcitx5Service)
    readonly property int cursor: FcitxSupport.candidateCursor(Fcitx5Service)
    readonly property bool composing: root.imeAvailable && (root.preedit !== "" || root.candidateList.length > 0)
    readonly property int pageSize: root.candidateList.length > 0 ? root.candidateList.length : CandidatePage.DEFAULT_PAGE_SIZE
    readonly property int pageStartIndex: CandidatePage.pageStartIndex(root.cursor, root.pageSize)
    readonly property var visibleCandidates: CandidatePage.visibleCandidates(root.candidateList, root.normalizedSide)
    readonly property int highlightedSliceIndex: CandidatePage.sliceHighlightIndex(root.cursor, root.normalizedSide, root.candidateList.length, root.pageStartIndex)
    readonly property string imeLabel: FcitxSupport.activeIM(Fcitx5Service, Fcitx5Service)

    readonly property bool showPreedit: root.composing && root.normalizedSide !== "right"
    readonly property bool showCandidateArea: root.composing
    readonly property bool showPageArrows: root.composing && root.candidateList.length > 0
    readonly property bool showPrev: root.showPageArrows && root.normalizedSide !== "right"
    readonly property bool showNext: root.showPageArrows && root.normalizedSide !== "left"
    // While composing, split side strips give their width to preedit and
    // candidates. The full strip has room for both candidates and tools.
    readonly property bool showTools: !root.composing || !root.splitSide
    readonly property bool showLeftGroup: root.showTools && (root.normalizedSide === "full" || root.normalizedSide === "left")
    readonly property bool showRightGroup: root.showTools && (root.normalizedSide === "full" || root.normalizedSide === "right")
    readonly property bool showFullSeparator: root.showTools && root.normalizedSide === "full"
    readonly property real preeditMaxWidth: root.normalizedSide === "full" ? 96 : 60
    readonly property real toolButtonSize: root.width < 250 ? 36 : 44
    readonly property real toolIconSize: Math.max(20, Theme.iconSize)

    implicitWidth: root.normalizedSide === "full" ? 720 : 320
    implicitHeight: root.barHeight
    radius: Theme.cornerRadiusS
    color: Theme.withAlpha(Theme.primary, 0.07)
    border.width: 1
    border.color: Theme.withAlpha(Theme.outlineVariant, 0.7)

    function selectCandidate(localIndexInSlice) {
        if (!root.composing)
            return;
        const index = CandidatePage.sliceSelectionIndex(localIndexInSlice, root.normalizedSide, root.candidateList.length, root.pageStartIndex);
        FcitxSupport.selectCandidate(Fcitx5Service, index);
    }

    function switchInputMethod() {
        if (!root.backend)
            return;
        if (root.backend.imeSwitchWithShift || !FcitxSupport.cycleInputMethod(Fcitx5Service))
            root.backend.toggleInputMethod();
    }

    function toggleClipboard() {
        if (root.backend)
            root.backend.clipboardOpen = !root.backend.clipboardOpen;
    }

    function toggleAdjustMode() {
        if (root.backend)
            root.backend.adjustMode = !root.backend.adjustMode;
    }

    function toggleHandwriting() {
        if (root.backend)
            root.backend.handwritingOpen = !root.backend.handwritingOpen;
    }

    RowLayout {
        anchors.fill: parent
        anchors.leftMargin: 6
        anchors.rightMargin: 6
        spacing: 4

        StyledText {
            id: preeditText

            visible: root.showPreedit && root.preedit !== ""
            Layout.maximumWidth: root.preeditMaxWidth
            Layout.preferredWidth: Math.min(preeditText.implicitWidth, root.preeditMaxWidth)
            Layout.alignment: Qt.AlignVCenter
            text: root.preedit
            textFormat: Text.PlainText
            elide: Text.ElideLeft
            maximumLineCount: 1
            font.pixelSize: Theme.fontSizeMedium
            font.weight: Theme.fontWeightMedium
            color: Theme.primary
        }

        Flickable {
            id: candidateFlick

            visible: root.showCandidateArea
            Layout.fillWidth: true
            Layout.minimumWidth: 24
            Layout.preferredHeight: 34
            Layout.alignment: Qt.AlignVCenter
            contentWidth: candidateRow.implicitWidth
            contentHeight: height
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            flickableDirection: Flickable.HorizontalFlick
            interactive: root.visibleCandidates.length > 0

            Row {
                id: candidateRow

                height: candidateFlick.height
                spacing: 4

                Repeater {
                    model: root.visibleCandidates

                    delegate: StyledRect {
                        id: candidateItem

                        required property var modelData
                        required property int index

                        readonly property bool current: root.highlightedSliceIndex === candidateItem.index

                        width: Math.max(36, candidateLabel.implicitWidth + 16)
                        height: 34
                        radius: Theme.cornerRadiusXS
                        color: candidateItem.current ? Theme.primarySelected : candidateMouse.containsMouse ? Theme.primaryHover : Theme.withAlpha(Theme.surfaceText, 0.06)

                        StyledText {
                            id: candidateLabel

                            anchors.centerIn: parent
                            text: String(candidateItem.modelData)
                            textFormat: Text.PlainText
                            font.pixelSize: Theme.fontSizeMedium
                            color: candidateItem.current ? Theme.primary : Theme.surfaceText
                        }

                        DRipple {
                            id: candidateRipple

                            rippleColor: Theme.primary
                            cornerRadius: candidateItem.radius
                        }

                        MouseArea {
                            id: candidateMouse

                            anchors.fill: parent
                            acceptedButtons: Qt.LeftButton
                            hoverEnabled: true
                            // Let the candidate strip's Flickable win a drag; a
                            // still tap stays a selection.
                            preventStealing: false
                            onPressed: mouse => {
                                if (!root.backend?.reduceMotion)
                                    candidateRipple.trigger(mouse.x, mouse.y);
                            }
                            onCanceled: candidateRipple.stop()
                            onReleased: candidateRipple.release()
                            onClicked: {
                                if (!candidateFlick.moving)
                                    root.selectCandidate(candidateItem.index);
                            }
                        }
                    }
                }
            }
        }

        DActionButton {
            visible: root.showPrev
            Layout.alignment: Qt.AlignVCenter
            buttonSize: 28
            iconName: "chevron_left"
            iconSize: 18
            iconColor: Theme.onSurfaceVariant
            enabled: root.imeAvailable && FcitxSupport.hasPrevPage(Fcitx5Service)
            opacity: enabled ? 1 : 0.4
            tooltipText: "上一页候选"
            onClicked: FcitxSupport.prevPage(Fcitx5Service)
        }

        DActionButton {
            visible: root.showNext
            Layout.alignment: Qt.AlignVCenter
            buttonSize: 28
            iconName: "chevron_right"
            iconSize: 18
            iconColor: Theme.onSurfaceVariant
            enabled: root.imeAvailable && FcitxSupport.hasNextPage(Fcitx5Service)
            opacity: enabled ? 1 : 0.4
            tooltipText: "下一页候选"
            onClicked: FcitxSupport.nextPage(Fcitx5Service)
        }

        // Keeps the tools right-aligned on the full and right strips when
        // there is no preedit/candidate content. The left strip packs its
        // tools against the left edge instead.
        Item {
            visible: !root.composing && root.normalizedSide !== "left"
            Layout.fillWidth: true
            Layout.minimumWidth: 0
        }

        DActionButton {
            visible: root.showLeftGroup
            Layout.alignment: Qt.AlignVCenter
            buttonSize: root.toolButtonSize
            iconName: root.pinned ? "vertical_align_bottom" : "picture_in_picture_alt"
            iconSize: root.toolIconSize
            iconColor: root.pinned ? Theme.primary : Theme.onSurfaceVariant
            tooltipText: root.pinned ? "停靠底部" : "悬浮"
            onClicked: root.toggleDockRequested()
        }

        DActionButton {
            visible: root.showLeftGroup
            Layout.alignment: Qt.AlignVCenter
            buttonSize: root.toolButtonSize
            iconName: "open_with"
            iconSize: root.toolIconSize
            iconColor: root.backend && root.backend.adjustMode ? Theme.primary : Theme.onSurfaceVariant
            tooltipText: root.backend && root.backend.adjustMode ? "完成调整" : "调整键盘布局"
            onClicked: root.toggleAdjustMode()
        }

        DActionButton {
            visible: root.showLeftGroup
            Layout.alignment: Qt.AlignVCenter
            buttonSize: root.toolButtonSize
            iconName: root.backend && root.backend.layoutMode === "split" ? "keyboard" : "view_column"
            iconSize: root.toolIconSize
            iconColor: Theme.onSurfaceVariant
            tooltipText: root.backend && root.backend.layoutMode === "split" ? "全键盘" : "分离键盘"
            onClicked: if (root.backend) root.backend.toggleLayoutMode()
        }

        StyledRect {
            visible: root.showLeftGroup
            Layout.alignment: Qt.AlignVCenter
            Layout.preferredWidth: Math.max(root.toolButtonSize, pageLabelText.implicitWidth + 14)
            Layout.preferredHeight: root.toolButtonSize
            radius: Theme.cornerRadiusXS
            color: pageMouse.pressed ? Theme.primaryPressed : pageMouse.containsMouse ? Theme.primaryHover : Theme.withAlpha(Theme.surfaceText, 0.06)

            StyledText {
                id: pageLabelText

                anchors.centerIn: parent
                text: root.backend ? root.backend.pageLabel : "?123"
                textFormat: Text.PlainText
                font.pixelSize: Theme.fontSizeSmall
                color: Theme.surfaceText
            }

            MouseArea {
                id: pageMouse

                anchors.fill: parent
                acceptedButtons: Qt.LeftButton
                hoverEnabled: true
                onClicked: if (root.backend) root.backend.cyclePage()
            }
        }

        Rectangle {
            visible: root.showFullSeparator
            Layout.alignment: Qt.AlignVCenter
            Layout.preferredWidth: 1
            Layout.preferredHeight: 20
            color: Theme.outlineVariant
        }

        StyledRect {
            visible: root.showRightGroup
            Layout.alignment: Qt.AlignVCenter
            Layout.preferredWidth: Math.max(root.toolButtonSize, Math.min(72, imeLabelText.implicitWidth + 14))
            Layout.preferredHeight: root.toolButtonSize
            radius: Theme.cornerRadiusXS
            color: imeMouse.pressed ? Theme.primaryPressed : imeMouse.containsMouse ? Theme.primaryHover : Theme.withAlpha(Theme.surfaceText, 0.06)

            StyledText {
                id: imeLabelText

                anchors.centerIn: parent
                width: Math.min(implicitWidth, 62)
                text: root.imeLabel !== "" ? root.imeLabel : "IME"
                textFormat: Text.PlainText
                elide: Text.ElideRight
                font.pixelSize: Theme.fontSizeSmall
                color: Theme.surfaceText
            }

            MouseArea {
                id: imeMouse

                anchors.fill: parent
                acceptedButtons: Qt.LeftButton
                hoverEnabled: true
                onClicked: root.switchInputMethod()
            }
        }

        DActionButton {
            visible: root.showRightGroup
            Layout.alignment: Qt.AlignVCenter
            buttonSize: root.toolButtonSize
            iconName: "mic"
            iconSize: root.toolIconSize
            iconColor: root.backend && root.backend.voiceOpen ? Theme.primary : Theme.onSurfaceVariant
            tooltipText: "语音输入"
            onClicked: {
                if (!root.backend)
                    return;
                if (root.backend.voiceOpen)
                    root.backend.cancelVoice();
                else
                    root.backend.startVoice();
            }
        }

        DActionButton {
            visible: root.showRightGroup
            Layout.alignment: Qt.AlignVCenter
            buttonSize: root.toolButtonSize
            iconName: "content_paste"
            iconSize: root.toolIconSize
            iconColor: root.backend && root.backend.clipboardOpen ? Theme.primary : Theme.onSurfaceVariant
            tooltipText: root.backend && root.backend.clipboardOpen ? "隐藏剪贴板" : "剪贴板历史"
            onClicked: root.toggleClipboard()
        }

        DActionButton {
            visible: root.showRightGroup
            Layout.alignment: Qt.AlignVCenter
            buttonSize: root.toolButtonSize
            iconName: "draw"
            iconSize: root.toolIconSize
            iconColor: root.backend && root.backend.handwritingOpen ? Theme.primary : Theme.onSurfaceVariant
            tooltipText: root.backend && root.backend.handwritingOpen ? "隐藏手写" : "手写"
            onClicked: root.toggleHandwriting()
        }

        DActionButton {
            visible: root.showRightGroup
            Layout.alignment: Qt.AlignVCenter
            buttonSize: root.toolButtonSize
            iconName: "keyboard_hide"
            iconSize: root.toolIconSize
            iconColor: Theme.onSurfaceVariant
            tooltipText: "隐藏键盘"
            onClicked: root.hideRequested()
        }
    }
}
