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
  the exit animation, not after it. A real retap during the slide clears the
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
  it occupies. Detaching does not query the Dock configuration.
- **Continuous detach.** The old code destroyed the surface at 36px and
  seeded the new one from the unmoved grip centre. Now the same layer surface
  is a bottom-anchored, full-height zone above the dock; the whole card follows
  the finger with scene deltas (no anchor change, no surface resize, no
  preview capsule), the original touch lives until release/cancel, and the
  floating card lands at the release point. The grip shows "松开悬浮" after
  36px. The surface is bottom-anchored only because a four-anchor surface has
  no implied exclusive edge in Smithay and would stop reserving space.
- **Floating memory.** Keep the card top relative to the shared bottom edge
  across the initial card-sized layer and the compositor's work-area configure.
  An edge snap glides only after release and stops at the next touch. Only a
  finished drag, hide or mode change saves a position for reopening.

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
  exclusive zone is only the card block. The floating layer reserves nothing.
- **Whole card follows.** The docked surface is the same input surface for the
  entire gesture. The card is positioned with explicit x/y and moved by scene
  deltas; no anchor change, no surface resize, no preview capsule. The grip
  shows "松开悬浮" after 36px. The pointer stays on the card, so no full-screen
  mask is needed; a 64px halo covers the mask-commit lag. The dock remains
  outside the surface and stays clickable.
- **Release.** Only on physical release does the daemon open the floating
  surface. The card retains its horizontal offset from the centre and distance
  from the bottom, without assuming the grip height or the screen origin.
  During resizing and rotation its position is clamped to the usable bounds.
- **Adjust/resize hot path.** The exclusive zone is frozen while the adjust
  overlay is open and updated once on exit; card width/height animate with a
  Behavior otherwise. This avoids a compositor reflow per handle event.

## Round 4: evidence first, the surface stays where it is

The 2.5x seat measured motion, not feel: the docked window's layer surface was
the whole remaining work area (1536x979 logical, 3840x2447 physical at 2.5x,
9.4 Mpx). Every reveal frame moved the full-width card inside it and animated
the card's group opacity, so one frame cost a full-surface scene render, a
full-surface commit, a new input region (the `mask` followed the card) and a
new background-effect region. The evidence was 1-3 presented positions per
160-180 ms for the card against 3-5 per 95 ms for a key press (small damage,
same window). The close's only intermediate frame was 43 px of 446 - one frame
at p~0.9 - and then 83 ms of wallpaper while the surface and its reservation
were already gone.

The first fix (a card-sized surface slid with layer-shell margins, compensating
`exclusiveZone` so `zone + margin` stayed constant) was **wrong on the board**:
the surface started entirely off the output, so the compositor stopped sending
frame callbacks, the Qt animation clock froze at progress 0, and a margin-only
change carries no buffer damage of its own. Result: wallpaper, a correctly
reserved editor (bottom 525) and zero animation frames.

- **Stay on the output.** Layer surfaces only animate while they are composited:
  an off-screen layer gets no frame callbacks and a margin change is not a
  render request. A pure margin slide also cannot hide the card and stay
  visible at the same time, because hiding means leaving the output. So the
  surface keeps a **constant** margin (the gap above the Dock) and a constant
  reservation; it is always fully on screen, and never reaches into the Dock's
  strip.
