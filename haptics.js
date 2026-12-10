.pragma library

// Haptic feedback discovery and command building.
//
// There is no portable Linux haptics API: tablets either expose a LED class
// device with a `duration`/`level` file (aw86927 and friends) or nothing at
// all. Only the discovery/formatting lives here so it can be tested against
// a fake sysfs listing; the QML side just runs the shell command this module
// builds, and silently does nothing when no target was found.

var TARGET_PATTERN = /vibrat|haptic|aw869|aw86|cs40l|rt6/i;

// Each line: "<path>|<has duration>|<has level>", as emitted by the scan in
// Haptics.qml.
function parseListing(text) {
    var entries = [];
    var lines = String(text === undefined || text === null ? "" : text).split("\n");
    for (var i = 0; i < lines.length; i++) {
        var line = lines[i].trim();
        if (line === "" || line.charAt(0) === "#")
            continue;
        var parts = line.split("|");
        var path = parts[0].trim();
        if (path === "")
            continue;
        entries.push({
            path: path,
            name: basename(path),
            hasDuration: parts.length > 1 && parts[1].trim() === "1",
            hasLevel: parts.length > 2 && parts[2].trim() === "1"
        });
    }
    return entries;
}

function basename(path) {
    var trimmed = String(path).replace(/\/+$/, "");
    var slash = trimmed.lastIndexOf("/");
    return slash === -1 ? trimmed : trimmed.slice(slash + 1);
}

function score(entry) {
    var value = 0;
    if (entry.hasDuration)
        value += 4;
    if (entry.hasLevel)
        value += 2;
    if (TARGET_PATTERN.test(entry.name))
        value += 3;
    return value;
}

// Best writable target, or null. An entry with no duration/level file is
// never a target even if its name looks like a vibrator.
function findTarget(entries) {
    if (!entries || entries.length === 0)
        return null;
    var best = null;
    var bestScore = 0;
    for (var i = 0; i < entries.length; i++) {
        var entry = entries[i];
        if (!entry.hasDuration && !entry.hasLevel)
            continue;
        var entryScore = score(entry);
        if (entryScore > bestScore) {
            best = entry;
            bestScore = entryScore;
        }
    }
    return best;
}

// Strength 1..100 -> pulse length in ms. Weak presses stay tactile but short
// so a fast typist does not get a continuous buzz.
function pulseDuration(strength) {
    var value = Number(strength);
    if (!isFinite(value))
        value = 50;
    value = Math.min(100, Math.max(1, value));
    return Math.round(8 + value * 0.32);
}

function supportsShellHaptics(capabilities) {
    if (!Array.isArray(capabilities))
        return false;
    return capabilities.indexOf("haptics") !== -1;
}

// Shell command that fires the pulse; "" when there is nothing to write.
function pulseCommand(target, strength) {
    if (!target)
        return "";
    if (String(target.path).indexOf("'") !== -1)
        return "";
    var ms = pulseDuration(strength);
    var commands = [];
    if (target.hasLevel)
        commands.push("printf '%s' " + ms + " > '" + target.path + "/level'");
    if (target.hasDuration)
        commands.push("printf '%s' " + ms + " > '" + target.path + "/duration'");
    return commands.join(" && ");
}
