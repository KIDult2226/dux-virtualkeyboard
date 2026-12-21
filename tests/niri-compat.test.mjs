import test from 'node:test';
import assert from 'node:assert/strict';
import { loadQmlJs } from './qmljs.mjs';

const compat = loadQmlJs('niri-compat.js', ['TRUSTED_INPUT_NAMESPACE', 'parseCapabilities', 'liftRequest', 'trustedInputRequest', 'subscribeTextInputGeometry']);

test('capabilities are parsed only from a successful capabilities reply', () => {
    // Flat format emitted by `niri msg --json capabilities`.
    assert.deepEqual(compat.parseCapabilities('{"window_minimization":true,"window_lift":true,"trusted_input_layer":true,"text_input_geometry":true}', 0),
        { lift: true, trustedInput: true, textInputGeometry: true });
    assert.deepEqual(compat.parseCapabilities('{"window_minimization":true,"window_lift":true,"trusted_input_layer":true}', 0),
        { lift: true, trustedInput: true, textInputGeometry: false });
    assert.deepEqual(compat.parseCapabilities('{"window_minimization":true}', 0),
        { lift: false, trustedInput: false, textInputGeometry: false });
    // Also accept a wrapped Response form.
    assert.deepEqual(compat.parseCapabilities('{"Capabilities":{"window_minimization":true,"window_lift":true,"trusted_input_layer":true,"text_input_geometry":true}}', 0),
        { lift: true, trustedInput: true, textInputGeometry: true });
    // Old niri -7 has the command but neither fork field.
    assert.deepEqual(compat.parseCapabilities('{"Capabilities":{"window_minimization":true}}', 0),
        { lift: false, trustedInput: false, textInputGeometry: false });
    assert.deepEqual(compat.parseCapabilities('{"Capabilities":{"window_lift":true}}', 0),
        { lift: true, trustedInput: false, textInputGeometry: false });
    assert.deepEqual(compat.parseCapabilities('{"Capabilities":{"trusted_input_layer":true}}', 0),
        { lift: false, trustedInput: true, textInputGeometry: false });
});

test('malformed, failed or non-object capability output disables both forks', () => {
    for (const [text, code] of [['{"Capabilities":{"window_lift":true}}', 1], ['', 0], ['not json', 0],
        ['null', 0], ['{"Capabilities":null}', 0], ['{"Capabilities":[]}', 0], [null, 0]])
        assert.deepEqual(compat.parseCapabilities(text, code), { lift: false, trustedInput: false, textInputGeometry: false });
});

test('fork requests use the exact persistent-socket wire shapes', () => {
    assert.equal(compat.TRUSTED_INPUT_NAMESPACE, 'dms:plugins:virtualKeyboard');
    assert.deepEqual(compat.liftRequest(7, 323), { SetWindowLift: { id: 7, lift: 323 } });
    assert.deepEqual(compat.liftRequest(7, 0), { SetWindowLift: { id: 7, lift: 0 } });
    assert.deepEqual(compat.trustedInputRequest(true),
        { SetTrustedInputLayer: { namespace: 'dms:plugins:virtualKeyboard' } });
    assert.deepEqual(compat.trustedInputRequest(false), { SetTrustedInputLayer: { namespace: null } });
    assert.deepEqual(compat.trustedInputRequest(undefined), { SetTrustedInputLayer: { namespace: null } });
    assert.deepEqual(compat.subscribeTextInputGeometry(),
        { SubscribeTextInputGeometry: { namespace: 'dms:plugins:virtualKeyboard' } });
    assert.deepEqual(compat.subscribeTextInputGeometry('test-osk'),
        { SubscribeTextInputGeometry: { namespace: 'test-osk' } });
});
