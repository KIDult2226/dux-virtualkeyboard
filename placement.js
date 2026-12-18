.pragma library

// Settings saved before there were per-layout frames used 45px keys and
// a percentage gap. The old unequal-width offset is not a position.
function initialFrame(defaults, width, height, split, keyWidth, keyHeight, gap) {
    if (!keyWidth && !keyHeight && !(split && gap))
        return defaults;
    const w = keyWidth ? Math.round((split ? 6.1 : 15) * (45 * keyWidth / 100 + 6) + 18) : defaults.w;
    const h = keyHeight ? Math.round((split ? 5 : 5.72) * (45 * keyHeight / 100 + 6) + 88) : defaults.h;
    const bottom = height - defaults.y - defaults.h;
    return { c: defaults.c, y: height - h - bottom, w: w, h: h,
             g: split && gap ? Math.round(width * gap / 100) : defaults.g };
}

// Niri reports logical coordinates relative to the output, including the
// decoration offset inside the tile. AT-SPI WINDOW bounds are client-local.
function liftOf(layout) {
    const value = Number(layout && layout.lift_y);
    return isFinite(value) && value > 0 ? value : 0;
}

function outputRect(field, layout, includeLift) {
    if (!field || !layout || !(field.w >= 0 && field.h > 0))
        return null;
    const pos = layout.tile_pos_in_workspace_view;
    const origin = layout.window_offset_in_tile;
    const size = layout.window_size;
    if (!pos || !origin || !size || field.y < 0 || field.x < 0 ||
            field.x + field.w > size[0] + 1 || field.y + field.h > size[1] + 1)
        return null;
    const lift = includeLift === false ? 0 : liftOf(layout);
    return { x: pos[0] + origin[0] + field.x, y: pos[1] + origin[1] - lift + field.y,
             w: field.w, h: field.h };
}

// Planning always uses the window's natural layout position. Niri reports the
// temporary visual lift separately as layout.lift_y, so subtracting it here
// would make the keyboard chase its own displacement.
function naturalOutputRect(field, layout) {
    return outputRect(field, layout, false);
}

// Account for the transparent gap when determining how far to pan.
function overlap(frame, split, field) {
    if (!field)
        return 0;
    const half = split ? frame.w + frame.g / 2 : frame.w / 2;
    if (field.y >= frame.y + frame.h || field.y + field.h <= frame.y ||
            field.x + field.w <= frame.c - half || field.x >= frame.c + half ||
            (split && field.x >= frame.c - frame.g / 2 && field.x + field.w <= frame.c + frame.g / 2))
        return 0;
    // Only a real intersection may move the window: touching edges or a
    // small gap below the panel must not add an artificial margin.
    return Math.ceil(field.y + field.h - frame.y);
}

function maxInset(frame, outputHeight, reserved) {
    return Math.max(0, Math.min(Math.ceil(outputHeight - frame.y - reserved), Math.floor(outputHeight * 0.65)));
}

// Browsers do not always publish a usable AT-SPI rectangle. Keep the
// editable client visible without including its shadow or guessing a caret.
function clientRect(layout) {
    const size = layout?.window_size;
    return size ? outputRect({ x: 0, y: 0, w: size[0], h: size[1] }, layout) : null;
}

function floatingAdjustment(win, covered, top, fieldKnown) {
    const start = win.layout.tile_pos_in_workspace_view[1];
    const room = Math.max(0, Math.floor(start - top));
    const delta = Math.min(room, covered);
    const height = win.layout.window_size[1];
    const target = height - (covered - delta);
    // With a known caret, prefer moving the keyboard to resizing the
    // editor. A resize can reflow the text and invalidate that caret.
    if (target <= 0 || (fieldKnown && target < height))
        return null;
    return { id: win.id, workspace: win.workspace_id, start, delta, height, target };
}

function restoreAdjustment(move, win) {
    if (!win?.is_floating || win.id !== move.id || win.workspace_id !== move.workspace)
        return null;
    const y = win.layout.tile_pos_in_workspace_view?.[1];
    const h = win.layout.window_size[1];
    // The user may have dragged or resized the window in the meantime.
    // Restore only the axes we still own. A configure can still be in flight.
    return {
        dy: move.delta && Math.abs(y - (move.start - move.delta)) <= 1 ? move.start - y : 0,
        height: move.target !== move.height && (h === move.target || h === move.height) ? move.height : 0
    };
}

