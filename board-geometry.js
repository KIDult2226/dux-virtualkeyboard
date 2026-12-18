.pragma library

// Single geometry source for the adjust-mode board.
//
// One frame describes the whole group in logical screen coordinates:
//   c  centre of the group (between the two panels in split mode)
//   y  top of both panels (and of the single panel in full mode)
//   w  width of one panel, padding included
//   h  common height, toolbar and grip included
//   g  gap between the two split panels; always 0 in full mode
//
// Split panels are the mirror image of each other about c:
//   left  [c - g/2 - w, c - g/2]
//   right [c + g/2,     c + g/2 + w]
// Full is the single panel [c - w/2, c + w/2].
//
// Every function is pure. It never mutates its arguments and returns the
// original frame when an operation would not change it, otherwise a fresh
// plain object with keys {c, y, w, h, g}. Coordinates are logical pixels.

var MIN_SPLIT_WIDTH = 318;
var MIN_SPLIT_HEIGHT = 318;
var MIN_FULL_WIDTH = 680;
var MIN_FULL_HEIGHT = 324;

// Keep a slice of the screen free above the board for the application, even
// when the board is moved upwards.
var MAX_HEIGHT_FRACTION = 0.72;

// Defaults: bottom gap when docked / floating, taken from the tablet layout
// proportions (1280x853 split -> 356x396, gap 294; full -> 885x400).
var DOCK_BOTTOM_GAP = 8;
var FLOATING_BOTTOM_GAP = 12;
var SPLIT_WIDTH_FRACTION = 195 / 701;
var SPLIT_GAP_FRACTION = 161 / 701;
var SPLIT_HEIGHT_FRACTION = 0.464;
var FULL_WIDTH_FRACTION = 0.6914;
var FULL_HEIGHT_FRACTION = 0.469;

var RESIZE_HANDLES = ["n", "s", "w", "e", "nw", "sw", "ne", "se"];

function _number(value, fallback) {
    var number = Number(value);
    return isFinite(number) ? number : fallback;
}

function _dimension(value) {
    var number = Number(value);
    return isFinite(number) && number > 0 ? number : 0;
}

function _clamp(value, minimum, maximum) {
    if (maximum < minimum)
        maximum = minimum;
    return Math.min(maximum, Math.max(minimum, value));
}

// Remove floating point noise when decoding saved fractions, so pack/unpack
// round trips are exact at the same screen size.
function _roundPixels(value) {
    return Math.round(value * 1000000) / 1000000;
}

function _frame(c, y, w, h, g) {
    return {
        c: c,
        y: y,
        w: w,
        h: h,
        g: g
    };
}

function _same(a, b) {
    return !!a && !!b && a.c === b.c && a.y === b.y && a.w === b.w && a.h === b.h && a.g === b.g;
}

function _maxHeight(height) {
    return Math.max(0, Math.floor(height * MAX_HEIGHT_FRACTION));
}

function _minHeight(height, split) {
    var modeMin = split ? MIN_SPLIT_HEIGHT : MIN_FULL_HEIGHT;
    return Math.min(modeMin, _maxHeight(height));
}

function _minWidth(width, split) {
    if (!split)
        return Math.min(MIN_FULL_WIDTH, width);
    // When the screen cannot fit two minimum panels side by side, share the
    // width evenly with no gap instead of overflowing.
    return width >= 2 * MIN_SPLIT_WIDTH ? MIN_SPLIT_WIDTH : Math.floor(width / 2);
}

function _defaultValues(width, height, split, floating) {
    var bottom = floating ? FLOATING_BOTTOM_GAP : DOCK_BOTTOM_GAP;
    if (split) {
        var h = Math.round(height * SPLIT_HEIGHT_FRACTION);
        return _frame(width / 2,
                      height - h - bottom,
                      Math.round(width * SPLIT_WIDTH_FRACTION),
                      h,
                      Math.round(width * SPLIT_GAP_FRACTION));
    }
    var fullH = Math.round(height * FULL_HEIGHT_FRACTION);
    return _frame(width / 2,
                  height - fullH - bottom,
                  Math.round(width * FULL_WIDTH_FRACTION),
                  fullH,
                  0);
}

