#!/usr/bin/env python3
"""Wake UT display via Unity.Screen D-Bus when huawei,ts_kit is touched while blanked."""
import glob
import os
import struct
import subprocess
import time

BRIGHTNESS_PATH = "/sys/devices/platform/hisi_fb.524289/leds/lcd_backlight0/brightness"
EVENT_FMT = "QQHHi"
EVENT_SIZE = struct.calcsize(EVENT_FMT)
COOLDOWN_SEC = 1.5

def find_touch_event():
    for name_path in sorted(glob.glob("/sys/class/input/event*/device/name")):
        try:
            with open(name_path, "r") as f:
                if "ts_kit" in f.read():
                    ev = name_path.split("/")[4]
                    return f"/dev/input/{ev}"
        except OSError:
            pass
    return "/dev/input/event3"

def enable_ts_wakeup():
    for p, val in (
        ("/sys/touchscreen/wakeup_gesture_enable", "1"),
        ("/sys/touchscreen/easy_wakeup_gesture", "1"),
    ):
        try:
            with open(p, "w") as f:
                f.write(val)
        except OSError:
            pass

def is_display_off():
    try:
        with open(BRIGHTNESS_PATH, "r") as f:
            return int(f.read().strip() or "0") == 0
    except OSError:
        return False

def wake_display():
    r = subprocess.run(
        ["busctl", "call", "com.canonical.Unity.Screen",
         "/com/canonical/Unity/Screen", "com.canonical.Unity.Screen", "keepDisplayOn"],
        capture_output=True, text=True, timeout=3
    )
    parts = r.stdout.strip().split()
    if r.returncode == 0 and len(parts) >= 2 and parts[0] == "i":
        subprocess.run(
            ["busctl", "call", "com.canonical.Unity.Screen",
             "/com/canonical/Unity/Screen", "com.canonical.Unity.Screen",
             "removeDisplayOnRequest", "i", parts[1]],
            capture_output=True, timeout=3
        )

def main():
    enable_ts_wakeup()
    dev = find_touch_event()
    last_wake = 0.0
    with open(dev, "rb", buffering=0) as f:
        while True:
            buf = f.read(EVENT_SIZE)
            if len(buf) < EVENT_SIZE:
                time.sleep(0.1)
                continue
            _, _, etype, ecode, eval_ = struct.unpack(EVENT_FMT, buf)
            is_press = (etype == 1 and ecode in (330, 59) and eval_ == 1) or (
                etype == 3 and ecode == 57 and eval_ >= 0
            )
            if not is_press:
                continue
            now = time.monotonic()
            if now - last_wake < COOLDOWN_SEC:
                continue
            if is_display_off():
                last_wake = now
                wake_display()

if __name__ == "__main__":
    main()
