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

    VK.KeyboardSpring {
        id: spring
        surface: fixture.surface
        stiffness: 900
        damping: 52
        positionEpsilon: 0.01
        velocityEpsilon: 0.1
    }

    SignalSpy {
        id: settled
        target: motion
        signalName: "finished"
    }

    SignalSpy {
        id: springSettled
        target: spring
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
        verify(motion.progress > interrupted && motion.progress < 1);
        compare(settled.count, 0);
        for (let i = 1; i <= 80 && motion.running; ++i)
            motion.advance(1225 + i * 16);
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

    function test_springCarriesReleaseVelocityAndSettles() {
        spring.snapTo(0);
        springSettled.clear();
        spring.retarget(100, 400);
        verify(spring.running);
        spring.advance(1000);
        verify(spring.value > 0);
        spring.advance(1016);
        verify(spring.value > 0 && spring.value < 100);
        for (let i = 1; i <= 80 && spring.running; ++i)
            spring.advance(1016 + i * 16);
        compare(spring.value, 100);
        compare(spring.velocity, 0);
        compare(springSettled.count, 1);
    }

    function test_springReverseResetsOpposingVelocity() {
        spring.snapTo(100);
        spring.retarget(0, 0);
        for (let i = 1; i <= 4; ++i)
            spring.advance(1000 + i * 16);
        const before = spring.value;
        verify(before < 100 && before > 0);
        spring.retarget(100, 0);
        compare(spring.value, before);
        compare(spring.velocity, 0);
        spring.advance(1200);
        verify(spring.value > before);
    }
}
