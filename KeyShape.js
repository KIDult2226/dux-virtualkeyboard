.pragma library

// Per-shape size multipliers and shift/caps label resolution, ported from
// end-4/dots-hyprland's OskKey.qml widthMultiplier/heightMultiplier tables
// and its `Ydotool.shiftMode` label-selection ternary.

var WIDTH_MULTIPLIER = {
    normal: 1,
    fn: 1,
    tab: 1.6,
    caps: 1.9,
    shift: 2.5,
    control: 1.3,
    space: 1,
    expand: 1
};

var HEIGHT_MULTIPLIER = {
    normal: 1,
    fn: 0.7,
    tab: 1,
    caps: 1,
    shift: 1,
    control: 1,
    space: 1,
    expand: 1
};

function widthMultiplier(shape) {
    return WIDTH_MULTIPLIER.hasOwnProperty(shape) ? WIDTH_MULTIPLIER[shape] : 1;
}

function heightMultiplier(shape) {
    return HEIGHT_MULTIPLIER.hasOwnProperty(shape) ? HEIGHT_MULTIPLIER[shape] : 1;
}

// shiftMode: 0 = plain, 1 = shift armed (held or one-shot), 2 = caps latched.
function labelFor(keyData, shiftMode) {
    if (!keyData)
        return "";
    if (shiftMode === 2)
        return keyData.labelCaps || keyData.labelShift || keyData.label;
    if (shiftMode === 1)
        return keyData.labelShift || keyData.label;
    return keyData.label;
}

// --- Long-press symbol table (US layout) ----------------------------------

// CP192 section 2: the 26 letter long-press first choices, matching the
// physical US number/symbol keycodes. Keys with extra slide choices carry an
// array; the first entry is what the corner legend shows and what a stationary
// long press selects. K/L slide to the square and curly brackets.
var LETTER_LONG_PRESS = {
    q: ["1"],
    w: ["2"],
    e: ["3"],
    r: ["4"],
    t: ["5"],
    y: ["6"],
    u: ["7"],
    i: ["8"],
    o: ["9"],
    p: ["0"],
    a: ["@"],
    s: ["#"],
    d: ["$"],
    f: ["_"],
    g: ["&"],
    h: ["-"],
    j: ["+"],
    k: ["(", "[", "{"],
    l: [")", "]", "}"],
    z: ["*"],
    x: ["\""],
    c: ["'"],
    v: [":"],
    b: [";"],
    n: ["!"],
    m: ["?"]
};

// US keycodes for the glyphs above and the punctuation keys. Every glyph is a
// real keymap keystroke (keycode + whether Shift is needed), never clipboard
// text or type-then-backspace.
var US_KEYCODES = {
    "1": [2, false], "2": [3, false], "3": [4, false], "4": [5, false], "5": [6, false],
    "6": [7, false], "7": [8, false], "8": [9, false], "9": [10, false], "0": [11, false],
    "!": [2, true], "@": [3, true], "#": [4, true], "$": [5, true], "%": [6, true],
    "^": [7, true], "&": [8, true], "*": [9, true], "(": [10, true], ")": [11, true],
    "-": [12, false], "_": [12, true], "=": [13, false], "+": [13, true],
    "[": [26, false], "{": [26, true], "]": [27, false], "}": [27, true],
    "\\": [43, false], "|": [43, true],
    ";": [39, false], ":": [39, true], "'": [40, false], "\"": [40, true],
    "`": [41, false], "~": [41, true],
    ",": [51, false], "<": [51, true], ".": [52, false], ">": [52, true],
    "/": [53, false], "?": [53, true]
};

var LETTER_KEYCODES = {
    q: 16, w: 17, e: 18, r: 19, t: 20, y: 21, u: 22, i: 23, o: 24, p: 25,
    a: 30, s: 31, d: 32, f: 33, g: 34, h: 35, j: 36, k: 37, l: 38,
    z: 44, x: 45, c: 46, v: 47, b: 48, n: 49, m: 50
};

function isLetterKey(keyData) {
    if (!keyData)
        return false;
    if (keyData.keytype === "text" || keyData.keytype === "page" || keyData.keytype === "caps")
        return false;
    return /^[a-zA-Z]$/.test(keyData.label || "");
}

