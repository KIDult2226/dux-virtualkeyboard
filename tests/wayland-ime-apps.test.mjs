import test from "node:test";
import assert from "node:assert/strict";
import { loadQmlJs } from "./qmljs.mjs";

const Apps = loadQmlJs("wayland-ime-apps.js", [
    "defaultAppIds",
    "normalizeAppId",
    "normalizeAppIds",
    "isAllowed",
    "isContextAllowed",
    "toggle",
    "rows"
]);

test("PiliPlus is the only default native Wayland fallback app", () => {
    assert.deepEqual(Array.from(Apps.defaultAppIds()), ["com.example.piliplus"]);
});

test("app ids match desktop ids case-insensitively without the desktop suffix", () => {
    assert.equal(Apps.normalizeAppId("  COM.Example.PiliPlus.desktop  "), "com.example.piliplus");
    assert.equal(Apps.isAllowed(["com.example.piliplus"], "COM.EXAMPLE.PILIPLUS.desktop"), true);
    assert.equal(Apps.isAllowed(["com.example.piliplus"], "org.example.other"), false);
});

test("the allowlist gates only native Wayland fallback and accepts compositor app_id", () => {
    const apps = ["com.example.piliplus"];
    assert.equal(Apps.isContextAllowed("wayland_v2", apps, "other-program", "com.example.piliplus"), true);
    assert.equal(Apps.isContextAllowed("wayland_v2", apps, "org.example.other", "org.example.other"), false);
    assert.equal(Apps.isContextAllowed("xim", apps, "org.example.other", "org.example.other"), true);
    assert.equal(Apps.isContextAllowed("", apps, "", ""), true);
});

test("allowlist toggles are idempotent and preserve unrelated entries", () => {
    const initial = ["com.example.piliplus", "org.example.editor"];
    const disabled = Apps.toggle(initial, "COM.EXAMPLE.PILIPLUS.desktop", false);
    assert.deepEqual(Array.from(disabled), ["org.example.editor"]);
    const enabled = Apps.toggle(disabled, "com.example.piliplus.desktop", true);
    assert.deepEqual(Array.from(enabled), ["org.example.editor", "com.example.piliplus"]);
    assert.deepEqual(Array.from(Apps.toggle(enabled, "COM.EXAMPLE.PILIPLUS", true)), Array.from(enabled));
});

test("settings rows show installed apps plus saved ids missing from the desktop database", () => {
    const result = Apps.rows([
        { id: "org.example.editor.desktop", name: "Editor", icon: "accessories-text-editor" },
        { id: "org.example.other.desktop", name: "Other", icon: "" }
    ], ["com.example.piliplus", "org.example.editor"], "");
    assert.deepEqual(Array.from(result, row => [row.id, row.enabled]), [
        ["com.example.piliplus", true],
        ["org.example.editor", true],
        ["org.example.other", false]
    ]);
    assert.deepEqual(Array.from(Apps.rows([], ["com.example.piliplus"], "other")), []);
});

test("the installed PiliPlus desktop entry matches its default allowlist id", () => {
    const result = Apps.rows([
        { id: "com.example.piliplus.desktop", name: "PiliPlus", icon: "piliplus" }
    ], Apps.defaultAppIds(), "");
    assert.equal(result.length, 1);
    assert.equal(result[0].id, "com.example.piliplus");
    assert.equal(result[0].enabled, true);
});
