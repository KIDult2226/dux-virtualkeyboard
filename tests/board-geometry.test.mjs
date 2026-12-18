import test from "node:test";
import assert from "node:assert/strict";
import { loadQmlJs } from "./qmljs.mjs";

const Board = loadQmlJs("board-geometry.js", [
    "defaults",
    "constrain",
    "pack",
    "unpack",
    "drag",
    "panels"
]);

const SCREEN = {width: 1280, height: 853};
const SPLIT = Object.freeze({c: 640, y: 449, w: 356, h: 396, g: 294});

function edges(frame, split = true, width = SCREEN.width, height = SCREEN.height) {
    const rects = Board.panels(frame, split);
    const left = rects[0];
    const right = split ? rects[1] : rects[0];
    return {
        leftOuter: left.x,
        leftInner: left.x + left.w,
        rightInner: split ? right.x : left.x,
        rightOuter: right.x + right.w,
        top: left.y,
        bottom: left.y + left.h,
        width: left.w,
        height: left.h,
        rightWidth: right.w
    };
}

function assertSplitInvariants(frame, width = SCREEN.width, height = SCREEN.height) {
    assert.deepEqual(Object.keys(frame).sort(), ["c", "g", "h", "w", "y"]);
    verifyFinite(frame);
    assert.ok(frame.g >= 0, "gap must not be negative");
    assert.ok(frame.w > 0 && frame.h > 0, "sizes must be positive");
    assert.ok(frame.h <= Math.floor(height * 0.72), "height must leave room for the app");
    const e = edges(frame, true, width, height);
    assert.equal(e.leftOuter, frame.c - frame.g / 2 - frame.w);
    assert.equal(e.leftInner, frame.c - frame.g / 2);
    assert.equal(e.rightInner, frame.c + frame.g / 2);
    assert.equal(e.rightOuter, frame.c + frame.g / 2 + frame.w);
    assert.ok(e.leftInner <= e.rightInner, "panels must not overlap");
    assert.ok(e.leftOuter >= -1e-9, `left edge ${e.leftOuter} is off screen`);
    assert.ok(e.rightOuter <= width + 1e-9, `right edge ${e.rightOuter} is off screen`);
    assert.ok(e.top >= -1e-9, "top must be on screen");
    assert.ok(e.bottom <= height + 1e-9, "bottom must be on screen");
    assert.equal(e.width, frame.w);
    assert.equal(e.rightWidth, frame.w);
}

function assertFullInvariants(frame, width = SCREEN.width, height = SCREEN.height) {
    assert.deepEqual(Object.keys(frame).sort(), ["c", "g", "h", "w", "y"]);
    verifyFinite(frame);
    assert.equal(frame.g, 0);
    assert.ok(frame.w > 0 && frame.h > 0);
    assert.ok(frame.h <= Math.floor(height * 0.72));
    assert.ok(frame.c - frame.w / 2 >= -1e-9);
    assert.ok(frame.c + frame.w / 2 <= width + 1e-9);
    assert.ok(frame.y >= -1e-9);
    assert.ok(frame.y + frame.h <= height + 1e-9);
}

function verifyFinite(frame) {
    for (const key of ["c", "y", "w", "h", "g"])
        assert.ok(Number.isFinite(frame[key]), `${key} must be finite, got ${frame[key]}`);
}

test("layout defaults match the 1280x853 reference proportions", () => {
    const splitDock = Board.defaults(1280, 853, true, false);
    assert.deepEqual(splitDock, {c: 640, y: 449, w: 356, h: 396, g: 294});
    assertSplitInvariants(splitDock);
    assert.equal(853 - (splitDock.y + splitDock.h), 8, "docked split leaves 8 px at the bottom");
    assert.ok(Math.abs(splitDock.g - 294) <= 1);

    const splitFloat = Board.defaults(1280, 853, true, true);
    assert.ok(splitFloat.y + splitFloat.h > 853 - 32, "the initial overlay reaches the dock");
    assertSplitInvariants(splitFloat);

    const fullDock = Board.defaults(1280, 853, false, false);
    assert.deepEqual(fullDock, {c: 640, y: 445, w: 885, h: 400, g: 0});
    assertFullInvariants(fullDock);
    assert.equal(853 - (fullDock.y + fullDock.h), 8);

    const fullFloat = Board.defaults(1280, 853, false, true);
    assert.ok(fullFloat.y + fullFloat.h > 853 - 32);
    assertFullInvariants(fullFloat);
});

