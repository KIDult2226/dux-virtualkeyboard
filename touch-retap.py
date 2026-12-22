#!/usr/bin/env python3
"""Report short touchscreen taps as a single `tap` line on stdout.

Used by the virtual keyboard only while an IME text field is still focused
and the keyboard is hidden. Some XWayland/Fcitx4 clients do not send a new
focus or cursor-rect update when the user taps the already focused field.

The device is opened read-only and never grabbed; touch input continues to
reach the compositor and applications normally.
"""
import sys
import time

from evdev import InputDevice, ecodes, list_devices


def touch_devices():
    preferred = []
    fallback = []
    for path in list_devices():
        try:
            dev = InputDevice(path)
        except Exception:
            continue
        name = dev.name or ""
        caps = dev.capabilities()
        if name == "NVTCapacitiveTouchScreen":
            preferred.append(dev)
        elif (ecodes.EV_ABS in caps and ecodes.EV_KEY in caps
              and ecodes.ABS_MT_POSITION_X in caps.get(ecodes.EV_ABS, [])
              and ecodes.BTN_TOUCH in caps.get(ecodes.EV_KEY, [])):
            fallback.append(dev)
    return preferred + fallback


def main():
    devices = touch_devices()
    if not devices:
        print("touch-retap: no touchscreen", file=sys.stderr, flush=True)
        return 1
    for dev in devices[1:]:
        dev.close()
    dev = devices[0]
    active = False
    start = 0.0
    sx = sy = x = y = None

    def begin():
        nonlocal active, start, sx, sy, x, y
        if active:
            return
        active = True
        start = time.monotonic()
        sx = sy = x = y = None

    def end():
        nonlocal active
        if not active:
            return
        active = False
        if (time.monotonic() - start <= 0.8
                and (sx is None or abs(x - sx) <= 120)
                and (sy is None or abs(y - sy) <= 120)):
            print("tap", flush=True)

    for event in dev.read_loop():
        if event.type == ecodes.EV_ABS:
            if event.code == ecodes.ABS_MT_POSITION_X:
                if not active:
                    begin()
                x = event.value
                if sx is None:
                    sx = x
            elif event.code == ecodes.ABS_MT_POSITION_Y:
                if not active:
                    begin()
                y = event.value
                if sy is None:
                    sy = y
            elif event.code == ecodes.ABS_MT_TRACKING_ID:
                if event.value >= 0:
                    begin()
                else:
                    end()
        elif event.type == ecodes.EV_KEY and event.code == ecodes.BTN_TOUCH:
            if event.value:
                begin()
            elif event.value == 0:
                end()
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except (KeyboardInterrupt, BrokenPipeError):
        sys.exit(0)
