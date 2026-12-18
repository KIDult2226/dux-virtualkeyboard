import QtQuick
import QtTest
import "../KeyShape.js" as KeyShape

TestCase {
    name: "KeyShape"

    function test_width_multiplier_known_shapes() {
        compare(KeyShape.widthMultiplier("tab"), 1.6);
        compare(KeyShape.widthMultiplier("caps"), 1.9);
        compare(KeyShape.widthMultiplier("shift"), 2.5);
        compare(KeyShape.widthMultiplier("control"), 1.3);
        compare(KeyShape.widthMultiplier("normal"), 1);
    }

    function test_width_multiplier_unknown_shape_defaults_to_one() {
        compare(KeyShape.widthMultiplier("bogus"), 1);
    }

    function test_height_multiplier_fn_is_shorter() {
        compare(KeyShape.heightMultiplier("fn"), 0.7);
        compare(KeyShape.heightMultiplier("normal"), 1);
    }

    function test_label_for_plain_mode_uses_base_label() {
        var key = {label: "a", labelShift: "A"};
        compare(KeyShape.labelFor(key, 0), "a");
    }

    function test_label_for_shift_mode_uses_shift_label() {
        var key = {label: "a", labelShift: "A"};
        compare(KeyShape.labelFor(key, 1), "A");
    }

    function test_label_for_shift_mode_falls_back_without_shift_label() {
        var key = {label: "Esc"};
        compare(KeyShape.labelFor(key, 1), "Esc");
    }

    function test_label_for_caps_mode_prefers_caps_label() {
        var key = {label: "Shift", labelShift: "Shift", labelCaps: "Caps"};
        compare(KeyShape.labelFor(key, 2), "Caps");
    }

    function test_label_for_caps_mode_falls_back_to_shift_label() {
        var key = {label: "a", labelShift: "A"};
        compare(KeyShape.labelFor(key, 2), "A");
    }

    function test_letter_long_press_primary_symbols() {
        var expected = {
            q: "1", w: "2", e: "3", r: "4", t: "5", y: "6", u: "7", i: "8", o: "9", p: "0",
            a: "@", s: "#", d: "$", f: "_", g: "&", h: "-", j: "+", k: "(", l: ")",
            z: "*", x: "\"", c: "'", v: ":", b: ";", n: "!", m: "?"
        };
        compare(Object.keys(KeyShape.LETTER_LONG_PRESS).length, 26);
        for (var label in expected) {
            var key = {keytype: "normal", label: label, labelShift: label.toUpperCase(), shape: "normal", keycode: 30};
            compare(KeyShape.longPressGlyph(key), expected[label]);
        }
    }

    function test_k_and_l_slide_brackets() {
        var k = {keytype: "normal", label: "k", labelShift: "K", shape: "normal", keycode: 37};
        var ko = KeyShape.longPressChoices(k);
        compare(ko.length, 4);
        compare(ko[0].glyph, "k");
        compare(ko[1].glyph, "(");
        compare(ko[2].glyph, "[");
        compare(ko[3].glyph, "{");
        compare(ko[2].keycode, 26);
        compare(ko[2].shift, false);
        compare(ko[3].shift, true);

        var l = {keytype: "normal", label: "l", labelShift: "L", shape: "normal", keycode: 38};
        var lo = KeyShape.longPressChoices(l);
        compare(lo.length, 4);
        compare(lo[1].glyph, ")");
        compare(lo[2].glyph, "]");
        compare(lo[3].glyph, "}");
    }

    function test_caps_and_shift_effective_modes() {
        var a = {keytype: "normal", label: "a", labelShift: "A", shape: "normal", keycode: 30};
        var one = {keytype: "normal", label: "1", labelShift: "!", shape: "normal", keycode: 2};
        compare(KeyShape.effectiveShiftMode(a, 2, false), 2);
        compare(KeyShape.effectiveShiftMode(a, 2, true), 0);
        compare(KeyShape.effectiveShiftMode(one, 2, false), 0);
        compare(KeyShape.effectiveShiftMode(one, 2, true), 1);
    }

    function test_bubble_geometry_is_clamped_and_flips() {
        var b = KeyShape.bubbleGeometry(750, 100, 50, 50, 800, 400, 2);
        verify(b.x + b.width <= 796);
        var top = KeyShape.bubbleGeometry(100, 6, 50, 50, 800, 400, 2);
        compare(top.placement, "below");
        verify(top.y >= 56 + top.gap);
    }

    function test_bubble_hit_test_corridor() {
        var bubble = KeyShape.bubbleGeometry(100, 200, 50, 50, 800, 400, 4);
        var keyHit = KeyShape.bubbleHitTest(125, 225, 100, 200, 50, 50, bubble, 4);
        compare(keyHit.inside, true);
        compare(keyHit.option, 1);
        var left = bubble.x + bubble.padding;
        var top = bubble.y + bubble.padding;
        var baseHit = KeyShape.bubbleHitTest(left + bubble.cellWidth / 2, top + bubble.cellHeight / 2, 100, 200, 50, 50, bubble, 4);
        compare(baseHit.inside, true);
        compare(baseHit.option, 0);
        var outside = KeyShape.bubbleHitTest(500, 225, 100, 200, 50, 50, bubble, 4);
        compare(outside.inside, false);
    }
}
