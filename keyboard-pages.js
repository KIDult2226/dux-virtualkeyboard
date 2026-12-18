.pragma library

// Numeric, symbol, CJK punctuation, math and emoji pages, shared by both
// layout modes.
//
// The letters page is owned by layout-us.js / layout-split.js. Every other
// page is defined once here at full width; in split mode each row is divided
// between the left and right halves (the bottom row keeps a space half on both
// sides), so no key is lost and every page stays reachable in either mode.
//
// Two kinds of keys live here:
//   - {keytype: "normal"} sends a Linux keycode. `shift: true` presses Shift
//     around the keycode, for glyphs a US layout only produces with Shift
//     (！（）《》...), so an IME still sees a normal punctuation keystroke.
//   - {keytype: "text"} cannot be produced by the keymap at all (emoji, math
//     symbols). The backend commits it through the clipboard and a paste
//     keystroke, which is the only unicode path an OSK has without an IME
//     commit API.

var PAGES = ["letters", "numbers", "symbols", "cjk", "math", "emoji"];

var PAGE_LABELS = {
    letters: "ABC",
    numbers: "?123",
    symbols: "#+=",
    cjk: "，。",
    math: "∑",
    emoji: "😊"
};

var NEXT_PAGE = {
    letters: "numbers",
    numbers: "symbols",
    symbols: "cjk",
    cjk: "math",
    math: "emoji",
    emoji: "letters"
};

function isPage(page) {
    return PAGES.indexOf(page) !== -1;
}

function normalizePage(page) {
    return isPage(page) ? page : "letters";
}

function pageLabel(page) {
    return PAGE_LABELS[normalizePage(page)];
}

// Label to print on a page-switch key while sitting on `page`: the name of
// the page it opens, not the page you are on.
function switchLabel(page) {
    return PAGE_LABELS[nextPage(page)];
}

function nextPage(page) {
    return NEXT_PAGE[normalizePage(page)];
}

function key(label, keycode, extra) {
    var data = {
        keytype: "normal",
        label: label,
        shape: "normal",
        keycode: keycode
    };
    if (extra) {
        for (var name in extra) {
            if (extra.hasOwnProperty(name))
                data[name] = extra[name];
        }
    }
    return data;
}

function shiftedKey(label, shiftLabel, keycode) {
    return key(label, keycode, {
        labelShift: shiftLabel
    });
}

// A key that needs Shift held around its keycode without engaging the
// keyboard's sticky shift state.
function forcedShiftKey(label, keycode) {
    return key(label, keycode, {
        shift: true
    });
}

function textKey(label, text) {
    return {
        keytype: "text",
        label: label,
        text: text || label,
        shape: "normal"
    };
}

function pageKey(target) {
    return {
        keytype: "page",
        label: PAGE_LABELS[target],
        shape: "normal",
        page: target
    };
}

function spaceKey() {
    return {
        keytype: "normal",
        label: "",
        shape: "space",
        keycode: 57
    };
}

// One shared bottom row for every non-letters page: back to letters, one step
// to the next page (the cycle also reaches the remaining pages), then the
// punctuation/space/backspace/enter a thumb board needs.
function bottomRow(page) {
    return [
        pageKey("letters"),
        pageKey(nextPage(page)),
        shiftedKey(",", "<", 51),
        spaceKey(),
        shiftedKey(".", ">", 52),
        {keytype: "normal", label: "Backspace", shape: "expand", keycode: 14},
        {keytype: "normal", label: "Enter", shape: "expand", keycode: 28}
    ];
}

var numericRows = [
    [
        key("1", 2),
        key("2", 3),
        key("3", 4),
        key("4", 5),
        key("5", 6),
        key("6", 7),
        key("7", 8),
        key("8", 9),
        key("9", 10),
        key("0", 11)
    ],
    [
        shiftedKey("-", "_", 12),
        shiftedKey("=", "+", 13),
        shiftedKey("[", "{", 26),
        shiftedKey("]", "}", 27),
        shiftedKey(";", ":", 39),
        shiftedKey("'", "\"", 40),
        shiftedKey(",", "<", 51),
        shiftedKey(".", ">", 52),
        shiftedKey("/", "?", 53),
        shiftedKey("`", "~", 41)
    ],
    bottomRow("numbers")
];

var symbolRows = [
    [
        shiftedKey("1", "!", 2),
        shiftedKey("2", "@", 3),
        shiftedKey("3", "#", 4),
        shiftedKey("4", "$", 5),
        shiftedKey("5", "%", 6),
        shiftedKey("6", "^", 7),
        shiftedKey("7", "&", 8),
        shiftedKey("8", "*", 9),
        shiftedKey("9", "(", 10),
        shiftedKey("0", ")", 11)
    ],
    [
        shiftedKey("`", "~", 41),
        shiftedKey("[", "{", 26),
        shiftedKey("]", "}", 27),
        shiftedKey("\\", "|", 43),
        shiftedKey(";", ":", 39),
        shiftedKey("'", "\"", 40),
        shiftedKey(",", "<", 51),
        shiftedKey(".", ">", 52),
        shiftedKey("/", "?", 53),
        shiftedKey("=", "+", 13)
    ],
    bottomRow("symbols")
];

