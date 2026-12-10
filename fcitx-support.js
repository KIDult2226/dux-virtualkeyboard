.pragma library

// Guarded access to Dux Shell's Fcitx5Service.
//
// The virtual-keyboard properties and signals land in the shell core
// independently of this plugin. Every read here goes through safeGet() so an
// older shell (or a partially landed backend) degrades to "no candidate bar,
// ydotool keys" instead of throwing on a missing member.

function safeGet(service, name) {
    if (!service)
        return undefined;
    try {
        return service[name];
    } catch (error) {
        return undefined;
    }
}

// Signal objects are fetched the same way signals are read: dynamically, so a
// shell that has not grown the signal yet just yields undefined.
function signalObject(service, name) {
    return safeGet(service, name);
}

function call(service, name, args) {
    var fn = safeGet(service, name);
    if (typeof fn !== "function")
        return undefined;
    try {
        return fn.apply(service, args || []);
    } catch (error) {
        console.warn("virtualKeyboard: Fcitx5Service." + name + " failed", error);
        return undefined;
    }
}

// True once the shell exposes the virtual-keyboard side of the IME service.
function hasVirtualKeyboard(service) {
    if (!service)
        return false;
    return typeof safeGet(service, "vkActive") === "boolean" || typeof safeGet(service, "preeditText") === "string" || typeof safeGet(service, "candidates") === "object";
}

function preeditText(service) {
    var value = safeGet(service, "preeditText");
    return typeof value === "string" ? value : "";
}

function preeditCaret(service) {
    var value = Number(safeGet(service, "preeditCaret"));
    if (!isFinite(value) || value < 0)
        return preeditText(service).length;
    return Math.min(preeditText(service).length, Math.floor(value));
}

function candidates(service) {
    var value = safeGet(service, "candidates");
    if (!value || typeof value.length !== "number")
        return [];
    var list = [];
    for (var i = 0; i < value.length; i++) {
        var item = value[i];
        if (item === undefined || item === null)
            continue;
        list.push(String(item));
    }
    return list;
}

function candidateCursor(service) {
    var value = Number(safeGet(service, "candidateCursor"));
    return isFinite(value) && value >= 0 ? Math.floor(value) : 0;
}

// The shell exposes candidatesHasPrev/candidatesHasNext; older builds used
// hasPrevPage/hasNextPage, so accept both.
function hasPrevPage(service) {
    return safeGet(service, "candidatesHasPrev") === true || safeGet(service, "hasPrevPage") === true;
}

function hasNextPage(service) {
    return safeGet(service, "candidatesHasNext") === true || safeGet(service, "hasNextPage") === true;
}

// IME name for the quick-switch button, falling back to the tray label so the
// button is still labelled on shells without the vk service.
function activeIM(service, fallbackService) {
    var name = safeGet(service, "activeIM");
    if (typeof name === "string" && name !== "")
        return name;
    var label = safeGet(fallbackService, "currentIMLabel");
    if (typeof label === "string" && label !== "")
        return label;
    var raw = safeGet(fallbackService, "currentIM");
    return typeof raw === "string" ? raw : "";
}

function selectCandidate(service, index) {
    call(service, "vkSelectCandidate", [index]);
}

function prevPage(service) {
    call(service, "vkPrevPage", []);
}

function nextPage(service) {
    call(service, "vkNextPage", []);
}

function setActive(service, active) {
    call(service, "vkSetActive", [active]);
}

// Prefer a dedicated cycle method if the shell grows one; the caller falls
// back to sending fcitx5's own switch hotkey through the key backend.
function cycleInputMethod(service) {
    var fn = safeGet(service, "cycleInputMethod");
    if (typeof fn !== "function")
        return false;
    call(service, "cycleInputMethod", []);
    return true;
}
