import test from 'node:test';
import assert from 'node:assert/strict';
import { loadQmlJs } from './qmljs.mjs';

const Tg = loadQmlJs('text-input-geometry.js', [
    'NAMESPACE', 'MAX_RETRIES', 'createState', 'beginLink', 'beginResubscribe',
    'retryDelay', 'subscribeRequest', 'parseReply', 'parseEvent', 'parseEventValue',
    'tapField', 'sanitizeRect', 'processLine', 'reassert',
    'LARGE_FIELD_MIN_HEIGHT', 'LARGE_FIELD_WINDOW_RATIO', 'FIELD_MATCH_MARGIN',
    'rectsIntersectWithMargin', 'isLargeField', 'helperFieldUsable'
]);

test('subscribe request and niri IPC replies use the exact wire shape', () => {
    assert.equal(Tg.NAMESPACE, 'dms:plugins:virtualKeyboard');
    assert.deepEqual(Tg.subscribeRequest(), { SubscribeTextInputGeometry: { namespace: 'dms:plugins:virtualKeyboard' } });
    assert.deepEqual(Tg.parseReply('{"Ok":"Handled"}'), { kind: 'ok' });
    assert.deepEqual(Tg.parseReply('{"Err":"not a trusted input layer"}'),
        { kind: 'error', message: 'not a trusted input layer' });
    assert.deepEqual(Tg.parseReply('{"Ok":"Version"}'), { kind: 'other' });
    for (const bad of ['', 'not json', 'null', '[]', '{"Ok":', '"Handled"'])
        assert.equal(Tg.parseReply(bad), null);
});

test('geometry, clear and tap events are parsed strictly', () => {
    assert.deepEqual(Tg.parseEvent('{"TextInputGeometry":{"window_id":42,"rect":[10,20,0,16]}}'),
        { kind: 'geometry', windowId: 42, rect: { x: 10, y: 20, w: 0, h: 16 } });
    assert.deepEqual(Tg.parseEvent('{"TextInputGeometry":{"window_id":null,"rect":null}}'), { kind: 'clear' });
    assert.deepEqual(Tg.parseEvent('{"TextInputTap":{"window_id":42,"point":[7,9]}}'),
        { kind: 'tap', windowId: 42, point: { x: 7, y: 9 } });
    for (const bad of [
        '{"TextInputGeometry":{"window_id":null,"rect":[1,2,3,4]}}',
        '{"TextInputGeometry":{"window_id":42,"rect":null}}',
        '{"TextInputGeometry":{"window_id":0,"rect":[1,2,3,4]}}',
        '{"TextInputGeometry":{"window_id":42,"rect":[1,2,3]}}',
        '{"TextInputGeometry":{"window_id":42,"rect":[1.5,2,3,4]}}',
        '{"TextInputTap":{"window_id":42,"point":[1]}}',
        '{"TextInputTap":{"window_id":null,"point":[1,2]}}',
        '{"TextInputGeometry":{"window_id":null,"rect":null},"TextInputTap":{"window_id":42,"point":[1,2]}}',
        '{"Unknown":{}}', 'null', '[]', 'bad'
    ])
        assert.equal(Tg.parseEvent(bad), null, bad);
});

test('content-local rects validate against the focused window size and allow caret width zero', () => {
    assert.deepEqual(Tg.sanitizeRect({ x: 10, y: 20, w: 0, h: 16 }, [300, 200]), { x: 10, y: 20, w: 0, h: 16 });
    assert.deepEqual(Tg.sanitizeRect({ x: 0, y: 0, w: 300, h: 200 }, [300, 200]), { x: 0, y: 0, w: 300, h: 200 });
    assert.deepEqual(Tg.sanitizeRect({ x: 0, y: 190, w: 0, h: 10 }, [300, 200]), { x: 0, y: 190, w: 0, h: 10 });
    for (const [rect, size] of [
        [{ x: -1, y: 0, w: 10, h: 10 }, [300, 200]],
        [{ x: 0, y: -1, w: 10, h: 10 }, [300, 200]],
        [{ x: 0, y: 0, w: -1, h: 10 }, [300, 200]],
        [{ x: 0, y: 0, w: 10, h: 0 }, [300, 200]],
        [{ x: 291, y: 0, w: 10, h: 10 }, [300, 200]],
        [{ x: 0, y: 191, w: 10, h: 10 }, [300, 200]],
        [{ x: 0, y: 0, w: 10.5, h: 10 }, [300, 200]],
        [{ x: 0, y: 0, w: 10, h: 10 }, [0, 200]],
        [{ x: 0, y: 0, w: 10, h: 10 }, null]
    ])
        assert.equal(Tg.sanitizeRect(rect, size), null);
    assert.deepEqual(Tg.tapField({ x: 7, y: 9 }), { x: 7, y: 9, w: 1, h: 1 });
    assert.equal(Tg.tapField({ x: 7, y: 9.5 }), null);
});

