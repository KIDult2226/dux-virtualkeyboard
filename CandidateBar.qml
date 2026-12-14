pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.Common
import qs.Services
import qs.Widgets
import qs.DCommon.Widgets
import "candidates.js" as CandidatePage
import "fcitx-support.js" as FcitxSupport

// IME toolbar above the keys: preedit text, candidate strip, page arrows, and
// the keyboard's own tool buttons. Only rendered when the shell exposes the
// virtual-keyboard side of Fcitx5Service; otherwise the card is just keys and
// typing goes through ydotool.
StyledRect {
    id: root

    required property var backend
    property bool pinned: false

    signal toggleDockRequested

    readonly property bool imeAvailable: FcitxSupport.hasVirtualKeyboard(Fcitx5Service)
    readonly property var candidateList: FcitxSupport.candidates(Fcitx5Service)
    readonly property string preedit: FcitxSupport.preeditText(Fcitx5Service)
    readonly property int cursor: FcitxSupport.candidateCursor(Fcitx5Service)
    readonly property int pageSize: root.candidateList.length > 0 ? root.candidateList.length : CandidatePage.DEFAULT_PAGE_SIZE
    readonly property int pageStartIndex: CandidatePage.pageStartIndex(root.cursor, root.pageSize)
    readonly property string imeLabel: FcitxSupport.activeIM(Fcitx5Service, Fcitx5Service)
    readonly property bool clipboardAvailable: DMSService.isConnected && (DMSService.capabilities.length === 0 || DMSService.capabilities.includes("clipboard"))

    visible: root.imeAvailable
    implicitHeight: 48
    radius: Theme.cornerRadius
    color: Theme.withAlpha(Theme.primary, 0.06)

    function selectCandidate(localIndex) {
        FcitxSupport.selectCandidate(Fcitx5Service, CandidatePage.selectionIndex(localIndex, root.pageStartIndex));
    }

    function pasteFromClipboard() {
        if (!root.clipboardAvailable)
            return;
        DMSService.sendRequest("clipboard.sendPaste", {
            "shift": false
        }, function (response) {
            if (response && response.error)
                console.warn("virtualKeyboard: clipboard paste failed", response.error);
        });
    }

    function switchInputMethod() {
        if (root.backend.imeSwitchWithShift || !FcitxSupport.cycleInputMethod(Fcitx5Service))
            root.backend.toggleInputMethod();
    }

    RowLayout {
        anchors.fill: parent
        anchors.leftMargin: Theme.spacingS
        anchors.rightMargin: Theme.spacingS
        spacing: Theme.spacingXS

        StyledText {
            Layout.maximumWidth: 160
            visible: root.preedit !== ""
            text: root.preedit
            elide: Text.ElideLeft
            font.pixelSize: Theme.fontSizeMedium
            color: Theme.primary
        }

        Flickable {
            id: candidateFlick

            Layout.fillWidth: true
            Layout.preferredHeight: 40
            contentWidth: candidateRow.implicitWidth
            contentHeight: height
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            flickableDirection: Flickable.HorizontalFlick

            Row {
                id: candidateRow

                height: candidateFlick.height
                spacing: Theme.spacingXS

                Repeater {
                    model: root.candidateList

                    delegate: StyledRect {
                        id: candidateItem

                        required property var modelData
                        required property int index

                        readonly property bool current: CandidatePage.localIndex(root.cursor, root.pageStartIndex) === candidateItem.index

                        width: Math.max(40, candidateLabel.implicitWidth + Theme.spacingM * 2)
                        height: 40
                        radius: Theme.cornerRadius
                        color: candidateItem.current ? Theme.primarySelected : candidateMouse.containsMouse ? Theme.primaryHover : Theme.withAlpha(Theme.surfaceText, 0.06)

                        StyledText {
                            id: candidateLabel

                            anchors.centerIn: parent
                            text: candidateItem.modelData
                            font.pixelSize: Theme.fontSizeMedium
                            color: candidateItem.current ? Theme.primary : Theme.surfaceText
                        }

                        // Same Dux ripple as the keys, so tapping a candidate
                        // feels like the rest of the keyboard.
                        DRipple {
                            id: candidateRipple

                            rippleColor: Theme.primary
                            cornerRadius: candidateItem.radius
                        }

                        MouseArea {
                            id: candidateMouse

                            anchors.fill: parent
                            acceptedButtons: Qt.LeftButton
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
            buttonSize: 40
            iconName: "chevron_left"
            iconSize: Theme.iconSize
            enabled: FcitxSupport.hasPrevPage(Fcitx5Service)
            opacity: enabled ? 1 : 0.4
            tooltipText: "上一页候选"
            onClicked: FcitxSupport.prevPage(Fcitx5Service)
        }

        DActionButton {
            buttonSize: 40
            iconName: "chevron_right"
            iconSize: Theme.iconSize
            enabled: FcitxSupport.hasNextPage(Fcitx5Service)
            opacity: enabled ? 1 : 0.4
            tooltipText: "下一页候选"
            onClicked: FcitxSupport.nextPage(Fcitx5Service)
        }

        Rectangle {
            Layout.preferredWidth: 1
            Layout.topMargin: Theme.spacingS
            Layout.bottomMargin: Theme.spacingS
            color: Theme.outlineVariant
        }

        DActionButton {
            buttonSize: 40
            iconName: root.pinned ? "vertical_align_bottom" : "picture_in_picture_alt"
            iconSize: Theme.iconSize
            tooltipText: root.pinned ? "停靠底部" : "悬浮"
            onClicked: root.toggleDockRequested()
        }

        DActionButton {
            buttonSize: 40
            iconName: "open_with"
            iconColor: root.backend && root.backend.adjustMode ? Theme.primary : Theme.surfaceText
            tooltipText: root.backend && root.backend.adjustMode ? "完成调整" : "调整键盘布局"
            onClicked: if (root.backend) root.backend.adjustMode = !root.backend.adjustMode
        }

        DActionButton {
            buttonSize: 40
            iconName: root.backend && root.backend.layoutMode === "split" ? "keyboard" : "view_column"
            iconSize: Theme.iconSize
            tooltipText: root.backend && root.backend.layoutMode === "split" ? "全键盘" : "分离键盘"
            onClicked: root.backend.toggleLayoutMode()
        }

        // Page switch and IME switch need words, not icons.
        StyledRect {
            Layout.preferredWidth: Math.max(40, pageLabelText.implicitWidth + Theme.spacingM)
            Layout.preferredHeight: 40
            radius: Theme.cornerRadius
            color: pageMouse.containsMouse ? Theme.primaryHover : Theme.withAlpha(Theme.surfaceText, 0.06)

            StyledText {
                id: pageLabelText

                anchors.centerIn: parent
                text: root.backend ? root.backend.pageLabel : "?123"
                font.pixelSize: Theme.fontSizeMedium
                color: Theme.surfaceText
            }

            MouseArea {
                id: pageMouse

                anchors.fill: parent
                acceptedButtons: Qt.LeftButton
                onClicked: root.backend.cyclePage()
            }
        }

        StyledRect {
            Layout.maximumWidth: 120
            Layout.preferredWidth: Math.max(40, imeLabelText.implicitWidth + Theme.spacingM)
            Layout.preferredHeight: 40
            radius: Theme.cornerRadius
            color: imeMouse.containsMouse ? Theme.primaryHover : Theme.withAlpha(Theme.surfaceText, 0.06)

            StyledText {
                id: imeLabelText

                anchors.centerIn: parent
                width: Math.min(implicitWidth, 104)
                text: root.imeLabel !== "" ? root.imeLabel : "IME"
                elide: Text.ElideRight
                font.pixelSize: Theme.fontSizeSmall
                color: Theme.surfaceText
            }

            MouseArea {
                id: imeMouse

                anchors.fill: parent
                acceptedButtons: Qt.LeftButton
                onClicked: root.switchInputMethod()
            }
        }

        DActionButton {
            buttonSize: 40
            iconName: "draw"
            iconColor: root.backend && root.backend.handwritingOpen ? Theme.primary : Theme.surfaceText
            tooltipText: "手写"
            onClicked: if (root.backend) root.backend.handwritingOpen = !root.backend.handwritingOpen
        }

        DActionButton {
            buttonSize: 40
            visible: root.clipboardAvailable
            iconName: "content_paste"
            iconSize: Theme.iconSize
            tooltipText: root.backend && root.backend.clipboardOpen ? "隐藏剪贴板" : "剪贴板历史"
            onClicked: {
                if (root.backend)
                    root.backend.clipboardOpen = !root.backend.clipboardOpen;
                else
                    root.pasteFromClipboard();
            }
        }
    }
}
