import test from 'node:test';
import assert from 'node:assert/strict';
import { loadQmlJs } from './qmljs.mjs';

const { defaults, panels, MIN_SPLIT_HEIGHT, MIN_FULL_HEIGHT } = loadQmlJs('board-geometry.js', ['defaults', 'panels', 'MIN_SPLIT_HEIGHT', 'MIN_FULL_HEIGHT']);
const { initialFrame, outputRect, naturalOutputRect, overlayPlan, createLift, planLift, observeLift, settleLift, releaseLift } = loadQmlJs('placement.js', ['initialFrame', 'outputRect', 'naturalOutputRect', 'overlayPlan', 'createLift', 'planLift', 'observeLift', 'settleLift', 'releaseLift']);
const W = 1280, H = 853;
const board = Object.freeze(defaults(W, H, true, false));
const place = field => overlayPlan(board, true, field, W, H, MIN_SPLIT_HEIGHT);

test('a client inside an offset tile is measured in logical output coordinates', () => {
    const layout = { tile_pos_in_workspace_view: [4, 34], window_offset_in_tile: [2, 36], window_size: [634, 770] };
    assert.deepEqual(outputRect({ x: 11, y: 688, w: 310, h: 49 }, layout), { x: 17, y: 758, w: 310, h: 49 });
    assert.equal(outputRect({ x: 300, y: 688, w: 930, h: 147 }, layout), null);
    assert.equal(outputRect(null, layout), null);
    assert.deepEqual(outputRect({ x: 4, y: 3, w: 0, h: 3 }, layout), { x: 10, y: 73, w: 0, h: 3 });
    assert.equal(outputRect({ x: 4, y: 3, w: -1, h: 3 }, layout), null);
});

test('no guessing, and no movement above or outside the keyboard envelope', () => {
    for (const field of [null, { x: 107, y: 90, w: 310, h: 49 }, { x: 12, y: 718, w: 98, h: 42 }, { x: 1180, y: 718, w: 98, h: 42 }]) {
        const planned = place(field);
        assert.equal(planned.frame, board);
        assert.equal(planned.lift, 0);
    }
});

test('text behind the split gap lifts with the same envelope as a full keyboard', () => {
    const gapField = { x: 564, y: 598, w: 171, h: 56 };
    const planned = place(gapField);
    assert.equal(planned.frame, board, 'the split frame and its gap stay untouched');
    assert.equal(planned.lift, Math.ceil(gapField.y + gapField.h - board.y));
    assert.deepEqual(panels(planned.frame, true), panels(board, true));

    const full = { c: board.c, y: board.y, w: 2 * board.w + board.g, h: board.h, g: 0 };
    const asFull = overlayPlan(full, false, gapField, W, H, MIN_FULL_HEIGHT);
    assert.equal(asFull.lift, planned.lift, 'split and full keyboards lift by the same rule');
});

test('the keyboard never moves or changes its split gap; only the window lifts', () => {
    const field = { x: 202, y: 410, w: 310, h: 49 };
    const planned = place(field);
    assert.equal(planned.frame, board, 'keyboard frame stays exactly as placed');
    assert.equal(planned.lift, Math.ceil(field.y + field.h - board.y));
    const bottomField = { x: 298, y: 730, w: 310, h: 49 };
    const bottom = place(bottomField);
    assert.equal(bottom.frame, board);
    assert.equal(bottom.lift, Math.ceil(bottomField.y + bottomField.h - board.y));
});

test('a small incursion in the split gap region lifts the window without moving the panels', () => {
    const field = { x: 512, y: 658, w: 292, h: 48 };
    const planned = place(field);
    assert.equal(planned.frame, board);
    assert.equal(planned.lift, Math.ceil(field.y + field.h - board.y));
    const [l, r] = panels(planned.frame, true);
    const [baseLeft, baseRight] = panels(board, true);
    assert.deepEqual(l, baseLeft);
    assert.deepEqual(r, baseRight);
});

