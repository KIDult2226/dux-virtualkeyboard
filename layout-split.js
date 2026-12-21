.pragma library

// Thumb-split letter layout for one side of the board.
//
// Each side is an independent grid: numbers on top, three letter rows, and a
// bottom row that stays inside that half. G and V are deliberately present on
// both sides with the same keycode so either thumb can reach them. Caps is an
// independent key above left Shift; it never sends evdev code 58.

var leftNumberRow = [
    digitKey("1", "!", 2),
    digitKey("2", "@", 3),
    digitKey("3", "#", 4),
    digitKey("4", "$", 5),
    digitKey("5", "%", 6)
];

var rightNumberRow = [
    digitKey("6", "^", 7),
    digitKey("7", "&", 8),
    digitKey("8", "*", 9),
    digitKey("9", "(", 10),
    digitKey("0", ")", 11)
];

function digitKey(label, symbol, keycode) {
    return {
        keytype: "normal",
        label: label,
        labelShift: symbol,
        shape: "normal",
        keycode: keycode
    };
}

var leftRows = [
    [
        {keytype: "normal", label: "q", labelShift: "Q", shape: "normal", keycode: 16},
        {keytype: "normal", label: "w", labelShift: "W", shape: "normal", keycode: 17},
        {keytype: "normal", label: "e", labelShift: "E", shape: "normal", keycode: 18},
        {keytype: "normal", label: "r", labelShift: "R", shape: "normal", keycode: 19},
        {keytype: "normal", label: "t", labelShift: "T", shape: "normal", keycode: 20}
    ],
    [
        {keytype: "caps", label: "Caps", shape: "normal"},
        {keytype: "normal", label: "a", labelShift: "A", shape: "normal", keycode: 30},
        {keytype: "normal", label: "s", labelShift: "S", shape: "normal", keycode: 31},
        {keytype: "normal", label: "d", labelShift: "D", shape: "normal", keycode: 32},
        {keytype: "normal", label: "f", labelShift: "F", shape: "normal", keycode: 33},
        {keytype: "normal", label: "g", labelShift: "G", shape: "normal", keycode: 34}
    ],
    [
        {keytype: "modkey", label: "Shift", labelShift: "Shift", shape: "shift", keycode: 42},
        {keytype: "normal", label: "z", labelShift: "Z", shape: "normal", keycode: 44},
        {keytype: "normal", label: "x", labelShift: "X", shape: "normal", keycode: 45},
        {keytype: "normal", label: "c", labelShift: "C", shape: "normal", keycode: 46},
        {keytype: "normal", label: "v", labelShift: "V", shape: "normal", keycode: 47}
    ]
];

var rightRows = [
    [
        {keytype: "normal", label: "y", labelShift: "Y", shape: "normal", keycode: 21},
        {keytype: "normal", label: "u", labelShift: "U", shape: "normal", keycode: 22},
        {keytype: "normal", label: "i", labelShift: "I", shape: "normal", keycode: 23},
        {keytype: "normal", label: "o", labelShift: "O", shape: "normal", keycode: 24},
        {keytype: "normal", label: "p", labelShift: "P", shape: "normal", keycode: 25}
    ],
    [
        {keytype: "normal", label: "g", labelShift: "G", shape: "normal", keycode: 34},
        {keytype: "normal", label: "h", labelShift: "H", shape: "normal", keycode: 35},
        {keytype: "normal", label: "j", labelShift: "J", shape: "normal", keycode: 36},
        {keytype: "normal", label: "k", labelShift: "K", shape: "normal", keycode: 37},
        {keytype: "normal", label: "l", labelShift: "L", shape: "normal", keycode: 38}
    ],
    [
        {keytype: "normal", label: "v", labelShift: "V", shape: "normal", keycode: 47},
        {keytype: "normal", label: "b", labelShift: "B", shape: "normal", keycode: 48},
        {keytype: "normal", label: "n", labelShift: "N", shape: "normal", keycode: 49},
        {keytype: "normal", label: "m", labelShift: "M", shape: "normal", keycode: 50},
        {keytype: "normal", label: "Backspace", shape: "expand", keycode: 14}
    ]
];

var leftBottomRow = [
    {keytype: "page", label: "?123", shape: "normal", page: "numbers"},
    {keytype: "normal", label: ",", labelShift: "<", shape: "normal", keycode: 51},
    {keytype: "normal", label: "", shape: "space", keycode: 57, spaceHalf: "left"}
];

var rightBottomRow = [
    {keytype: "normal", label: "", shape: "space", keycode: 57, spaceHalf: "right"},
    {keytype: "normal", label: ".", labelShift: ">", shape: "normal", keycode: 52},
    {keytype: "normal", label: "Enter", shape: "expand", keycode: 28}
];

// Rows rendered for one side: number row, three letter rows, bottom row.
function rowsFor(side) {
    if (side === "left")
        return [leftNumberRow].concat(leftRows, [leftBottomRow]);
    if (side === "right")
        return [rightNumberRow].concat(rightRows, [rightBottomRow]);
    return [];
}

function normalizeLayoutMode(value) {
    return value === "split" ? "split" : "full";
}
