.pragma library

// Numeric and symbol pages, shared by both layout modes.
//
// The letters page is the only one that differs between full and split (see
// layout-us.js / layout-split.js). Once you leave it, both modes render these
// rows at full width -- a split thumb board with a numeric keypad is still a
// keypad -- so the numeric page is reachable and escapable from either mode.

var PAGES = ["letters", "numbers", "symbols"];

var PAGE_LABELS = {
    letters: "ABC",
    numbers: "?123",
    symbols: "#+="
};

var NEXT_PAGE = {
    letters: "numbers",
    numbers: "symbols",
    symbols: "letters"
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

function bottomRow(page) {
    var other = page === "symbols" ? "numbers" : "symbols";
    return [
        pageKey("letters"),
        pageKey(other),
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

// [] for the letters page: that one is owned by the layout mode.
function rowsFor(page) {
    var normalized = normalizePage(page);
    if (normalized === "numbers")
        return numericRows;
    if (normalized === "symbols")
        return symbolRows;
    return [];
}

// Same rows for both modes; the `mode` argument exists so callers never
// accidentally special-case numeric pages, and the test can assert the page
// is actually reachable from full and split alike.
function pageRows(page, mode) {
    var normalized = normalizePage(page);
    if (normalized === "letters")
        return [];
    if (mode !== "full" && mode !== "split")
        return [];
    return rowsFor(normalized);
}
