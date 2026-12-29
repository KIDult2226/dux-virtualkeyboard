import assert from "node:assert/strict";
import test from "node:test";
import { loadQmlJs } from "./qmljs.mjs";

const Spring = loadQmlJs("keyboard-spring.js", [
    "stiffness", "damping", "dampingRatio", "mass",
    "positionEpsilon", "velocityEpsilon", "velocityWindowMs",
    "coefficients", "step", "dragVelocity"
]);

test("shared preset is one slightly underdamped spring", () => {
    const ratio = Spring.damping / (2 * Math.sqrt(Spring.stiffness * Spring.mass));
    assert.ok(Math.abs(ratio - 0.95) < 1e-12);
    assert.equal(Spring.dampingRatio, 0.95);
    const c = Spring.coefficients(Spring.stiffness, Spring.damping, Spring.mass, 0);
    assert.deepEqual(c, [1, 0, 0, 1]);
});

test("step matches the analytic oscillator and settles", () => {
    let value = 0;
    let velocity = 0;
    let settled = false;
    for (let i = 0; i < 200 && !settled; ++i) {
        const next = Spring.step(value, velocity, 100, Spring.stiffness, Spring.damping, Spring.mass,
                                 0.016, Spring.positionEpsilon, Spring.velocityEpsilon);
        value = next[0];
        velocity = next[1];
        settled = next[2];
    }
    assert.equal(settled, true);
    assert.equal(value, 100);
    assert.equal(velocity, 0);
});

test("step preserves initial velocity through the closed form", () => {
    const matrix = Spring.coefficients(900, 52, 1, 0.016);
    const expectedValue = 100 + matrix[0] * -100 + matrix[1] * 400;
    const expectedVelocity = matrix[2] * -100 + matrix[3] * 400;
    const next = Spring.step(0, 400, 100, 900, 52, 1, 0.016, 0.01, 0.1);
    assert.ok(Math.abs(next[0] - expectedValue) < 1e-9);
    assert.ok(Math.abs(next[1] - expectedVelocity) < 1e-9);
});

test("dragVelocity filters stale samples and keeps the gesture window", () => {
    const samples = [
        { x: 0, y: 0, time: 0 },
        { x: 60, y: -30, time: 30 },
        { x: 90, y: -45, time: 40 }
    ];
    const v = Spring.dragVelocity(samples, 45, 100);
    assert.equal(v.x, 2250);
    assert.equal(v.y, -1125);
    assert.deepEqual(Spring.dragVelocity(samples, 200, 100), { x: 0, y: 0 });
    assert.deepEqual(Spring.dragVelocity(samples.slice(0, 1), 45, 100), { x: 0, y: 0 });
});