test('overlay never jumps above a bottom field; it lifts the window minimally instead', () => {
    for (const [w, h] of [[W,H], [H,W], [1536,1024]]) {
        const frame = defaults(w, h, false, false);
        const top = overlayPlan(frame, false, { x: w / 2 - 100, y: 32, w: 200, h: 44 }, w, h, MIN_FULL_HEIGHT);
        assert.equal(top.frame, frame, 'top field does not move the keyboard');
        assert.equal(top.lift, 0, 'top field does not move the window');

        const middleField = { x: w / 2 - 100, y: h / 2 - 12, w: 200, h: 44 };
        const middle = overlayPlan(frame, false, middleField, w, h, MIN_FULL_HEIGHT);
        assert.equal(middle.frame, frame, 'keyboard stays at its saved frame');
        assert.equal(middle.lift, Math.max(0, Math.ceil(middleField.y + middleField.h - frame.y)));
        assert.ok(middle.frame.y >= 0 && middle.frame.y + middle.frame.h <= h);
        assert.ok(middle.frame.h >= MIN_FULL_HEIGHT);
        assert.equal(middle.frame.w, frame.w);

        const field = { x: w / 2 - 100, y: h - 70, w: 200, h: 44 };
        const bottom = overlayPlan(frame, false, field, w, h, MIN_FULL_HEIGHT);
        assert.equal(bottom.frame, frame, 'bottom field keeps the keyboard at rest');
        assert.equal(bottom.lift, Math.ceil(field.y + field.h - frame.y));
        assert.ok(bottom.lift > 0);
        // After the minimal lift the field bottom touches the keyboard top;
        // the candidate bar below that top does not cover the field.
        assert.equal(field.y + field.h - bottom.lift, frame.y);
    }
});

test('touching edges or a 1-8px gap never moves the window or keyboard for margin', () => {
    for (const gap of [0, 1, 4, 8]) {
        const field = { x: 298, y: board.y - 49 - gap, w: 310, h: 49 };
        const planned = overlayPlan(board, true, field, W, H, MIN_SPLIT_HEIGHT);
        assert.equal(planned.frame, board, `gap ${gap}: keyboard stays at rest`);
        assert.equal(planned.lift, 0, `gap ${gap}: window is not lifted for margin`);
    }
    // Exact vertical and horizontal touching also count as non-overlap.
    assert.equal(overlap(board, true, { x: 298, y: board.y - 49, w: 310, h: 49 }), 0);
    const left = panels(board, true)[0];
    assert.equal(overlap(board, true, { x: left.x - 310, y: board.y + 10, w: 310, h: 49 }), 0);
});

test('a real 1px incursion lifts the window by exactly 1px without moving the board', () => {
    const bottomField = { x: 298, y: board.y - 48, w: 310, h: 49 };
    const fitted = overlayPlan(board, true, bottomField, W, H, MIN_SPLIT_HEIGHT);
    assert.equal(fitted.frame, board, 'keyboard never moves down into bottom slack');
    assert.equal(fitted.lift, 1, 'window lifts by the real 1px overlap');

    // A board without bottom slack lifts the window by the real intersection.
    const raised = { ...board, y: 260, h: 377 };
    for (const gap of [0, 1, 8]) {
        const touching = { x: 298, y: raised.y - 49 - gap, w: 310, h: 49 };
        const still = overlayPlan(raised, true, touching, W, H, MIN_SPLIT_HEIGHT);
        assert.equal(still.lift, 0, `raised gap ${gap}: no lift for margin`);
        assert.equal(still.frame, raised);
    }
    const incursion = { x: 298, y: raised.y - 48, w: 310, h: 49 };
    const lifted = overlayPlan(raised, true, incursion, W, H, MIN_SPLIT_HEIGHT);
    assert.equal(lifted.frame, raised);
    assert.equal(lifted.lift, 1);
    assert.equal(incursion.y + incursion.h - lifted.lift, raised.y);
    // The candidate/grip area sits inside the panel top; keeping the field
    // above the panel top keeps it clear of the candidate bar too.
    assert.ok(raised.y < raised.y + 84 - 32 - 6);
});

