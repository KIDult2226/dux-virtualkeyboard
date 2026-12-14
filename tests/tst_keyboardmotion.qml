import QtQuick
import QtTest
import ".." as VK

TestCase {
    id: testCase
    name: "KeyboardMotion"

    // No window: simulate irregularly spaced swaps without racing the renderer.
    QtObject {
        id: fixture
        readonly property Item surface: Item {}
    }

    VK.KeyboardMotion {
        id: motion
        surface: fixture.surface
        duration: 160
    }

    SignalSpy {
        id: settled
        target: motion
        signalName: "finished"
    }

    function init() {
        motion.moveTo(0, true);
        settled.clear();
    }

    function test_lateFramesStillRevealIntermediatePositions() {
        motion.moveTo(1, false);
        motion.advance(1000);
        const first = motion.progress;
        verify(first > 0);
        motion.advance(1250);
        verify(motion.progress > first && motion.progress < 1);
        compare(settled.count, 0);
        for (let i = 1; i <= 16; ++i)
            motion.advance(1250 + i * 16);
        compare(motion.progress, 1);
        compare(settled.count, 1);
    }

    function test_reopenDuringExitNeverFinishesClose() {
        motion.moveTo(1, true);
        settled.clear();
        motion.moveTo(0, false);
        motion.advance(1000);
        motion.advance(1020);
        const interrupted = motion.progress;
        verify(interrupted > 0 && interrupted < 1);
        motion.moveTo(1, false);
        compare(motion.progress, interrupted);
        motion.advance(1200);
        verify(motion.progress > interrupted && motion.progress < 1);
        motion.advance(1225);
        compare(motion.progress, 1);
        compare(settled.count, 1);
    }

    function test_reducedMotionCancelsQueuedFrames() {
        motion.moveTo(1, false);
        motion.advance(1000);
        motion.moveTo(0, true);
        motion.advance(1016);
        compare(motion.progress, 0);
        verify(!motion.running);
        compare(settled.count, 1);
    }

    function test_unmappedSurfaceReleasesExit() {
        motion.moveTo(1, true);
        settled.clear();
        motion.moveTo(0, false);
        tryCompare(settled, "count", 1, 1500);
        compare(motion.progress, 0);
        verify(!motion.running);
    }
}
