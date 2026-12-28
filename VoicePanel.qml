pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.Common
import qs.Widgets
import qs.DCommon.Widgets

// Voice input strip shown above the keys while a WowType voice session is
// active. The heavy lifting (microphone, NPU ASR, commit into the focused
// input context) lives in the WowType fcitx5 addon; this panel only drives
// org.wowtype.Input and renders the status it reports.
StyledRect {
    id: root

    property var backend: null

    readonly property int phase: root.backend ? root.backend.voicePhase : 0
    readonly property int level: root.backend ? root.backend.voiceLevel : 0
    readonly property string detail: root.backend ? root.backend.voiceText : ""
    readonly property string errorText: root.backend ? root.backend.voiceError : ""
    readonly property string backendName: root.backend ? root.backend.voiceBackend : ""
    readonly property int modelState: root.backend ? root.backend.voiceModel : 0

    readonly property bool listening: root.phase === 1
    readonly property bool recognizing: root.phase === 2
    readonly property bool done: root.phase === 3
    readonly property bool failed: root.phase === 4
    readonly property bool showDetail: root.failed ? root.errorText !== "" : root.detail !== ""

    readonly property string statusLabel: {
        if (root.failed)
            return "语音出错";
        if (root.recognizing)
            return "识别中…";
        if (root.done)
            return "已上屏";
        if (root.listening) {
            if (root.modelState === 2 && root.detail === "" && root.level === 0)
                return "正在载入语音模型…";
            return "正在听…";
        }
        return "准备语音输入…";
    }

    radius: Theme.cornerRadius
    color: Theme.readableSurface
    border.width: 1
    border.color: root.listening || root.recognizing ? Theme.primary : Theme.outlineVariant

    RowLayout {
        anchors.fill: parent
        anchors.leftMargin: 12
        anchors.rightMargin: 8
        spacing: 8

        DIcon {
            Layout.alignment: Qt.AlignVCenter
            name: "mic"
            size: 22
            color: root.failed ? Theme.error : (root.listening || root.recognizing ? Theme.primary : Theme.surfaceVariantText)
        }

        Row {
            Layout.alignment: Qt.AlignVCenter
            visible: root.listening
            spacing: 2

            Repeater {
                model: [0.45, 0.75, 1.0, 0.65, 0.9, 0.5]

                Rectangle {
                    required property var modelData

                    width: 3
                    height: 4 + Math.round((root.level / 100) * 22 * modelData)
                    radius: 1.5
                    color: Theme.primary
                    opacity: root.level > 0 ? 0.95 : 0.4

                    Behavior on height {
                        NumberAnimation { duration: 90; easing.type: Easing.OutCubic }
                    }
                }
            }
        }

        StyledText {
            Layout.alignment: Qt.AlignVCenter
            text: root.statusLabel
            font.pixelSize: Theme.fontSizeSmall
            color: root.failed ? Theme.error : (root.listening || root.recognizing ? Theme.primary : Theme.surfaceText)
            elide: Text.ElideRight
            maximumLineCount: 1
        }

        StyledText {
            Layout.fillWidth: true
            Layout.minimumWidth: 24
            Layout.alignment: Qt.AlignVCenter
            visible: root.showDetail
            text: root.failed ? root.errorText : root.detail
            textFormat: Text.PlainText
            elide: Text.ElideRight
            maximumLineCount: 1
            font.pixelSize: Theme.fontSizeMedium
            font.weight: Font.DemiBold
            color: root.failed ? Theme.error : Theme.surfaceText
        }

        Item {
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            visible: !root.showDetail
        }

        StyledText {
            Layout.alignment: Qt.AlignVCenter
            visible: root.backendName === "npu" || root.backendName === "cpu"
            text: root.backendName === "npu" ? "NPU" : "CPU"
            font.pixelSize: Math.max(9, Theme.fontSizeSmall - 2)
            font.weight: Font.DemiBold
            color: root.backendName === "npu" ? Theme.primary : Theme.surfaceVariantText
        }

        PillButton {
            Layout.alignment: Qt.AlignVCenter
            visible: root.listening
            text: "停止"
            primary: true
            onClicked: if (root.backend) root.backend.stopVoice()
        }

        PillButton {
            Layout.alignment: Qt.AlignVCenter
            visible: root.listening || root.recognizing || root.phase === 0
            text: "取消"
            onClicked: if (root.backend) root.backend.cancelVoice()
        }

        PillButton {
            Layout.alignment: Qt.AlignVCenter
            visible: root.done || root.failed
            text: "关闭"
            onClicked: if (root.backend) root.backend.closeVoicePanel()
        }
    }
}
