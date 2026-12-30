#!/usr/bin/env python3
# Watches gamepads: Home opens games or Steam Big Picture (hold it for the recorder), and
# everything else is forwarded through a virtual copy. Home presses SUPER + H or
# SUPER + G on a virtual keyboard, so while Moonlight has captured the keyboard it
# goes to the other machine, like Super does. Inputs also count as
# activity, like the keyboard and mouse. Also notifies about connecting,
# disconnecting and low battery.
#
# Home together with another button goes to Steam as it is, for its own shortcuts,
# such as Home + X for the on-screen keyboard.
#
# While the recorder's overlay is open, the controller moves around in it (D-pad or
# sticks, A and B), and the game doesn't get its buttons and sticks. On a slider, how
# far a stick is leaned left or right sets how fast it moves.
import os
import queue
import socket
import subprocess
import threading
import time

from evdev import InputDevice, UInput, ecodes, list_devices

BTN_MODE = ecodes.BTN_MODE
DPAD = (ecodes.ABS_HAT0X, ecodes.ABS_HAT0Y)
STICKS = (ecodes.ABS_X, ecodes.ABS_Y, ecodes.ABS_RX, ecodes.ABS_RY)
STICK_PRESS = 0.6           # how far a stick has to go to count as an arrow key in the overlay
STICK_DEAD = 0.15           # leaned less than this is not at all, for sliders
STICK_RELEASE = 0.4         # and how far back to let go of it
# There while the recorder's overlay is open (scripts/game-recorder.sh)
OVERLAY_FILE = os.path.join(os.environ.get("XDG_RUNTIME_DIR", "/run/user/1000"), "game-recorder", "overlay")
# Where the overlay gets how far a stick is leaned (services/GameRecorder.qml in Caelestia)
STICK_SOCKET = os.path.join(os.path.dirname(OVERLAY_FILE), "stick.sock")
OVERLAY_KEYS = {
    ecodes.BTN_SOUTH: ecodes.KEY_ENTER,
    ecodes.BTN_EAST: ecodes.KEY_ESC,
    ecodes.BTN_DPAD_UP: ecodes.KEY_UP,
    ecodes.BTN_DPAD_DOWN: ecodes.KEY_DOWN,
    ecodes.BTN_DPAD_LEFT: ecodes.KEY_LEFT,
    ecodes.BTN_DPAD_RIGHT: ecodes.KEY_RIGHT,
    (ecodes.ABS_HAT0X, -1): ecodes.KEY_LEFT,
    (ecodes.ABS_HAT0X, 1): ecodes.KEY_RIGHT,
    (ecodes.ABS_HAT0Y, -1): ecodes.KEY_UP,
    (ecodes.ABS_HAT0Y, 1): ecodes.KEY_DOWN,
}
# Held for as long as they are on the controller, to repeat like on a keyboard
OVERLAY_ARROWS = (ecodes.KEY_UP, ecodes.KEY_DOWN, ecodes.KEY_LEFT, ecodes.KEY_RIGHT)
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
watched = {}                # event path to inode, for devices we already looked at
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


def press_with_super(*keys, seconds=KEY_DELAY):
    """Presses SUPER + keys, the last one for that long. Returns whether it could."""
    if keyboard is None:
        return False
    with keyboard_lock:
        try:
            keys = (ecodes.KEY_LEFTMETA, *keys)
            for key in keys:
                keyboard.write(ecodes.EV_KEY, key, 1)
                keyboard.syn()
                time.sleep(seconds if key == keys[-1] else KEY_DELAY)
            for key in reversed(keys):
                keyboard.write(ecodes.EV_KEY, key, 0)
                keyboard.syn()
                time.sleep(KEY_DELAY)
        except OSError:
            return False
    return True


# These shortcuts are defined in dots/hypr/hyprland/gameworkspace.lua. Without the
# virtual keyboard, these do the same thing directly, always on this machine.

def open_recorder():
    if not press_with_super(ecodes.KEY_G, seconds=RECORDER_HOLD):
        subprocess.Popen(["caelestia", "shell", "ipc", "gameRecorder", "toggle"], stdout=subprocess.DEVNULL)


def toggle_big_picture():
    if not press_with_super(ecodes.KEY_H):
        subprocess.Popen(["hyprctl", "eval", "toggle_big_picture()"], stdout=subprocess.DEVNULL)


