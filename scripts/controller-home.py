#!/usr/bin/env python3
# Watches every gamepad for the home button (BTN_MODE). Home is swallowed and
# sent to game-key; everything else is forwarded through a virtual copy of the
# controller, which has the same name so Steam still sees a normal controller.
import subprocess
import threading
import time

from evdev import InputDevice, UInput, ecodes, list_devices

BTN_MODE = ecodes.BTN_MODE

lock = threading.Lock()
watched = set()   # event paths we are already handling
ours = set()      # event paths of virtual copies we created; never grab these


def forget(path):
    with lock:
        watched.discard(path)


def send(action):
    subprocess.Popen(["game-key", action, "home"])


def watch(path):
    try:
        dev = InputDevice(path)
    except OSError:
        forget(path)
        return

    # Not a gamepad: stays in `watched` so the scanner ignores it
    if BTN_MODE not in dev.capabilities().get(ecodes.EV_KEY, []):
        dev.close()
        return

    grabbed = False
    ui = None
    try:
        dev.grab()  # fails if another program already holds the device
        grabbed = True

        # Create the copy and record its path under the same lock, so the
        # scanner can't pick it up before it's marked as ours
        with lock:
            ui = UInput.from_device(dev, name=dev.name,
                                    filtered_types=(ecodes.EV_SYN, ecodes.EV_FF))
            ours.add(ui.device.path)

        for ev in dev.read_loop():
            if ev.type == ecodes.EV_KEY and ev.code == BTN_MODE:
                if ev.value == 1:
                    send("press")
                elif ev.value == 0:
                    send("release")
                continue  # swallow Home, don't forward it
            ui.write_event(ev)
    except OSError:
        pass  # unplugged
    finally:
        if ui is not None:
            with lock:
                ours.discard(ui.device.path)
            ui.close()
        if grabbed:
            try:
                dev.ungrab()
            except OSError:
                pass
        dev.close()
        if grabbed:
            forget(path)


while True:
    for path in list_devices():
        with lock:
            if path in watched or path in ours:
                continue
            watched.add(path)
        threading.Thread(target=watch, args=(path,), daemon=True).start()
    time.sleep(2)
