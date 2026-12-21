import test from "node:test";
import assert from "node:assert/strict";
import { loadQmlJs } from "./qmljs.mjs";

const Drag = loadQmlJs("drag-geometry.js", [
    "clamp",
    "clampPosition",
    "snapToEdges",
    "detachReached",
    "detachFromPress",
    "riseOffset"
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

test("a vertical drag keeps a nearly full-width split keyboard centred", () => {
    const up = Drag.snapToEdges(20, 170, 1497, 400, 1536, 979, 24);
    assert.deepEqual(up, { x: 20, y: 170 });
    assert.deepEqual(Drag.snapToEdges(up.x, 570, 1497, 400, 1536, 979, 24), { x: 20, y: 579 });
});

test("touching snap zones preserve the released axis without disabling clamping", () => {
    assert.deepEqual(Drag.snapToEdges(585, 24, 400, 752, 1000, 800, 24), { x: 600, y: 24 });
    assert.deepEqual(Drag.snapToEdges(40, -4, 980, 780, 1000, 800, 24), { x: 20, y: 0 });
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

test("detach reads the finger from the press, not the card lift", () => {
    assert.equal(Drag.detachFromPress(100, 500, 100, 484, 36), false, "16 px tap");
    assert.equal(Drag.detachFromPress(100, 500, 100, 464, 36), true, "36 px is the boundary");
    assert.equal(Drag.detachFromPress(100, 500, 100, 290, 36), true, "210 px drag");
    assert.equal(Drag.detachFromPress(100, 500, 100, 465, 36), false, "just below");
    assert.equal(Drag.detachFromPress(100, 500, 180, 464, 36), false, "mostly horizontal");
});

test("the card starts clipped by the surface edge and ends flush", () => {
    // The card's top sits exactly on the surface's bottom edge at progress 0,
    // so it is clipped away by the surface instead of the surface leaving the
    // output. No progress is spent below the surface: the exposed height is
    // progress * cardHeight, which is what makes every step of the curve a
    // visible intermediate position.
    const cardHeight = 438;
    const surfaceHeight = cardHeight;
    assert.equal(Drag.riseOffset(cardHeight, 0), surfaceHeight, "start is fully clipped");
    assert.equal(Drag.riseOffset(cardHeight, 1), 0, "ends flush");
    for (let frame = 0; frame <= 60; frame++) {
        const progress = frame / 60;
        assert.equal(Drag.riseOffset(cardHeight, progress), surfaceHeight * (1 - progress), `frame ${frame} is below the edge`);
    }
    // The very first step already exposes part of the card.
    assert.ok(surfaceHeight - Drag.riseOffset(cardHeight, 0.02) > 0, "a sliver shows at once");
    // Monotonic, so the card only ever moves up during an open.
    let previous = Infinity;
    for (let frame = 0; frame <= 60; frame++) {
        const rise = Drag.riseOffset(cardHeight, frame / 60);
        assert.ok(rise <= previous, `frame ${frame} did not rise`);
        previous = rise;
    }
});
