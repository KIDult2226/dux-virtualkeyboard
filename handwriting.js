.pragma library

// Handwriting recognition is an optional service this keyboard can talk to,
// not something it can provide on its own. Nothing on this machine implements
// it today: fcitx5 ships no handwriting addon and wetypex exposes no D-Bus
// interface, so the panel collects strokes and reports the missing backend
// instead of guessing. A recognizer plugs in by setting HandwritingPanel's
// `recognizer` to a function(payload, callback) and answering with
// {text: "..."} or {error: "..."}.

// Bus names a recognizer would own. Kept as data so a future backend is one
// list entry plus its name, not a new code path.
var KNOWN_BACKENDS = [
    "org.fcitx.Fcitx5.Handwriting",
    "org.kde.kimpanel.handwriting",
    "org.wetypex.Handwriting"
];

// Versioned payload: a backend that supports this can ignore unknown fields
// and stay compatible with future stroke metadata.
function strokesPayload(strokes) {
    var list = Array.isArray(strokes) ? strokes : [];
    var clean = [];
    for (var i = 0; i < list.length; i++) {
        var stroke = list[i];
        if (!Array.isArray(stroke) || stroke.length === 0)
            continue;
        var points = [];
        for (var j = 0; j < stroke.length; j++) {
            var point = stroke[j];
            if (!point || !isFinite(point.x) || !isFinite(point.y))
                continue;
            points.push([Math.round(point.x), Math.round(point.y)]);
        }
        if (points.length > 0)
            clean.push(points);
    }
    return {
        version: 1,
        strokes: clean
    };
}

function countPoints(payload) {
    if (!payload || !Array.isArray(payload.strokes))
        return 0;
    var total = 0;
    for (var i = 0; i < payload.strokes.length; i++)
        total += payload.strokes[i].length;
    return total;
}

function isAvailable(busNames) {
    if (!Array.isArray(busNames))
        return false;
    for (var i = 0; i < KNOWN_BACKENDS.length; i++) {
        if (busNames.indexOf(KNOWN_BACKENDS[i]) !== -1)
            return true;
    }
    return false;
}

function missingReason() {
    return "No handwriting recognizer found. fcitx5 has no handwriting addon installed and wetypex exposes no D-Bus interface.";
}

function backendHint() {
    return "A recognizer plugs in through the panel's recognizer(payload, callback) hook; strokes are sent as versioned JSON.";
}
