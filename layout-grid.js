.pragma library

// Explicit key geometry for one KeyboardLayout panel.
//
// No QtQuick Layouts are involved: every key gets an exact x/y/width/height
// calculated from the panel's own width and height. Letter grids share one
// horizontal pitch across all rows (staggered by moving rows, never by
// resizing keys); function keys use wider cells in the same pitch grid.
//
// Split letter grids use a 6.1-unit grid per half:
//   left  rows: numbers/QWERT at 0.8; Caps+ASDFG at 0 with a 1.1 Caps cell;
//               Shift+ZXCV at 0 with a 1.6 Shift cell -> A is +0.3, Z is +0.5
//               further, and Caps starts directly above Shift.
//   right rows: numbers/YUIOP at 0.8; GHJKL at 0.5; VBNM+Backspace at 0 with
//               a 1.6 Backspace cell -> rows stagger inward by 0.3 then 0.5.
//   bottom rows fill the same 6.1 units and mirror each other.

var SPLIT_GRID_UNITS = 6.1;
var FULL_GRID_UNITS = 15;

function ones(count) {
    var result = [];
    for (var i = 0; i < count; ++i)
        result.push(1);
    return result;
}

var SPLIT_SPECS = {
    left: [
        {offset: 0.8, widths: [1, 1, 1, 1, 1]},
        {offset: 0.8, widths: [1, 1, 1, 1, 1]},
        {offset: 0, widths: [1.1, 1, 1, 1, 1, 1]},
        {offset: 0, widths: [1.6, 1, 1, 1, 1]},
        {offset: 0, widths: [1.6, 1, 3.5]}
    ],
    right: [
        {offset: 0.8, widths: [1, 1, 1, 1, 1]},
        {offset: 0.8, widths: [1, 1, 1, 1, 1]},
        {offset: 0.5, widths: [1, 1, 1, 1, 1]},
        {offset: 0, widths: [1, 1, 1, 1, 1.6]},
        {offset: 0, widths: [3.5, 1, 1.6]}
    ]
};

var FULL_SPECS = [
    {weight: 0.72, offset: 0, widths: ones(15)},
    {weight: 1, offset: 0, widths: ones(13).concat([2])},
    {weight: 1, offset: 0, widths: [1.5].concat(ones(12), [1.5])},
    {weight: 1, offset: 0, widths: [1.75].concat(ones(11), [2.25])},
    {weight: 1, offset: 0, widths: [2.25].concat(ones(10), [2.75])},
    {weight: 1, offset: 0, widths: [1.6, 1.6, 7.0, 1.6, 1.6, 1.6]}
];

function gapFor(width, height) {
    var smallest = Math.min(Number(width), Number(height));
    if (!isFinite(smallest) || smallest <= 0)
        return 0;
    return Math.max(1, Math.min(6, Math.round(smallest * 0.022)));
}

function fullRowSpec(index, row) {
    var spec = FULL_SPECS[index];
    if (spec && spec.widths.length === row.length)
        return spec;
    return {
        weight: index === 0 ? 0.72 : 1,
        offset: 0,
        widths: ones(Math.max(1, row.length))
    };
}

function splitRowSpec(side, index, row) {
    var table = SPLIT_SPECS[side] || SPLIT_SPECS.left;
    var spec = table[index];
    if (spec && spec.widths.length === row.length)
        return {weight: 1, offset: spec.offset, widths: spec.widths};
    return {weight: 1, offset: 0, widths: ones(Math.max(1, row.length))};
}

function pageRowSpec(row) {
    var widths = [];
    for (var i = 0; i < row.length; ++i)
        widths.push(row[i] && row[i].shape === "space" ? 2.2 : 1);
    return {weight: 1, offset: 0, widths: widths};
}

// rows: array of key descriptor arrays (already chosen for the page/side)
// kind: "full" | "split" | "pages"
// side: "left" | "right" | "full"
// Returns {width, height, gap, rows, keys}; keys is a flat list of
// {keyData, x, y, width, height, row, column}.
function compute(rows, kind, side, width, height) {
    var w = Number(width);
    var h = Number(height);
    if (!isFinite(w) || w < 0)
        w = 0;
    if (!isFinite(h) || h < 0)
        h = 0;
    if (!rows || !rows.length || w <= 0 || h <= 0)
        return {width: w, height: h, gap: 0, rows: [], keys: []};

    var gap = gapFor(w, h);
    var kindName = kind === "full" || kind === "split" ? kind : "pages";
    var sideName = side === "left" || side === "right" ? side : "full";
    var specs = [];
    var weightTotal = 0;
    for (var r = 0; r < rows.length; ++r) {
        var sourceRow = rows[r] || [];
        var spec;
        if (kindName === "full")
            spec = fullRowSpec(r, sourceRow);
        else if (kindName === "split")
            spec = splitRowSpec(sideName, r, sourceRow);
        else
            spec = pageRowSpec(sourceRow);
        specs.push(spec);
        weightTotal += spec.weight;
    }
    if (weightTotal <= 0)
        weightTotal = rows.length;
    var vPitch = h / weightTotal;
    var outRows = [];
    var keys = [];
    var yCursor = 0;

    for (var i = 0; i < rows.length; ++i) {
        var rowSpec = specs[i];
        var rowKeysSource = rows[i] || [];
        var rowHeight = rowSpec.weight * vPitch;
        var boxHeight = Math.max(1, rowHeight - gap);
        var totalUnits = 0;
        for (var u = 0; u < rowSpec.widths.length; ++u)
            totalUnits += rowSpec.widths[u];
        if (totalUnits <= 0)
            totalUnits = Math.max(1, rowKeysSource.length);

        var gridUnits = kindName === "pages" ? totalUnits : (kindName === "full" ? FULL_GRID_UNITS : SPLIT_GRID_UNITS);
        var pitch = w / gridUnits;
        var cursorUnits = 0;
        var rowKeys = [];
        for (var c = 0; c < rowKeysSource.length; ++c) {
            var widthUnits = c < rowSpec.widths.length ? rowSpec.widths[c] : 1;
            var baseUnits = kindName === "pages" ? 0 : rowSpec.offset;
            var keyX = (baseUnits + cursorUnits) * pitch;
            var keyW = Math.max(1, widthUnits * pitch - gap);
            var entry = {
                keyData: rowKeysSource[c],
                x: keyX,
                y: yCursor,
                width: keyW,
                height: boxHeight,
                row: i,
                column: c
            };
            keys.push(entry);
            rowKeys.push(entry);
            cursorUnits += widthUnits;
        }
        outRows.push({y: yCursor, height: rowHeight, keys: rowKeys});
        yCursor += rowHeight;
    }

    return {width: w, height: h, gap: gap, rows: outRows, keys: keys};
}
