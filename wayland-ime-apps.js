.pragma library

function defaultAppIds() {
    return ["com.example.piliplus"];
}

function normalizeAppId(value) {
    return String(value ?? "").trim().replace(/\.desktop$/i, "").toLowerCase();
}

function normalizeAppIds(values) {
    if (!Array.isArray(values))
        return [];

    var result = [];
    var seen = {};
    for (var i = 0; i < values.length; i++) {
        var raw = String(values[i] ?? "").trim().replace(/\.desktop$/i, "");
        var key = normalizeAppId(raw);
        if (!key || seen[key])
            continue;
        seen[key] = true;
        result.push(raw);
    }
    return result;
}

function isAllowed(appIds, candidateA, candidateB) {
    var allowed = {};
    var normalized = normalizeAppIds(appIds);
    for (var i = 0; i < normalized.length; i++)
        allowed[normalizeAppId(normalized[i])] = true;

    var candidates = [candidateA, candidateB];
    for (var j = 0; j < candidates.length; j++) {
        var key = normalizeAppId(candidates[j]);
        if (key && allowed[key])
            return true;
    }
    return false;
}

function isContextAllowed(frontend, appIds, program, compositorAppId) {
    return String(frontend ?? "") !== "wayland_v2" || isAllowed(appIds, program, compositorAppId);
}

function toggle(appIds, appId, enabled) {
    var result = normalizeAppIds(appIds);
    var raw = String(appId ?? "").trim().replace(/\.desktop$/i, "");
    var key = normalizeAppId(raw);
    if (!key)
        return result;

    var found = false;
    var next = [];
    for (var i = 0; i < result.length; i++) {
        if (normalizeAppId(result[i]) === key) {
            found = true;
            if (!enabled)
                continue;
        }
        next.push(result[i]);
    }
    if (enabled && !found)
        next.push(raw);
    return next;
}

function rows(entries, savedApps, query) {
    var saved = normalizeAppIds(savedApps);
    var search = String(query ?? "").trim().toLowerCase();
    var byId = {};

    for (var i = 0; i < (entries || []).length; i++) {
        var entry = entries[i];
        if (!entry)
            continue;
        var rawId = String(entry.id ?? "").trim().replace(/\.desktop$/i, "");
        var key = normalizeAppId(rawId);
        if (!key || byId[key])
            continue;
        byId[key] = {
            "id": rawId,
            "name": String(entry.name || rawId),
            "icon": String(entry.icon || ""),
            "enabled": isAllowed(saved, rawId)
        };
    }

    for (var j = 0; j < saved.length; j++) {
        var savedId = saved[j];
        var savedKey = normalizeAppId(savedId);
        if (!savedKey || byId[savedKey])
            continue;
        byId[savedKey] = { "id": savedId, "name": savedId, "icon": "", "enabled": true };
    }

    var result = Object.keys(byId).map(function (key) { return byId[key]; }).filter(function (item) {
        if (!search)
            return true;
        return item.name.toLowerCase().includes(search) || item.id.toLowerCase().includes(search);
    });
    result.sort(function (a, b) {
        if (a.enabled !== b.enabled)
            return a.enabled ? -1 : 1;
        return a.name.localeCompare(b.name);
    });
    return result;
}