test('helper complete field must agree with the newer niri caret/tap and not be a large editor', () => {
    const field = { x: 298, y: 696, w: 310, h: 49 };
    const caretInside = { x: 302, y: 716, w: 0, h: 16 };
    const caretOutside = { x: 102, y: 22, w: 0, h: 16 };
    const tapInside = { x: 400, y: 720, w: 1, h: 1 };
    const tapOutside = { x: 600, y: 20, w: 1, h: 1 };
    assert.equal(Tg.helperFieldUsable(field, null, '', 770), true);
    assert.equal(Tg.helperFieldUsable(field, caretInside, 'geometry', 770), true);
    assert.equal(Tg.helperFieldUsable(field, caretOutside, 'geometry', 770), false,
        'a caret clearly outside the helper field marks the helper field stale');
    assert.equal(Tg.helperFieldUsable(field, { x: 609, y: 716, w: 0, h: 16 }, 'geometry', 770), true,
        '2px margin tolerates a caret just outside the field edge');
    assert.equal(Tg.helperFieldUsable(field, { x: 611, y: 716, w: 0, h: 16 }, 'geometry', 770), false);
    assert.equal(Tg.helperFieldUsable(field, tapInside, 'tap', 770), true);
    assert.equal(Tg.helperFieldUsable(field, tapOutside, 'tap', 770), false);

    assert.equal(Tg.isLargeField({ x: 0, y: 0, w: 100, h: 160 }, 600), true);
    assert.equal(Tg.isLargeField({ x: 0, y: 0, w: 100, h: 159 }, 600), false);
    assert.equal(Tg.isLargeField({ x: 0, y: 0, w: 100, h: 192 }, 770), true);
    assert.equal(Tg.isLargeField({ x: 0, y: 0, w: 100, h: 191 }, 770), false);
    assert.equal(Tg.isLargeField({ x: 0, y: 0, w: 100, h: 120 }, 853), false);
    const largeField = { x: 100, y: 200, w: 500, h: 300 };
    const caretInLarge = { x: 200, y: 250, w: 0, h: 16 };
    const tapInLarge = { x: 400, y: 400, w: 1, h: 1 };
    assert.equal(Tg.helperFieldUsable(largeField, caretInLarge, 'geometry', 770), false,
        'a large editor/document box must not displace its caret');
    assert.equal(Tg.helperFieldUsable(largeField, tapInLarge, 'tap', 770), false);
    assert.equal(Tg.helperFieldUsable(largeField, null, '', 770), true,
        'large helper field is only rejected when a competing niri geometry exists');
    assert.equal(Tg.helperFieldUsable(null, caretInside, 'geometry', 770), false);
    assert.equal(Tg.helperFieldUsable({ x: 0, y: 0, w: -1, h: 10 }, null, '', 770), false);
});

test('initial snapshot TextInputTap is authoritative for the first activating tap', () => {
    let r = Tg.processLine(Tg.beginLink(), '{"Ok":"Handled"}');
    assert.equal(r.state.phase, 'initial');
    r = Tg.processLine(r.state, '{"TextInputTap":{"window_id":7,"point":[298,740]}}');
    assert.equal(r.action, 'emit');
    assert.deepEqual(r.event, { kind: 'tap', windowId: 7, point: { x: 298, y: 740 } });
    assert.equal(r.state.phase, 'live');
    assert.deepEqual(Tg.tapField(r.event.point), { x: 298, y: 740, w: 1, h: 1 });
});