function glyphKey(glyph) {
    if (!US_KEYCODES.hasOwnProperty(glyph))
        return null;
    const entry = US_KEYCODES[glyph];
    return { keycode: entry[0], shift: entry[1] };
}

// First long-press choice (the always-visible corner legend).
function longPressGlyph(keyData) {
    if (!keyData)
        return "";
    if (isLetterKey(keyData)) {
        const lower = keyData.label.toLowerCase();
        return LETTER_LONG_PRESS.hasOwnProperty(lower) ? LETTER_LONG_PRESS[lower][0] : "";
    }
    if (keyData.keytype === "normal" && !keyData.shift && typeof keyData.labelShift === "string" && keyData.labelShift.length > 0)
        return keyData.labelShift;
    return "";
}

function glyphOption(glyph) {
    const info = glyphKey(glyph);
    if (!info)
        return null;
    return {
        glyph: glyph,
        kind: "glyph",
        keycode: info.keycode,
        shift: info.shift,
        base: false
    };
}

// Ordered bubble choices. Index 0 is always the original key; index 1 is the
// primary long-press symbol; further entries are slide choices.
function longPressChoices(keyData) {
    if (!keyData)
        return [];
    if (isLetterKey(keyData)) {
        const lower = keyData.label.toLowerCase();
        const keycode = keyData.keycode || LETTER_KEYCODES[lower] || 0;
        const choices = [{
            glyph: keyData.label,
            kind: "letter",
            keycode: keycode,
            shift: false,
            base: true
        }];
        const symbols = LETTER_LONG_PRESS.hasOwnProperty(lower) ? LETTER_LONG_PRESS[lower] : [];
        for (let i = 0; i < symbols.length; ++i) {
            const option = glyphOption(symbols[i]);
            if (option)
                choices.push(option);
        }
        return choices;
    }
    if (keyData.keytype === "normal" && typeof keyData.labelShift === "string" && keyData.labelShift.length > 0) {
        const baseShift = keyData.shift === true;
        const choices = [{
            glyph: keyData.label,
            kind: "glyph",
            keycode: keyData.keycode || 0,
            shift: baseShift,
            base: true
        }];
        const shifted = glyphKey(keyData.labelShift);
        if (shifted && shifted.keycode === (keyData.keycode || 0) && shifted.shift !== baseShift) {
            choices.push({
                glyph: keyData.labelShift,
                kind: "glyph",
                keycode: keyData.keycode,
                shift: shifted.shift,
                base: false
            });
        } else {
            choices.push({
                glyph: keyData.labelShift,
                kind: "glyph",
                keycode: keyData.keycode || 0,
                shift: !baseShift,
                base: false
            });
        }
        return choices;
    }
    return [];
}

// Effective shift for keycap display/typing:
//  - letters: Caps locks uppercase; holding Shift reverses it while locked;
//    otherwise holding Shift or one-shot Shift uppercases.
//  - digits/symbols: Caps never shifts them; held/one-shot Shift does.
function effectiveShiftMode(keyData, shiftMode, shiftHeld) {
    const held = shiftHeld === true;
    if (!isLetterKey(keyData))
        return (held || shiftMode === 1) ? 1 : 0;
    if (shiftMode === 2)
        return held ? 0 : 2;
    return (held || shiftMode === 1) ? 1 : 0;
}

// --- Long-press bubble geometry --------------------------------------------

function pointInRect(x, y, rect) {
    return x >= rect.x && x <= rect.x + rect.width && y >= rect.y && y <= rect.y + rect.height;
}

