import QtQuick
import QtQuick.Layouts
import qs.Common
import qs.Services
import qs.Widgets
import qs.DCommon.Widgets
import "handwriting.js" as Handwriting

// Optional handwriting strip. Collects strokes and, only if someone assigns a
// real recognizer, turns them into text. Without one it says so plainly --
// no fake recognition results are ever produced.
StyledRect {
    id: root

    property var backend: null
    // function(payload, callback); callback({text}) or callback({error}).
    // Left null until a recognizer service is wired in.
    property var recognizer: null
    property var strokes: []
    property string status: ""

    readonly property bool open: !!root.backend && root.backend.handwritingOpen

    signal textRecognized(string text)

    function clear() {
        strokes = [];
        status = "";
        canvas.requestPaint();
    }

    function recognize() {
        const payload = Handwriting.strokesPayload(root.strokes);
        if (Handwriting.countPoints(payload) === 0) {
            status = "Draw something first.";
            return;
        }
        const handler = typeof root.recognizer === "function"
            ? root.recognizer : root.serviceRecognizer;
        status = "Recognizing…";
        handler(payload, function (result) {
            if (result && result.text) {
                status = "";
                root.clear();
                root.textRecognized(result.text);
            } else {
                status = result && result.error ? result.error : "Recognition failed.";
            }
        });
    }

    function serviceRecognizer(payload, callback) {
        if (typeof DMSService.dbusCall !== "function") {
            callback({ error: Handwriting.missingReason() });
            return;
        }
        DMSService.dbusCall(
            "session",
            "org.fcitx.Fcitx5.Handwriting",
            "/org/fcitx/Fcitx5/Handwriting",
            "org.fcitx.Fcitx5.Handwriting1",
            "Recognize",
            [JSON.stringify(payload)],
            response => callback(Handwriting.parseServiceResponse(response))
        );
    }

    visible: root.open
    Layout.fillWidth: true
    implicitHeight: root.open ? 168 : 0
    radius: Theme.cornerRadius
    color: Theme.withAlpha(Theme.surfaceText, 0.05)
    border.width: 1
    border.color: Theme.outlineVariant

    Canvas {
        id: canvas

        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: controls.top
        anchors.topMargin: Theme.spacingS
        anchors.leftMargin: Theme.spacingS
        anchors.rightMargin: Theme.spacingS
        anchors.bottomMargin: Theme.spacingS
        clip: true

        onWidthChanged: requestPaint()
        onHeightChanged: requestPaint()
        onVisibleChanged: if (visible) requestPaint()

        onPaint: {
            const ctx = getContext("2d");
            ctx.reset();
            ctx.fillStyle = Theme.withAlpha(Theme.surfaceText, 0.04);
            ctx.fillRect(0, 0, width, height);
            ctx.strokeStyle = Theme.primary;
            ctx.lineWidth = 3;
            ctx.lineCap = "round";
            ctx.lineJoin = "round";
            for (let s = 0; s < root.strokes.length; s++) {
                const points = root.strokes[s];
                if (!points || points.length === 0)
                    continue;
                ctx.beginPath();
                ctx.moveTo(points[0].x, points[0].y);
                for (let p = 1; p < points.length; p++)
                    ctx.lineTo(points[p].x, points[p].y);
                ctx.stroke();
            }
        }

        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.LeftButton
            onPressed: mouse => {
                root.strokes = root.strokes.concat([[{
                    "x": mouse.x,
                    "y": mouse.y
                }]]);
                canvas.requestPaint();
            }
            onPositionChanged: mouse => {
                if (!pressed || root.strokes.length === 0)
                    return;
                const last = root.strokes[root.strokes.length - 1];
                last.push({
                    "x": mouse.x,
                    "y": mouse.y
                });
                canvas.requestPaint();
            }
        }
    }

    RowLayout {
        id: controls

        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.leftMargin: Theme.spacingS
        anchors.rightMargin: Theme.spacingS
        anchors.bottomMargin: Theme.spacingS
        height: 34
        spacing: Theme.spacingS

        StyledText {
            Layout.fillWidth: true
            text: root.status !== "" ? root.status : Handwriting.backendHint()
            elide: Text.ElideRight
            maximumLineCount: 2
            wrapMode: Text.WordWrap
            font.pixelSize: Theme.fontSizeSmall - 2
            color: Theme.surfaceVariantText
        }

        DActionButton {
            buttonSize: 34
            iconName: "undo"
            tooltipText: "Clear strokes"
            onClicked: root.clear()
        }

        DActionButton {
            buttonSize: 34
            iconName: "check"
            tooltipText: "Recognize"
            onClicked: root.recognize()
        }
    }
}
