import test from "node:test";
import assert from "node:assert/strict";
import { loadQmlJs } from "./qmljs.mjs";

const Drag = loadQmlJs("drag-geometry.js", [
    "clamp",
    "clampPosition",
    "snapToEdges",
    "detachReached",
    "seededPosition",
    "dragPlan"
]);

test("clamp keeps values in range and survives NaN", () => {
    assert.equal(Drag.clamp(5, 0, 10), 5);
    assert.equal(Drag.clamp(-5, 0, 10), 0);
    assert.equal(Drag.clamp(50, 0, 10), 10);
    assert.equal(Drag.clamp(NaN, 3, 10), 3);
    assert.equal(Drag.clamp(5, 10, 0), 10);
});

test("clampPosition keeps the whole card on screen", () => {
    assert.deepEqual(Drag.clampPosition(100, 50, 400, 300, 1000, 800), { x: 100, y: 50 });
    assert.deepEqual(Drag.clampPosition(-20, -10, 400, 300, 1000, 800), { x: 0, y: 0 });
    assert.deepEqual(Drag.clampPosition(900, 700, 400, 300, 1000, 800), { x: 600, y: 500 });
});

test("a card larger than the screen sits at the origin", () => {
    assert.deepEqual(Drag.clampPosition(50, 50, 1200, 900, 1000, 800), { x: 0, y: 0 });
});

test("rotation to a smaller screen pulls the card back inside", () => {
    // Landed in landscape near the right edge, then the screen rotates.
    const before = Drag.clampPosition(1100, 500, 500, 300, 1600, 900);
    assert.deepEqual(before, { x: 1100, y: 500 });
    const after = Drag.clampPosition(before.x, before.y, 500, 300, 900, 1600);
    assert.deepEqual(after, { x: 400, y: 500 });
});

test("snap pulls a thrown card to the nearest edge", () => {
    assert.deepEqual(Drag.snapToEdges(10, 200, 400, 300, 1000, 800, 24), { x: 0, y: 200 });
    assert.deepEqual(Drag.snapToEdges(590, 200, 400, 300, 1000, 800, 24), { x: 600, y: 200 });
    assert.deepEqual(Drag.snapToEdges(300, 5, 400, 300, 1000, 800, 24), { x: 300, y: 0 });
    assert.deepEqual(Drag.snapToEdges(300, 495, 400, 300, 1000, 800, 24), { x: 300, y: 500 });
});

test("a card in the middle is not snapped", () => {
    assert.deepEqual(Drag.snapToEdges(300, 250, 400, 300, 1000, 800, 24), { x: 300, y: 250 });
});

test("snap clamps before deciding, so a throw past the edge still lands", () => {
    assert.deepEqual(Drag.snapToEdges(2000, 2000, 400, 300, 1000, 800, 24), { x: 600, y: 500 });
});

test("detach requires an upward, mostly vertical drag", () => {
    assert.equal(Drag.detachReached(0, -40, 36), true);
    assert.equal(Drag.detachReached(10, -40, 36), true);
    assert.equal(Drag.detachReached(0, -20, 36), false);
    assert.equal(Drag.detachReached(80, -40, 36), false);
    assert.equal(Drag.detachReached(0, 40, 36), false);
});

test("seededPosition puts the grip under the finger and stays on screen", () => {
    assert.deepEqual(Drag.seededPosition(500, 600, 400, 300, 1000, 800, 22), { x: 300, y: 500 });
    assert.deepEqual(Drag.seededPosition(10, 10, 400, 300, 1000, 800, 22), { x: 0, y: 0 });
    assert.deepEqual(Drag.seededPosition(990, 790, 400, 300, 1000, 800, 22), { x: 600, y: 500 });
});

test("dragPlan expands only after a small travel", () => {
    let p = Drag.dragPlan({x: 100, y: 100}, {x: 103, y: 100}, false, 36);
    assert.equal(p.expand, false);
    assert.equal(p.detach, false);
    p = Drag.dragPlan({x: 100, y: 100}, {x: 107, y: 100}, false, 36);
    assert.equal(p.expand, true);
    assert.equal(p.detach, false);
});

test("dragPlan detaches only once expanded and thrown upward", () => {
    const start = {x: 100, y: 300};
    let p = Drag.dragPlan(start, {x: 104, y: 260}, true, 36);
    assert.equal(p.detach, true);
    assert.equal(p.dy, -40);
    p = Drag.dragPlan(start, {x: 104, y: 260}, false, 36);
    assert.equal(p.detach, false, "the first update expands, it does not detach");
    p = Drag.dragPlan(start, {x: 104, y: 340}, true, 36);
    assert.equal(p.detach, false, "downward drag collapses");
    p = Drag.dragPlan(start, {x: 180, y: 300}, true, 36);
    assert.equal(p.detach, false, "horizontal drag is not a detach");
});
