import test from "node:test";
import assert from "node:assert/strict";
import { loadQmlJs } from "./qmljs.mjs";

const handwriting = loadQmlJs("handwriting.js", [
    "KNOWN_BACKENDS",
    "strokesPayload",
    "countPoints",
    "isAvailable",
    "parseServiceResponse",
    "missingReason",
    "backendHint"
]);

test("strokes are serialised as versioned, integer coordinates", () => {
    const payload = handwriting.strokesPayload([
        [{ x: 1.4, y: 2.6 }, { x: 10, y: 20 }],
        [{ x: -5, y: 0 }]
    ]);
    assert.equal(payload.version, 1);
    assert.deepEqual(payload.strokes, [[[1, 3], [10, 20]], [[-5, 0]]]);
    assert.equal(handwriting.countPoints(payload), 3);
});

test("invalid strokes and points are dropped instead of sent", () => {
    const payload = handwriting.strokesPayload([
        [],
        null,
        [{ x: "nope", y: 1 }, { x: 3, y: 4 }],
        [{ x: 1, y: undefined }]
    ]);
    assert.deepEqual(payload.strokes, [[[3, 4]]]);
    assert.equal(handwriting.countPoints(payload), 1);
    assert.equal(handwriting.countPoints(null), 0);
    assert.equal(handwriting.countPoints(handwriting.strokesPayload(undefined)), 0);
});

test("a backend is only reported when one of the known bus names exists", () => {
    assert.equal(handwriting.isAvailable(handwriting.KNOWN_BACKENDS), true);
    assert.equal(handwriting.isAvailable(["org.fcitx.Fcitx5.Handwriting"]), true);
    assert.equal(handwriting.isAvailable(["org.fcitx.Fcitx5"]), false);
    assert.equal(handwriting.isAvailable([]), false);
    assert.equal(handwriting.isAvailable(undefined), false);
});

test("D-Bus recognition responses are parsed and errors are explicit", () => {
    const ok = handwriting.parseServiceResponse({
        result: { values: [JSON.stringify({ text: "一", candidates: [{ text: "一", score: 0.9 }] })] }
    });
    assert.equal(ok.text, "一");
    assert.equal(ok.candidates.length, 1);
    assert.equal(handwriting.parseServiceResponse({ error: "not connected" }).error, "not connected");
    assert.equal(handwriting.parseServiceResponse({
        result: { values: [JSON.stringify({ error: "没有识别到文字" })] }
    }).error, "没有识别到文字");
    assert.match(handwriting.parseServiceResponse({ result: { values: ["not json"] } }).error, /failed/i);
});

test("the missing-backend message names the checked engine and hint stays relevant", () => {
    assert.match(handwriting.missingReason(), /Handwriting/);
    assert.match(handwriting.backendHint(), /Zinnia/);
    assert.ok(handwriting.KNOWN_BACKENDS.every(name => typeof name === "string" && name.includes(".")));
});
