import QtQuick
import QtTest
import ".." as VK
import qs.Services

TestCase {
    id: testCase
    name: "Handwriting"
    property string received: ""

    VK.HandwritingPanel {
        id: panel
        width: 420
        height: 180
        onTextRecognized: text => testCase.received = text
    }

    function init() {
        DMSService.reset();
        panel.clear();
        testCase.received = "";
        DMSService.dbusCallResponder = null;
    }

    function test_service_recognizer_sends_strokes_and_commits_text() {
        let seen = null;
        DMSService.dbusCallResponder = function(bus, dest, path, iface, method, args) {
            seen = { bus, dest, path, iface, method, args };
            return { result: { values: [JSON.stringify({ text: "一", candidates: [{ text: "一", score: 0.9 }] })] } };
        };
        panel.strokes = [[{ x: 0, y: 10 }, { x: 200, y: 10 }]];
        panel.recognize();
        compare(seen.bus, "session");
        compare(seen.dest, "org.fcitx.Fcitx5.Handwriting");
        compare(seen.path, "/org/fcitx/Fcitx5/Handwriting");
        compare(seen.iface, "org.fcitx.Fcitx5.Handwriting1");
        compare(seen.method, "Recognize");
        compare(typeof seen.args[0], "string");
        compare(JSON.parse(seen.args[0]).strokes.length, 1);
        compare(testCase.received, "一");
        compare(panel.strokes.length, 0);
    }

    function test_service_error_is_shown_without_commit() {
        DMSService.dbusCallResponder = function() {
            return { result: { values: [JSON.stringify({ error: "没有识别到文字" })] } };
        };
        panel.strokes = [[{ x: 0, y: 10 }, { x: 200, y: 10 }]];
        panel.recognize();
        compare(panel.status, "没有识别到文字");
        compare(testCase.received, "");
    }
}
