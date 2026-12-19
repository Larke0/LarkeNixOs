#!/usr/bin/env python3
# Watches every gamepad for the home button (BTN_MODE).
# Press and release are forwarded to game-key, which decides tap vs hold.
import subprocess
import threading
import time

from evdev import InputDevice, ecodes, list_devices

BTN_MODE = ecodes.BTN_MODE

watched = set()
lock = threading.Lock()


def forget(path):
    with lock:
        watched.discard(path)


def send(action):
    subprocess.Popen(["game-key", action])


def watch(path):
    try:
        dev = InputDevice(path)
    except OSError:
        forget(path)
        return

    # Not a gamepad: close it and let the scanner skip it until it's replugged
    if BTN_MODE not in dev.capabilities().get(ecodes.EV_KEY, []):
        dev.close()
        return

    try:
        for ev in dev.read_loop():
            if ev.type == ecodes.EV_KEY and ev.code == BTN_MODE:
                if ev.value == 1:
                    send("press")
                elif ev.value == 0:
                    send("release")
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