test('fixed and floating position profiles both use zero-reserve overlay avoidance', () => {
    for (const isFloating of [true, false]) {
        const frame = defaults(W, H, true, isFloating);
        const top = overlayPlan(frame, true, { x: 298, y: 30, w: 310, h: 49 }, W, H, MIN_SPLIT_HEIGHT);
        assert.equal(top.lift, 0, 'top field never moves for either position profile');
        assert.equal(top.frame, frame, 'top field never moves the keyboard');
        const bottom = overlayPlan(frame, true, { x: 298, y: 730, w: 310, h: 49 }, W, H, MIN_SPLIT_HEIGHT);
        assert.equal(bottom.frame, frame, 'bottom field keeps the position profile frame');
        assert.equal(bottom.lift, Math.ceil(779 - frame.y), 'lift uses only the real intersection');
    }
});

test('unknown or manually placed boards stay put; a field in the gap lifts without moving the panels', () => {
    assert.deepEqual(overlayPlan(board, true, null, W, H, MIN_SPLIT_HEIGHT), { frame: board, lift: 0 });
    const raised = { ...board, y: 200, h: 377 };
    const field = { x: 298, y: 500, w: 310, h: 49 };
    const manual = overlayPlan(raised, true, field, W, H, MIN_SPLIT_HEIGHT);
    assert.equal(manual.frame, raised, 'a user-moved keyboard is not snapped back');
    assert.equal(manual.lift, Math.ceil(field.y + field.h - raised.y));

    const gapField = { x: 564, y: 598, w: 171, h: 56 };
    const inGap = overlayPlan(board, true, gapField, W, H, MIN_SPLIT_HEIGHT);
    assert.equal(inGap.frame, board, 'the selected split gap is not touched');
    assert.equal(inGap.lift, Math.ceil(gapField.y + gapField.h - board.y));

    // An incursion into one panel lifts the window but leaves both panels and
    // the split gap exactly where the user placed them.
    const edgeField = { x: 512, y: 658, w: 292, h: 48 };
    const edge = overlayPlan(board, true, edgeField, W, H, MIN_SPLIT_HEIGHT);
    assert.equal(edge.frame, board);
    assert.equal(edge.lift, Math.ceil(edgeField.y + edgeField.h - board.y));
    assert.deepEqual(panels(edge.frame, true), panels(board, true));
});

test('an intersecting same-input popup joins minimal lift and is capped for field visibility', () => {
    const raised = { c: 640, y: 260, w: 373, h: 377, g: 218 };
    const field = { x: 298, y: 240, w: 310, h: 49 };
    const base = overlayPlan(raised, true, field, W, H, MIN_SPLIT_HEIGHT);
    assert.equal(base.lift, 29);
    assert.equal(base.frame, raised);

    // Actual popup rect below the input overlaps the keyboard panel.
    const popup = { x: 202, y: 300, w: 310, h: 100 };
    const withPopup = overlayPlan(raised, true, field, W, H, MIN_SPLIT_HEIGHT, popup, 0);
    assert.equal(withPopup.frame, raised);
    assert.equal(withPopup.lift, 140, 'lift uses the popup bottom minus keyboard top');
    assert.equal(popup.y + popup.h - withPopup.lift, raised.y);

    // A popup in the split gap overlaps the same envelope and lifts.
    assert.equal(overlayPlan(raised, true, field, W, H, MIN_SPLIT_HEIGHT, { x: 564, y: 300, w: 120, h: 100 }, 0).lift, 140);
    // A popup outside the keyboard or above it is ignored.
    assert.equal(overlayPlan(raised, true, field, W, H, MIN_SPLIT_HEIGHT, { x: 10, y: 300, w: 100, h: 100 }, 0).lift, 29);
    assert.equal(overlayPlan(raised, true, field, W, H, MIN_SPLIT_HEIGHT, { x: 202, y: 100, w: 310, h: 40 }, 0).lift, 29);

    // A popup can require a lift even when the field itself is above the keyboard.
    const highField = { x: 298, y: 100, w: 310, h: 49 };
    const lowPopup = { x: 202, y: 240, w: 310, h: 100 };
    assert.equal(overlayPlan(raised, true, highField, W, H, MIN_SPLIT_HEIGHT, lowPopup, 0).lift, 80);

    // An overlong list must not push the active field above the top edge.
    const longPopup = { x: 202, y: 300, w: 310, h: 500 };
    const capped = overlayPlan(raised, true, field, W, H, MIN_SPLIT_HEIGHT, longPopup, 0);
    assert.equal(capped.lift, 240, 'field top stays at the output top');
    assert.equal(field.y - capped.lift, 0);
    const insetCapped = overlayPlan(raised, true, field, W, H, MIN_SPLIT_HEIGHT, longPopup, 34);
    assert.equal(insetCapped.lift, 206);
    assert.equal(field.y - insetCapped.lift, 34);

    // Popup absent returns to the input-only lift.
    assert.equal(overlayPlan(raised, true, field, W, H, MIN_SPLIT_HEIGHT, null, 0).lift, 29);
});