// Chinese punctuation: fcitx's punctuation conversion turns these US-layout
// keystrokes into the fullwidth forms while an IME is active, exactly like a
// physical keyboard would.
var cjkRows = [
    [
        key("，", 51),
        key("。", 52),
        key("？", 53),
        forcedShiftKey("！", 2),
        key("、", 43),
        key("；", 39),
        forcedShiftKey("：", 39),
        forcedShiftKey("“", 40),
        key("‘", 40)
    ],
    [
        forcedShiftKey("”", 40),
        key("’", 40),
        forcedShiftKey("（", 10),
        forcedShiftKey("）", 11),
        forcedShiftKey("《", 51),
        forcedShiftKey("》", 52),
        textKey("—", "—"),
        textKey("·", "·")
    ],
    bottomRow("cjk")
];

// Math: the first row is reachable from the US keymap, the second is unicode
// and goes through the text path.
var mathRows = [
    [
        forcedShiftKey("+", 13),
        key("-", 12),
        forcedShiftKey("=", 13),
        key("/", 53),
        forcedShiftKey("(", 9),
        forcedShiftKey(")", 10),
        forcedShiftKey("%", 5),
        forcedShiftKey("^", 6),
        textKey("×", "×"),
        textKey("÷", "÷")
    ],
    [
        textKey("±", "±"),
        textKey("≠", "≠"),
        textKey("≤", "≤"),
        textKey("≥", "≥"),
        textKey("∞", "∞"),
        textKey("√", "√"),
        textKey("π", "π"),
        textKey("∑", "∑"),
        textKey("∫", "∫"),
        textKey("≈", "≈"),
        textKey("°", "°"),
        textKey("µ", "µ")
    ],
    bottomRow("math")
];

var emojiRows = [
    ["😀", "😂", "😊", "😍", "🥰", "😎", "🤔", "😭"],
    ["👍", "👎", "👏", "🙏", "💪", "✌️", "👌", "🤝"],
    ["❤️", "🔥", "🎉", "✅", "❌", "⭐", "✨", "🎵"]
].map(function (row) {
    return row.map(function (glyph) {
        return textKey(glyph, glyph);
    });
}).concat([bottomRow("emoji")]);

function spaceHalf(side) {
    return {
        keytype: "normal",
        label: "",
        shape: "space",
        keycode: 57,
        spaceHalf: side
    };
}

// Left gets the first half of each row and right the second half; the bottom
// row keeps both page keys on the left and the editing keys on the right, with
// a real space half on each side so neither thumb loses Space.
function splitRowsFor(normalized, side) {
    var rows = fullRowsFor(normalized);
    if (!rows.length)
        return [];
    var result = [];
    for (var r = 0; r < rows.length; ++r) {
        var row = rows[r];
        if (r === rows.length - 1) {
            var bottom = bottomRow(normalized);
            result.push(side === "left"
                ? [bottom[0], bottom[1], bottom[2], spaceHalf("left")]
                : [spaceHalf("right"), bottom[4], bottom[5], bottom[6]]);
            continue;
        }
        var half = Math.ceil(row.length / 2);
        result.push(side === "left" ? row.slice(0, half) : row.slice(half));
    }
    return result;
}

function fullRowsFor(normalized) {
    if (normalized === "numbers")
        return numericRows;
    if (normalized === "symbols")
        return symbolRows;
    if (normalized === "cjk")
        return cjkRows;
    if (normalized === "math")
        return mathRows;
    if (normalized === "emoji")
        return emojiRows;
    return [];
}

// [] for the letters page: that one is owned by the layout mode. Passing
// "left"/"right" returns that half's rows; omitting side (or "full") returns
// the full-width page.
function rowsFor(page, side) {
    var normalized = normalizePage(page);
    if (normalized === "letters")
        return [];
    if (side === "left" || side === "right")
        return splitRowsFor(normalized, side);
    return fullRowsFor(normalized);
}

// `mode` and `side` are explicit so callers cannot accidentally special-case
// non-letter pages; split rows are always requested per side.
function pageRows(page, mode, side) {
    var normalized = normalizePage(page);
    if (normalized === "letters")
        return [];
    if (mode === "full")
        return fullRowsFor(normalized);
    if (mode !== "split")
        return [];
    if (side !== "left" && side !== "right")
        return [];
    return splitRowsFor(normalized, side);
}
