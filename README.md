> [!IMPORTANT]
> **Y900 / 8E (SM8750) fork modifications** — maintained by [KIDult2226](https://github.com/KIDult2226) · part of the [Y900 / TB522FU Linux porting hub](https://github.com/KIDult2226/y900-porting).
>
> **通用 / Universal**
> - Tablet virtual keyboard: docked/floating modes, split numeric row, drag-to-detach, resize, 5 pages, manual dismiss persistence, Fcitx5 candidate bar/paging, WeTypeX Shift toggle, reduce-motion transitions, niri text-input geometry.
> - Full-width handwriting and WowType voice input (mic button + live voice strip over `org.wowtype.Input`), with handwriting/keys/clipboard sharing the full keyboard area in both full and split layouts.
> - Compact layer surface: the keyboard window is sized to the painted keyboard bounds (plus the reveal strip) instead of covering the whole output, so the compositor stops paying for a full-screen transparent overlay while the keyboard is mapped.
> - Physical keyboard/cover detection (`keyboard_online` on newer kernels, passive-cover fallback) suppresses automatic opening without disabling manual summon; touch tap helper and Fcitx addon reopen hidden IME, wire handwriting callbacks and retap cursor focus for XWayland Fcitx5.
>
> **Y900 / 8E (SM8750) 专用 / specific**
> - Y900 magnetic keyboard reports power-only nodes when detached; `keyboard_online` distinguishes cover vs communicating keyboard. 3x HiDPI and touch hotplug/drag validated on Y900.
> - Package `dux-plugin-virtualkeyboard-y900.20261218.r9.ge09d36d3-1` (aarch64/x86_64).
>
> **Branch**: `main` (`e09d36d`) · **Release**: [`desktop-2026.12.25.1`](https://github.com/KIDult2226/desktop-env-forks/releases/tag/desktop-2026.12.25.1) · Own Dux plugin repository.

---

## 总览 / Overview

![Y900 分离布局虚拟键盘与 Fcitx5 候选](docs/assets/y900/overview.png)

实机：Lenovo Y900 13"（TB522FU / SM8750）· Arch Linux ARM64 · niri + Dux Shell 2.2.0 · 3840×2560 @120Hz 3× HiDPI · 插件 `dux-plugin-virtualkeyboard-y900.20261218.r9.ge09d36d3-1`。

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
press feedback and haptics. The keyboard floats over the bottom edge by
default. Both thumb panels keep the same size. The gap between them passes
touches through to the focused application or the Dock.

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

The clipboard button replaces the keys with clipboard history without
moving the toolbar, resizing the editor or opening another window. Tap it
again to go back. Handwriting needs a separate recognizer; its drawing area
fills the whole keyboard area across both panels and the split gap, and its
canvas expands with that area instead of staying a thin strip.

In split mode each thumb cluster starts with its number row — left `1 2 3 4 5`
(`! @ # $ %`), right `6 7 8 9 0` (`^ & * ( )`) — exactly like Gboard's tablet
split. Hold a letter or number to see its symbol. Release on the key for the
highlighted choice, slide across the bubble for alternatives (for example
`K` offers `(`, `[` and `{`), or slide outside both areas to cancel.
Swipe on the Space key (either split half or full width) to move the caret
with Left/Right/Up/Down arrow keys; a plain tap still types one space, and a
swipe never leaves a space behind.

On niri each panel uses the desktop blur effect, leaving the center gap
clear to touches. By default the keyboard is a pure overlay with **zero**
bottom reservation in both position modes (fixed at the bottom and floating):
a field near the top (including a browser address bar), an unobstructed field,
or a field touching the keyboard top or only 1–8 px above it never moves or
resizes the keyboard or application. The split keyboard uses the same lift
policy as the full keyboard: both panels and the transparent gap between them
form one keyboard envelope, so a field or popup visible behind the gap is
lifted too. The keyboard itself never moves, resizes, or changes its split gap
to avoid a field; with known field coordinates, when the field really
intersects that envelope (or the candidate bar), the focused window is lifted
visually by only the intersecting amount so the field bottom meets the
keyboard top (including the candidate bar below it). That temporary lift is
absolute (never accumulated), leaves the window size, columns and adjacent
windows unchanged, does not
resize or reflow the app, and never changes focus. It requires niri's
`window_lift` capability (`SetWindowLift`); with an unknown field or an older
compositor the keyboard stays a pure overlay without moving anything. A brief
missing field report is held for 250 ms and then released; hide, window
switch, rotation and the compositor's own auto-clear release the lift, and a
window the user moved is not pulled back. The toolbar fixed/floating button
only chooses the saved position profile and never reserves the work area.
Only the explicit **自动弹出时使用底部专属区域（调整窗口大小）** setting starts
a reserved session for an automatic open; switching position, dragging or
adjusting the keyboard drops that session immediately, and closing returns the
reservation to zero.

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
which piece is missing. Every keyboard surface (overlay, docked, clipboard,
handwriting, voice, adjust and drag) deliberately requests `WlrKeyboardFocus.None`
and has no focusable subpage controls: the injected keys and pointer actions
have to reach the focused application, not the surface that generated them.
Opening/closing the clipboard page, entering adjust mode, dragging the board
or switching pages never takes focus, moves the caret or clears the client
selection; only intentional typing or a tapped clipboard paste changes the
client content. On niri with the `trusted_input_layer` capability the plugin
registers its exact `dms:plugins:virtualKeyboard` surface while shown, so a
pointer press or drag on the keys/clipboard page also keeps an open app
autofill/password popup and text-input focus instead of dismissing the popup;
a click outside the panel mask still goes to the application and behaves
normally. Without both fork capabilities the keyboard stays a non-focusable
overlay and nothing moves or reserves.

When the shell also exposes the IME side of `Fcitx5Service`, a candidate bar
appears above the keys with the preedit text, a horizontally scrollable
candidate strip, page arrows and quick tool buttons; otherwise the card is
just keys. Typing keystrokes that fcitx has to compose (pinyin, kana, …) is
only possible through that backend — `ydotool` types the raw characters.

For engines such as WeTypeX that use a standalone Shift to switch languages,
enable **用 Shift 切换中英文** (`imeSwitchWithShift`). Tap the input method
button on the candidate bar to switch. The regular Shift keys keep their
one-shot uppercase and caps-lock behavior.

Tap `Shift` for one keystroke, or hold it while typing with the other thumb.
Tap `Caps` or double-tap `Shift` to lock uppercase letters, not numbers.
Tap either key to unlock. Holding Shift with Caps on temporarily lowers the
case. This never changes the physical keyboard's Caps Lock state.

## Install

Requires a Dux Shell build with the `virtualkeyboard` capability, or `ydotool`
on `PATH`. Install `focus-rect.py` and `touch-retap.py` next to the QML and
JavaScript files, with Python 3, PyGObject, AT-SPI and python-evdev
(`python-gobject`, `at-spi2-core` and `python-evdev` on Arch). The plugin runs
`focus-rect.py PID WIDTH HEIGHT` with the focused window's niri logical size
and consumes `{"x","y","w","h"}` (content-local logical coordinates) or
`null`. The helper reports rectangles, not typed text, and exits with the
editor session. While an XWayland/Fcitx5 text field is focused and the
keyboard is hidden, the daemon runs `touch-retap.py` read-only to detect a
screen tap and reopen the keyboard; it never grabs the touchscreen.

For XWayland/Fcitx4 clients such as WPS, build and install the bundled
`fcitx-addon/duximefocus.cpp` into `/usr/lib/fcitx5/libduximefocus.so` and
`/usr/share/fcitx5/addon/duximefocus.conf`, then restart Fcitx5. It watches all
eligible Fcitx5 input contexts and broadcasts `org.dux.ImeFocus1.FocusChanged`
and `Retapped` on the session bus, including the frontend and app ID. Native
Wayland contexts are filtered by the virtual-keyboard plugin's persisted app
allowlist before using the FocusIn fallback; the default entry is PiliPlus,
whose Flutter GTK runner may not publish a caret rect until composition starts.
Optional handwriting recognition uses the separate
`dux-handwriting` D-Bus service (`org.fcitx.Fcitx5.Handwriting`).

For this fork install `dux-plugin-virtualkeyboard` from the
[desktop stack](https://github.com/KIDult2226/desktop-env-forks) together
with the matching Dux and niri builds. Enable `virtualKeyboard` in Dux
Settings → Plugins. The plugin settings page has an app-level whitelist for
the native Wayland Fcitx fallback (PiliPlus is enabled by default); its value
is stored in DMS settings and is not replaced by desktop package updates. A
user copy with the same ID can shadow the system plugin in
`/etc/xdg/quickshell/dms-plugins/virtualKeyboard/`.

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

Use the toolbar to switch between a fixed-bottom position and a movable
floating overlay, change layouts, adjust the keyboard or dismiss it. Both
position modes only cover the window; neither reserves the work area. Drag
the upper grip to move the group; drag a fixed keyboard up at least 36 logical
pixels to detach it to the floating profile.

In **Adjust**, tap the left or right panel. Drag the four-way control to
move the panels symmetrically apart or together and up or down. Drag an
edge or corner to resize both panels equally. The top grip moves the pair
without changing the gap. **Reset** previews the recommended size, **Done**
saves it and **Cancel** discards the preview. Landscape and portrait, full
and split layouts, and fixed-bottom and floating positions are saved
separately; adjusting a reserved session drops the reservation for that
session.

When the shell's IME service is available, the candidate bar adds:

| control | effect |
| --- | --- |
| preedit text (left) | what fcitx is currently composing |
| candidate strip | scroll horizontally, tap a candidate to select it |
| `<` / `>` | previous / next candidate page |
| fixed / float | switch between the saved fixed-bottom position and the movable floating overlay; neither reserves work area |
| keyboard / columns icon | full QWERTY ↔ split thumb layout |
| `?123` / `#+=` / `ABC` | numeric and symbol pages, reachable from both layouts |
| IME label | cycle input methods (via fcitx's own switch hotkey) |
| mic icon | start/cancel WowType voice input; while active a full-width strip shows listening/recognizing/done/error, level bars, backend (NPU/CPU), stop and cancel |
| paste icon | open or close clipboard history |
| draw icon | open or close the full-width handwriting area |

The voice control talks to `org.wowtype.Input` on the session bus
(`/org/wowtype/Input`, `org.wowtype.Input1`, methods `VoiceStart`, `VoiceStop`,
`VoiceCancel`, `VoiceStatus`). On systems without that service the strip
reports the unavailable/connection error and offers cancel/close; the mic
button itself stays available so the keyboard matches builds with WowType.

## Layouts

| mode | rows |
| --- | --- |
| full | the original six-row US QWERTY from [`layout-us.js`](layout-us.js) |
| split | left `1 2 3 4 5` / `qwert` / `Caps asdfg` / `Shift zxcv`, right `6 7 8 9 0` / `yuiop` / `ghjkl` / `vbnm Backspace`, plus a bottom row with `?123`, comma, two space halves, period and enter |

The split layout duplicates `g` and `v` on both sides of the gap — that is the
reference tablet layout: either thumb reaches them without crossing the
centre. Each half keeps its own number keys and punctuation pages.

## Settings

`Mod+,` → Plugins → **Virtual Keyboard**:

| setting | default | effect |
| --- | --- | --- |
| Auto-show without a physical keyboard | on | open on a text-input activation or an IME request only while no real keyboard is attached; never at startup, never after the user closed it for the same edit |
| Float by default | on | manual opens default to the floating position; off defaults to fixed at the bottom. Both are zero-reservation overlays |
| Dedicated area on automatic open (resize windows) | off | explicit opt-in: automatic opens reserve the bottom area and keep the older exclusive-edge behaviour; toolbar/position changes, drags and close clear it |
| Layout | Full QWERTY | full or split thumb layout |
| Long press | 350 ms | open the symbol bubble after 200–500 ms |
| Animations | on | key feedback, opening, closing and page transitions; respects reduced motion |
| Haptic feedback | on | pulse the vibrator on key press |
| Haptic strength | 50 % | pulse length on devices with a sysfs vibrator |

## Notes

- Layouts are plain data: rows of `{keytype, label, labelShift, shape,
  keycode}` with keycodes from `linux/input-event-codes.h` — see
  [`layout-us.js`](layout-us.js), [`layout-split.js`](layout-split.js) and
  [`keyboard-pages.js`](keyboard-pages.js).
- Closing the keyboard clears latched modifiers and uncommitted taps.
- Haptics look for `/sys/class/leds/*vibrator*` (or an `aw86927`-style device)
  with a `duration`/`level` file; they fall back to the shell's `haptics`
  capability and otherwise do nothing at all.
- The keyboard opens itself on a text-input activation forwarded by Dux
  (`NiriService.textInputActiveChanged`), on Fcitx5's `org.dux.ImeFocus1`
  broadcast (emitted by the bundled `fcitx-addon/duximefocus.cpp` bridge for
  eligible XWayland/XIM/Fcitx4 clients such as WPS and native Wayland apps
  enabled in the plugin's app_id allowlist), or on Fcitx5's virtual-keyboard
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
- The tablet reference output is 1280×853 logical at 3×. Previous key width,
  height and gap preferences seed the first layout; the old left/right width
  bias is not applied.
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
python3 -B tests/focus-rect.test.py
QT_QPA_PLATFORM=offscreen /usr/lib/qt6/bin/qmltestrunner -input tests -import "$PWD/tests/qmlstubs"
```

Synthetic mouse events are not delivered by the offscreen/minimal Qt
platforms, so `tst_draghandle.qml` drives the same `beginAt`/`updateAt`/
`endDrag` bookkeeping that both input paths call; actual finger delivery is
verified on the tablet. Real surface/layer-shell behaviour (explicit
dedicated-area inset, mask, rotation) needs a compositor and is checked by the
owner.

`tests/lint-qml.sh` defaults to the local shell checkout
(`~/.config/aur-local/dux-shell-local/dux-work/quickshell`) and takes a
different `quickshell/` directory as its only argument. Do not run
`dms qs` to "test" the plugin — that spawns a second shell.

## License

GPL-3.0-only — see [`LICENSE`](LICENSE).
