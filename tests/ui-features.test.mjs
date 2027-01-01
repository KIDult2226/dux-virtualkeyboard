import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const read = name => readFileSync(new URL(`../${name}`, import.meta.url), "utf8");
const candidateBar = read("CandidateBar.qml");
const keyboardWindow = read("KeyboardWindow.qml");
const keyboardCard = read("KeyboardCard.qml");
const handwritingPanel = read("HandwritingPanel.qml");
const keyboardWidget = read("VirtualKeyboardWidget.qml");
const keyboardDaemon = read("VirtualKeyboardDaemon.qml");
const keyboardSettings = read("VirtualKeyboardSettings.qml");
const imeFocusAddon = read("fcitx-addon/duximefocus.cpp");

test("the IME focus bridge ignores Quickshell/Qt nameless dbus contexts", () => {
    assert.match(imeFocusAddon, /frontend == "dbus"/);
    assert.match(imeFocusAddon, /program\.empty\(\) \|\| program == "\."/);
    assert.match(imeFocusAddon, /if \(ignoredContext\(ic\)\)/);
});

test("native Wayland fallback sends app identity for the plugin whitelist", () => {
    assert.match(imeFocusAddon, /frontend == "wayland_v2"/);
    assert.match(imeFocusAddon, /return false;/);
    assert.match(imeFocusAddon, /msg << active << frontend << program/);
    assert.match(imeFocusAddon, /msg << frontend << program/);
    assert.match(keyboardDaemon, /waylandImeAutoShowApps/);
    assert.match(keyboardDaemon, /function isImeContextAllowed\(frontend, program\)/);
    assert.match(keyboardDaemon, /root\.isImeContextAllowed\(frontend, program\)/);
    assert.match(keyboardSettings, /原生 Wayland 应用自动唤起白名单/);
    assert.match(keyboardSettings, /waylandImeAutoShowApps/);
    assert.match(keyboardSettings, /WaylandImeApps\.toggle/);
    assert.match(keyboardSettings, /^import Quickshell$/m, "DesktopEntries is provided by Quickshell");
});

