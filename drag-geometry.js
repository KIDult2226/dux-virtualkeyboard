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

// Pixel distance at which a released card is considered "thrown" at an edge.
function snapToEdges(x, y, cardWidth, cardHeight, screenWidth, screenHeight, threshold) {
    var position = clampPosition(x, y, cardWidth, cardHeight, screenWidth, screenHeight);
    var distance = Math.max(0, Number(threshold) || 0);
    var maxX = Math.max(0, Number(screenWidth) - Math.max(0, Number(cardWidth)));
    var maxY = Math.max(0, Number(screenHeight) - Math.max(0, Number(cardHeight)));
    if (position.x <= distance)
        position.x = 0;
    else if (position.x >= maxX - distance)
        position.x = maxX;
    if (position.y <= distance)
        position.y = 0;
    else if (position.y >= maxY - distance)
        position.y = maxY;
    return position;
}

// Dragging the docked grip upwards (mostly vertically) detaches it.
function detachReached(dx, dy, threshold) {
    var up = -Number(dy);
    var distance = Math.max(0, Number(threshold) || 0);
    return up >= distance && up >= Math.abs(Number(dx) || 0);
}

// Where a detached card should land so the grip stays under the finger.
function seededPosition(pointX, pointY, cardWidth, cardHeight, screenWidth, screenHeight, gripHalf) {
    var grip = Math.max(0, Number(gripHalf) || 0);
    return clampPosition(Number(pointX) - Math.max(0, Number(cardWidth)) / 2,
                         Number(pointY) - grip,
                         cardWidth, cardHeight, screenWidth, screenHeight);
}

// One decision per drag update. Expanding the docked surface happens only
// after a small travel (so a tap does not turn the whole screen into an input
// region), and detaching is only possible once it is expanded.
function dragPlan(start, current, expanded, threshold) {
    var dx = Number(current.x) - Number(start.x);
    var dy = Number(current.y) - Number(start.y);
    var distance = Math.sqrt(dx * dx + dy * dy);
    if (!isFinite(distance))
        distance = 0;
    return {
        dx: dx,
        dy: dy,
        expand: expanded !== true && distance >= 6,
        detach: expanded === true && detachReached(dx, dy, threshold)
    };
}