test("portrait recomputes both layout widths instead of reusing landscape values", () => {
    const split = Board.defaults(853, 1280, true, false);
    assert.deepEqual(split, {c: 426.5, y: 678, w: 318, h: 594, g: 196});
    assertSplitInvariants(split, 853, 1280);
    assert.ok(split.w < 356, "portrait split panels must not keep the landscape width");

    const full = Board.defaults(853, 1280, false, false);
    assert.deepEqual(full, {c: 426.5, y: 672, w: 680, h: 600, g: 0});
    assertFullInvariants(full, 853, 1280);
    assert.ok(full.w < 885, "portrait full panel must not keep the landscape width");
});

test("minimum sizes apply when the screen has room", () => {
    const split = Board.constrain({c: 640, y: 100, w: 100, h: 100, g: 100}, 1280, 853, true);
    assert.deepEqual(split, {c: 640, y: 100, w: 318, h: 318, g: 100});
    assertSplitInvariants(split);

    const full = Board.constrain({c: 640, y: 100, w: 100, h: 100, g: 99}, 1280, 853, false);
    assert.deepEqual(full, {c: 640, y: 100, w: 680, h: 324, g: 0});
    assertFullInvariants(full);
});

test("tiny screens relax the minimums and keep both panels inside", () => {
    const split = Board.defaults(500, 300, true, false);
    assert.deepEqual(split, {c: 250, y: 84, w: 250, h: 216, g: 0});
    assertSplitInvariants(split, 500, 300);
    assert.equal(Math.floor(300 * 0.72), 216);

    const full = Board.defaults(500, 300, false, false);
    assert.deepEqual(full, {c: 250, y: 84, w: 500, h: 216, g: 0});
    assertFullInvariants(full, 500, 300);
});

test("constrain clamps position, gap, size and the app reserve", () => {
    const clamped = Board.constrain({c: -100, y: -50, w: 500, h: 800, g: 500}, 1280, 853, true);
    assert.deepEqual(clamped, {c: 640, y: 0, w: 500, h: 614, g: 280});
    assertSplitInvariants(clamped);

    const full = Board.constrain({c: 2000, y: 2000, w: 1200, h: 900, g: 40}, 1280, 853, false);
    assert.deepEqual(full, {c: 680, y: 239, w: 1200, h: 614, g: 0});
    assertFullInvariants(full);
});

test("margins and gap shrink before the panels are made smaller", () => {
    // 1000 px wide: 356*2 + 294 > 1000, so the gap alone gives way.
    const gapOnly = Board.constrain({c: 500, y: 100, w: 356, h: 396, g: 294}, 1000, 853, true);
    assert.deepEqual(gapOnly, {c: 500, y: 100, w: 356, h: 396, g: 288});
    assertSplitInvariants(gapOnly, 1000, 853);

    // 800 px wide: still enough for two 356 panels, gap drops to 88.
    const stillWide = Board.constrain({c: 400, y: 100, w: 356, h: 396, g: 294}, 800, 853, true);
    assert.deepEqual(stillWide, {c: 400, y: 100, w: 356, h: 396, g: 88});
    assertSplitInvariants(stillWide, 800, 853);

    // 700 px wide: 2*356 no longer fits even with a zero gap, so both
    // panels shrink together and the gap closes.
    const shrinkBoth = Board.constrain({c: 350, y: 100, w: 356, h: 396, g: 294}, 700, 853, true);
    assert.deepEqual(shrinkBoth, {c: 350, y: 100, w: 350, h: 396, g: 0});
    assertSplitInvariants(shrinkBoth, 700, 853);
});

test("constrain returns the same object when nothing changes and a new one otherwise", () => {
    const split = Board.defaults(1280, 853, true, false);
    assert.equal(Board.constrain(split, 1280, 853, true), split);
    assert.notEqual(Board.constrain({...split, c: split.c + 5}, 1280, 853, true), split);

    const full = Board.defaults(1280, 853, false, false);
    assert.equal(Board.constrain(full, 1280, 853, false), full);
});

