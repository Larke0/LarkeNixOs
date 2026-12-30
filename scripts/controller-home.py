#!/usr/bin/env python3
# Watches gamepads: Home opens games or Steam Big Picture (hold it for the recorder), and
# everything else is forwarded through a virtual copy. Home presses SUPER + H or
# SUPER + G on a virtual keyboard, so while Moonlight has captured the keyboard it
# goes to the other machine, like Super does. Inputs also count as
# activity, like the keyboard and mouse. Also notifies about connecting,
# disconnecting and low battery.
import os
import subprocess
import threading
import time

from evdev import InputDevice, UInput, ecodes, list_devices

BTN_MODE = ecodes.BTN_MODE
HOLD_SECONDS = 0.5          # holding Home this long opens the recorder instead
KEY_DELAY = 0.03            # seconds between the keys of a shortcut
RECORDER_HOLD = 0.7         # hold SUPER + G this long, over HOLD_MS in gameworkspace.lua
LOW_BATTERY = 20            # alert at or below this percent
RECOVER_ABOVE = 25          # re-arm the alert above this percent
BATTERY_INTERVAL = 60       # seconds between battery checks
STARTUP_QUIET = 5           # don't announce devices found at startup
ACTIVITY_INTERVAL = 5       # tell Hyprland about activity at most this often, in seconds
STICK_MOVEMENT = 0.2        # part of its range an axis must move to count, so drift does not
NAME_FILTER = ("controller", "gamepad")  # battery alerts only for matching models

started = time.monotonic()
lock = threading.Lock()
watched = set()             # event paths we are already handling
ours = set()                # event paths of virtual copies we created
low_alerted = set()         # power supplies already alerted


def notify(title, body, icon="sports_esports", urgency="normal"):
    # Caelestia shows these as toasts (modules/caelestia-notifications.patch)
    subprocess.Popen(["notify-send", "-a", "Controller", "-i", icon, "-u", urgency, title, body])


def announce_ok():
    return time.monotonic() - started > STARTUP_QUIET


def create_keyboard():
    # Created once at startup, because Hyprland needs a moment to notice it. Has
    # all the usual keys, so it's recognized as a keyboard
    try:
        return UInput({ecodes.EV_KEY: range(ecodes.KEY_ESC, ecodes.KEY_COMPOSE + 1)}, name="Controller Home Keyboard")
    except Exception as err:
        print(f"No virtual keyboard, Home will only work on this machine: {err}", flush=True)
        return None


keyboard = create_keyboard()
keyboard_lock = threading.Lock()


def press_with_super(key, seconds=KEY_DELAY):
    """Presses SUPER + key. Returns whether it could."""
    if keyboard is None:
        return False
    with keyboard_lock:
        try:
            for code, value, wait in (
                (ecodes.KEY_LEFTMETA, 1, KEY_DELAY),
                (key, 1, seconds),
                (key, 0, KEY_DELAY),
                (ecodes.KEY_LEFTMETA, 0, KEY_DELAY),
            ):
                keyboard.write(ecodes.EV_KEY, code, value)
                keyboard.syn()
                time.sleep(wait)
        except OSError:
            return False
    return True


# Both shortcuts are defined in dots/hypr/hyprland/gameworkspace.lua. Without the
# virtual keyboard, these do the same thing directly, always on this machine.

def open_recorder():
    if not press_with_super(ecodes.KEY_G, RECORDER_HOLD):
        subprocess.Popen(["gsr-ui-cli", "toggle-show"])


def toggle_big_picture():
    if not press_with_super(ecodes.KEY_H):
        subprocess.Popen(["hyprctl", "eval", "toggle_big_picture()"], stdout=subprocess.DEVNULL)


class Activity:
    """Keeps the screen on, or turns it back on, while the controller is used."""

    def __init__(self, dev):
        self.axes = dict(dev.capabilities().get(ecodes.EV_ABS, []))
        self.positions = {code: info.value for code, info in self.axes.items()}
        self.reported = 0

    def is_input(self, ev):
        if ev.type == ecodes.EV_KEY:
            return True
        if ev.type != ecodes.EV_ABS or ev.code not in self.axes:
            return False
        info = self.axes[ev.code]
        if abs(ev.value - self.positions[ev.code]) < (info.max - info.min) * STICK_MOVEMENT:
            return False
        self.positions[ev.code] = ev.value
        return True

    def handle(self, ev):
        if self.is_input(ev) and time.monotonic() - self.reported > ACTIVITY_INTERVAL:
            self.reported = time.monotonic()
            # Restarts the idle timers, as a key press would
            subprocess.Popen(["hyprctl", "eval", "hl.dispatch(hl.dsp.force_idle(0))"], stdout=subprocess.DEVNULL)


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
            notify("Controller connected", dev.name)

        activity = Activity(dev)
        hold = None  # running while Home is held, until it opens the recorder
        for ev in dev.read_loop():
            activity.handle(ev)
            if ev.type == ecodes.EV_KEY and ev.code == BTN_MODE:
                if ev.value == 1:
                    hold = threading.Timer(HOLD_SECONDS, open_recorder)
                    hold.start()
                elif ev.value == 0 and hold and hold.is_alive():
                    hold.cancel()
                    # In its own thread, so the other buttons aren't delayed
                    threading.Thread(target=toggle_big_picture, daemon=True).start()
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
                notify("Controller disconnected", dev.name)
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
                notify("Low controller battery", f"{model}: {level}%", "battery_alert", "critical")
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
