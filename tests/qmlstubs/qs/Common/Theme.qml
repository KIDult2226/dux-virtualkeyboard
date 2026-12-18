pragma Singleton
import QtQuick

QtObject {
    property color primary: "#6750a4"
    property color primaryPressed: "#d0bcff"
    property color primarySelected: "#eaddff"
    property color primaryHover: "#eaddff"
    property color surfaceText: "#1d1b20"
    property color surfaceVariantText: "#49454f"
    property color outlineVariant: "#cac4d0"
    property color readableSurface: "#fef7ff"
    property color surfaceContainerHighest: "#e6e0e9"
    property color onPrimary
    property real cornerRadius: 12
    property int fontSizeSmall: 12
    property int fontSizeMedium: 14
    property int iconSize: 24
    property bool reduceMotion: false

    function withAlpha(color, alpha) {
        return Qt.rgba(color.r, color.g, color.b, alpha);
    }
}
