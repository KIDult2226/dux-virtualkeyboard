import QtQuick
import QtTest
import ".." as VK
import qs.Services
import TestProbe

// Drives the real NiriTextInputGeometry QML client against a scripted socket
// stub: subscription wire shape, authoritative initial snapshot, clear
// reconnect, retry/reassert, link recovery and deactivate/destroy cleanup.
TestCase {
    id: testCase

    name: "NiriTextInputGeometry"
    when: windowShown
    width: 100
    height: 100

    property var events: []

    VK.NiriTextInputGeometry {
        id: geometry
        socketPath: "/tmp/fake-niri.sock"
        active: false
        onEvent: ev => testCase.events.push(ev)
    }

    function findSocket(item) {
        const kids = item.children || [];
        for (let i = 0; i < kids.length; i++) {
            const c = kids[i];
            if (!c)
                continue;
            if (typeof c.feed === "function")
                return c;
            const nested = findSocket(c);
            if (nested)
                return nested;
        }
        return null;
    }

    function init() {
        geometry.active = false;
        wait(30);
        events = [];
        const s = findSocket(geometry);
        if (s) {
            s.sent = [];
            s.connectCount = 0;
            s.syncConnect = false;
        }
        Recorder.reset();
        wait(10);
        if (s) {
            s.sent = [];
            s.connectCount = 0;
        }
        events = [];
    }

    function test_sync_link_connect_subscribes_and_becomes_live() {
        const s = findSocket(geometry);
        verify(s !== null);
        s.syncConnect = true;
        geometry.active = true;
        wait(20);
        compare(s.sent.length, 1);
        compare(geometry.status, "subscribing", "synchronous linkUp sends subscribe before status can be overwritten");
        s.feed('{"Ok":"Handled"}');
        wait(5);
        compare(geometry.status, "initial");
        s.feed('{"TextInputGeometry":{"window_id":7,"rect":[10,20,0,16]}}');
        wait(5);
        compare(geometry.status, "live");
        const last = events[events.length - 1];
        compare(last.kind, "geometry");
        compare(last.windowId, 7);
    }

    function test_initial_clear_no_reconnect_live_events_and_deactivate_cleanup() {
        const s = findSocket(geometry);
        verify(s !== null);
        geometry.active = true;
        wait(30);
        compare(s.sent.length, 1);
        compare(JSON.parse(s.sent[0]).SubscribeTextInputGeometry.namespace, "dms:plugins:virtualKeyboard");

        s.feed('{"Ok":"Handled"}');
        s.feed('{"TextInputGeometry":{"window_id":null,"rect":null}}');
        wait(10);
        compare(events[events.length - 1].kind, "clear");
        compare(s.sent.length, 1, "authoritative initial clear does not reconnect");

        s.feed('{"TextInputGeometry":{"window_id":7,"rect":[298,696,0,49]}}');
        compare(events[events.length - 1].kind, "geometry");
        compare(events[events.length - 1].rect.w, 0);
        s.feed('{"TextInputTap":{"window_id":7,"point":[300,740]}}');
        compare(events[events.length - 1].kind, "tap");
        compare(events[events.length - 1].point.x, 300);

        const before = s.sent.length;
        s.feed('{"TextInputGeometry":{"window_id":null,"rect":null}}');
        wait(30);
        compare(events[events.length - 1].kind, "clear");
        compare(s.sent.length, before + 1, "live clear opens a fresh subscription");
        s.feed('{"Ok":"Handled"}');
        s.feed('{"TextInputGeometry":{"window_id":7,"rect":[10,20,0,16]}}');
        compare(events[events.length - 1].kind, "geometry");

        const count = events.length;
        geometry.active = false;
        wait(20);
        compare(s.connected, false);
        compare(events[events.length - 1].kind, "clear", "deactivate clears geometry");
        const afterClose = events.length;
        s.feed('{"TextInputGeometry":{"window_id":7,"rect":[1,2,0,3]}}');
        wait(10);
        compare(events.length, afterClose, "inactive client ignores events");
        verify(afterClose >= count);
    }

    function test_untrusted_reply_retry_and_reassert_restarts_attempt() {
        const s = findSocket(geometry);
        verify(s !== null);
        geometry.active = true;
        wait(30);
        compare(s.sent.length, 1);
        s.feed('{"Err":"not a trusted input layer"}');
        wait(20);
        compare(s.sent.length, 1, "retry waits for backoff");
        geometry.reassert();
        wait(10);
        compare(s.sent.length, 2, "reassert retries subscribe immediately");
        s.feed('{"Ok":"Handled"}');
        s.feed('{"TextInputGeometry":{"window_id":null,"rect":null}}');
        wait(10);
        compare(events[events.length - 1].kind, "clear");

        // The timer path sends another subscribe on the same connection.
        geometry.active = false;
        wait(20);
        events = [];
        geometry.active = true;
        wait(30);
        const before = s.sent.length;
        s.feed('{"Err":"not a trusted input layer"}');
        wait(160);
        compare(s.sent.length, before + 1, "backoff retry sends subscribe again");
    }

    function test_link_drop_clears_and_link_up_resubscribes() {
        const s = findSocket(geometry);
        verify(s !== null);
        geometry.active = true;
        wait(30);
        s.feed('{"Ok":"Handled"}');
        s.feed('{"TextInputGeometry":{"window_id":7,"rect":[10,20,0,16]}}');
        compare(events[events.length - 1].kind, "geometry");
        const sentBefore = s.sent.length;
        s.setLink(false);
        wait(10);
        compare(events[events.length - 1].kind, "clear", "link loss clears stale geometry");
        s.setLink(true);
        wait(10);
        compare(s.sent.length, sentBefore + 1, "link restore resubscribes");
        s.feed('{"Ok":"Handled"}');
        s.feed('{"TextInputGeometry":{"window_id":null,"rect":null}}');
        wait(10);
        compare(s.sent.length, sentBefore + 1, "initial clear after relink stays put");
    }
}
