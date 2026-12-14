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

## Round 2: real Wayland corrections

- **Hide-start semantics.** A hide button now tells the gate at the start of
  the exit animation, not after it. A real retap in those ~110ms clears the
  dismissal and calls `show()` on the still-alive surface, which cancels the
  animation; the old finish cannot close the revived board. Programmatic
  closes (focus loss, hotplug, the daemon's manual IPC path which already
  updated the gate) pass `manual=false` and do not mark an extra dismissal.
- **Input region.** The docked surface used to be a full-width rectangle with
  a dock-sized transparent inset, and the whole rectangle took input. It now
  masks to the card (plus a 64px halo while dragging). The transparent area
  never blocks the dock or the app; the dock is outside the surface entirely.
- **Double reservation removed.** Smithay's `LayerMap::arrange` iterates
  exclusive surfaces and shrinks its remaining zone before positioning each
  one, so a bottom keyboard is placed above an already-reserved bottom dock.
  Calling `SettingsData.dockReservationForEdge(screen, "bottom")` (signature
  verified: ShellScreen + side string) and adding the inset to the surface
  reserved the dock twice. The keyboard surface is now a bottom-anchored,
  full-height layer above the dock; its exclusive zone is only the card block
  it occupies. `dockReservationForEdge` is used only to derive the surface's
  global top for detach coordinates, not for layout.
- **Continuous detach.** The old code destroyed the surface at 36px and
  seeded the new one from the unmoved grip centre. Now the same layer surface
  is a bottom-anchored, full-height zone above the dock; the whole card follows
  the finger with scene deltas (no anchor change, no surface resize, no
  preview capsule), the original touch lives until release/cancel, and the
  floating card lands at the release point. The grip shows "松开悬浮" after
  36px. The surface is bottom-anchored only because a four-anchor surface has
  no implied exclusive edge in Smithay and would stop reserving space.
- **Floating memory.** The settled card top-left is reported to the daemon
  and restored on the next floating open; every reclamp (rotation, size
  change) updates it. A fresh detach seed wins once, then is cleared.

## Round 3: stable surface, rise, exclusive edge

- **Rise, don't drop.** The docked card now starts fully below the surface's
  bottom (behind the dock) and rises to its dock position; hide runs the same
  path downward. The old `bottomMargin +24 -> 0` moved it downward from above
  and was clipped at the top.
- **First map.** `show()` arms a pending reveal; `afterAnimating` /
  `afterRendering` on the backing QQuickWindow start the 150ms rise, with a
  40ms fallback. A LazyLoader-created surface therefore shows progress 0 on its
  first visible frame instead of landing mid-animation. Reduced motion skips
  the wait and sets progress directly.
- **Exclusive edge.** Smithay (`implied_exclusive_edge_for_anchor`) gives a
  surface anchored to both top and bottom **no** exclusive edge, so a
  four-anchor keyboard would silently stop reserving space. The docked surface
  is therefore bottom-anchored only, full height of the remaining zone; its
  exclusive zone is only the card block. The top-bar/dock split is recovered
  for detach coordinates from `screen.height - dockReservation - surface.height`
  and never used to reserve twice.
- **Whole card follows.** The docked surface is the same input surface for the
  entire gesture. The card is positioned with explicit x/y and moved by scene
  deltas; no anchor change, no surface resize, no preview capsule. The grip
  shows "松开悬浮" after 36px. The pointer stays on the card, so no full-screen
  mask is needed; a 64px halo covers the mask-commit lag. The dock remains
  outside the surface and stays clickable.
- **Release.** Only on physical release does the daemon open the floating
  surface, seeded from the final finger point; a fresh seed is consumed once
  and the settled top-left is remembered. Offset defaults or incomplete
  width/height never report a position over the remembered home.
- **Adjust/resize hot path.** The exclusive zone is frozen while the adjust
  overlay is open and updated once on exit; card width/height animate with a
  Behavior otherwise. This avoids a compositor reflow per handle event.
