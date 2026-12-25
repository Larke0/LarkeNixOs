#!/usr/bin/env python3
# Watches gamepads: swallows the Home button (sent to game-key), forwards
# everything else through a virtual copy, shows Caelestia toasts for connect
# and disconnect, and sends a notification for low battery.
import os
import subprocess
import threading
import time

from evdev import InputDevice, UInput, ecodes, list_devices

BTN_MODE = ecodes.BTN_MODE
LOW_BATTERY = 20            # alert at or below this percent
RECOVER_ABOVE = 25          # re-arm the alert above this percent
BATTERY_INTERVAL = 60       # seconds between battery checks
STARTUP_QUIET = 5           # don't announce devices found at startup
NAME_FILTER = ("controller", "gamepad")  # battery alerts only for matching models

started = time.monotonic()
lock = threading.Lock()
watched = set()             # event paths we are already handling
ours = set()                # event paths of virtual copies we created
low_alerted = set()         # power supplies already alerted


def notify(title, body="", urgency="normal"):
    subprocess.Popen(["notify-send", "-a", "Controller", "-u", urgency, title, body])


def toast(title, body):
    """Show a Caelestia toast, or a normal notification if that fails."""
    try:
        # It exits with 0 even on errors, but only prints something if it failed
        result = subprocess.run(["caelestia", "shell", "ipc", "toaster", "info", title, body, "sports_esports"],
                                stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=5)
        shown = result.returncode == 0 and not result.stdout.strip()
    except (OSError, subprocess.TimeoutExpired):
        shown = False
    if not shown:
        notify(title, body)


def announce(title, body):
    # In the background, so the controller's input isn't held up
    threading.Thread(target=toast, args=(title, body), daemon=True).start()


def announce_ok():
    return time.monotonic() - started > STARTUP_QUIET


def send(action):
    subprocess.Popen(["game-key", action, "home"])


def forget(path):
    with lock:
        watched.discard(path)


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
            ui = UInput.from_device(dev, name="Microsoft X-Box 360 pad", vendor=0x045E, product=0x028E, version=0x0110,
                                    filtered_types=(ecodes.EV_SYN, ecodes.EV_FF))
            ours.add(ui.device.path)

        if announce_ok():
            announce("Controller connected", dev.name)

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
            if announce_ok():
                announce("Controller disconnected", dev.name)
            try:
                dev.ungrab()
            except OSError:
                pass
        dev.close()
        if grabbed:
            forget(path)


def read(path):
    try:
        with open(path) as f:
            return f.read().strip()
    except OSError:
        return None


def check_batteries():
    base = "/sys/class/power_supply"
    for name in os.listdir(base):
        supply = os.path.join(base, name)
        if read(os.path.join(supply, "type")) != "Battery":
            continue

        model = read(os.path.join(supply, "model_name")) or name
        if not any(word in model.lower() for word in NAME_FILTER):
            continue

        cap = read(os.path.join(supply, "capacity"))
        if cap is None or not cap.isdigit():
            continue
        level = int(cap)

        with lock:
            if level <= LOW_BATTERY and name not in low_alerted:
                low_alerted.add(name)
                notify("Low controller battery", f"{model}: {level}%", "critical")
            elif level > RECOVER_ABOVE:
                low_alerted.discard(name)


def battery_loop():
    while True:
        try:
            check_batteries()
        except OSError:
            pass
        time.sleep(BATTERY_INTERVAL)


threading.Thread(target=battery_loop, daemon=True).start()

while True:
    for path in list_devices():
        with lock:
            if path in watched or path in ours:
                continue
            watched.add(path)
        threading.Thread(target=watch, args=(path,), daemon=True).start()
    time.sleep(2)