test("split outer-edge resize widens both panels and keeps inner edges fixed", () => {
    const start = {...SPLIT};
    // Acceptance: drag the right outer edge right by 12.
    const right = Board.drag(start, "right", "e", 12, 0, 1280, 853, true);
    assert.deepEqual(right, {c: 640, y: 449, w: 368, h: 396, g: 294});
    assertSplitInvariants(right);
    const before = edges(start);
    const after = edges(right);
    assert.equal(after.leftInner, before.leftInner);
    assert.equal(after.rightInner, before.rightInner);
    assert.equal(after.leftOuter, before.leftOuter - 12);
    assert.equal(after.rightOuter, before.rightOuter + 12);
    assert.equal(after.width, before.width + 12);

    // Mirror: dragging the left outer edge left by 12 is the other side of
    // the same symmetric change.
    const leftMirror = Board.drag(start, "left", "w", -12, 0, 1280, 853, true);
    assert.deepEqual(leftMirror, right);

    // Opposite edge of the selected panel (its inner edge) stays glued.
    const shrink = Board.drag(start, "left", "w", 12, 0, 1280, 853, true);
    assert.deepEqual(shrink, {c: 640, y: 449, w: 344, h: 396, g: 294});
    assert.equal(edges(shrink, true).leftInner, before.leftInner);
    assert.equal(edges(shrink, true).rightInner, before.rightInner);
});

test("split inner-edge resize trades width for gap with outer edges fixed", () => {
    const start = {...SPLIT};
    const before = edges(start);

    // Left panel inner (east) edge moves right: gap narrows by 24, both grow 12.
    const leftInner = Board.drag(start, "left", "e", 12, 0, 1280, 853, true);
    assert.deepEqual(leftInner, {c: 640, y: 449, w: 368, h: 396, g: 270});
    assertSplitInvariants(leftInner);
    const le = edges(leftInner);
    assert.equal(le.leftOuter, before.leftOuter);
    assert.equal(le.rightOuter, before.rightOuter);
    assert.equal(le.leftInner, before.leftInner + 12);
    assert.equal(le.rightInner, before.rightInner - 12);
    assert.equal(le.width, before.width + 12);

    // Mirroring the drag (right inner edge moving left) yields the same frame.
    const rightInnerMirror = Board.drag(start, "right", "w", -12, 0, 1280, 853, true);
    assert.deepEqual(rightInnerMirror, leftInner);

    // Right inner edge moves right: gap widens by 24, both shrink 12.
    const rightInner = Board.drag(start, "right", "w", 12, 0, 1280, 853, true);
    assert.deepEqual(rightInner, {c: 640, y: 449, w: 344, h: 396, g: 318});
    const re = edges(rightInner);
    assert.equal(re.leftOuter, before.leftOuter);
    assert.equal(re.rightOuter, before.rightOuter);
    assert.equal(re.leftInner, before.leftInner - 12);
    assert.equal(re.rightInner, before.rightInner + 12);

    // And its mirror: left inner edge moves left.
    const leftInnerMirror = Board.drag(start, "left", "e", -12, 0, 1280, 853, true);
    assert.deepEqual(leftInnerMirror, rightInner);
});

test("resize limits stop at edges and minimums without incidental size changes", () => {
    const start = {...SPLIT};

    // Right outer edge to the screen edge: only w changes; g/h stay fixed.
    const maxOuter = Board.drag(start, "right", "e", 1000, 0, 1280, 853, true);
    assert.deepEqual(maxOuter, {c: 640, y: 449, w: 493, h: 396, g: 294});
    assertSplitInvariants(maxOuter);
    assert.equal(edges(maxOuter).leftOuter, 0);
    assert.equal(edges(maxOuter).rightOuter, 1280);

    // Left outer edge shrink stops at the 318 px minimum.
    const minOuter = Board.drag(start, "left", "w", 1000, 0, 1280, 853, true);
    assert.deepEqual(minOuter, {c: 640, y: 449, w: 318, h: 396, g: 294});
    assertSplitInvariants(minOuter);

    // Inner edge dragging into the centre closes the gap and stops there.
    const closed = Board.drag(start, "left", "e", 1000, 0, 1280, 853, true);
    assert.deepEqual(closed, {c: 640, y: 449, w: 503, h: 396, g: 0});
    assertSplitInvariants(closed);
    const ce = edges(closed);
    assert.equal(ce.leftOuter, edges(start).leftOuter);
    assert.equal(ce.rightOuter, edges(start).rightOuter);

    const closedMirror = Board.drag(start, "right", "w", -1000, 0, 1280, 853, true);
    assert.deepEqual(closedMirror, closed);

    // Inner edge dragging outwards shrinks only to the minimum width; the
    // extra room becomes gap and the outer edges remain fixed.
    const innerMin = Board.drag(start, "left", "e", -1000, 0, 1280, 853, true);
    assert.deepEqual(innerMin, {c: 640, y: 449, w: 318, h: 396, g: 370});
    const ie = edges(innerMin);
    assert.equal(ie.leftOuter, edges(start).leftOuter);
    assert.equal(ie.rightOuter, edges(start).rightOuter);
    assertSplitInvariants(innerMin);

    // Horizontal clipping never touches height or y.
    assert.equal(maxOuter.h, start.h);
    assert.equal(maxOuter.y, start.y);
});

