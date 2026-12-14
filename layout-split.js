.pragma library

// Gboard-style tablet split (thumb) layout.
//
// Two five-column thumb clusters with a configurable gap between them. The
// middle columns are deliberately duplicated -- "g" sits in both the left
// `asdfg` row and the right `ghjkl` row, "v" in both `zxcv` and `vbnm` -- so
// whichever thumb is on that side can reach them without crossing the gap.
// That duplication is the reference layout's default, not a typo; the tests
// pin it so a future "cleanup" cannot quietly remove it.

var leftRows = [
    [
        {keytype: "normal", label: "q", labelShift: "Q", shape: "normal", keycode: 16},
        {keytype: "normal", label: "w", labelShift: "W", shape: "normal", keycode: 17},
        {keytype: "normal", label: "e", labelShift: "E", shape: "normal", keycode: 18},
        {keytype: "normal", label: "r", labelShift: "R", shape: "normal", keycode: 19},
        {keytype: "normal", label: "t", labelShift: "T", shape: "normal", keycode: 20}
    ],
    [
        {keytype: "normal", label: "a", labelShift: "A", shape: "normal", keycode: 30},
        {keytype: "normal", label: "s", labelShift: "S", shape: "normal", keycode: 31},
        {keytype: "normal", label: "d", labelShift: "D", shape: "normal", keycode: 32},
        {keytype: "normal", label: "f", labelShift: "F", shape: "normal", keycode: 33},
        {keytype: "normal", label: "g", labelShift: "G", shape: "normal", keycode: 34}
    ],
    [
        {keytype: "modkey", label: "Shift", labelShift: "Shift", labelCaps: "Caps", shape: "shift", keycode: 42},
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

// Gboard's tablet split has a number row on both thumb clusters: 1-5 on the
// left, 6-0 on the right, each with its symbol in the corner (long press or
// Shift types it). The digits use the evdev number keycodes.
function digitKey(label, symbol, keycode) {
    return {
        keytype: "normal",
        label: label,
        labelShift: symbol,
        shape: "normal",
        keycode: keycode
    };
}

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

// The rows actually rendered by each cluster, numbers first.
var leftClusterRows = [leftNumberRow].concat(leftRows);
var rightClusterRows = [rightNumberRow].concat(rightRows);

// One full-width row under both clusters: page switch, comma, the two
// symmetric space halves, period, enter/search.
var bottomRow = [
    {keytype: "page", label: "?123", shape: "normal", page: "numbers"},
    {keytype: "normal", label: ",", labelShift: "<", shape: "normal", keycode: 51},
    {keytype: "normal", label: "", shape: "space", keycode: 57, spaceHalf: "left"},
    {keytype: "normal", label: "", shape: "space", keycode: 57, spaceHalf: "right"},
    {keytype: "normal", label: ".", labelShift: ">", shape: "normal", keycode: 52},
    {keytype: "normal", label: "Enter", shape: "expand", keycode: 28}
];

var GAP_MIN_PERCENT = 2;
var GAP_MAX_PERCENT = 20;
var GAP_DEFAULT_PERCENT = 8;

// The gap can move off-centre (left cluster grows, right shrinks) without ever
// taking more than 60% of the board from one thumb.
var OFFSET_MIN_PERCENT = -15;
var OFFSET_MAX_PERCENT = 15;
var OFFSET_DEFAULT_PERCENT = 0;

function clampGapPercent(percent) {
    var value = Number(percent);
    if (!isFinite(value))
        return GAP_DEFAULT_PERCENT;
    return Math.min(GAP_MAX_PERCENT, Math.max(GAP_MIN_PERCENT, value));
}

function gapFraction(percent) {
    return clampGapPercent(percent) / 100;
}

function gapWidth(totalWidth, percent) {
    var width = Number(totalWidth);
    if (!isFinite(width) || width <= 0)
        return 0;
    return Math.round(width * gapFraction(percent));
}

function clampOffsetPercent(percent) {
    var value = Number(percent);
    if (!isFinite(value))
        return OFFSET_DEFAULT_PERCENT;
    return Math.min(OFFSET_MAX_PERCENT, Math.max(OFFSET_MIN_PERCENT, value));
}

// Left/right cluster widths and gap width for a board of `totalWidth`.
// The two clusters always add up to totalWidth - gap, so a translated gap
// cannot open a hole or overlap at the edges.
function geometry(totalWidth, gapPercent, offsetPercent) {
    var width = Number(totalWidth);
    if (!isFinite(width) || width <= 0)
        return {gap: 0, left: 0, right: 0};
    var gap = gapWidth(width, gapPercent);
    var half = (width - gap) / 2;
    var shift = width * clampOffsetPercent(offsetPercent) / 100;
    return {
        gap: gap,
        left: Math.max(0, Math.round(half + shift)),
        right: Math.max(0, Math.round(half - shift))
    };
}

function clusterWidth(totalWidth, percent) {
    return geometry(totalWidth, percent, OFFSET_DEFAULT_PERCENT).left;
}

function normalizeLayoutMode(value) {
    return value === "split" ? "split" : "full";
}

function rowsFor(cluster) {
    return cluster === "right" ? rightClusterRows : leftClusterRows;
}