test('a lift_y from the compositor shifts the visual rect but not planning coordinates', () => {
    const layout = { tile_pos_in_workspace_view: [4, 34], window_offset_in_tile: [0, 0], window_size: [634, 770], lift_y: 120 };
    const field = { x: 12, y: 688, w: 310, h: 49 };
    assert.deepEqual(naturalOutputRect(field, layout), { x: 16, y: 722, w: 310, h: 49 });
    assert.deepEqual(outputRect(field, layout), { x: 16, y: 602, w: 310, h: 49 });
    assert.deepEqual(outputRect(field, { ...layout, lift_y: 0 }), naturalOutputRect(field, layout));
    assert.deepEqual(outputRect(field, { ...layout, lift_y: -50 }), naturalOutputRect(field, layout));
    assert.equal(outputRect({ x: 300, y: 688, w: 930, h: 147 }, layout), null);
});

test('legacy dimensions seed both panels equally without changing the preferred bottom margin', () => {
    const migrated = initialFrame(board, W, H, true, 116, 115, 17);
    assert.equal(migrated.y + migrated.h, board.y + board.h);
    assert.equal(migrated.g, 218);
    assert.equal(migrated.c, W / 2);
    assert.equal(initialFrame(board, W, H, true, 0, 0, 0), board);
});

const {overlap, maxInset, clientRect, floatingAdjustment, restoreAdjustment} = loadQmlJs('placement.js',
    ['overlap', 'maxInset', 'clientRect', 'floatingAdjustment', 'restoreAdjustment']);

test('a bottom field does not relocate the whole board sideways', () => {
    const field = { x: 298, y: 650, w: 310, h: 49 };
    const planned = overlayPlan({ c: 640, y: 449, w: 356, h: 396, g: 294 }, true, field, W, H, MIN_SPLIT_HEIGHT);
    assert.equal(planned.frame.c, 640, 'board stays centred');
    assert.equal(planned.frame.y, 449);
    assert.equal(planned.lift, Math.ceil(field.y + field.h - 449));
});

test('a shallow overlap never shrinks the board or moves it below the field', () => {
    const frame = { c: 640, y: 464, w: 373, h: 377, g: 218 };
    const field = { x: 202, y: 433, w: 310, h: 49 };
    const planned = overlayPlan(frame, true, field, W, H, MIN_SPLIT_HEIGHT);
    assert.equal(planned.frame, frame);
    assert.equal(planned.lift, Math.ceil(field.y + field.h - frame.y));
});

test('overlap covers the full split envelope and respects existing dock reservation', () => {
    assert.equal(maxInset(board, H, 45), 359);
    assert.equal(overlap(board, true, {x: 502, y: 695, w: 276, h: 40}), 286);
    assert.equal(overlap(board, false, {x: 502, y: 695, w: 276, h: 40}), 286);
    assert.equal(overlap(board, true, {x: 202, y: 399, w: 310, h: 49}), 0);
    assert.equal(overlap(board, true, {x: 298, y: 730, w: 310, h: 49}), 330);
    assert.equal(maxInset(board, H, 418), 0);
});

function floating(y, h = 352) {
    return {id: 9, workspace_id: 4, is_floating: true,
        layout: {tile_pos_in_workspace_view: [48, y], window_offset_in_tile: [0, 0], window_size: [634, h]}};
}

