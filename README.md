> [!IMPORTANT]
> **Y900 / 8E (SM8750) fork modifications** — maintained by [KIDult2226](https://github.com/KIDult2226) · part of the [Y900 / TB522FU Linux porting hub](https://github.com/KIDult2226/y900-porting).
>
> **通用 / Universal**
> - Tablet virtual keyboard: docked/floating modes, split numeric row, drag-to-detach, resize, manual dismiss persistence, Fcitx5 candidate bar/paging, WeTypeX Shift toggle, reduce-motion transitions.
> - Physical keyboard detection and automatic soft-keyboard suppression without disabling manual summon.
>
> **Y900 / 8E (SM8750) 专用 / specific**
> - Y900 magnetic keyboard reports power-only nodes when detached; `keyboard_online` distinguishes cover vs communicating keyboard. 3x HiDPI and touch hotplug/drag validated on Y900.
> - Y900 package `dux-plugin-virtualkeyboard-0.0.0.r41.g5674f038-9-aarch64`.
>
> **Branch**: `integration/desktop` · **Release**: [`y900-20261218`](https://github.com/KIDult2226/dux-virtualkeyboard/releases/tag/y900-20261218) · Own Dux plugin repository.

---

## 总览 / Overview

![Y900 分离布局虚拟键盘与 Fcitx5 候选](docs/assets/y900/overview.png)

实机：Lenovo Y900 13"（TB522FU / SM8750）· Arch Linux ARM64 · niri + Dux Shell 2.0 · 3840×2560 @120Hz 3× HiDPI · 插件 `dux-plugin-virtualkeyboard-0.0.0.r41.g5674f038-9-aarch64`。

### 一眼看懂有什么改变 / At a glance

| 方面 | 上游原版 | Y900 / 本 fork |
| --- | --- | --- |
| 形态 | 仅停靠全键盘 | 停靠/悬浮双形态，分离式拇指布局 + 每侧数字行；拖动/上滑脱离，间隙与高度可调 |
| 页面 / 输入 | 基础字母 | 5 页（`?123` / `#+=` / `，。` / `∑` / `😊`）、多指 rollover、Shift/Ctrl/Alt 锁存、剪贴板历史、手写钩子 |
| 输入法 | — | Fcitx5 预编辑/候选栏/翻页；WeTypeX Shift 切换中英文 |
| 实体键盘 | — | 磁吸/实体键盘检测自动抑制软键盘，仍可手动唤起；Y900 `keyboard_online` 区分充电触点与通信键盘 |
| 设备适配 | — | Y900 3× HiDPI、触控热插拔与拖拽验证；`dux-plugin-virtualkeyboard` 包 |

### GIF 演示 / Demos

| 功能 | 演示 |
| --- | --- |
| 触摸输入拼音 `nihao` → Fcitx5 候选选择 `你好` → 符号页 | ![Touch type and candidate](docs/assets/y900/demo-open-type.gif) |
| 悬浮 / 停靠形态（实机状态） | ![Floating and docked](docs/assets/y900/demo-float-dock.gif) |

---

# virtualKeyboard

A tablet-grade on-screen keyboard for
[Dux Shell](https://github.com/duxlabs-dev/dux-shell), grown out of the
[end-4](https://github.com/end-4)
[dots-hyprland](https://github.com/end-4/dots-hyprland) keyboard: an IME
candidate bar on top of the keys, a Gboard-style split thumb layout with a
number row on each thumb next to the classic full QWERTY, multi-touch rollover,
press ripples and haptics. It docks to the bottom of the screen above a
persistent DMS dock, types into whatever has focus, and pins out into a movable
window when the docked position is in the way. Drag the grip with touch, pen
or mouse. Pulling a docked keyboard upwards detaches it at the release point;
on a nearly full-width keyboard, lifting it does not snap it sideways.

![the docked keyboard](screenshots/docked.png)

Pin it to switch to a movable overlay that leaves keyboard focus with the app:

![the pinned floating keyboard](screenshots/floating.png)

## Credits

The design is [end-4](https://github.com/end-4)'s, from
[dots-hyprland](https://github.com/end-4/dots-hyprland) (GPL-3.0) — the
layout, the key shapes, the docked card and the pin-to-float idea are all
theirs, and this plugin's US QWERTY table is a port of their `layouts.js`
"English (US)" entry. Their dotfiles are worth a look regardless of whether
you run DMS.

Porting their tables makes this plugin a derivative work, which is why this
repo is GPL-3.0 rather than MIT.

## Pages, clipboard, split adjustment and IME inset

Beyond letters, the keyboard cycles through five pages: `?123` numbers,
`#+=` ASCII symbols, `，。` CJK punctuation, `∑` math and `😊` emoji. CJK
punctuation is sent as normal keystrokes (with Shift held where a US layout
needs it), so fcitx still applies its fullwidth punctuation conversion.
Emoji and unicode-only math symbols cannot be expressed as keycodes; those
keys put the glyph on the clipboard and send the paste chord.

The clipboard button opens a history strip backed by DMS's clipboard service
(`clipboard.getHistory` / `copyEntry` / `deleteEntry`): tap an entry to paste
it, delete entries, refresh. A handwriting strip collects strokes and exposes
a `recognizer(payload, callback)` hook; when no recognizer is installed it says
so explicitly instead of inventing text.

In split mode each thumb cluster starts with its number row — left `1 2 3 4 5`
(`! @ # $ %`), right `6 7 8 9 0` (`^ & * ( )`) — exactly like Gboard's tablet
split. Tap types the digit; hold for 420 ms (or hold Shift) types the symbol.
The gap between the thumb clusters is draggable: horizontal drag moves the gap
(widening one side, narrowing the other), vertical drag changes its width. The
key-height slider scales the whole board. Both settings persist in the plugin's
data and are also editable in the plugin settings page.

The docked keyboard sits **above** a persistent DMS dock and reserves the
bottom of the screen through its layer surface's `exclusiveZone`, so niri
shrinks the tiled area instead of letting the keyboard cover the focused input
line. Smithay arranges exclusive surfaces in order inside the remaining zone
(`LayerMap::arrange`), so a bottom keyboard is placed above an already
reserved bottom dock; the plugin does **not** add the dock thickness a second
time. The reservation is the card block plus its gap and does not follow the
card's height while it animates, so a layout switch reflows the editor once, not
once per frame. The dock stays visible and touchable below, and the keyboard surface's
input region is only its card (the transparent padding passes through). The
floating variant keeps `exclusiveZone` at 0 and stays an overlay.
Enable **Dock on automatic open** (`dockOnAutoShow`) to reserve space for
the editor even if you normally use a floating keyboard. The pin button
still works during editing. Automatic docking does not change where the
next manually opened keyboard appears; the grip detaches an automatic dock
just as it does a manual one.

## How it types

Keys are injected as raw Linux input events, not as Wayland text input. That
means it types into anything the focused window would accept from a physical
keyboard — terminals, games, password prompts, `Ctrl`/`Alt` combos included —
rather than only into applications that implement a text-input protocol.

Two backends exist, picked at load time from the shell's capabilities:

| backend | when | what |
| --- | --- | --- |
| Wayland virtual keyboard | the shell advertises the `virtualkeyboard` capability | keys go through `zwp_virtual_keyboard_v1`; no extra daemon, no `ydotool` |
| [ydotool](https://github.com/ReimuNotMoe/ydotool) | no capability, but `ydotool` is on `PATH` | `ydotool key <code>:1` / `:0` |

With neither available the plugin still loads, but the startup check tells you
which piece is missing. On the virtual-keyboard backend the docked surface
deliberately does **not** take keyboard focus: the injected keys have to reach
the focused application, not the overlay that generated them.

When the shell also exposes the IME side of `Fcitx5Service`, a candidate bar
appears above the keys with the preedit text, a horizontally scrollable
candidate strip, page arrows and quick tool buttons; otherwise the card is
just keys. Typing keystrokes that fcitx has to compose (pinyin, kana, …) is
only possible through that backend — `ydotool` types the raw characters.

For engines such as WeTypeX that use a standalone Shift to switch languages,
enable **用 Shift 切换中英文** (`imeSwitchWithShift`). Tap the input method
button on the candidate bar to switch. The regular Shift keys keep their
one-shot uppercase and caps-lock behavior.

Modifiers latch rather than requiring two hands: tapping `Shift` arms it for
the next key, tapping it twice in quick succession caps-locks it, and `Ctrl`,
`Alt` and `Menu` stay held until pressed again or until the keyboard closes.
Number and symbol keys print their shifted character in the corner, the way a
physical keycap does. Every key also does multi-touch rollover — a left thumb
can hold `Shift` or a letter while the right thumb presses another key — and a
press ripple plus (on hardware that has one) a vibrator pulse.

## Install

Requires a Dux Shell build with the `virtualkeyboard` capability, or `ydotool`
on `PATH`. The plugin itself is QML and JavaScript — no build step, and it
references no path above its own root.

For this fork install `dux-plugin-virtualkeyboard` from the
[desktop stack](https://github.com/KIDult2226/desktop-env-forks) together
with the matching Dux and niri builds. Enable `virtualKeyboard` in Dux
Settings → Plugins. A user copy with the same ID can shadow the system
plugin in `/etc/xdg/quickshell/dms-plugins/virtualKeyboard/`.

The plugin registry and the Nix example below refer to the upstream plugin,
not this fork. For automatic opening use a Wayland input method such as
Fcitx5 and an application supporting text-input-v3.

### ydotool (fallback only)

Only needed on shells without the `virtualkeyboard` capability. Install
`ydotool` from your distro (`ydotool` on Arch and Fedora,
`ydotool` + `ydotoold` on Debian/Ubuntu), then start its daemon:

```bash
systemctl --user enable --now ydotool     # or `ydotoold` — the unit name varies
```

Some distros ship `ydotoold` as a *system* service instead, with its socket at
a fixed path. When it is not the default `$XDG_RUNTIME_DIR/.ydotool_socket`,
point `YDOTOOL_SOCKET` at the real one **in the environment DMS itself runs
in** — the plugin spawns plain `ydotool`, which reads that variable:

```bash
systemctl --user set-environment YDOTOOL_SOCKET=/run/ydotoold.socket
```

Check it works before blaming the plugin:

```bash
ydotool key 30:1 30:0   # types `a` into the focused window
```

### NixOS, via home-manager

```nix
# flake.nix
inputs.dux-plugins.url = "github:sitolam/dux-plugins";
```

```nix
programs.dank-material-shell.plugins.virtualKeyboard = {
  enable = true;
  src = inputs.dux-plugins.packages.${pkgs.system}.virtualkeyboard;
};

programs.ydotool.enable = true;   # system-level: starts ydotoold

# ydotoold's socket is not the per-user default, so tell DMS where it is.
systemd.user.services.dms.Service.Environment = [
  "YDOTOOL_SOCKET=/run/ydotoold.socket"
];
```
## Using it

The plugin has no default keybind — it exposes IPC verbs, and your compositor
decides what opens it:

```bash
dms ipc call virtualKeyboard toggle
dms ipc call virtualKeyboard open
dms ipc call virtualKeyboard close
dms ipc call virtualKeyboard layout split   # or `full`
```

`dms ipc call virtualKeyboard layout` with no argument flips between the two
layout modes.

**niri** — `~/.config/niri/config.kdl`:

```kdl
binds {
    Mod+Shift+K { spawn "dms" "ipc" "call" "virtualKeyboard" "toggle"; }
}
```

**Hyprland** — `~/.config/hypr/hyprland.conf`:

```conf
bind = SUPER SHIFT, K, exec, dms ipc call virtualKeyboard toggle
```

There is also an optional DankBar pill (enable the plugin's widget in
`Mod+,` → DankBar): a keyboard icon that lights up while the keyboard is
open and toggles it on click. This is also a manual entry point for apps
that do not expose an editing state to the compositor.

The two buttons on the left edge of the card are **pin** and **hide**:

| button | effect |
| --- | --- |
| pin | swap between docked at the bottom and a floating window |
| hide | close the keyboard (`Escape` does the same while docked with ydotool) |

Use the wide grip at the top of the card to move a floating keyboard with
touch, pen or mouse; it is a real drag handler (not a synthesized mouse click),
a small halo around the card remains input-active while the grip is held, and the card is
clamped to the screen on rotation and after a split/full size change. Release
near an edge to snap to it. The floating card remembers its last position and
reopens there. On the docked card the same grip detaches it: the card follows your finger
with no preview capsule and the original touch stays alive until release. The
docked surface is only as tall as the card and never leaves the work area; the
card moves inside it and is clipped by its bottom edge. The grip changes to "松开悬浮" once 36 px of upward travel is
reached; release and the floating card appears at the same card edge, release
lower and the card animates back to the dock. The docked surface is
bottom-anchored and only the card is in its input region, so the dock below
stays clickable and the app behind the transparent area is not blocked. In
adjustment mode you can also drag inside the frame. The panel is a
non-focusing layer surface, not a tiled application window.

Keys start their press colour/ripple on touch-down and spring back on release.
Show and hide slide the card up from behind the dock inside a card-sized
surface that stays on screen, so the intermediate positions are actually
presented on a 2.5x screen instead of being lost to a workspace-sized repaint;
layout/split switches and the adjust overlay also use short real intermediate
frames. Turning off **Animations** (or DMS's global reduce-motion
setting) makes them immediate without changing behaviour.

When the shell's IME service is available, the candidate bar adds:

| control | effect |
| --- | --- |
| preedit text (left) | what fcitx is currently composing |
| candidate strip | scroll horizontally, tap a candidate to select it |
| `<` / `>` | previous / next candidate page |
| pin icon | same dock/float swap as the card button |
| keyboard / columns icon | full QWERTY ↔ split thumb layout |
| `?123` / `#+=` / `ABC` | numeric and symbol pages, reachable from both layouts |
| IME label | cycle input methods (via fcitx's own switch hotkey) |
| paste icon | `clipboard.sendPaste` when the shell has the clipboard capability |

All toolbar targets are at least 40 px.

## Layouts

| mode | rows |
| --- | --- |
| full | the original six-row US QWERTY from [`layout-us.js`](layout-us.js) |
| split | left `1 2 3 4 5` / `qwert` / `asdfg` / `Shift zxcv`, right `6 7 8 9 0` / `yuiop` / `ghjkl` / `vbnm Backspace`, plus a bottom row with `?123`, comma, two symmetric space halves, period and enter |

The split layout duplicates `g` and `v` on both sides of the gap — that is the
reference tablet layout: either thumb reaches them without crossing the
centre. The gap is a percentage of the keyboard width (8 % by default,
adjustable 2–20 %). Numeric and symbol pages are full-width in both modes.

## Settings

`Mod+,` → Plugins → **Virtual Keyboard**:

| setting | default | effect |
| --- | --- | --- |
| Auto-show without a physical keyboard | on | open on a text-input activation or an IME request only while no real keyboard is attached; never at startup, never after the user closed it for the same edit |
| Float by default | off | open as a floating window rather than docked |
| Dock on automatic open | off | start each automatic open at the bottom without changing the manual mode |
| Layout | Full QWERTY | full or split thumb layout |
| Split centre gap | 8 % | width of the gap between the thumb clusters |
| Animations | on | Key press/rebound, show/hide and layout transitions. Opening, closing and resizing advance after each frame swap. Disable animations or use DMS reduce-motion for immediate changes. |
| Haptic feedback | on | pulse the vibrator on key press |
| Haptic strength | 50 % | pulse length on devices with a sysfs vibrator |

## Notes

- Layouts are plain data: rows of `{keytype, label, labelShift, shape,
  keycode}` with keycodes from `linux/input-event-codes.h` — see
  [`layout-us.js`](layout-us.js), [`layout-split.js`](layout-split.js) and
  [`keyboard-pages.js`](keyboard-pages.js).
- Modifiers held by the keyboard are released when it closes, when the window
  is swapped dock↔float, and when the surface is torn down, so a crash or a
  hasty `close` cannot leave `Ctrl` stuck down.
- Haptics look for `/sys/class/leds/*vibrator*` (or an `aw86927`-style device)
  with a `duration`/`level` file; they fall back to the shell's `haptics`
  capability and otherwise do nothing at all.
- The keyboard opens itself on a text-input activation forwarded by Dux
  (`NiriService.textInputActiveChanged`) or on Fcitx5's virtual-keyboard
  request, but only when no physical keyboard is attached and the setting
  above allows it. Connecting a keyboard closes only an automatically opened
  board; a manual one stays, and manual open/toggle/pill always works.
  Disconnecting a keyboard merely lifts the suppression — it does not pop the
  keyboard. Closing it by hand suppresses duplicate IME requests. A new
  activation or a deliberate retap can reopen it. Hotplug is event-driven
  (`udevadm monitor`), never polled, and startup opens nothing.
  The hide button marks the manual close as soon as the exit animation starts,
  so a retap during the slide reverses it instead of being swallowed; the
  old window's finish cannot close the revived one.
- Dux also offers `NiriService.textInputRetapped()` (no arguments) when the
  same text field is tapped again with a real touch or primary click. The
  plugin consumes it through a `Connections` with `ignoreUnknownSignals`, so
  an older shell simply does not emit it. A retap clears the manual dismissal
  for that edit and runs the normal automatic gate again — this is how a
  keyboard closed by hand reopens on the next tap without faking a focus
  bounce, and it is distinct from Fcitx5's empty-preedit echo, which only
  cancels a pending open.
- The tablet reference configuration this layout is tuned for: 1536×1024
  logical @2.5, `pinnedOnStartup=true`, `dockOnAutoShow=true`,
  `layoutMode=split`, `gapPercent=17`, `splitOffsetPercent=-6`,
  `keyWidthPercent=116`, `keyHeightPercent=115`, with a permanent compact
  bottom dock (`iconSize=32`, `spacing=6`). Automatic opens dock above that
  dock; the grip detaches them with one upward drag.
- Design research (Denial/Denial Mobile, Gboard, iPadOS) and the checkpoints
  used for this round are recorded in
  [`docs/tablet-keyboard-notes.md`](docs/tablet-keyboard-notes.md).

On a Lenovo Yoga Tab the keyboard node can remain registered even when only
a magnetic cover is attached. With a driver that exposes `keyboard_online`,
only keyboard traffic since the last attachment counts. Older drivers can
report whether the port is powered but cannot distinguish a passive case.
Add these bindings to niri to refresh the connection state on each edge:

```kdl
switch-events {
    tablet-mode-on  { spawn "dms" "ipc" "call" "virtualKeyboard" "rescanKeyboards"; }
    tablet-mode-off { spawn "dms" "ipc" "call" "virtualKeyboard" "rescanKeyboards"; }
}
```

This does not change the desktop layout. A connected USB or Bluetooth
keyboard still suppresses automatic opening. Check with
`dms ipc call virtualKeyboard keyboardNames`.

## Development

```bash
node --test tests/*.test.mjs   # pure-JS layout, paging, backend, haptics, gate, drag geometry tests
tests/lint-qml.sh              # qmllint against the shell's import paths
QT_QPA_PLATFORM=offscreen /usr/lib/qt6/bin/qmltestrunner -platform offscreen -input tests/tst_draghandle.qml
QT_QPA_PLATFORM=offscreen /usr/lib/qt6/bin/qmltestrunner -input tests/tst_keyboardmotion.qml
```

The QML suites still run under `qmltestrunner`:

```bash
qmltestrunner -input tests/tst_keyshape.qml
qmltestrunner -input tests/tst_layout_us.qml
```

Synthetic mouse events are not delivered by the offscreen/minimal Qt
platforms, so `tst_draghandle.qml` drives the same `beginAt`/`updateAt`/
`endDrag` bookkeeping that both input paths call; actual finger delivery is
verified on the tablet. Real surface/layer-shell behaviour (dock inset, mask,
rotation) needs a compositor and is checked by the owner.

`tests/lint-qml.sh` defaults to the local shell checkout
(`~/.config/aur-local/dux-shell-local/dux-work/quickshell`) and takes a
different `quickshell/` directory as its only argument. Do not run
`dms qs` to "test" the plugin — that spawns a second shell.

## License

GPL-3.0-only — see [`LICENSE`](LICENSE).