// Clamp a frame to the screen and mode limits. Margins and the gap give way
// before the panels are shrunk together; resizing never changes the centre.
function constrain(frame, width, height, split) {
    var W = _dimension(width);
    var H = _dimension(height);
    var modeSplit = !!split;
    var source = frame && typeof frame === "object" ? frame : {};
    var fallback = _defaultValues(W, H, modeSplit, false);
    var maxH = _maxHeight(H);
    var minH = _minHeight(H, modeSplit);
    var w, g, c, y, h;

    h = _number(source.h, fallback.h);
    y = _number(source.y, fallback.y);
    c = _number(source.c, fallback.c);

    if (modeSplit) {
        var minW = _minWidth(W, modeSplit);
        var maxW = Math.floor(W / 2);
        w = _clamp(_number(source.w, fallback.w), minW, maxW);
        g = Math.max(0, _number(source.g, fallback.g));
        // Shrink the gap / outer margins first, keeping the panel size.
        g = Math.min(g, Math.max(0, W - 2 * w));
        h = _clamp(h, minH, maxH);
        y = _clamp(y, 0, Math.max(0, H - h));
        var half = w + g / 2;
        c = _clamp(c, half, Math.max(half, W - half));
        var result = _frame(c, y, w, h, g);
        return _same(frame, result) ? frame : result;
    }

    w = _clamp(_number(source.w, fallback.w), _minWidth(W, modeSplit), W);
    h = _clamp(h, minH, maxH);
    y = _clamp(y, 0, Math.max(0, H - h));
    c = _clamp(c, w / 2, Math.max(w / 2, W - w / 2));
    var fullResult = _frame(c, y, w, h, 0);
    return _same(frame, fullResult) ? frame : fullResult;
}

// Recommended frame for the current orientation, layout and dock mode.
function defaults(width, height, split, floating) {
    var W = _dimension(width);
    var H = _dimension(height);
    var modeSplit = !!split;
    var raw = _defaultValues(W, H, modeSplit, !!floating);
    return constrain(raw, W, H, modeSplit);
}

// Normalise for persistence: every axis is stored relative to the screen
// extent it lives on. Packing is lossless (no rounding) so a round trip at
// the same size reproduces the exact confirmed frame.
function pack(frame, width, height) {
    var W = _dimension(width);
    var H = _dimension(height);
    var f = frame && typeof frame === "object" ? frame : {};
    var c = _number(f.c, 0);
    var y = _number(f.y, 0);
    var w = _number(f.w, 0);
    var h = _number(f.h, 0);
    var g = _number(f.g, 0);
    return {
        c: W > 0 ? c / W : 0,
        y: H > 0 ? y / H : 0,
        w: W > 0 ? w / W : 0,
        h: H > 0 ? h / H : 0,
        g: W > 0 ? g / W : 0
    };
}

// Decode normalised values and clamp them for the current screen. Invalid or
// incomplete saved data falls back to the mode default.
function unpack(saved, width, height, split) {
    var W = _dimension(width);
    var H = _dimension(height);
    var modeSplit = !!split;
    if (!saved || typeof saved !== "object")
        return defaults(W, H, modeSplit, false);

    var c = _number(saved.c, NaN);
    var y = _number(saved.y, NaN);
    var w = _number(saved.w, NaN);
    var h = _number(saved.h, NaN);
    var g = modeSplit ? _number(saved.g, NaN) : 0;
    if (!isFinite(c) || !isFinite(y) || !isFinite(w) || !isFinite(h) || (modeSplit && !isFinite(g)))
        return defaults(W, H, modeSplit, false);

    var frame = _frame(_roundPixels(c * W),
                       _roundPixels(y * H),
                       _roundPixels(w * W),
                       _roundPixels(h * H),
                       modeSplit ? _roundPixels(Math.max(0, g) * W) : 0);
    return constrain(frame, W, H, modeSplit);
}

function _finishDrag(base, next, W, H, split) {
    var checked = constrain(next, W, H, split);
    return _same(base, checked) ? base : checked;
}