// A board resting at the bottom may move down into the unused space below
// the field, or widen the split gap around it. It never jumps above the field:
// when the field is too low, the application window is lifted instead.
// Never save these temporary changes as a profile.
function avoidField(frame, split, field, width, height, minimumHeight, allowSide) {
    if (!field)
        return frame;
    const top = Math.floor(field.y);
    const bottom = Math.ceil(field.y + field.h);
    const left = Math.floor(field.x);
    const right = Math.ceil(field.x + field.w);
    const half = split ? frame.w + frame.g / 2 : frame.w / 2;
    if (top >= frame.y + frame.h || bottom <= frame.y ||
            left >= frame.c + half || right <= frame.c - half ||
            (split && left >= frame.c - frame.g / 2 && right <= frame.c + frame.g / 2))
        return frame;

    let best = frame;
    let distance = Infinity;
    // Cost is the largest displacement of any panel edge. Unnecessary
    // changes in key size get a penalty, especially mid-composition.
    function consider(c, y, h, g) {
        const cost = Math.abs(c - frame.c) + Math.abs(g - frame.g) / 2 +
                     Math.max(Math.abs(y - frame.y), Math.abs(y + h - frame.y - frame.h)) + frame.h - h;
        if (cost < distance) {
            best = { c: c, y: y, w: frame.w, h: h, g: g };
            distance = cost;
        }
    }
    const below = Math.min(frame.h, height - bottom);
    if (below >= minimumHeight)
        consider(frame.c, bottom, below, frame.g);
    if (split && left >= frame.w && right <= width - frame.w) {
        const innerLeft = Math.min(frame.c - frame.g / 2, left);
        const innerRight = Math.max(frame.c + frame.g / 2, right);
        consider((innerLeft + innerRight) / 2, frame.y, frame.h, innerRight - innerLeft);
    }
    if (allowSide !== false && left >= 2 * half)
        consider(left - half, frame.y, frame.h, frame.g);
    if (allowSide !== false && right + 2 * half <= width)
        consider(right + half, frame.y, frame.h, frame.g);
    return best;
}


// Default overlay behaviour: a known field first lets a bottom-resting board
// use the remaining bottom space (and split gap). Only a residual overlap is
// answered by lifting the current application window by that minimal amount.
// A manually placed board is left where the user put it.
var OVERLAY_BOTTOM_SLACK = 24;

function overlayPlan(preferred, split, field, width, height, minimumHeight, popup, topEdge, fieldCap) {
    if (!preferred || !field)
        return { frame: preferred, lift: 0 };
    const bottom = preferred.y + preferred.h >= height - OVERLAY_BOTTOM_SLACK;
    // Overlay avoidance only uses vertical bottom slack and the split gap; it
    // never relocates the whole board sideways or above the field.
    const frame = bottom ? avoidField(preferred, split, field, width, height, minimumHeight, false) : preferred;
    const fieldLift = overlap(frame, split, field);
    let lift = fieldLift;
    if (popup) {
        // A same-input popup only matters when it really intersects the
        // keyboard panels. Use its actual rect (never a guessed height) and
        // never add a fixed margin. If an overlong list would push the active
        // field above the top edge, cap at keeping the whole field visible.
        // When niri cursor geometry is only a caret, fieldCap carries the
        // helper's full input-control rect for this visibility priority.
        const popupLift = overlap(frame, split, popup);
        if (popupLift > 0) {
            const top = Math.max(0, Number(topEdge) || 0);
            const fullField = fieldCap && isFinite(Number(fieldCap.y)) ? fieldCap : field;
            const fieldVisibleCap = Math.max(fieldLift, fullField.y - top);
            lift = Math.min(Math.max(fieldLift, popupLift), fieldVisibleCap);
        }
    }
    return { frame: frame, lift: lift };
}

