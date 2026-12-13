import test from "node:test";
import assert from "node:assert/strict";
import { loadQmlJs } from "./qmljs.mjs";

const Devices = loadQmlJs("keyboard-devices.js", [
    "KEY_A",
    "KEY_Z",
    "parseDevices",
    "parseWords",
    "bitSet",
    "isVirtual",
    "hasTypingKeys",
    "isPhysicalKeyboard",
    "scanDevices"
]);

const FULL_KEY = "1000000000007 ff9f207ac14057ff febeffdfffefffff fffffffffffffffe";

function block(name, { phys = "", sysfs = "/devices/test/input/input99", handlers = "kbd event3", ev = "120013", key = FULL_KEY } = {}) {
    return [
        "I: Bus=0011 Vendor=0001 Product=0001 Version=ab83",
        `N: Name="${name}"`,
        `P: Phys=${phys}`,
        `S: Sysfs=${sysfs}`,
        "U: Uniq=",
        `H: Handlers=${handlers} `,
        "B: PROP=0",
        `B: EV=${ev}`,
        `B: KEY=${key}`,
        "B: MSC=10",
        ""
    ].join("\n");
}

test("a real PS/2 keyboard is a physical keyboard", () => {
    const text = block("AT Translated Set 2 keyboard", {
        phys: "isa0060/serio0/input0",
        key: "402000007 ff803078f800d001 feffffdfffcfffff fffffffffffffffe"
    });
    assert.equal(Devices.scanDevices(text).count, 1);
});

test("a Bluetooth keyboard is counted", () => {
    const text = block("Keychron K1 SE", { phys: "aa:bb:cc:dd:ee:ff" });
    assert.deepEqual(Devices.scanDevices(text).keyboards, ["Keychron K1 SE"]);
});

test("a magnetic/USB keyboard is counted", () => {
    const text = block("Pogo Keyboard", { phys: "usb-0000:00:14.0-3/input0" });
    assert.equal(Devices.scanDevices(text).count, 1);
});

test("a detachable cover can go offline and reconnect without disappearing from procfs", () => {
    const sysfs = "/devices/platform/serial1/serial1-0/input/input3";
    const cover = block("Lenovo Yoga Tab Keyboard", { sysfs });
    const offline = `/sys${sysfs}\n/sys/devices/platform/serial1/serial1-0/input/input4\n`;
    assert.equal(Devices.scanDevices(offline + cover).count, 0);
    assert.equal(Devices.scanDevices(cover).count, 1);
    const external = block("Lenovo Yoga Tab Keyboard", { sysfs: "/devices/bluetooth/input/input30", handlers: "kbd event10" });
    assert.deepEqual(Devices.scanDevices(offline + cover + "\n" + external).keyboards, ["Lenovo Yoga Tab Keyboard"]);
    assert.equal(Devices.scanDevices(cover + "\n" + external).count, 2);
});

test("media-key blocks and buttons are not keyboards", () => {
    const text = [
        block("Video Bus", { key: "3e000b00000000 0 0 0" }),
        block("Power Button", { ev: "3", key: "8000 10000000000000 0" }),
        block("Sleep Button", { ev: "3", key: "4000 0 0" })
    ].join("\n");
    assert.equal(Devices.scanDevices(text).count, 0);
});

test("a mouse or touchpad is not a keyboard", () => {
    const text = block("Mouse for Windows", {
        phys: "usb-0000:65:00.3-4/input0",
        handlers: "event5 mouse0",
        ev: "17",
        key: "1f0000 0 0 0 0"
    });
    assert.equal(Devices.scanDevices(text).count, 0);
});

test("virtual keyboards are ignored", () => {
    const text = [
        block("ydotool"),
        block("Virtual Keyboard"),
        block("input-remapper keyboard"),
        block("uinput-device")
    ].join("\n");
    assert.equal(Devices.scanDevices(text).count, 0);
});

test("multiple real keyboards all count", () => {
    const text = [
        block("AT Translated Set 2 keyboard"),
        block("Keychron K1 SE", { phys: "aa:bb:cc:dd:ee:ff" })
    ].join("\n");
    const info = Devices.scanDevices(text);
    assert.equal(info.count, 2);
    assert.deepEqual(info.keyboards, ["AT Translated Set 2 keyboard", "Keychron K1 SE"]);
});

test("key bitmap words are read highest-word-first", () => {
    const words = Devices.parseWords("402000007 ff803078f800d001 feffffdfffcfffff fffffffffffffffe");
    assert.equal(Devices.bitSet(words, 30), true);
    assert.equal(Devices.bitSet(words, 44), true);
    assert.equal(Devices.bitSet(words, 0), false);
});

test("a KEY bitmap without A/Z is not a typing keyboard", () => {
    const words = Devices.parseWords("3e000b00000000 0 0 0");
    assert.equal(Devices.bitSet(words, 30), false);
    assert.equal(Devices.bitSet(words, 44), false);
});

test("EV is parsed once and checked as a bitmask", () => {
    // Regression: ev used to be parsed as hex twice, so EV=120013 never
    // matched EV_KEY and every keyboard was rejected.
    const withKey = Devices.parseDevices(block("Board", { ev: "120013" }))[0];
    assert.equal(withKey.ev, 0x120013);
    assert.equal(Devices.isPhysicalKeyboard(withKey), true);

    const noKey = Devices.parseDevices(block("Board", { ev: "1" }))[0];
    assert.equal(Devices.isPhysicalKeyboard(noKey), false);
});

test("parser handles a trailing block without a blank line", () => {
    const text = block("Pogo Keyboard").trimEnd();
    assert.equal(Devices.scanDevices(text).count, 1);
});