test("vertical and corner resize keeps the opposite edge fixed", () => {
    const start = {...SPLIT};
    const bottom = start.y + start.h;

    // Top edge moves up: bottom stays, height grows.
    const north = Board.drag(start, "right", "n", 0, -50, 1280, 853, true);
    assert.deepEqual(north, {c: 640, y: 399, w: 356, h: 446, g: 294});
    assert.equal(north.y + north.h, bottom);
    assertSplitInvariants(north);

    // Top edge moves down: stops at min height, bottom still fixed.
    const northMin = Board.drag(start, "right", "n", 0, 100, 1280, 853, true);
    assert.deepEqual(northMin, {c: 640, y: 527, w: 356, h: 318, g: 294});
    assert.equal(northMin.y + northMin.h, bottom);
    assertSplitInvariants(northMin);

    // Move above the edge to leave room for southward growth.
    const floating = {...start, y: 377};
    const south = Board.drag(floating, "left", "s", 0, 20, 1280, 853, true);
    assert.deepEqual(south, {c: 640, y: 377, w: 356, h: 416, g: 294});
    assert.equal(south.y, floating.y);
    assert.equal(south.y + south.h, floating.y + floating.h + 20);

    // Upwards drag grows to the app reserve limit, not to the screen top.
    const tallest = Board.drag(start, "right", "n", 0, -1000, 1280, 853, true);
    assert.deepEqual(tallest, {c: 640, y: 231, w: 356, h: 614, g: 294});
    assert.equal(tallest.y + tallest.h, bottom);
    assertSplitInvariants(tallest);

    // South drag can fill to the bottom edge; top stays fixed.
    const toBottom = Board.drag(start, "left", "s", 0, 1000, 1280, 853, true);
    assert.deepEqual(toBottom, {c: 640, y: 449, w: 356, h: 404, g: 294});
    assert.equal(toBottom.y + toBottom.h, 853);
    assert.equal(toBottom.y, start.y);

    // Corner combines horizontal outer-edge and vertical north changes.
    const corner = Board.drag(start, "right", "ne", 12, -10, 1280, 853, true);
    assert.deepEqual(corner, {c: 640, y: 439, w: 368, h: 406, g: 294});
    assertSplitInvariants(corner);
    assert.equal(edges(corner).leftInner, edges(start).leftInner);
    assert.equal(edges(corner).rightInner, edges(start).rightInner);
    assert.equal(corner.y + corner.h, bottom);
});

test("full-mode resize anchors the opposite edge and moves the centre", () => {
    const start = Board.defaults(1280, 853, false, false);
    const before = edges(start, false);

    const east = Board.drag(start, "full", "e", 20, 0, 1280, 853, false);
    assert.deepEqual(east, {c: 650, y: 445, w: 905, h: 400, g: 0});
    assertFullInvariants(east);
    assert.equal(edges(east, false).leftOuter, before.leftOuter);
    assert.equal(edges(east, false).rightOuter, before.rightOuter + 20);

    const west = Board.drag(start, "full", "w", -20, 0, 1280, 853, false);
    assert.deepEqual(west, {c: 630, y: 445, w: 905, h: 400, g: 0});
    assert.equal(edges(west, false).rightOuter, before.rightOuter);
    assert.equal(edges(west, false).leftOuter, before.leftOuter - 20);

    // Full mode clamps at screen edges while keeping the anchored edge.
    const eastMax = Board.drag(start, "full", "e", 1000, 0, 1280, 853, false);
    assertFullInvariants(eastMax);
    assert.equal(edges(eastMax, false).leftOuter, before.leftOuter);
    assert.equal(edges(eastMax, false).rightOuter, 1280);

    const westMax = Board.drag(start, "full", "w", -1000, 0, 1280, 853, false);
    assertFullInvariants(westMax);
    assert.equal(edges(westMax, false).rightOuter, before.rightOuter);
    assert.equal(edges(westMax, false).leftOuter, 0);

    // Shrinking stops at the full minimum width.
    const eastMin = Board.drag(start, "full", "e", -1000, 0, 1280, 853, false);
    assert.deepEqual(eastMin, {c: 537.5, y: 445, w: 680, h: 400, g: 0});
    assert.equal(edges(eastMin, false).leftOuter, before.leftOuter);
    assertFullInvariants(eastMin);

    const westMin = Board.drag(start, "full", "w", 1000, 0, 1280, 853, false);
    assert.deepEqual(westMin, {c: 742.5, y: 445, w: 680, h: 400, g: 0});
    assert.equal(edges(westMin, false).rightOuter, before.rightOuter);
    assertFullInvariants(westMin);
});