// One absolute visual lift owned by the keyboard for the focused window.
// `lift` is the last requested (desired) absolute offset; `observed` is the
// compositor's applied layout.lift_y. Nothing here ever accumulates deltas.
function createLift() {
    return {
        id: -1,
        session: "",
        fieldKey: "",
        lift: 0,
        observed: 0,
        applied: 0,
        pending: false,
        from: 0,
        suppressed: false
    };
}

function releaseLift(state) {
    const requests = [];
    if (state && state.id > 0 && state.lift > 0)
        requests.push({ id: state.id, lift: 0 });
    return { state: createLift(), requests: requests };
}

// target: null to release, or
// { id, session, fieldKey, known, want, supported }.
// Returns the next state and the ordered absolute requests to send.
function planLift(state, target) {
    let next = state || createLift();
    const requests = [];
    if (!target || !target.supported || !(target.id > 0))
        return releaseLift(next);

    if (next.id !== target.id || next.session !== target.session) {
        if (next.id > 0 && next.lift > 0)
            requests.push({ id: next.id, lift: 0 });
        next = {
            id: target.id,
            session: target.session,
            fieldKey: target.known ? target.fieldKey : "",
            lift: 0,
            observed: 0,
            applied: 0,
            pending: false,
            from: 0,
            suppressed: false
        };
    } else if (target.known && target.fieldKey !== next.fieldKey) {
        // A different field inside the same window is a new user intent.
        next = Object.assign({}, next, { fieldKey: target.fieldKey, suppressed: false });
    }

    if (!target.known) {
        if (next.lift > 0) {
            requests.push({ id: next.id, lift: 0 });
            next = Object.assign({}, next, {
                lift: 0, pending: true, from: next.observed
            });
        }
        return { state: next, requests: requests };
    }

    if (next.suppressed)
        return { state: next, requests: requests };

    const want = Math.max(0, Math.round(Number(target.want) || 0));
    if (want !== next.lift) {
        requests.push({ id: next.id, lift: want });
        next = Object.assign({}, next, {
            lift: want, pending: true, from: next.observed
        });
    }
    return { state: next, requests: requests };
}

// Apply a layout.lift_y observation for our owned window. A nonzero lift that
// the compositor clears on its own (focus/workspace/layout/user move/rotate)
// drops our ownership and suppresses an immediate re-lift for the same field.
function observeLift(state, observation) {
    if (!state || state.id <= 0 || !observation || observation.id !== state.id)
        return { state: state, external: false };
    const observed = Math.max(0, Number(observation.lift) || 0);
    if (state.pending) {
        if (Math.abs(observed - state.lift) < 0.5) {
            return { state: Object.assign({}, state, {
                observed: observed, applied: observed, pending: false
            }), external: false };
        }
        if (Math.abs(observed - state.from) < 0.5 && Math.abs(state.from - state.lift) >= 0.5)
            return { state: state, external: false };
        if (observed > 0 && state.lift > 0) {
            // Compositor clamped the request; accept the applied value.
            return { state: Object.assign({}, state, {
                observed: observed, applied: observed, pending: false
            }), external: false };
        }
        if (state.lift > 0 && observed === 0) {
            // Requested lift was cleared/rejected right away; never fight it.
            return { state: Object.assign({}, state, {
                observed: 0, applied: 0, lift: 0, pending: false, suppressed: true
            }), external: true };
        }
        return { state: Object.assign({}, state, {
            observed: observed, applied: observed, pending: false
        }), external: false };
    }
    if (observed === state.observed)
        return { state: state, external: false };
    if (state.lift > 0 && observed === 0) {
        return { state: Object.assign({}, state, {
            observed: 0, applied: 0, lift: 0, suppressed: true
        }), external: true };
    }
    return { state: Object.assign({}, state, {
        observed: observed, applied: observed
    }), external: false };
}

// A missing or lost layout update must not leave a phantom lift.
function settleLift(state) {
    if (!state || !state.pending)
        return state;
    if (state.lift > 0 && state.observed === 0)
        return Object.assign({}, state, {
            lift: 0, applied: 0, pending: false, suppressed: true
        });
    return Object.assign({}, state, { applied: state.observed, pending: false });
}
