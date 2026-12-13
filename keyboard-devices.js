// Reading /proc/bus/input/devices.
//
// The goal is one question: is there a *real* keyboard attached right now?
//
// - A physical keyboard reports the typing keys KEY_A and KEY_Z. Media-key
//   blocks, power/sleep buttons, mice and touchpads do not, even when the
//   kernel gives them a "kbd" handler.
// - Virtual devices (ydotool's uinput node, input-remapper, other injected
//   keyboards) must not count, or the software keyboard would suppress itself.
//
// Bitmaps are printed by the kernel highest-word-first, so the last word holds
// bits 0..63. Everything is plain JS (no BigInt) because this runs inside QML.

var KEY_EV = 0x2;
var KEY_A = 30;
var KEY_Z = 44;

var VIRTUAL_NAME = /(ydotool|uinput|virtual|vnk|input-remapper|wtype|wdotool)/i;

function parseWords(value) {
    if (!value)
        return [];
    return String(value).trim().split(/\s+/).filter(word => word.length > 0);
}

function bitSet(words, bit) {
    if (!words || words.length === 0 || bit < 0)
        return false;
    // Last word = lowest bits.
    var index = words.length - 1 - Math.floor(bit / 64);
    if (index < 0)
        return false;
    var padded = String(words[index]).padStart(16, "0");
    var within = bit % 64;
    if (within < 32)
        return (parseInt(padded.slice(8), 16) & (1 << within)) !== 0;
    return (parseInt(padded.slice(0, 8), 16) & (1 << (within - 32))) !== 0;
}

function bitHex(value, bit) {
    var number = parseInt(String(value || "0"), 16);
    return (number & bit) !== 0;
}

function parseDevices(text) {
    var devices = [];
    var current = null;
    var lines = String(text || "").split("\n");
    for (var i = 0; i < lines.length; i++) {
        var line = lines[i];
        if (line.trim() === "") {
            if (current)
                devices.push(current);
            current = null;
            continue;
        }
        if (!current) {
            current = {
                name: "",
                phys: "",
                handlers: "",
                ev: 0,
                keyWords: []
            };
        }
        if (line.indexOf("N: Name=") === 0) {
            current.name = line.slice("N: Name=".length).replace(/^"|"$/g, "");
        } else if (line.indexOf("P: Phys=") === 0) {
            current.phys = line.slice("P: Phys=".length);
        } else if (line.indexOf("H: Handlers=") === 0) {
            current.handlers = line.slice("H: Handlers=".length);
        } else if (line.indexOf("B: EV=") === 0) {
            current.ev = parseInt(line.slice("B: EV=".length), 16) || 0;
        } else if (line.indexOf("B: KEY=") === 0) {
            current.keyWords = parseWords(line.slice("B: KEY=".length));
        }
    }
    if (current)
        devices.push(current);
    return devices;
}

function isVirtual(device) {
    return VIRTUAL_NAME.test(device.name || "") || VIRTUAL_NAME.test(device.phys || "");
}

function hasTypingKeys(device) {
    return bitSet(device.keyWords, KEY_A) && bitSet(device.keyWords, KEY_Z);
}

function isPhysicalKeyboard(device) {
    if (!device || isVirtual(device))
        return false;
    if (!bitHex(device.ev, KEY_EV))
        return false;
    return hasTypingKeys(device);
}

function scanDevices(text) {
    var devices = parseDevices(text);
    var keyboards = [];
    for (var i = 0; i < devices.length; i++) {
        if (isPhysicalKeyboard(devices[i]))
            keyboards.push(devices[i].name);
    }
    return {
        count: keyboards.length,
        keyboards: keyboards
    };
}

module.exports = {
    KEY_A,
    KEY_Z,
    parseDevices,
    parseWords,
    bitSet,
    isVirtual,
    hasTypingKeys,
    isPhysicalKeyboard,
    scanDevices
};
