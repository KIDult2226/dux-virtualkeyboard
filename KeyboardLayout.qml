pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.Common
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
    property bool resizing: false

    readonly property real keySpacing: 6
    readonly property string page: backend ? backend.page : "letters"
    readonly property string layoutMode: backend ? backend.layoutMode : "full"
    readonly property int gapPercent: backend ? backend.gapPercent : LayoutSplit.GAP_DEFAULT_PERCENT
    readonly property int splitOffsetPercent: backend ? backend.splitOffsetPercent : LayoutSplit.OFFSET_DEFAULT_PERCENT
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

    readonly property var splitGeometry: LayoutSplit.geometry(root.targetWidth, root.gapPercent, root.splitOffsetPercent)
    readonly property real splitGap: root.splitGeometry.gap
    readonly property real leftClusterWidth: root.splitGeometry.left
    readonly property real rightClusterWidth: root.splitGeometry.right
    readonly property int motionMs: root.backend && root.backend.reduceMotion ? 0 : 120
    property real contentOpacity: 1
    property real contentScale: 1

    function playTransition() {
        if (root.motionMs === 0 || root.resizing) {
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

        // The page and its new implicit size settle in the same turn. Don't
        // repaint the cached grid with a second fade during a card resize.
        function onPageChanged() {
            Qt.callLater(root.playTransition);
        }
    }

    spacing: root.keySpacing
    opacity: root.contentOpacity
    scale: root.contentScale
    transformOrigin: Item.Top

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
                Layout.preferredWidth: root.leftClusterWidth
                rows: LayoutSplit.rowsFor("left")
                backend: root.backend
                keySpacing: root.keySpacing
            }

            // Draggable centre gap: horizontal drag moves the gap (left/right
            // cluster widths), vertical drag changes its width. Both persist
            // through KeyboardBackend's plugin data.
            Item {
                id: gapHandle

                Layout.fillWidth: false
                Layout.preferredWidth: root.splitGap
                Layout.fillHeight: true
                Layout.alignment: Qt.AlignVCenter
                implicitHeight: 1

                Rectangle {
                    anchors.centerIn: parent
                    width: 4
                    height: parent.height * 0.7
                    radius: 2
                    color: Theme.withAlpha(Theme.primary, gapMouse.pressed ? 0.7 : 0.25)
                }

                MouseArea {
                    id: gapMouse

                    width: Math.max(parent.width, 28)
                    height: parent.height
                    anchors.centerIn: parent
                    cursorShape: Qt.SizeHorCursor
                    acceptedButtons: Qt.LeftButton
                    preventStealing: true

                    property point startScene: Qt.point(0, 0)
                    property int startGap: 0
                    property int startOffset: 0

                    onPressed: mouse => {
                        startScene = mapToItem(null, mouse.x, mouse.y);
                        startGap = root.backend ? root.backend.gapPercent : root.gapPercent;
                        startOffset = root.backend ? root.backend.splitOffsetPercent : root.splitOffsetPercent;
                    }
                    onPositionChanged: mouse => {
                        if (!root.backend)
                            return;
                        const scene = mapToItem(null, mouse.x, mouse.y);
                        const dx = scene.x - startScene.x;
                        const dy = scene.y - startScene.y;
                        if (Math.abs(dx) + Math.abs(dy) < 6)
                            return;
                        if (Math.abs(dx) >= Math.abs(dy)) {
                            const width = Math.max(1, root.targetWidth);
                            root.backend.splitOffsetPercent = LayoutSplit.clampOffsetPercent(startOffset + dx / width * 100);
                        } else {
                            root.backend.gapPercent = LayoutSplit.clampGapPercent(startGap + dy * 0.15);
                        }
                    }
                }
            }

            SplitCluster {
                id: rightCluster

                Layout.fillWidth: true
                Layout.preferredWidth: root.rightClusterWidth
                rows: LayoutSplit.rowsFor("right")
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
