import test from "node:test";
import assert from "node:assert/strict";
import { loadQmlJs } from "./qmljs.mjs";

const haptics = loadQmlJs("haptics.js", [
    "parseListing",
    "basename",
    "findTarget",
    "pulseDuration",
    "pulseCommand",
    "supportsShellHaptics",
    "TARGET_PATTERN"
]);

const FAKE_SYSFS = [
    "/sys/class/leds/input3::capslock|0|0",
    "",
    "# comment lines are ignored",
    "/sys/class/leds/mmc0::|0|0",
    "/sys/class/leds/aw86927_vibrator|1|1",
    "/sys/class/hwmon/hwmon2|1|0"
].join("\n");

test("sysfs listing parses into path + file flags", () => {
    const entries = haptics.parseListing(FAKE_SYSFS);
    assert.equal(entries.length, 4);
    const vibrator = entries.find(entry => entry.path === "/sys/class/leds/aw86927_vibrator");
    assert.ok(vibrator);
    assert.equal(vibrator.name, "aw86927_vibrator");
    assert.equal(vibrator.hasDuration, true);
    assert.equal(vibrator.hasLevel, true);
    assert.equal(entries.find(entry => entry.path === "/sys/class/leds/mmc0::").hasDuration, false);
});

test("empty or malformed listings yield no entries", () => {
    assert.deepEqual(haptics.parseListing(""), []);
    assert.deepEqual(haptics.parseListing(null), []);
    assert.deepEqual(haptics.parseListing("\n\n"), []);
    assert.deepEqual(haptics.parseListing("|1|1"), []);
});

test("basename strips directories and trailing slashes", () => {
    assert.equal(haptics.basename("/sys/class/leds/aw86927_vibrator"), "aw86927_vibrator");
    assert.equal(haptics.basename("/sys/class/leds/vibrator/"), "vibrator");
    assert.equal(haptics.basename("duration"), "duration");
});

test("the vibrator with both files is chosen over plain LEDs", () => {
    const target = haptics.findTarget(haptics.parseListing(FAKE_SYSFS));
    assert.ok(target);
    assert.equal(target.path, "/sys/class/leds/aw86927_vibrator");
});

test("a named vibrator without writable files is not a target", () => {
    assert.equal(haptics.findTarget(haptics.parseListing("/sys/class/leds/vibrator|0|0")), null);
    assert.equal(haptics.findTarget([]), null);
    assert.equal(haptics.findTarget(null), null);
});

test("a duration-only device is still usable", () => {
    const target = haptics.findTarget(haptics.parseListing("/sys/class/leds/gpio-vibrator|1|0"));
    assert.ok(target);
    assert.equal(target.hasDuration, true);
    assert.equal(target.hasLevel, false);
    assert.equal(haptics.pulseCommand(target, 50), "printf '%s' 24 > '/sys/class/leds/gpio-vibrator/duration'");
});

test("pulse length follows strength and stays bounded", () => {
    assert.equal(haptics.pulseDuration(1), 8);
    assert.equal(haptics.pulseDuration(50), 24);
    assert.equal(haptics.pulseDuration(100), 40);
    assert.equal(haptics.pulseDuration(0), 8);
    assert.equal(haptics.pulseDuration(1000), 40);
    assert.equal(haptics.pulseDuration("junk"), 24);
});

test("pulse command writes level then duration, and nothing without a target", () => {
    const target = haptics.findTarget(haptics.parseListing("/sys/class/leds/aw86927_vibrator|1|1"));
    const command = haptics.pulseCommand(target, 50);
    assert.equal(command, "printf '%s' 24 > '/sys/class/leds/aw86927_vibrator/level' && printf '%s' 24 > '/sys/class/leds/aw86927_vibrator/duration'");
    assert.equal(haptics.pulseCommand(null, 50), "");
    assert.equal(haptics.pulseCommand({ path: "/tmp/it's", hasDuration: true, hasLevel: false }, 50), "");
});

test("shell haptics is only used when the capability is really there", () => {
    assert.equal(haptics.supportsShellHaptics(["haptics"]), true);
    assert.equal(haptics.supportsShellHaptics(["virtualkeyboard", "haptics"]), true);
    assert.equal(haptics.supportsShellHaptics(["virtualkeyboard"]), false);
    assert.equal(haptics.supportsShellHaptics([]), false);
    assert.equal(haptics.supportsShellHaptics(null), false);
    assert.equal(haptics.supportsShellHaptics("haptics"), false);
});
