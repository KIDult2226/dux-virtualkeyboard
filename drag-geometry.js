.pragma library

// Pure geometry for moving, snapping and re-detaching the floating keyboard.
// Kept out of QML so the drag rules can be asserted without a compositor.

function clamp(value, minimum, maximum) {
    var number = Number(value);
    if (!isFinite(number))
        number = minimum;
    if (maximum < minimum)
        maximum = minimum;
    return Math.min(maximum, Math.max(minimum, number));
}

// Keep the card completely inside the screen. Used after a drag and whenever
// the screen rotates or the card grows/shrinks (split <-> full, number row).
function clampPosition(x, y, cardWidth, cardHeight, screenWidth, screenHeight) {
    var maxX = Math.max(0, Number(screenWidth) - Math.max(0, Number(cardWidth)));
    var maxY = Math.max(0, Number(screenHeight) - Math.max(0, Number(cardHeight)));
    return {
        x: clamp(x, 0, maxX),
        y: clamp(y, 0, maxY)
    };
}

function snapAxis(value, travel, distance) {
    // Overlapping edge zones would pull even a centred card sideways on release.
    if (travel <= 2 * distance)
        return value;
    if (value <= distance)
        return 0;
    return value >= travel - distance ? travel : value;
}

// Pixel distance at which a released card is considered "thrown" at an edge.
function snapToEdges(x, y, cardWidth, cardHeight, screenWidth, screenHeight, threshold) {
    var position = clampPosition(x, y, cardWidth, cardHeight, screenWidth, screenHeight);
    var distance = Math.max(0, Number(threshold) || 0);
    var maxX = Math.max(0, Number(screenWidth) - Math.max(0, Number(cardWidth)));
    var maxY = Math.max(0, Number(screenHeight) - Math.max(0, Number(cardHeight)));
    position.x = snapAxis(position.x, maxX, distance);
    position.y = snapAxis(position.y, maxY, distance);
    return position;
}

// Dragging the docked grip upwards (mostly vertically) detaches it.
function detachReached(dx, dy, threshold) {
    var up = -Number(dy);
    var distance = Math.max(0, Number(threshold) || 0);
    return up >= distance && up >= Math.abs(Number(dx) || 0);
}

// The detach decision uses the finger's travel from the press, not the card
// lift. The docked surface grows under the press, so a card-local lift can
// exceed the threshold for a short tap; LatinIME/HeliBoard track the pointer
// start and current position for the same reason.
function detachFromPress(startX, startY, pointX, pointY, threshold) {
    return detachReached(Number(pointX) - Number(startX),
                         Number(pointY) - Number(startY), threshold);
}

// --- Docked reveal ---------------------------------------------------------
//
// The docked window keeps its surface exactly on the card's block and never
// moves it: a layer that is moved off the output stops getting frame callbacks
// and freezes the animation clock, and a margin-only change carries no buffer
// damage anyway. The card instead travels inside the surface, clipped by the
// surface's bottom edge, so every frame is a real content change.

// How far below its resting place the card still is, times the remaining
// progress. At progress 0 the card's top sits exactly on the surface's bottom
// edge: no frame is spent traveling through invisible space, so the exposed
// height is progress * cardHeight from the first step of the curve.
function riseOffset(cardHeight, progress) {
    var remaining = 1 - clamp(progress, 0, 1);
    return remaining * Math.max(0, Number(cardHeight) || 0);
}

// The card's top as a distance from the shared bottom edge: the gap it rests
// above, its height and the lift of a drag in progress. The floating window
// consumes this as its own bottom-referenced seed.
function cardTopFromBottom(gap, cardHeight, lift) {
    return (Number(gap) || 0) + (Number(cardHeight) || 0) + (Number(lift) || 0);
}

// The Wayland grab reports motion relative to the press. Never subtract the
// card's new scene y: the docked surface also grows upwards during the grab.
function liftFromPress(initialLift, pressY, pointY) {
    return Math.max(0, initialLift + pressY - pointY);
}

// Horizontal grip drag. The card moves inside a surface that does not move
// sideways, so the offset is clamped to the surface and left alone otherwise.
function clampCardOffset(offset, restX, cardWidth, surfaceWidth) {
    var maxLeft = Math.max(0, (Number(surfaceWidth) || 0) - Math.max(0, Number(cardWidth) || 0));
    var left = clamp((Number(restX) || 0) + (Number(offset) || 0), 0, maxLeft);
    return left - (Number(restX) || 0);
}
