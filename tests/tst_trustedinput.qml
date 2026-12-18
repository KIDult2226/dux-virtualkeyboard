import QtQuick
import QtTest
import ".." as VK
import qs.Services
import TestProbe

// Drives the real NiriTrustedInput QML client against a scripted socket stub:
// trust must come only from niri's Ok reply, rejection/loss clears it and
// stops retrying, and hiding/destroying closes the connection.
TestCase {
    id: testCase

    name: "NiriTrustedInput"
    when: windowShown
    width: 100
    height: 100

    VK.NiriTrustedInput {
        id: trusted
        socketPath: "/tmp/fake-niri.sock"
        active: false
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
        trusted.active = false;
        wait(30);
        const s = findSocket(trusted);
        if (s) {
            s.sent = [];
            s.connectCount = 0;
            s.syncConnect = false;
        }
        Recorder.reset();
        wait(5);
    }

    function test_ok_reply_sets_trusted_and_err_fails_closed_without_loop() {
        const s = findSocket(trusted);
        verify(s !== null);
        trusted.active = true;
        wait(30);
        compare(trusted.trusted, false, "write success is not trust");
        compare(s.sent.length, 1);
        compare(JSON.parse(s.sent[0]).SetTrustedInputLayer.namespace, "dms:plugins:virtualKeyboard");
        s.feed('{"Ok":"Handled"}');
        wait(10);
        compare(trusted.trusted, true);
        compare(trusted.status, "trusted");

        // Rejection must clear trust and stop this connection (no retry loop).
        trusted.active = false;
        wait(20);
        compare(trusted.trusted, false, "deactivate clears trust");
        trusted.active = true;
        wait(30);
        s.feed('{"Err":"not a trusted desktop shell process"}');
        wait(300);
        compare(trusted.trusted, false);
        compare(trusted.status, "rejected");
        compare(s.sent.length, 2, "rejected connection does not resend in a loop");
        compare(s.connected, false, "rejected connection is closed");

        // A later show retries once with a fresh connection.
        trusted.active = false;
        wait(20);
        trusted.active = true;
        wait(30);
        compare(s.sent.length, 3);
        compare(trusted.trusted, false);
        s.feed('{"Ok":"Handled"}');
        wait(10);
        compare(trusted.trusted, true);
    }

    function test_sync_link_connect_accepts_reply_and_rejects_without_loop() {
        const s = findSocket(trusted);
        verify(s !== null);
        s.syncConnect = true;
        trusted.active = true;
        wait(20);
        compare(s.sent.length, 1);
        compare(trusted.status, "awaitingReply", "synchronous linkUp status is not overwritten to connecting");
        compare(trusted.trusted, false);

        s.feed('{"Ok":"Handled"}');
        wait(5);
        compare(trusted.trusted, true, "Ok reply is accepted after synchronous linkUp");
        compare(trusted.status, "trusted");

        trusted.active = false;
        wait(10);
        trusted.active = true;
        wait(20);
        compare(s.sent.length, 2);
        s.feed('{"Err":"not a trusted desktop shell process"}');
        wait(80);
        compare(trusted.trusted, false);
        compare(trusted.status, "rejected");
        compare(s.sent.length, 2, "rejection does not resend in a loop with sync linkUp");
        compare(s.connected, false);
    }

    function test_link_loss_clears_trust_and_reconnect_resends() {
        const s = findSocket(trusted);
        verify(s !== null);
        trusted.active = true;
        wait(30);
        s.feed('{"Ok":"Handled"}');
        wait(10);
        compare(trusted.trusted, true);

        s.setLink(false);
        wait(10);
        compare(trusted.trusted, false, "link loss clears trusted");
        compare(trusted.status, "disconnected");

        const before = s.sent.length;
        s.setLink(true);
        wait(10);
        compare(s.sent.length, before + 1, "relink requests trust again");
        compare(trusted.trusted, false);
        s.feed('{"Ok":"Handled"}');
        wait(10);
        compare(trusted.trusted, true);

        trusted.active = false;
        wait(20);
        compare(trusted.trusted, false);
        compare(s.connected, false, "hide closes the trust connection");
    }
}