test("group drag translates both panels without changing size or gap", () => {
    const start = {...SPLIT};
    const before = edges(start);
    const moved = Board.drag(start, "right", "group", 100, -60, 1280, 853, true);
    assert.deepEqual(moved, {c: 740, y: 389, w: 356, h: 396, g: 294});
    assertSplitInvariants(moved);
    assert.equal(edges(moved).leftOuter, before.leftOuter + 100);
    assert.equal(edges(moved).rightOuter, before.rightOuter + 100);
    assert.equal(edges(moved).top, before.top - 60);
    assert.equal(edges(moved).bottom, before.bottom - 60);

    // The whole group may reach each screen edge; only c/y change.
    const rightEdge = Board.drag(start, "right", "group", 5000, 0, 1280, 853, true);
    assert.deepEqual(rightEdge, {c: 777, y: 449, w: 356, h: 396, g: 294});
    assert.equal(edges(rightEdge).rightOuter, 1280);
    assertSplitInvariants(rightEdge);

    const leftEdge = Board.drag(start, "left", "group", -5000, 0, 1280, 853, true);
    assert.deepEqual(leftEdge, {c: 503, y: 449, w: 356, h: 396, g: 294});
    assert.equal(edges(leftEdge).leftOuter, 0);
    assertSplitInvariants(leftEdge);

    const bottomEdge = Board.drag(start, "right", "group", 0, 5000, 1280, 853, true);
    assert.equal(bottomEdge.y, 853 - 396);
    assert.equal(edges(bottomEdge).bottom, 853);
    const topEdge = Board.drag(start, "right", "group", 0, -5000, 1280, 853, true);
    assert.equal(topEdge.y, 0);
    assertSplitInvariants(bottomEdge);
    assertSplitInvariants(topEdge);

    // Full mode group drag clamps the same way.
    const full = Board.defaults(1280, 853, false, false);
    const fullMoved = Board.drag(full, "full", "group", 5000, -5000, 1280, 853, false);
    assert.deepEqual(fullMoved, {c: 837.5, y: 0, w: 885, h: 400, g: 0});
    assertFullInvariants(fullMoved);
});