test('initial clear is authoritative without triggering a reconnect', () => {
    let r = Tg.processLine(Tg.beginLink(), '{"Ok":"Handled"}');
    assert.equal(r.state.phase, 'initial');
    assert.equal(r.action, 'none');
    r = Tg.processLine(r.state, '{"TextInputGeometry":{"window_id":null,"rect":null}}');
    assert.equal(r.action, 'emit');
    assert.deepEqual(r.event, { kind: 'clear' });
    assert.equal(r.state.phase, 'live');
});

test('live geometry/tap are emitted; a later clear emits and requests a fresh connection', () => {
    let r = Tg.processLine(Tg.beginLink(), '{"Ok":"Handled"}');
    r = Tg.processLine(r.state, '{"TextInputGeometry":{"window_id":42,"rect":[8,90,0,16]}}');
    assert.equal(r.action, 'emit');
    assert.equal(r.event.kind, 'geometry');
    assert.equal(r.state.phase, 'live');

    r = Tg.processLine(r.state, '{"TextInputTap":{"window_id":42,"point":[7,9]}}');
    assert.equal(r.action, 'emit');
    assert.equal(r.event.kind, 'tap');

    // Invalid events are ignored in live phase.
    for (const bad of ['garbage', '{"TextInputGeometry":{"window_id":null,"rect":null,"x":1}}', '{}']) {
        const ignored = Tg.processLine(r.state, bad);
        assert.equal(ignored.action, 'none');
        assert.equal(ignored.state.phase, 'live');
    }

    const clear = Tg.processLine(r.state, '{"TextInputGeometry":{"window_id":null,"rect":null}}');
    assert.equal(clear.action, 'reconnect');
    assert.deepEqual(clear.event, { kind: 'clear' });
    assert.equal(clear.state.phase, 'reconnecting');
});

test('untrusted or incomplete subscriptions retry with a bounded backoff budget', () => {
    let state = Tg.beginLink();
    let first = Tg.processLine(state, '{"Err":"not a trusted input layer"}');
    assert.equal(first.action, 'retry');
    assert.equal(first.state.retries, 1);
    assert.equal(first.delayMs, 100);
    state = first.state;
    let last = null;
    for (let i = 2; i <= Tg.MAX_RETRIES; i++) {
        last = Tg.processLine(Tg.beginResubscribe(state), '{"Err":"not a trusted input layer"}');
        assert.equal(last.action, 'retry');
        assert.equal(last.state.retries, i);
        state = last.state;
    }
    const exhausted = Tg.processLine(state, '{"Err":"not a trusted input layer"}');
    assert.equal(exhausted.action, 'exhausted');
    assert.equal(exhausted.state.phase, 'exhausted');
    assert.equal(Tg.retryDelay(0), 100);
    assert.equal(Tg.retryDelay(3), 800);
    assert.ok(Tg.retryDelay(20) <= 1000);
});

test('reassert restarts a bounded attempt without disturbing a live stream', () => {
    let live = Tg.processLine(Tg.beginLink(), '{"Ok":"Handled"}');
    live = Tg.processLine(live.state, '{"TextInputGeometry":{"window_id":42,"rect":[1,2,3,4]}}');
    const unchanged = Tg.reassert(live.state);
    assert.equal(unchanged.action, 'none');
    assert.equal(unchanged.state.phase, 'live');

    const exhausted = Tg.reassert({ phase: 'exhausted', retries: 9 });
    assert.equal(exhausted.action, 'subscribe');
    assert.deepEqual(exhausted.state, { phase: 'awaitingReply', retries: 0 });

    const retrying = Tg.reassert({ phase: 'awaitingReply', retries: 3 });
    assert.equal(retrying.action, 'subscribe');
    assert.deepEqual(retrying.state, { phase: 'awaitingReply', retries: 0 });
});