- **The card moves inside it.** Reveal = the card's y inside the surface, from
  one card plus two gaps below its resting place (so it is clipped away by the
  surface's bottom edge, one gap above the Dock) up to flush. Every frame is a
  real content change of a card-sized surface, which schedules the render that
  also advances the animation and produces a buffer commit with damage.
- **No per-frame side effects.** The input region is the resting card block and
  is static during a reveal; the reservation is the card block and does not
  follow the animated height (a card height change is debounced 180 ms); the
  surface height takes the larger of the card's target and current height, so a
  layout switch animates inside one surface instead of reconfiguring per frame.
  The blur region still follows the card, because it has to, and its update
  rides on the same commit.
- **Cheap frames.** The card's contents are rendered into a layer for the
  duration of the reveal (`cached`), so an animation frame is one composited
  quad over a 4.1 Mpx surface instead of a re-raster of every key over the old
  9.4 Mpx one. The docked card has no opacity animation: the clip does the
  revealing and a fade would defeat the cached layer.
- **One coordinate frame for the detach.** The seed is the card's left and its
  top measured up from the shared bottom edge (`gap + card height + lift`); the
  floating window derives the card's y from its own height, so a work-area
  reconfigure cannot mirror it. Quickshell deletes a hidden window with
  `deleteLater`, so the replacement surface could be arranged while the old
  reservation was still alive; the docked window drops its reservation
  (`releaseReservation`) and the daemon creates the floating surface one
  compositor frame later, with the released card still on screen.
- **Grip and adjust need a taller surface.** A lift and the adjust overlay move
  or grow the card above its resting place, so those two states use a surface
  as tall as the work area (`tallSurface`). Both are entered by a press or a
  toolbar tap, never by the reveal. On niri, the touch grab retains the
  surface origin from the press. Measure both axes from that press and add
  the lift at the start of the gesture. Recomputing the pointer relative to
  the raised surface counts the resize as travel. Hand off the card edges,
  not the centre of the grip; this also preserves off-centre grabs.

## Round 5: the card-sized frame costs 60-100 ms, so animate a quad

`open71` on the 2.5x board (Mesa -4, DMS `aa8662dc`, niri `a6cb51e0`) is the
measured baseline this round starts from:

| test | result |
| --- | --- |
| open | card top 976 -> 530, one intermediate (586) held for 3 recorded frames |
| close | 530 -> 976, one intermediate (822) held for 3 |
| press | 3 rise / 11 fall frames over the same 95 ms window |
| layout full <-> split | card width 1489.9 -> 967.7 with **0** intermediates in both directions |
| adjust open | dim 12.8 luma, 0 intermediates |
| adjust resize / done | the tap never reached the handle (input region) |

A key press and a whole-card move differ only in damaged area and draw count,
and the ratio (14 ms vs 60-100 ms) is per-draw, not per-pixel: the grid is
~66 key fills plus ~130 glyphs, and a card-sized scene re-raster is 60-100 ms.
Animations run on the wall clock, so an 150-180 ms curve finishes inside one or
two of those frames - that is the "two frames", not a missing commit.

- **Warm the layer, then animate it.** `cached` (the card's layer) used to be
  enabled at `startReveal()`, so the first animated frame both rendered the
  card into the texture and reported progress 0.87 of 180 ms. Now the layer is
  enabled for the pending frame, which parks the card at its resting place at
  1% opacity (`warmPose`): invisible, but inside the surface, so that frame is
  where the texture is rendered. Every frame after it is one quad.
- **Warm the exit too.** `hide()` marks the gate immediately and starts a
  `hidePending` frame; the 160 ms curve starts on the next rendered frame, when
  the parked card is already in its layer. The close is therefore ~16-100 ms
  later than the tap and smooth instead of one frame.
- **The rise starts on the edge.** `riseOffset` no longer adds two gaps: the
  card's top starts exactly on the surface's bottom edge, so the exposed height
  is `progress * cardHeight` and no frame is spent in invisible space.
- **A tall card is reachable.** The input region was the resting block even
  when the card was glued to the bottom of a tall surface (adjust mode, a
  lift), which left the lower part of the card - both bottom adjust handles and
  the done button - outside it. Tall states now publish the card's own rect;
  the reveal keeps the static resting block.
- **Resizing: keep the geometry, drop the glyphs.** A split/full change
  re-lays out every key on every frame, and `playTransition`'s full-grid fade
  and 1.5% pop added a second card-sized repaint to each of those frames.
  Layout changes no longer fade (the resize is the transition); page changes
  keep the fade (their card size does not move). During a resize the glyphs are
  hidden, the card is `clip`ped so re-centred content cannot paint outside the
  frame, and the width/height Behaviors run 220 ms with `InOutCubic` so the
  distance is spread evenly over the frames instead of being spent by the first
  one.
- **Adjust overlay.** Its fade covers the whole board and its first frame also
  renders the key grid into the grid's layer, so 120 ms completed inside that
  frame. 240 ms leaves the rest of the curve at frame rate.
- **Remaining costs, not hidden.** Handing the card back from its layer when
  the reveal ends re-rasters it once (~60-100 ms, static, the user is not
  typing yet). A layout resize still re-rasters the card per frame; it is the
  one motion on this board that is stepped rather than fluid, and it is kept
  only because the alternative is an instant swap.

## Round 6: no glyph muting, the layer does the work

`motion72` (plugin `vk72`) showed the layout switch at 6 intermediates, the
adjust fade at 4 and done at 3, but open 3 positions (hold 3), close 2
(hold 7), press rise 0 and the resize drag with no tracking frames.

- **Glyphs stay.** Dropping the key labels for a resize is gone. A resize now
  puts the card in its layer (`layer.enabled` while the width/height Behavior
  runs, 150 ms as before), so the frame and the centred grid are one scaled
  quad per step; the grid is fitted into the animating frame with a uniform
  scale instead of being re-laid out and re-rastered per frame.
- **The exit's warm frame now carries damage.** Enabling the layer is not a
  visible change, so the pending frame rendered nothing, `afterRendering` never
  fired and the 40 ms fallback started the curve - whose first frame then paid
  the layer render (117 ms for one position in `motion72`). `hide()` now shifts
  the parked card by half a pixel (`cardNudge`) for that frame; the open's warm
  pose likewise leaves one pixel of the card's top edge inside the surface
  instead of an opacity trick, so neither path needs an opacity node on the
  card.
- **A dead blur is still work.** With `popupTransparency` at 1.0 the card is
  opaque and the shell draws no blur, but the `WindowBlur` region still
  followed the card's y every frame, dirtying a card-sized area for nothing.
  Its geometry now tracks the card only when `card.color.a < 1`.
- `clip: true` on the card was dropped again (it came with the glyph muting and
  is the only change left on the press path, where `motion72` lost the press
  rise); the resize fit scale keeps the grid inside the frame without it.