test("four-way move opens the gap symmetrically and translates both panels vertically", () => {
    const start = {...SPLIT};
    const before = edges(start);

    // Acceptance: right selected, drag right 24 and up 16.
    const moved = Board.drag(start, "right", "move", 24, -16, 1280, 853, true);
    assert.deepEqual(moved, {c: 640, y: 433, w: 356, h: 396, g: 342});
    assertSplitInvariants(moved);
    const after = edges(moved);
    assert.equal(after.width, before.width);
    assert.equal(after.rightWidth, before.rightWidth);
    assert.equal(after.leftOuter, before.leftOuter - 24);
    assert.equal(after.leftInner, before.leftInner - 24);
    assert.equal(after.rightInner, before.rightInner + 24);
    assert.equal(after.rightOuter, before.rightOuter + 24);
    assert.equal(after.top, before.top - 16);
    assert.equal(after.bottom, before.bottom - 16);
    assert.equal(moved.g - start.g, 48);

    // Mirror with the left side selected.
    const mirrored = Board.drag(start, "left", "move", -24, -16, 1280, 853, true);
    assert.deepEqual(mirrored, moved);

    // Closing the gap stops at panels touching; sizes stay unchanged.
    const closed = Board.drag(start, "right", "move", -1000, 0, 1280, 853, true);
    assert.deepEqual(closed, {c: 640, y: 449, w: 356, h: 396, g: 0});
    assertSplitInvariants(closed);
    assert.equal(edges(closed).leftInner, edges(closed).rightInner);

    // Opening the gap stops when both panels reach the screen edges.
    const open = Board.drag(start, "right", "move", 5000, 0, 1280, 853, true);
    assert.deepEqual(open, {c: 640, y: 449, w: 356, h: 396, g: 568});
    assertSplitInvariants(open);
    assert.equal(edges(open).leftOuter, 0);
    assert.equal(edges(open).rightOuter, 1280);
    assert.equal(open.w, start.w);
    assert.equal(open.h, start.h);

    // Vertical travel stops at the screen edges without touching the gap.
    const up = Board.drag(start, "left", "move", 0, -5000, 1280, 853, true);
    assert.equal(up.y, 0);
    assert.equal(up.g, start.g);
    const down = Board.drag(start, "left", "move", 0, 5000, 1280, 853, true);
    assert.equal(down.y, 853 - start.h);
    assert.equal(down.g, start.g);

    // Full mode has no gap: 'move' translates the panel on both axes, like
    // the group grip.
    const full = Board.defaults(1280, 853, false, false);
    const fullMove = Board.drag(full, "full", "move", 24, -16, 1280, 853, false);
    assert.deepEqual(fullMove, {c: 664, y: 429, w: 885, h: 400, g: 0});
    assertFullInvariants(fullMove);
    assert.deepEqual(fullMove, Board.drag(full, "full", "group", 24, -16, 1280, 853, false));
});

test("full-mode four-way move clamps both axes at the screen edges", () => {
    const start = Board.defaults(1280, 853, false, false);

    // Horizontal + vertical travel moves by the full pointer delta and keeps
    // size and gap unchanged.
    const moved = Board.drag(start, "full", "move", 100, -80, 1280, 853, false);
    assert.deepEqual(moved, {c: 740, y: 365, w: 885, h: 400, g: 0});
    assertFullInvariants(moved);
    assert.equal(moved.w, start.w);
    assert.equal(moved.h, start.h);
    assert.equal(moved.g, 0);

    // Down-right stops with the single panel touching the right and bottom edges.
    const bottomRight = Board.drag(start, "full", "move", 5000, 5000, 1280, 853, false);
    assert.deepEqual(bottomRight, {c: 837.5, y: 453, w: 885, h: 400, g: 0});
    assertFullInvariants(bottomRight);
    assert.equal(bottomRight.c + bottomRight.w / 2, 1280);
    assert.equal(bottomRight.y + bottomRight.h, 853);
    assert.equal(bottomRight.w, start.w);
    assert.equal(bottomRight.h, start.h);

    // Up-left stops touching the left and top edges; sizes stay fixed.
    const topLeft = Board.drag(start, "full", "move", -5000, -5000, 1280, 853, false);
    assert.deepEqual(topLeft, {c: 442.5, y: 0, w: 885, h: 400, g: 0});
    assertFullInvariants(topLeft);
    assert.equal(topLeft.c - topLeft.w / 2, 0);
    assert.equal(topLeft.y, 0);
    assert.equal(topLeft.w, start.w);
    assert.equal(topLeft.h, start.h);

    // One axis clamped does not disturb the other.
    const rightOnly = Board.drag(start, "full", "move", 5000, -80, 1280, 853, false);
    assert.deepEqual(rightOnly, {c: 837.5, y: 365, w: 885, h: 400, g: 0});
    assertFullInvariants(rightOnly);

    // Releasing without travel returns the pressed frame object unchanged.
    assert.equal(Board.drag(start, "full", "move", 0, 0, 1280, 853, false), start);
});

