pragma ComponentBehavior: Bound

import QtQuick
import qs.Common
import qs.Widgets
import qs.DCommon.Widgets

// Compact text button used by the voice strip and cursor pad.
StyledRect {
    id: root

    property string text: ""
    property bool primary: false
    signal clicked()

    implicitWidth: Math.max(root.primary ? 56 : 48, label.implicitWidth + (root.primary ? 26 : 20))
    implicitHeight: 32
    radius: Theme.cornerRadiusXS
    color: mouse.pressed ? (root.primary ? Theme.primaryPressed : Theme.primaryHover)
                         : (mouse.containsMouse ? Theme.primaryHover
                                                : (root.primary ? Theme.primary : Theme.withAlpha(Theme.surfaceText, 0.08)))
    border.width: root.primary ? 0 : 1
    border.color: Theme.outlineVariant

    StyledText {
        id: label

        anchors.centerIn: parent
        text: root.text
        font.pixelSize: Theme.fontSizeSmall
        font.weight: Font.DemiBold
        color: root.primary ? Theme.onPrimary : Theme.surfaceText
    }

    MouseArea {
        id: mouse

        anchors.fill: parent
        hoverEnabled: true
        onClicked: root.clicked()
    }
}