// Apply one drag step from the frame captured at pointer-down. dx/dy are the
// total pointer travel from that press. Always starts over from `start`, so
// clamping and retracing can never accumulate drift.
//
// Resize rules:
//  - split: c stays fixed, both panels stay mirror images. Dragging an outer
//    edge resizes both panels away from/towards the screen; dragging an inner
//    edge keeps the outer edges fixed and trades width for gap (gap >= 0).
//  - full: the opposite edge stays fixed, so c moves by half the width delta.
//  - n/s: the opposite top/bottom edge stays fixed and h changes for both.
function drag(start, side, handle, dx, dy, width, height, split) {
    var W = _dimension(width);
    var H = _dimension(height);
    var modeSplit = !!split;
    var base = constrain(start, W, H, modeSplit);
    var dX = _number(dx, 0);
    var dY = _number(dy, 0);
    var hdl = handle || "group";
    var currentSide = modeSplit ? (side === "left" ? "left" : "right") : "full";

    if (hdl === "group") {
        var half = modeSplit ? base.w + base.g / 2 : base.w / 2;
        var groupC = _clamp(base.c + dX, half, Math.max(half, W - half));
        var groupY = _clamp(base.y + dY, 0, Math.max(0, H - base.h));
        return _finishDrag(base, _frame(groupC, groupY, base.w, base.h, base.g), W, H, modeSplit);
    }

    if (hdl === "move") {
        if (!modeSplit) {
            // A single panel has no gap to change, so the four-way control
            // translates it on both axes exactly like the group grip.
            var fullHalf = base.w / 2;
            var fullC = _clamp(base.c + dX, fullHalf, Math.max(fullHalf, W - fullHalf));
            var fullY = _clamp(base.y + dY, 0, Math.max(0, H - base.h));
            return _finishDrag(base, _frame(fullC, fullY, base.w, base.h, 0), W, H, false);
        }
        // Dragging the selected panel outwards moves both panels in opposite
        // directions by the same amount and changes the gap by twice the
        // pointer delta. The symmetry axis c stays put.
        var gapDelta = currentSide === "left" ? -2 * dX : 2 * dX;
        var maxGap = Math.max(0, 2 * (Math.min(base.c, W - base.c) - base.w));
        var gap = _clamp(base.g + gapDelta, 0, Math.max(base.g, maxGap));
        var moveY = _clamp(base.y + dY, 0, Math.max(0, H - base.h));
        return _finishDrag(base, _frame(base.c, moveY, base.w, base.h, gap), W, H, true);
    }

    if (RESIZE_HANDLES.indexOf(hdl) === -1)
        return base;

    var hasN = hdl.indexOf("n") !== -1;
    var hasS = hdl.indexOf("s") !== -1;
    var hasW = hdl.indexOf("w") !== -1;
    var hasE = hdl.indexOf("e") !== -1;

    var maxH = _maxHeight(H);
    var minH = _minHeight(H, modeSplit);
    var newY = base.y;
    var newH = base.h;

    if (hasN && !hasS) {
        // Top edge moves; bottom edge stays fixed.
        var bottom = base.y + base.h;
        var capTop = Math.max(minH, Math.min(maxH, bottom));
        newH = _clamp(base.h - dY, minH, capTop);
        newY = bottom - newH;
    } else if (hasS && !hasN) {
        // Bottom edge moves; top edge stays fixed.
        var capBottom = Math.max(minH, Math.min(maxH, H - base.y));
        newH = _clamp(base.h + dY, minH, capBottom);
        newY = base.y;
    }

    var newC = base.c;
    var newW = base.w;
    var newG = base.g;
    var minW = _minWidth(W, modeSplit);

    if (modeSplit) {
        if (hasE && !hasW) {
            if (currentSide === "left") {
                // Left panel's east edge is its inner edge: outer edges and c
                // stay fixed, width grows while the gap shrinks by the same
                // amount twice over.
                newW = _clamp(base.w + dX, minW, base.w + base.g / 2);
                newG = Math.max(0, base.g - 2 * (newW - base.w));
            } else {
                // Right panel's east edge is its outer edge: inner edges and
                // g stay fixed, both outer edges move symmetrically.
                var maxOuterE = Math.max(base.w, Math.min(base.c, W - base.c) - base.g / 2);
                newW = _clamp(base.w + dX, minW, maxOuterE);
                newG = base.g;
            }
        } else if (hasW && !hasE) {
            if (currentSide === "left") {
                // Left panel's west edge is its outer edge.
                var maxOuterW = Math.max(base.w, Math.min(base.c, W - base.c) - base.g / 2);
                newW = _clamp(base.w - dX, minW, maxOuterW);
                newG = base.g;
            } else {
                // Right panel's west edge is its inner edge.
                newW = _clamp(base.w - dX, minW, base.w + base.g / 2);
                newG = Math.max(0, base.g - 2 * (newW - base.w));
            }
        }
    } else {
        if (hasE && !hasW) {
            // East edge moves, west edge stays fixed.
            var leftEdge = base.c - base.w / 2;
            var maxByLeft = Math.max(minW, W - leftEdge);
            newW = _clamp(base.w + dX, minW, maxByLeft);
            newC = leftEdge + newW / 2;
        } else if (hasW && !hasE) {
            // West edge moves, east edge stays fixed.
            var rightEdge = base.c + base.w / 2;
            var maxByRight = Math.max(minW, rightEdge);
            newW = _clamp(base.w - dX, minW, maxByRight);
            newC = rightEdge - newW / 2;
        }
        newG = 0;
    }

    return _finishDrag(base, _frame(newC, newY, newW, newH, newG), W, H, modeSplit);
}

// Visual decomposition of a frame into panel rectangles. Used by the adjust
// overlay so drawing and hit testing share the same geometry as the drag
// rules instead of recomputing the mirror formula.
function panels(frame, split) {
    var f = frame && typeof frame === "object" ? frame : {};
    var c = _number(f.c, 0);
    var y = _number(f.y, 0);
    var w = _number(f.w, 0);
    var h = _number(f.h, 0);
    var g = Math.max(0, _number(f.g, 0));
    if (!split) {
        return [{
            side: "full",
            x: c - w / 2,
            y: y,
            w: w,
            h: h
        }];
    }
    return [{
        side: "left",
        x: c - g / 2 - w,
        y: y,
        w: w,
        h: h
    }, {
        side: "right",
        x: c + g / 2,
        y: y,
        w: w,
        h: h
    }];
}
