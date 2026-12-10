pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import "layout-us.js" as LayoutUs
import "layout-split.js" as LayoutSplit
import "keyboard-pages.js" as Pages

// Key grid. Three tables share this component:
//   - letters + full  -> layout-us.js (the original desktop QWERTY)
//   - letters + split -> layout-split.js thumb clusters with a centre gap
//   - numbers/symbols -> keyboard-pages.js, full width in either mode
ColumnLayout {
    id: root

    property var backend: null
    property real availableWidth: 0

    readonly property real keySpacing: 6
    readonly property string page: backend ? backend.page : "letters"
    readonly property string layoutMode: backend ? backend.layoutMode : "full"
    readonly property int gapPercent: backend ? backend.gapPercent : LayoutSplit.GAP_DEFAULT_PERCENT
    readonly property bool splitLetters: page === "letters" && layoutMode === "split"
    readonly property bool pageMode: page !== "letters"

    // Split and page layouts stretch to the surface; the full QWERTY table
    // keeps its natural width (its own space/expand keys absorb slack).
    readonly property real targetWidth: {
        if (root.splitLetters)
            return root.availableWidth > 0 ? Math.min(root.availableWidth, 1400) : 1000;
        if (root.pageMode)
            return root.availableWidth > 0 ? Math.min(root.availableWidth, 900) : implicitWidth;
        return implicitWidth;
    }

    readonly property real splitGap: LayoutSplit.gapWidth(root.targetWidth, root.gapPercent)
    readonly property real clusterWidth: LayoutSplit.clusterWidth(root.targetWidth, root.gapPercent)

    spacing: root.keySpacing

    ColumnLayout {
        visible: root.page === "letters" && root.layoutMode === "full"
        spacing: root.keySpacing

        Repeater {
            model: LayoutUs.rows

            delegate: RowLayout {
                id: fullRow

                required property var modelData

                spacing: root.keySpacing

                Repeater {
                    model: fullRow.modelData

                    delegate: Key {
                        required property var modelData

                        keyData: modelData
                        backend: root.backend
                    }
                }
            }
        }
    }

    ColumnLayout {
        visible: root.splitLetters
        spacing: root.keySpacing

        RowLayout {
            Layout.fillWidth: true
            spacing: 0

            SplitCluster {
                id: leftCluster

                Layout.fillWidth: true
                Layout.preferredWidth: root.clusterWidth
                rows: LayoutSplit.leftRows
                backend: root.backend
                keySpacing: root.keySpacing
            }

            Item {
                Layout.fillWidth: false
                Layout.preferredWidth: root.splitGap
                Layout.alignment: Qt.AlignVCenter
                implicitHeight: 1
            }

            SplitCluster {
                id: rightCluster

                Layout.fillWidth: true
                Layout.preferredWidth: root.clusterWidth
                rows: LayoutSplit.rightRows
                backend: root.backend
                keySpacing: root.keySpacing
            }
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: root.keySpacing

            Repeater {
                model: LayoutSplit.bottomRow

                delegate: Key {
                    required property var modelData

                    keyData: modelData
                    backend: root.backend
                    stretch: true
                }
            }
        }
    }

    ColumnLayout {
        visible: root.pageMode
        spacing: root.keySpacing

        Repeater {
            model: Pages.rowsFor(root.page)

            delegate: RowLayout {
                id: pageRow

                required property var modelData

                Layout.fillWidth: true
                spacing: root.keySpacing

                Repeater {
                    model: pageRow.modelData

                    delegate: Key {
                        required property var modelData

                        keyData: modelData
                        backend: root.backend
                        stretch: true
                    }
                }
            }
        }
    }
}