test("the daemon has one completion handler for whitelist and runtime setup", () => {
    const completionHandlers = keyboardDaemon.match(/\bComponent\.onCompleted\s*:/g) ?? [];
    assert.equal(completionHandlers.length, 1, "QML rejects multiple Component.onCompleted assignments");
    assert.match(keyboardDaemon, /Component\.onCompleted:\s*\{[\s\S]*?root\.loadWaylandImeAutoShowApps\(\)/);
    assert.match(keyboardDaemon, /root\.probeKeyBackend\(\)/);
    assert.match(keyboardDaemon, /root\.ensureImeFocusSubscription\(\)/);
});

test("an unmapped keyboard board is rebuilt with the fresh loader item shown", () => {
    assert.match(keyboardDaemon, /id:\s*boardMapWatchdog/);
    assert.match(keyboardDaemon, /function showLoadedBoard\(\)[\s\S]*?const board = loader\.item as KeyboardWindow/);
    assert.match(keyboardDaemon, /function rebuildUnmappedBoard\(\)[\s\S]*?const board = loader\.item as KeyboardWindow/);
    assert.match(keyboardDaemon, /board\.layerReady/);
    assert.match(keyboardDaemon, /root\.boardRebuilds/);
    assert.match(keyboardDaemon, /loader\.active = false/);
    assert.match(keyboardDaemon, /onItemChanged:\s*root\.showLoadedBoard\(\)/);
    assert.match(keyboardDaemon, /Qt\.callLater\(\(\) => \{[\s\S]*?loader\.active = true;\s*root\.showLoadedBoard\(\);/);
});

test("bar pill lets Dux own its padding, radius and slot width", () => {
    assert.match(keyboardWidget, /pillIcon:\s*"keyboard"/);
    assert.match(keyboardWidget, /pillActive:\s*root\.keyboardOpen/);
    assert.doesNotMatch(keyboardWidget, /horizontalBarPill:/);
    assert.doesNotMatch(keyboardWidget, /verticalBarPill:/);
    assert.doesNotMatch(keyboardWidget, /width:\s*root\.widgetThickness/);
});

test("candidate bar keeps the mic voice button wired to the backend", () => {
    assert.match(candidateBar, /iconName:\s*"mic"/);
    assert.match(candidateBar, /tooltipText:\s*"语音输入"/);
    assert.match(candidateBar, /root\.backend\.voiceOpen/);
    assert.match(candidateBar, /root\.backend\.startVoice\(\)/);
    assert.match(candidateBar, /root\.backend\.cancelVoice\(\)/);
});

test("keyboard window mounts the full-width voice strip and masks it", () => {
    assert.match(keyboardWindow, /VoicePanel\s*\{/);
    assert.match(keyboardWindow, /id:\s*voicePanel/);
    assert.match(keyboardWindow, /width:\s*root\.span - 2 \* root\.inset/);
    assert.match(keyboardWindow, /root\.backend\.voiceOpen \? 48 : 0/);
});

test("handwriting spans both split panels instead of only the right card", () => {
    assert.match(keyboardWindow, /id:\s*handwritingPanelLoader/);
    assert.match(keyboardWindow, /width:\s*root\.span - 2 \* root\.inset/);
    assert.match(keyboardWindow, /height:\s*root\.gridHeight/);
    assert.match(keyboardWindow, /root\.backend\.handwritingOpen \? root\.span - 2 \* root\.inset : 0/);
    assert.doesNotMatch(keyboardCard, /HandwritingPanel/);
    assert.doesNotMatch(keyboardCard, /side !== "left"/);
});

test("handwriting canvas grows with the panel height and fills the width", () => {
    assert.match(handwritingPanel, /anchors\.bottom:\s*controls\.top/);
    assert.doesNotMatch(handwritingPanel, /height:\s*100/);
});

test("keyboard layer surface is sized to the keyboard bounds instead of the output", () => {
    assert.match(keyboardWindow, /anchors \{ top: true; left: true \}/);
    assert.match(keyboardWindow, /margins\.left:\s*root\.surfaceX/);
    assert.match(keyboardWindow, /margins\.top:\s*root\.surfaceY/);
    assert.match(keyboardWindow, /implicitWidth:\s*root\.surfaceWidth/);
    assert.match(keyboardWindow, /implicitHeight:\s*root\.surfaceHeight/);
    assert.match(keyboardWindow, /x:\s*root\.left - root\.surfaceX/);
    assert.match(keyboardWindow, /x:\s*-root\.surfaceX/);
    assert.match(keyboardWindow, /function screenPoint\(point\)/);
    assert.doesNotMatch(keyboardWindow, /anchors \{ top: true; bottom: true; left: true; right: true \}/);
});

test("keyboard surface expands to a fixed output origin during move gestures", () => {
    assert.match(keyboardWindow, /readonly property bool expandedSurface: root\.dragging \|\| root\.adjusting/);
    assert.match(keyboardWindow, /readonly property real compactSurfaceX:/);
    assert.match(keyboardWindow, /readonly property real surfaceX: root\.expandedSurface \? 0 : root\.compactSurfaceX/);
    assert.match(keyboardWindow, /readonly property real surfaceY: root\.expandedSurface \? 0 : root\.compactSurfaceY/);
    assert.match(keyboardWindow, /readonly property real surfaceWidth: root\.expandedSurface \? root\.screenWidth : root\.compactSurfaceWidth/);
    assert.match(keyboardWindow, /readonly property real surfaceHeight: root\.expandedSurface \? root\.screenHeight : root\.compactSurfaceHeight/);
    assert.match(keyboardWindow, /function moveDrag\(index, position\) \{\s*if \(root\.owner !== index \|\| !root\.surfaceSettled\)/);
    assert.match(keyboardWindow, /enabled: root\.surfaceSettled/);
});

test("touch drags keep the surface origin captured at touch-down", () => {
    const dragHandle = read("DragHandle.qml");
    assert.match(dragHandle, /property bool draggingWithTouch/);
    assert.match(dragHandle, /function beginAt\(point, touch\)/);
    assert.match(dragHandle, /beginAt\(root\.mapToItem\(null, touchPoints\[0\]\.x, touchPoints\[0\]\.y\), true\)/);
    assert.match(keyboardCard, /signal dragStarted\(point origin, bool touch\)/);
    assert.match(keyboardWindow, /property real dragMapX: 0/);
    assert.match(keyboardWindow, /function dragScreenPoint\(point\)/);
    assert.match(keyboardWindow, /function beginDrag\(index, origin, touch\)/);
    assert.match(keyboardWindow, /root\.dragMapX = root\.surfaceX/);
    assert.match(keyboardWindow, /root\.dragMapY = root\.surfaceY/);
    assert.match(keyboardWindow, /onDragMoved: position => root\.moveDrag\(index, root\.dragScreenPoint\(position\)\)/);
});
