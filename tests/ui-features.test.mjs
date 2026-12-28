import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const read = name => readFileSync(new URL(`../${name}`, import.meta.url), "utf8");
const candidateBar = read("CandidateBar.qml");
const keyboardWindow = read("KeyboardWindow.qml");
const keyboardCard = read("KeyboardCard.qml");
const handwritingPanel = read("HandwritingPanel.qml");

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
