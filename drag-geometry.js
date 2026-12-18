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

// Use total finger travel, not a card-local offset that moves during the drag.
function detachFromPress(startX, startY, pointX, pointY, threshold) {
    return detachReached(Number(pointX) - Number(startX),
                         Number(pointY) - Number(startY), threshold);
}

// Only move content inside the visible layer so Qt keeps receiving callbacks.
function riseOffset(cardHeight, progress) {
    var remaining = 1 - clamp(progress, 0, 1);
    return remaining * Math.max(0, Number(cardHeight) || 0);
}
