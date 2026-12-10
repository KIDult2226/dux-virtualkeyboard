import test from "node:test";
import assert from "node:assert/strict";
import { loadQmlJs } from "./qmljs.mjs";

const handwriting = loadQmlJs("handwriting.js", [
    "KNOWN_BACKENDS",
    "strokesPayload",
    "countPoints",
    "isAvailable",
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

test("the missing-backend message names the checked engines", () => {
    assert.match(handwriting.missingReason(), /fcitx5/);
    assert.match(handwriting.missingReason(), /wetypex/);
    assert.match(handwriting.backendHint(), /recognizer/);
    assert.ok(handwriting.KNOWN_BACKENDS.every(name => typeof name === "string" && name.includes(".")));
});
