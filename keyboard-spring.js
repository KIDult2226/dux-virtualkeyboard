.pragma library

// Shared damped-spring model for keyboard reveal and drag settle. The preset is
// slightly underdamped (ratio 0.95) so both motions finish on the same curve.
const stiffness = 1000;
const dampingRatio = 0.95;
const damping = 2 * dampingRatio * Math.sqrt(stiffness);
const mass = 1;
const positionEpsilon = 0.003;
const velocityEpsilon = 0.5;
const velocityWindowMs = 100;

// Closed-form coefficients for a damped oscillator, matching SpringMath.js.
function coefficients(stiffness, damping, mass, seconds) {
    if (!isFinite(seconds) || !isFinite(stiffness) || !isFinite(damping) || !isFinite(mass))
        return [0, 0, 0, 0];
    if (seconds <= 0)
        return [1, 0, 0, 1];

    const inverseMass = 1 / Math.max(0.001, mass);
    const omegaSquared = Math.max(0, stiffness) * inverseMass;
    const decay = Math.max(0, damping) * inverseMass / 2;
    const discriminant = decay * decay - omegaSquared;
    const tolerance = 1e-10 * Math.max(1, omegaSquared);
    if (discriminant > tolerance) {
        const root = Math.sqrt(discriminant);
        const slow = -omegaSquared / (decay + root);
        const fast = -decay - root;
        const slowExp = Math.exp(slow * seconds);
        const fastExp = Math.exp(fast * seconds);
        const divisor = slow - fast;
        const b = (slowExp - fastExp) / divisor;
        return [(-fast * slowExp + slow * fastExp) / divisor, b, -omegaSquared * b, (slow * slowExp - fast * fastExp) / divisor];
    }

    const envelope = Math.exp(-decay * seconds);
    let cosine = 1;
    let sine = seconds;
    if (discriminant < -tolerance) {
        const frequency = Math.sqrt(-discriminant);
        cosine = Math.cos(frequency * seconds);
        sine = Math.sin(frequency * seconds) / frequency;
    }
    const b = envelope * sine;
    return [envelope * cosine + decay * b, b, -omegaSquared * b, envelope * cosine - decay * b];
}

// Advances one state by seconds and returns [value, velocity, settled].
function step(value, velocity, target, springStiffness, springDamping, springMass, seconds, posEpsilon, velEpsilon) {
    const matrix = coefficients(springStiffness, springDamping, springMass, seconds);
    const displacement = value - target;
    const nextValue = target + matrix[0] * displacement + matrix[1] * velocity;
    const nextVelocity = matrix[2] * displacement + matrix[3] * velocity;
    if (Math.abs(target - nextValue) <= posEpsilon && Math.abs(nextVelocity) <= velEpsilon)
        return [target, 0, true];
    return [nextValue, nextVelocity, false];
}

// Pointer velocity from recent {x, y, time} drag samples, in units per second.
function dragVelocity(samples, now, windowMs) {
    const kept = samples.filter(sample => now - sample.time < windowMs);
    if (kept.length < 2)
        return { "x": 0, "y": 0 };
    const span = kept[kept.length - 1].time - kept[0].time;
    if (span <= 0)
        return { "x": 0, "y": 0 };
    return {
        "x": (kept[kept.length - 1].x - kept[0].x) / span * 1000,
        "y": (kept[kept.length - 1].y - kept[0].y) / span * 1000
    };
}
