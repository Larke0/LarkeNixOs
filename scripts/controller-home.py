#!/usr/bin/env python3
# Watches every gamepad for the home button (BTN_MODE) and runs game-toggle.
import subprocess
import threading
import time

from evdev import InputDevice, ecodes, list_devices

BTN_MODE = ecodes.BTN_MODE
DEBOUNCE = 0.5  # seconds; ignores duplicate events from virtual/duplicate nodes

watched = set()
lock = threading.Lock()
last_toggle = 0.0


def forget(path):
    with lock:
        watched.discard(path)


def toggle():
    global last_toggle
    now = time.monotonic()
    if now - last_toggle < DEBOUNCE:
        return
    last_toggle = now
    subprocess.Popen(["game-toggle"])


def watch(path):
    try:
        dev = InputDevice(path)
    except OSError:
        forget(path)
        return

    # Not a gamepad: keep the path in `watched` so we don't reopen it every scan
    if BTN_MODE not in dev.capabilities().get(ecodes.EV_KEY, []):
        dev.close()
        return

    try:
        for ev in dev.read_loop():
            if ev.type == ecodes.EV_KEY and ev.code == BTN_MODE and ev.value == 1:
                toggle()
    except OSError:
        pass  # controller unplugged
    finally:
        forget(path)


while True:
    for path in list_devices():
        with lock:
            if path in watched:
                continue
            watched.add(path)
        threading.Thread(target=watch, args=(path,), daemon=True).start()
    time.sleep(2)
