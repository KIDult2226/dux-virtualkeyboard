import QtQuick
import QtTest
import "../layout-us.js" as LayoutUs

TestCase {
    name: "LayoutUs"

    function findByLabel(row, label) {
        for (var i = 0; i < row.length; i++)
            if (row[i].label === label)
                return row[i];
        return null;
    }

    function labels(row) {
        var result = [];
        for (var i = 0; i < row.length; i++)
            result.push(row[i].label);
        return result;
    }

    function test_has_six_rows() {
        compare(LayoutUs.rows.length, 6);
        compare(LayoutUs.rows.map(function (row) { return row.length; }), [15, 14, 14, 13, 12, 6]);
    }

    function test_function_row_starts_with_esc() {
        compare(LayoutUs.rows[0][0].label, "Esc");
        compare(LayoutUs.rows[0][0].shape, "fn");
        compare(LayoutUs.rows[0].length, 15);
        compare(LayoutUs.rows[0][14].label, "Del");
    }

    function test_caps_is_independent_and_above_shift() {
        var row = LayoutUs.rows[3];
        var caps = row[0];
        compare(caps.keytype, "caps");
        compare(caps.label, "Caps");
        compare(caps.shape, "normal");
        compare(caps.keycode, undefined);
        compare(caps.labelShift, undefined);
        // Left Shift is the first key of the row directly below.
        compare(LayoutUs.rows[4][0].label, "Shift");
        compare(LayoutUs.rows[4][0].keycode, 42);
        compare(LayoutUs.rows[4][0].labelCaps, undefined);
    }

    function test_letter_a_keycode_and_shift_label() {
        var a = findByLabel(LayoutUs.rows[3], "a");
        compare(a.keycode, 30);
        compare(a.labelShift, "A");
        compare(a.shape, "normal");
        // a follows Caps, but every letter is still present.
        compare(LayoutUs.rows[3][1].label, "a");
    }

    function test_space_key_shape_and_keycode() {
        var space = findByLabel(LayoutUs.rows[5], "Space");
        compare(space.keycode, 57);
        compare(space.shape, "space");
    }

    function test_shift_key_is_modkey_type() {
        var row = LayoutUs.rows[4];
        compare(row[0].keytype, "modkey");
        compare(row[0].shape, "shift");
        compare(row[0].keycode, 42);
    }

    function test_right_shift_shares_shift_keycode_family() {
        var row = LayoutUs.rows[4];
        var rightShift = row[row.length - 1];
        compare(rightShift.keytype, "modkey");
        compare(rightShift.keycode, 54);
    }

    function test_backspace_and_enter_expand_the_row() {
        var backspace = findByLabel(LayoutUs.rows[1], "Backspace");
        compare(backspace.shape, "expand");
        compare(backspace.keycode, 14);
        var enter = findByLabel(LayoutUs.rows[3], "Enter");
        compare(enter.shape, "expand");
        compare(enter.keycode, 28);
    }

    function test_all_letters_and_desktop_shortcuts_are_preserved() {
        var labels = [];
        for (var r = 0; r < LayoutUs.rows.length; r++)
            labels = labels.concat(this.labels(LayoutUs.rows[r]));
        var letters = [];
        for (var i = 0; i < labels.length; i++)
            if (/^[a-z]$/.test(labels[i]))
                letters.push(labels[i]);
        compare(letters.length, 26);
        compare(letters.slice().sort().join(""), "abcdefghijklmnopqrstuvwxyz");
        var required = ["Tab", "Ctrl", "Alt", "Menu", "Enter", "Backspace", "\\", "/", ";", "'", "[", "]", "`", "-", "="];
        for (var ki = 0; ki < required.length; ++ki) {
            var key = required[ki];
            compare(labels.filter(function (label) { return label === key; }).length > 0, true, "missing " + key);
        }
        for (var n = 1; n <= 12; n++)
            compare(labels.indexOf("F" + n) !== -1, true, "missing F" + n);
    }

    function test_caps_lock_keycode_is_never_used() {
        for (var r = 0; r < LayoutUs.rows.length; r++) {
            for (var c = 0; c < LayoutUs.rows[r].length; c++) {
                var key = LayoutUs.rows[r][c];
                if (key.label === "Caps")
                    compare(key.keycode, undefined);
                else
                    compare(key.keycode === 58, false);
            }
        }
    }
}
