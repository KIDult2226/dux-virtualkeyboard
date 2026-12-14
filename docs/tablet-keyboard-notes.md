# Tablet keyboard notes (research → decisions)

This file records what was borrowed and what was deliberately not copied.

## Sources

- Denial / Denial Mobile, `compositor/window-layout/src/keyboard_resize.rs`
  (local checkout `~/Projects/denial-src`): keyboard resize steps accept
  pixels or percentages of the **work area**, constrain to minimum/maximum,
  and pull a grown window back inside the work area's right edge.
- Denial Mobile, `plugins/denial_desktop/lib/src/widgets/input_deck/input_deck_keyboard.dart`:
  one recognizer maps every touch to a key band; modifiers and Backspace act
  **on touch-down**, text commits on lift, and a touch can be cancelled
  (`onCancelled`) without leaving a key held. Key metrics are derived from the
  available height with font-size clamps, not fixed pixels.
- Denial Mobile, `plugins/denial_desktop/lib/src/widgets/osk/shell_osk_panel.dart`:
  a single touch recognizer for the whole panel, long-press accents, repeat
  timers, and explicit cancellation.
- Gboard on Pixel Tablet (official): split keyboard is a keyboard-level toggle;
  a floating keyboard is a separate mode; a down-arrow near the space bar hides;
  symbols live behind `?123` / `=\<` and long-press. References:
  <https://support.google.com/googlepixeltablet/answer/13555948>
- iPadOS floating/split keyboard (official): the floating keyboard is moved by
  touching and holding the **More** button (a visible handle), pinched to
  resize, and toggled back to full size; split is a keyboard-level toggle.
  References:
  <https://support.apple.com/en-us/111789>,
  <https://support.apple.com/guide/ipad/use-a-split-keyboard-ipad02663f08/16.0/ipados/16.0>

## What we took

- **A visible, large grab target for moving** rather than a border-only drag
  area (Apple's More handle): a 40 px grip with dots and a label on every
  keyboard card. Touch and mouse share the same scene-coordinate delta logic,
  so the card moving under the finger cannot feed back into the next event.
- **Separate modes, not an outer frame imitation**: split is a key layout
  (`layout-split.js`), floating is a layer-surface mode, and adjusting is a
  third explicit mode with handles. Each has its own state and can be entered
  independently.
- **Number row per thumb cluster** as on Gboard's tablet split: `1–5` on the
  left, `6–0` on the right, with the shifted symbol visible in the corner and
  long-press/Shift producing it.
- **Denial's constraints**: floating placement is clamped to the screen on
  rotation and resize; a detach seed is clamped the same way; keys act on
  touch-down visually while symbol keys defer the choice to release so a
  long-press can still produce the symbol.
- **Cancellation**: a cancelled touch never leaves a key held; a released
  docked grip either detaches or does nothing.

## What we did not copy

- Denial's integrated OSK is full-width and part of the shell; this plugin is
  an overlay that must not take keyboard focus (the injected keys would be
  delivered back to it). Focus and pass-through stay different by design.
- Gboard/iPadOS pinch-to-resize is replaced by explicit edge handles, because
  a layer surface receives no multi-touch pinch gesture guarantee and the
  surface mask would clip a pinch outside the card.
- Denial's per-language XKB tables are not imported; this plugin keeps its
  existing US fiducial table and Fcitx5 candidate path.

## Checkpoints used for this round

1. Layout data: number rows exist on both clusters and are covered by tests.
2. Gate: first activation, manual close, echo, retap, hotplug and setting.
3. Drag geometry: clamp, snap, detach threshold, seeded placement.
4. Animation: key press/rebound, card size, layout switch, adjust overlay,
   show/hide, with reduce-motion off.
5. Docked inset: one reservation above a permanent dock, none for auto-hide.
6. Verification: Node tests, qmllint, offscreen QML execution, qmltestrunner.