test('unreported floating field clears the full split envelope without moving the top off screen', () => {
    const win = floating(420);
    const area = clientRect(win.layout);
    const move = floatingAdjustment(win, overlap(board, true, area), 34, false);
    assert.equal(area.y + area.h - move.delta, board.y);
    assert.equal(move.target, 352);
    assert.equal(overlap(board, true, clientRect(floating(34).layout)), 0);
    const gapArea = clientRect({...win.layout, tile_pos_in_workspace_view: [560, 420], window_size: [160, 352]});
    assert.equal(overlap(board, true, gapArea), Math.ceil(gapArea.y + gapArea.h - board.y));
    assert.equal(floatingAdjustment(win, overlap(board, true, gapArea), 34, false).delta, overlap(board, true, gapArea));
    assert.equal(overlap(board, true, clientRect({...win.layout, tile_pos_in_workspace_view: [1180, 420], window_size: [100, 352]})), 0);
    assert.equal(clientRect({...win.layout, tile_pos_in_workspace_view: null}), null);
});

test('only an unmeasurable tall float needs a temporary height, not a known field', () => {
    const win = floating(50, 720);
    const amount = overlap(board, true, clientRect(win.layout));
    const move = floatingAdjustment(win, amount, 34, false);
    assert.equal(move.delta, 16);
    assert.equal(move.target, board.y - 34);
    assert.equal(floatingAdjustment(win, amount, 34, true), null);
    assert.deepEqual(restoreAdjustment(move, floating(34, move.target)), {dy: 16, height: 720});
    assert.deepEqual(restoreAdjustment(move, floating(34, 350)), {dy: 16, height: 0});
    assert.deepEqual(restoreAdjustment(move, floating(80, move.target)), {dy: 0, height: 720});
});

test('restore only our own move on the same floating client', () => {
    const move = floatingAdjustment(floating(265), 100, 34, true);
    const win = floating(165);
    assert.deepEqual(restoreAdjustment(move, win), {dy: 100, height: 0});
    assert.deepEqual(restoreAdjustment(move, floating(130)), {dy: 0, height: 0});
    for (const other of [null, {...win, is_floating:false}, {...win, workspace_id:7}, {...win, id:11}])
        assert.equal(restoreAdjustment(move, other), null);
});


function target(id, session, fieldKey, want, extra = {}) {
    return { id, session, fieldKey, known: true, want, supported: true, ...extra };
}

function sendAll(planned, sent) {
    for (const request of planned.requests)
        sent.push(request);
    return planned.state;
}

test('lift is absolute, idempotent and switches bottom/top without accumulation', () => {
    const sent = [];
    let state = createLift();
    state = sendAll(planLift(state, target(9, "9:100", "298,730,310,49", 342)), sent);
    assert.deepEqual(sent, [{ id: 9, lift: 342 }]);
    // The pre-request layout event (0) is stale: stay pending.
    let seen = observeLift(state, { id: 9, lift: 0 });
    assert.equal(seen.state.pending, true);
    assert.equal(seen.external, false);
    state = seen.state;
    state = observeLift(state, { id: 9, lift: 342 }).state;
    assert.equal(state.pending, false);
    assert.equal(state.applied, 342);

    // Same field/want on repeated layout events sends nothing.
    const again = planLift(state, target(9, "9:100", "298,730,310,49", 342));
    assert.deepEqual(again.requests, []);
    state = again.state;

    // Field moves to the top: absolute 0 restores the natural layout.
    state = sendAll(planLift(state, target(9, "9:100", "298,56,310,49", 0)), sent);
    assert.deepEqual(sent.at(-1), { id: 9, lift: 0 });
    state = observeLift(state, { id: 9, lift: 0 }).state;

    // Bottom again: the same 342, never 684.
    state = sendAll(planLift(state, target(9, "9:100", "298,730,310,49", 342)), sent);
    assert.deepEqual(sent.at(-1), { id: 9, lift: 342 });
    assert.equal(state.lift, 342);
});