test("a cancelled or retraced drag returns the exact pressed frame", () => {
    const start = Object.freeze({...SPLIT});
    // Dragging a fresh preview never mutates the pressed frame.
    const preview = Board.drag(start, "right", "move", 24, -16, 1280, 853, true);
    assert.notEqual(preview, start);
    assert.deepEqual(start, SPLIT);

    // Releasing without travel or cancelling back to the origin returns the
    // identical pressed frame, so the caller can drop the draft.
    assert.equal(Board.drag(start, "right", "move", 0, 0, 1280, 853, true), start);
    assert.equal(Board.drag(start, "right", "move", 0, 0, 1280, 853, true), start);

    // Retracing bit by bit always resolves against the press frame, so no
    // drift accumulates and the endpoint equals the start object.
    let current = start;
    for (const [dx, dy] of [[10, 0], [24, -16], [10, -20], [0, 0]])
        current = Board.drag(start, "right", "move", dx, dy, 1280, 853, true);
    assert.equal(current, start);

    // Unknown handles do not change the frame.
    assert.equal(Board.drag(start, "right", "bogus", 10, 10, 1280, 853, true), start);
});

test("pack/unpack round-trips exact confirmed geometry at the same size", () => {
    const split = Board.defaults(1280, 853, true, false);
    const packedSplit = Board.pack(split, 1280, 853);
    assert.deepEqual(Object.keys(packedSplit).sort(), ["c", "g", "h", "w", "y"]);
    assert.deepEqual(packedSplit, {
        c: 640 / 1280,
        y: 449 / 853,
        w: 356 / 1280,
        h: 396 / 853,
        g: 294 / 1280
    });
    assert.deepEqual(Board.unpack(packedSplit, 1280, 853, true), split);

    const full = Board.defaults(1280, 853, false, false);
    const packedFull = Board.pack(full, 1280, 853);
    assert.equal(packedFull.g, 0);
    assert.deepEqual(Board.unpack(packedFull, 1280, 853, false), full);

    // Also for an off-centre edited frame.
    const edited = Board.drag(split, "right", "e", 12, -20, 1280, 853, true);
    const roundTrip = Board.unpack(Board.pack(edited, 1280, 853), 1280, 853, true);
    assert.deepEqual(roundTrip, edited);
});

test("unpack constrains a rotation without overwriting the saved normal form", () => {
    const landscape = Board.defaults(1280, 853, true, false);
    const saved = Board.pack(landscape, 1280, 853);
    const snapshot = {...saved};

    const portrait = Board.unpack(saved, 853, 1280, true);
    assertSplitInvariants(portrait, 853, 1280);
    assert.equal(portrait.w, 318);
    assert.equal(portrait.c, 426.5);
    assert.ok(portrait.g > 190 && portrait.g < 200);
    assert.ok(portrait.h > 590 && portrait.h < 600);
    assert.deepEqual(saved, snapshot, "saved normal form must not be modified by unpack");

    const fullSaved = Board.pack(Board.defaults(1280, 853, false, false), 1280, 853);
    const fullPortrait = Board.unpack(fullSaved, 853, 1280, false);
    assertFullInvariants(fullPortrait, 853, 1280);
    assert.equal(fullPortrait.w, 680);
});

test("unpack falls back to defaults on missing or invalid saved data", () => {
    const expectedSplit = Board.defaults(1280, 853, true, false);
    assert.deepEqual(Board.unpack(null, 1280, 853, true), expectedSplit);
    assert.deepEqual(Board.unpack(undefined, 1280, 853, true), expectedSplit);
    assert.deepEqual(Board.unpack({}, 1280, 853, true), expectedSplit);
    assert.deepEqual(Board.unpack({c: 0.5, y: 0.5, w: NaN, h: 0.5, g: 0.2}, 1280, 853, true), expectedSplit);
    assert.deepEqual(Board.unpack({c: 0.5, y: 0.5, w: 0.25, h: 0.5}, 1280, 853, true), expectedSplit);

    const expectedFull = Board.defaults(1280, 853, false, false);
    assert.deepEqual(Board.unpack(null, 1280, 853, false), expectedFull);
    // Full mode always has no gap, even if older data carried one.
    const withGap = Board.pack(expectedFull, 1280, 853);
    withGap.g = 0.25;
    assert.deepEqual(Board.unpack(withGap, 1280, 853, false), expectedFull);
});

test("panels splits the frame into mirrored panel rectangles", () => {
    const splitRects = Board.panels(SPLIT, true);
    assert.deepEqual(splitRects, [
        {side: "left", x: 137, y: 449, w: 356, h: 396},
        {side: "right", x: 787, y: 449, w: 356, h: 396}
    ]);
    const full = Board.defaults(1280, 853, false, false);
    assert.deepEqual(Board.panels(full, false), [
        {side: "full", x: 197.5, y: 445, w: 885, h: 400}
    ]);
});