def overlay_open():
    return os.path.exists(OVERLAY_FILE)


overlay_keys = queue.Queue()  # (key, 1 for down or 0 for up)


def overlay_key_loop():
    # In its own thread, because opening the overlay can still hold the lock
    while True:
        key, value = overlay_keys.get()
        with keyboard_lock:
            try:
                keyboard.write(ecodes.EV_KEY, key, value)
                keyboard.syn()
            except OSError:
                pass


if keyboard is not None:
    threading.Thread(target=overlay_key_loop, daemon=True).start()


def press_in_overlay(key, *values):
    for value in values or (1, 0):
        overlay_keys.put((key, value))


class Home:
    """The Home button of one controller, with the copy it forwards to."""

    def __init__(self, ui, axes):
        self.ui = ui
        self.axes = axes      # code to AbsInfo
        self.timer = None     # running while Home is held, until it opens the recorder
        self.timer_lock = threading.Lock()
        self.undecided = False  # whether this is a tap or a hold: the first to clear it decides
        self.waiting = False  # Home is down, and nothing was pressed with it yet
        self.sent = False     # Steam was told Home is down
        self.swallowed = set()  # buttons whose release Steam shouldn't see either
        self.arrows = {}      # button, axis or stick to the arrow key it holds down in the overlay
        self.tilt = dict.fromkeys(STICKS, 0.0)  # -1 to 1
        # Sticks that were let go. One that was already held when the overlay opened
        # does nothing there until then.
        self.rested = {"left", "right"}
        self.lean = 0.0       # the last one sent to the overlay
        self.socket = None    # to the overlay

    def send(self, value):
        self.ui.write(ecodes.EV_KEY, BTN_MODE, value)
        self.ui.syn()

    def decide(self):
        with self.timer_lock:
            undecided, self.undecided = self.undecided, False
            return undecided

    def held(self):
        if self.decide():
            open_recorder()

    def stop_timer(self):
        """Returns whether it was in time. The timer's thread still runs while the
        recorder opens, so is_alive() doesn't tell."""
        self.timer.cancel()
        return self.decide()

    def release_arrow(self, code):
        if code in self.arrows:
            press_in_overlay(self.arrows.pop(code), 0)

    def release_arrows(self):
        for code in list(self.arrows):
            self.release_arrow(code)
        self.send_lean(0.0)

    def send_lean(self, lean):
        """Tells the overlay how far a stick is leaned to a side, or disconnects with 0."""
        if lean == self.lean:
            return
        self.lean = lean
        try:
            if self.socket is None:
                self.socket = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
                self.socket.settimeout(0.05)  # Never hold up the controller for long
                self.socket.connect(STICK_SOCKET)
            self.socket.sendall(f"{lean:.2f}\n".encode())
        except OSError:
            self.close_socket()
        if lean == 0:
            self.close_socket()

    def close_socket(self):
        if self.socket is not None:
            self.socket.close()
            self.socket = None

    def update_lean(self):
        lean = 0.0
        if not self.waiting and overlay_open():
            for stick, axis in (("left", ecodes.ABS_X), ("right", ecodes.ABS_RX)):
                if stick in self.rested and abs(self.tilt[axis]) > max(abs(lean), STICK_DEAD):
                    lean = self.tilt[axis]
        self.send_lean(round(lean * 20) / 20)  # In steps, to not send every tiny change

    def move_stick(self, ev):
        """Turns a stick into arrow keys while the overlay is open."""
        info = self.axes.get(ev.code)
        if info is None or info.max <= info.min:
            return
        self.tilt[ev.code] = (ev.value - info.min) / (info.max - info.min) * 2 - 1
        stick, x_axis, y_axis = ("left", *STICKS[:2]) if ev.code in STICKS[:2] else ("right", *STICKS[2:])
        x, y = self.tilt[x_axis], self.tilt[y_axis]
        far = max(abs(x), abs(y))

        if far < STICK_RELEASE:
            self.rested.add(stick)
            self.release_arrow(stick)
        elif self.waiting or not overlay_open():
            self.rested.discard(stick)
            self.release_arrow(stick)
        elif far > STICK_PRESS and stick in self.rested:
            if abs(x) > abs(y):
                key = ecodes.KEY_RIGHT if x > 0 else ecodes.KEY_LEFT
            else:
                key = ecodes.KEY_DOWN if y > 0 else ecodes.KEY_UP
            if self.arrows.get(stick) != key:
                self.release_arrow(stick)
                self.arrows[stick] = key
                press_in_overlay(key, 1)

    def handle(self, ev):
        """Returns whether ev was dealt with, so it isn't forwarded."""
        if ev.type == ecodes.EV_ABS and ev.code in STICKS:
            self.move_stick(ev)
            self.update_lean()

        # Also after the overlay closed
        if (ev.type == ecodes.EV_KEY and ev.value == 0) or (ev.type == ecodes.EV_ABS and ev.code in DPAD):
            self.release_arrow(ev.code)

        if ev.type == ecodes.EV_KEY and ev.code == BTN_MODE:
            if ev.value == 1:
                self.waiting = True
                self.timer = threading.Timer(HOLD_SECONDS, self.held)
                self.undecided = True
                self.timer.start()
            elif ev.value == 0:
                if self.sent:
                    self.send(0)
                elif self.waiting and self.stop_timer():
                    if overlay_open():
                        press_in_overlay(ecodes.KEY_ESC)
                        self.waiting = False
                        return True
                    # In its own thread, so the other buttons aren't delayed
                    threading.Thread(target=toggle_big_picture, daemon=True).start()
                self.waiting = self.sent = False
            return True

        if ev.type == ecodes.EV_KEY and ev.value == 0 and ev.code in self.swallowed:
            self.swallowed.discard(ev.code)
            return True

        if self.in_overlay(ev):
            return True

        pressed = (ev.type == ecodes.EV_KEY and ev.value == 1) or (
            ev.type == ecodes.EV_ABS and ev.code in DPAD and ev.value != 0)
        if pressed and self.waiting and self.stop_timer():
            self.waiting = False
            return self.combine()
        return False

    def in_overlay(self, ev):
        """Uses ev for the recorder's overlay, if it's open."""
        if ev.type not in (ecodes.EV_KEY, ecodes.EV_ABS) or self.waiting or not overlay_open():
            return False
        if ev.type == ecodes.EV_KEY:
            if ev.value == 0:
                return False  # Pressed before it opened, so the game has to know
            self.swallowed.add(ev.code)
            key = OVERLAY_KEYS.get(ev.code) if ev.value == 1 else None
        else:
            key = OVERLAY_KEYS.get((ev.code, ev.value))
            # The game sees sticks and triggers at rest
            info = self.axes.get(ev.code)
            if info is not None:
                rest = (info.min + info.max + 1) // 2 if info.min < 0 or ev.code in STICKS else info.min
                self.ui.write(ecodes.EV_ABS, ev.code, rest)
                self.ui.syn()
        if key in OVERLAY_ARROWS:
            self.arrows[ev.code] = key
            press_in_overlay(key, 1)
        elif key is not None:
            press_in_overlay(key)
        return True

    def combine(self):
        self.send(1)
        self.sent = True
        time.sleep(KEY_DELAY)
        return False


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


def inode(path):
    """Different for each device, unlike its path: that's used again by the next
    device after one is unplugged."""
    try:
        return os.stat(path).st_ino
    except OSError:
        return None


def forget(path, node):
    with lock:
        if watched.get(path) == node:
            del watched[path]


def watch(path, node):
    try:
        dev = InputDevice(path)
    except OSError:
        forget(path, node)
        return

    # Not a gamepad: stays in `watched` so the scanner ignores it
    if BTN_MODE not in dev.capabilities().get(ecodes.EV_KEY, []):
        dev.close()
        return

    grabbed = False
    ui = None
    home = None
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
        home = Home(ui, activity.axes)
        for ev in dev.read_loop():
            activity.handle(ev)
            if not home.handle(ev):
                ui.write_event(ev)
    except OSError:
        pass  # unplugged
    finally:
        if home is not None:
            home.release_arrows()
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
        # Tries again if it's still there
        forget(path, node)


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
        node = inode(path)
        with lock:
            if node is None or watched.get(path) == node or path in ours:
                continue
            watched[path] = node
        threading.Thread(target=watch, args=(path, node), daemon=True).start()
    time.sleep(2)
