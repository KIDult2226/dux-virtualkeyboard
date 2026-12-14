import test from "node:test";
import assert from "node:assert/strict";
import { loadQmlJs } from "./qmljs.mjs";

const Drag = loadQmlJs("drag-geometry.js", [
    "clamp",
    "clampPosition",
    "snapToEdges",
    "detachReached",
    "detachFromPress",
    "riseOffset",
    "cardTopFromBottom",
    "liftFromPress",
    "clampCardOffset"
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
    // The docked surface grows under the press, so a card-local lift can be
    // large for a 16 px tap. The pointer is the only stable measure.
    assert.equal(Drag.detachFromPress(100, 500, 100, 484, 36), false, "16 px tap");
    assert.equal(Drag.detachFromPress(100, 500, 100, 464, 36), true, "36 px is the boundary");
    assert.equal(Drag.detachFromPress(100, 500, 100, 290, 36), true, "210 px drag");
    assert.equal(Drag.detachFromPress(100, 500, 100, 465, 36), false, "just below");
    assert.equal(Drag.detachFromPress(100, 500, 180, 464, 36), false, "mostly horizontal");
});

test("detaching a grown layer keeps the pressed point under the finger", () => {
    // 2.5x Wayland seat: the down origin survives the layer growing upwards.
    const dockTop = 979, gap = 16, height = 432;
    const top = dockTop - gap - height;
    const press = 569, release = 359;
    const grabOffset = press - top;
    const lift = Drag.liftFromPress(0, grabOffset, release - top);
    const seed = Drag.cardTopFromBottom(gap, height, lift);
    assert.equal(lift, 210);
    assert.equal(dockTop - seed + grabOffset, release);
    // A grip need not be pressed in the middle of the card.
    const restX = 20, pressX = 700, dx = 12;
    const offset = Drag.clampCardOffset(dx, restX, 1496, 1536);
    assert.equal(restX + offset + (pressX - restX), pressX + dx);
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

test("the reservation does not depend on the reveal or a lift", () => {
    // The surface keeps a constant margin and a constant zone, so the editor's
    // bottom is the card block plus the gap on every frame, and a lift moves
    // the card without reflowing the workspace.
    const usableBottom = 979;
    const gap = 16;
    const cardHeight = 438;
    const reserved = gap + cardHeight;
    assert.equal(usableBottom - reserved, 525, "the editor's bottom");
    for (const lift of [0, 36, 200, gap + cardHeight]) {
        const cardTop = Drag.cardTopFromBottom(gap, cardHeight, lift);
        assert.equal(usableBottom - cardTop, 525 - lift, `lift ${lift} moved the block`);
        assert.equal(usableBottom - reserved, 525, `lift ${lift} reflowed the editor`);
    }
});

test("vertical travel is absolute from down, including re-grabs during return", () => {
    const move = y => Drag.liftFromPress(25, 38, y);
    assert.equal(move(38), 25, "pressing during an animated return keeps its lift");
    assert.equal(move(-2), 65, "40 px upwards");
    assert.equal(move(-2), 65, "release does not double-apply the motion");
    assert.equal(move(90), 0, "cannot move down past the dock");
    assert.equal(move(23), 40, "coming back from the edge tracks the finger");
});

test("the card slides sideways inside a fixed-width surface", () => {
    // restX is the card's centred x; the offset is clamped to the surface.
    assert.equal(Drag.clampCardOffset(0, 10, 400, 1000), 0);
    assert.equal(Drag.clampCardOffset(-50, 10, 400, 1000), -10);
    assert.equal(Drag.clampCardOffset(700, 10, 400, 1000), 590);
    assert.equal(Drag.clampCardOffset(-5000, 300, 400, 1000), -300);
});

test("detach keeps the card's top on the edge both windows share", () => {
    // Docked: 16 px above the Dock's top, card 438 tall.
    const topFromBottom = Drag.cardTopFromBottom(16, 438, 0);
    assert.equal(topFromBottom, 454);
    // A released card 40 px up keeps its top in the same place.
    assert.equal(Drag.cardTopFromBottom(16, 438, 40), 494);
    // The floating window derives the card's top from its own height, so a
    // reconfigure of that surface cannot move it: the card's distance from
    // the shared bottom edge is what is preserved.
    const dockedBottom = 979;
    for (const height of [525, 963, 979]) {
        const surfaceTop = dockedBottom - height;
        const cardTop = height - topFromBottom;
        assert.equal(surfaceTop + cardTop, dockedBottom - topFromBottom);
    }
});

test("the docked reveal and the detach share one geometry", () => {
    // The measured 2.5x board: 1536x1024, Dock top at 979, card 438 tall.
    const usableBottom = 979;
    const gap = 16;
    const cardHeight = 438;
    const surfaceHeight = cardHeight;

    const frame = progress => {
        const rise = Drag.riseOffset(cardHeight, progress);
        // The surface is fixed: bottom margin is the gap, so its top and the
        // card's visible window never leave the work area above the Dock.
        const surfaceTop = usableBottom - gap - surfaceHeight;
        return {
            surfaceTop,
            cardTop: surfaceTop + rise,
            visible: surfaceTop + rise < usableBottom - gap,
            editorBottom: usableBottom - (gap + cardHeight)
        };
    };

    const rest = frame(1);
    assert.equal(rest.cardTop, 525, "the card rests where it used to");
    assert.equal(rest.editorBottom, 525, "the editor keeps the card block");
    // The surface never leaves the output, or the animation clock would stop.
    assert.ok(rest.surfaceTop >= 0 && rest.surfaceTop < 1024, "surface is on screen");
    // The first frame is clipped away by the surface, not moved off screen.
    assert.ok(frame(0).cardTop >= rest.surfaceTop + surfaceHeight, "the card starts clipped");
    // No frame moves the workspace.
    for (let i = 0; i <= 12; i++) {
        assert.equal(frame(i / 12).editorBottom, 525, `frame ${i / 12} reflowed`);
    }

    // Detach after 40 px of lift: the floating surface (same 979 px usable
    // height) must put the card's top exactly where the lifted card was.
    const topFromBottom = Drag.cardTopFromBottom(gap, cardHeight, 40);
    const dockedTop = rest.cardTop - 40;
    assert.equal(usableBottom - topFromBottom, dockedTop);
});
