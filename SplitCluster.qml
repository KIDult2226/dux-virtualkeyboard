pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts

// One thumb cluster of the split layout: three rows that share the cluster
// width. Left and right are the same component fed different key tables, so a
// future row count change cannot make the two halves drift apart.
ColumnLayout {
    id: root

    required property var rows
    property var backend: null
    property real keySpacing: 6

    spacing: root.keySpacing

    Repeater {
        model: root.rows

        delegate: RowLayout {
            id: clusterRow

            required property var modelData

            Layout.fillWidth: true
            spacing: root.keySpacing

            Repeater {
                model: clusterRow.modelData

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