// Geometry is in the KeyboardLayout panel's coordinate space. The bubble
// centers over the key, slides inward at either edge, prefers above, flips
// below when there is no room above, and shrinks its cells if the panel is
// narrower than the full option row.
function bubbleGeometry(keyX, keyY, keyW, keyH, panelW, panelH, count, options) {
    const opts = options || {};
    const gap = opts.gap !== undefined ? opts.gap : 6;
    const padding = opts.padding !== undefined ? opts.padding : 6;
    const cellGap = opts.cellGap !== undefined ? opts.cellGap : 6;
    const margin = opts.margin !== undefined ? opts.margin : 4;
    const minCell = opts.minCell !== undefined ? opts.minCell : 32;
    const width = Math.max(0, Number(panelW) || 0);
    const height = Math.max(0, Number(panelH) || 0);
    const n = Math.max(1, Math.floor(count) || 1);

    let cellHeight = Math.max(48, Math.round(keyH * 1.2));
    let cellWidth = Math.max(44, Math.round(Math.max(keyW, keyH) * 1.04));
    let bubbleWidth = n * cellWidth + (n - 1) * cellGap + padding * 2;
    const available = Math.max(0, width - margin * 2);
    if (available > 0 && bubbleWidth > available) {
        const inner = available - padding * 2 - (n - 1) * cellGap;
        cellWidth = Math.max(minCell, Math.floor(inner / n));
        bubbleWidth = n * cellWidth + (n - 1) * cellGap + padding * 2;
        if (bubbleWidth > available)
            bubbleWidth = available;
        if (bubbleWidth < padding * 2)
            bubbleWidth = Math.min(available, padding * 2);
    }
    const bubbleHeight = cellHeight + padding * 2;

    let x = Math.round(keyX + (keyW - bubbleWidth) / 2);
    const maxX = Math.max(margin, width - margin - bubbleWidth);
    x = Math.min(maxX, Math.max(margin, x));
    if (width <= 0)
        x = 0;

    let placement = "above";
    let y = Math.round(keyY - gap - bubbleHeight);
    if (y < margin) {
        placement = "below";
        y = Math.round(keyY + keyH + gap);
        if (y + bubbleHeight > height - margin) {
            const spaceAbove = keyY - gap - margin;
            const spaceBelow = height - margin - (keyY + keyH + gap);
            if (spaceAbove >= spaceBelow) {
                placement = "above";
                y = margin;
            } else {
                placement = "below";
                y = Math.max(margin, height - margin - bubbleHeight);
            }
        }
    }
    if (height > 0)
        y = Math.min(Math.max(margin, y), Math.max(margin, height - margin - bubbleHeight));
    else
        y = Math.max(0, y);

    return {
        x: x,
        y: y,
        width: bubbleWidth,
        height: bubbleHeight,
        placement: placement,
        cellWidth: cellWidth,
        cellHeight: cellHeight,
        padding: padding,
        gap: gap,
        cellGap: cellGap
    };
}

// Hit test in the same panel coordinate space: the valid corridor is the key
// rect, the bubble rect and the gap joining them. Inside the key picks the
// primary symbol (index 1); inside the bubble picks the option cell (0 is the
// original letter); padding/gap keeps the current choice (-1); outside cancels.
function bubbleHitTest(px, py, keyX, keyY, keyW, keyH, bubble, count) {
    const keyRect = { x: keyX, y: keyY, width: keyW, height: keyH };
    if (pointInRect(px, py, keyRect))
        return { inside: true, option: 1 };
    const bubbleRect = { x: bubble.x, y: bubble.y, width: bubble.width, height: bubble.height };
    if (pointInRect(px, py, bubbleRect)) {
        const top = bubble.y + bubble.padding;
        const cellHeight = bubble.height - bubble.padding * 2;
        const left = bubble.x + bubble.padding;
        for (let i = 0; i < count; ++i) {
            const cell = {
                x: left + i * (bubble.cellWidth + bubble.cellGap),
                y: top,
                width: bubble.cellWidth,
                height: cellHeight
            };
            if (pointInRect(px, py, cell))
                return { inside: true, option: i };
        }
        return { inside: true, option: -1 };
    }
    const minX = Math.min(keyX, bubble.x);
    const maxX = Math.max(keyX + keyW, bubble.x + bubble.width);
    let bridge = null;
    if (bubble.placement === "above") {
        const bottom = bubble.y + bubble.height;
        bridge = { x: minX, y: bottom, width: maxX - minX, height: keyY - bottom };
    } else {
        const top = keyY + keyH;
        bridge = { x: minX, y: top, width: maxX - minX, height: bubble.y - top };
    }
    if (bridge.height > 0 && pointInRect(px, py, bridge))
        return { inside: true, option: -1 };
    return { inside: false, option: -1 };
}