test('latency, clamping and clamping-free observations do not double-apply', () => {
    let state = createLift();
    const sent = [];
    state = sendAll(planLift(state, target(9, "9:100", "f", 342)), sent);
    state = observeLift(state, { id: 9, lift: 342 }).state;
    // A later re-lift request (new field) supersedes 342; the old echo is stale.
    state = sendAll(planLift(state, target(9, "9:100", "f2", 500)), sent);
    let seen = observeLift(state, { id: 9, lift: 342 });
    assert.equal(seen.state.pending, true);
    assert.equal(seen.external, false);
    state = seen.state;
    // Compositor clamps to 300: accept applied without ever resending 500.
    seen = observeLift(state, { id: 9, lift: 300 });
    state = seen.state;
    assert.equal(state.applied, 300);
    assert.equal(state.pending, false);
    assert.deepEqual(planLift(state, target(9, "9:100", "f2", 500)).requests, []);
    // Old-window observations are ignored.
    assert.equal(observeLift(state, { id: 10, lift: 0 }).external, false);
});

test('switching windows clears only our old id before lifting the new focused window', () => {
    const sent = [];
    let state = createLift();
    state = sendAll(planLift(state, target(9, "9:100", "a", 200)), sent);
    state = observeLift(state, { id: 9, lift: 200 }).state;
    state = sendAll(planLift(state, target(14, "14:101", "b", 80)), sent);
    assert.deepEqual(sent, [{ id: 9, lift: 200 }, { id: 9, lift: 0 }, { id: 14, lift: 80 }]);
    // Late layout from the old window cannot touch the new ownership.
    const late = observeLift(state, { id: 9, lift: 0 });
    assert.equal(late.external, false);
    assert.equal(late.state.id, 14);
    assert.equal(late.state.lift, 80);
});

test('hide, unknown coordinates, unavailable capability and external clears release safely', () => {
    const sent = [];
    let state = sendAll(planLift(createLift(), target(9, "9:100", "a", 200)), sent);
    state = observeLift(state, { id: 9, lift: 200 }).state;

    // Hidden/tracking off: clear our id exactly once.
    let planned = planLift(state, null);
    assert.deepEqual(planned.requests, [{ id: 9, lift: 0 }]);
    assert.equal(planned.state.id, -1);
    assert.deepEqual(planLift(planned.state, null).requests, []);

    // Unknown coordinates after a known field release the lift.
    planned = planLift(state, { id: 9, session: "9:100", fieldKey: "a", known: false, want: 0, supported: true });
    assert.deepEqual(planned.requests, [{ id: 9, lift: 0 }]);
    assert.equal(planned.state.lift, 0);

    // Old compositor without SetWindowLift: only release, never move.
    planned = planLift(state, target(9, "9:100", "a", 200, { supported: false }));
    assert.deepEqual(planned.requests, [{ id: 9, lift: 0 }]);
    assert.equal(planned.state.id, -1);
    assert.deepEqual(planLift(createLift(), target(9, "9:100", "a", 200, { supported: false })).requests, []);

    // User move / compositor auto-clear: drop ownership, suppress same field.
    const cleared = observeLift(state, { id: 9, lift: 0 });
    assert.equal(cleared.external, true);
    assert.equal(cleared.state.lift, 0);
    assert.equal(cleared.state.suppressed, true);
    assert.deepEqual(planLift(cleared.state, target(9, "9:100", "a", 200)).requests, []);
    // A genuinely different field in the same window may be avoided again.
    assert.deepEqual(planLift(cleared.state, target(9, "9:100", "b", 120)).requests, [{ id: 9, lift: 120 }]);
});

test('a lost layout echo settles without leaving a phantom lift', () => {
    const sent = [];
    let state = sendAll(planLift(createLift(), target(9, "9:100", "a", 300)), sent);
    state = settleLift(state);
    assert.equal(state.pending, false);
    assert.equal(state.lift, 0);
    assert.equal(state.suppressed, true);
    assert.deepEqual(planLift(state, target(9, "9:100", "a", 300)).requests, []);
    // Already-settled state is unchanged.
    assert.equal(settleLift(state), state);
});

test('releaseLift clears a live lift and is silent when nothing is owned', () => {
    const state = { ...createLift(), id: 9, session: "9:100", lift: 120, observed: 120 };
    assert.deepEqual(releaseLift(state).requests, [{ id: 9, lift: 0 }]);
    assert.deepEqual(releaseLift(createLift()).requests, []);
});
