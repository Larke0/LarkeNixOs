# Lets you adjust the speed of the pointer, one for the mice and one for the
# touchpads, and keeps the mice's the same when a Logitech mouse changes its DPI.
# Packaged in home/mouse-speed.nix.
#
# It works with accel_profile = "flat", where the pointer moves as many pixels as
# the device says, times (1 + sensitivity).
#
# The mice's speed is saved as an effective DPI: how many pixels the pointer moves
# for each inch of the mouse, which is DPI * (1 + sensitivity). So the sensitivity
# follows from the mouse's DPI. Logitech mice say when it changes, over their
# HID++ 2.0 protocol.
#
# Nobody knows the DPI of other mice. At the default speed they go as fast as they
# do by themselves, and at other speeds faster or slower by as much. Touchpads work
# the same way, and their speed is a percentage.
import glob
import json
import math
import os
import re
import selectors
import socket
import subprocess
import sys
import threading
import time

USAGE = """\
mouse-speed                Show the speeds, and the DPI of each mouse
mouse-speed up | down      5% faster or slower
mouse-speed set 700        As fast as a mouse at 700 DPI with sensitivity 0
mouse-speed reset          Back to the default of home/mouse-speed.nix
mouse-speed touchpad ...   The same for touchpads, in percent: touchpad set 80
mouse-speed daemon 640 100 Run the service, with these defaults

Add "quiet" to not show a toast. Caelestia's Mouse & touchpad page
(modules/caelestia-mouse-page.patch) does, and reads the speeds and the devices
from mouse-speed.json in $XDG_RUNTIME_DIR."""

RUNTIME = os.environ.get("XDG_RUNTIME_DIR", f"/run/user/{os.getuid()}")
CONTROL = os.path.join(RUNTIME, "mouse-speed.sock")
REPORT = os.path.join(RUNTIME, "mouse-speed.json")
STATE = os.environ.get("XDG_STATE_HOME") or os.path.expanduser("~/.local/state")

# Limits of the speeds you can set. Hyprland can at most double a device's own speed
MOUSE_LIMITS = 50, 20000
TOUCHPAD_LIMITS = 10, 200
STEP = 1.05
SETTLE = 0.03                   # seconds to wait after a change before reading the DPI
TOAST_DELAY = 0.25              # so holding the key shows one toast, not twenty
RETRY, RETRIES = 2, 5           # for a mouse that doesn't answer, maybe asleep
SLOW_RETRY = 30                 # and after those

SWID = 0x0B                     # marks the answers to us, not to ratbagd or the kernel
ROOT, ONBOARD_PROFILES, WIRELESS_STATUS = 0x0000, 0x8100, 0x1D4B
DPI_FEATURES = ((0x2201, 2), (0x2202, 5))   # feature, and its function that reads the DPI
RECONNECTED = 0x41              # the receiver says this when a mouse comes back


def log(text):
    print(text, flush=True)


# --- Hyprland --------------------------------------------------------------------
def hypr_folder():
    base = os.path.join(RUNTIME, "hypr")
    ours = os.path.join(base, os.environ.get("HYPRLAND_INSTANCE_SIGNATURE") or "-")
    others = sorted(glob.glob(base + "/*/"), key=os.path.getmtime, reverse=True)
    for folder in (ours, *others):
        try:
            with connect(os.path.join(folder, ".socket.sock")):
                return folder
        except OSError:
            pass
    sys.exit("Hyprland isn't running")


def connect(path):
    s = socket.socket(socket.AF_UNIX)
    s.settimeout(3)
    try:
        s.connect(path)
    except OSError:
        s.close()
        raise
    return s


def ask(path, text):
    with connect(path) as s:
        s.sendall(text.encode())
        answer = b""
        while part := s.recv(65536):
            answer += part
    return answer.decode().strip()


# --- Mice ------------------------------------------------------------------------
class Link:
    """A hidraw node that carries HID++ messages, for one mouse or a whole receiver."""

    def __init__(self, node):
        self.node = node
        self.fd = os.open(node, os.O_RDWR | os.O_NONBLOCK | os.O_CLOEXEC)
        self.inode = os.fstat(self.fd).st_rdev, os.fstat(self.fd).st_ctime
        self.mice = {}

    def read(self):
        """Takes one message, and notes which mouse needs its DPI read again."""
        try:
            r = os.read(self.fd, 64)
        except BlockingIOError:
            return None
        if len(r) < 7 or r[0] not in (0x10, 0x11):
            return None
        if mouse := self.mice.get(r[1]):
            mouse.heard(r)
        return r

    def call(self, index, feature, function, *params):
        """Sends a request. None if the mouse is away, asleep, or refuses."""
        func = function << 4 | SWID
        os.write(self.fd, bytes([0x11, index, feature, func, *params]).ljust(20, b"\0"))
        end = time.monotonic() + 0.5
        with selectors.DefaultSelector() as wait:
            wait.register(self.fd, selectors.EVENT_READ)
            while (left := end - time.monotonic()) > 0:
                if not wait.select(left):
                    return None
                r = self.read()
                if not r or r[1] != index:
                    continue
                if r[2] == feature and r[3] == func:
                    return r[4:]
                if r[2] in (0x8F, 0xFF) and r[3] == feature and r[4] == func:
                    return None
        return None


class Mouse:
    """A Logitech mouse that might tell its DPI."""
    hidden = False
    group = "mouse"

    def __init__(self, link, index, names):
        self.link, self.index, self.names = link, index, names
        self.label = names[0] if names else "Logitech mouse"
        self.features = None        # (number of the DPI feature, its function), once known
        self.watched = set()
        self.ignored = False        # a keyboard, for example
        self.dpi = None
        self.applied = None
        self.missing = 0            # times that Hyprland didn't have it
        self.announced = None       # the DPI you know about, from a toast or from the start
        self.due = time.monotonic()
        self.tries = 0

    def heard(self, r):
        now = time.monotonic()
        ours = r[3] & 0x0F == SWID or r[2] in (0x8F, 0xFF)
        if self.ignored or ours:
            return
        if r[2] == RECONNECTED:
            self.tries = 0
            self.due = now + 0.5
        elif r[2] in self.watched or self.dpi is None:
            self.tries = 0
            self.due = now + SETTLE

    def number(self, feature):
        r = self.link.call(self.index, ROOT, 0, feature >> 8, feature & 0xFF)
        return None if r is None else r[0]

    def find_features(self):
        """Whether the mouse answered."""
        found = None
        for feature, function in DPI_FEATURES:
            number = self.number(feature)
            if number is None:
                return False
            if number:
                found = number, function
                break
        if not found:
            self.ignored = True
            return True
        others = self.number(ONBOARD_PROFILES), self.number(WIRELESS_STATUS)
        if None in others:
            return False
        self.features = found
        self.watched = {n for n in (found[0], *others) if n}
        return True

    def refresh(self):
        """Reads the DPI, or tries again later."""
        self.due = None
        if not self.features and not self.find_features():
            return self.later()
        if self.ignored:
            return
        r = self.link.call(self.index, self.features[0], self.features[1], 0)
        dpi = r[1] << 8 | r[2] if r else 0
        if not dpi:
            self.dpi = None     # so the next message from it reads the DPI again
            return self.later()
        self.dpi, self.tries = dpi, 0

    def later(self):
        self.tries += 1
        self.due = time.monotonic() + (RETRY if self.tries <= RETRIES else SLOW_RETRY)


class Pointer:
    """Any other mouse or touchpad. Its speed is relative to its own."""
    ignored = False
    announced = None

    def __init__(self, group, name, hidden):
        self.group, self.label, self.names, self.hidden = group, name, [name], hidden
        self.applied = None
        self.missing = 0


def find_pointers():
    """Yields a key, and the group, name and whether not to list it, of each mouse and touchpad."""
    found = []
    for path in glob.glob("/sys/class/input/event*"):
        try:
            real = os.path.realpath(path)
            with open(path + "/dev") as f:
                number = f.read().strip()
            with open("/run/udev/data/c" + number) as f:
                info = set(f.read().split("\n"))
            with open(path + "/device/name") as f:
                name = f.read().strip()
            plugged = os.stat("/dev/input/" + os.path.basename(path)).st_ctime
        except OSError:
            continue    # unplugged meanwhile
        if "/devices/virtual/input/" in real:
            continue    # made by a program, like Sunshine
        if "E:ID_INPUT_TOUCHPAD=1" in info:
            group = "touchpad"
        elif "E:ID_INPUT_MOUSE=1" in info:
            group = "mouse"
        else:
            continue
        # The device that this is a part of: .../<device>/input/input5/event5
        found.append(((path, name, plugged), group, name, real.split("/input/input")[0]))
    touchpads = {device for _, group, _, device in found if group == "touchpad"}
    for key, group, name, device in found:
        # Keyboards and touchpads often have a mouse part that isn't used
        hidden = group == "mouse" and (device in touchpads or name.lower().endswith("keyboard"))
        yield key, group, name, hidden


def input_names(folder):
    names = []
    for path in sorted(glob.glob(folder + "/input/input*/name")):
        with open(path) as f:
            names.append(f.read().strip())
    return names


def find_links():
    """Yields each node that speaks HID++, with its {device index: input names}."""
    for path in sorted(glob.glob("/sys/class/hidraw/hidraw*")):
        try:
            dev = os.path.realpath(path + "/device")
            with open(dev + "/uevent") as f:
                info = dict(line.rstrip("\n").split("=", 1) for line in f if "=" in line)
            with open(dev + "/report_descriptor", "rb") as f:
                hidpp = b"\x85\x11" in f.read()     # has report 0x11, HID++'s long one
        except OSError:
            continue    # unplugged meanwhile
        if not hidpp or ":0000046D:" not in info.get("HID_ID", "").upper():
            continue
        parent = os.path.dirname(dev)
        if os.path.exists(parent + "/hidraw"):
            continue    # behind a receiver, which also works without every movement
        if info.get("DRIVER") == "logitech-djreceiver":
            mice = {}
            for child in glob.glob(dev + "/*:*:*.*/uevent"):
                with open(child) as f:
                    phys = re.search(r"^HID_PHYS=.*:(\d+)$", f.read(), re.M)
                if phys:
                    mice[int(phys[1])] = input_names(os.path.dirname(child))
        else:
            names = input_names(dev)
            if info.get("HID_ID", "").startswith("0003:"):
                # By USB, the pointer can be another interface of the same device
                for other in glob.glob(os.path.dirname(parent) + "/*/*:*:*.*"):
                    names += [n for n in input_names(other) if n not in names]
            # A receiver the kernel doesn't know: its mice share the receiver's name
            receiver = "receiver" in info.get("HID_NAME", "").lower()
            mice = {i: names for i in (range(1, 7) if receiver else [0xFF])}
        yield "/dev/" + os.path.basename(path), mice


def show_toast(kind, title, text, icon):
    """Through Caelestia, or a normal notification if that fails."""
    try:
        p = subprocess.run(["caelestia", "shell", "ipc", "toaster", kind, title, text, icon],
                           capture_output=True, text=True, timeout=5)
        if p.returncode == 0 and not p.stdout.strip():
            return
    except (OSError, subprocess.TimeoutExpired):
        pass
    try:
        subprocess.run(["notify-send", "-a", "Mouse", title, text], timeout=5)
    except (OSError, subprocess.TimeoutExpired):
        pass


# --- The service -----------------------------------------------------------------
class Speed:
    """The speed of the mice or of the touchpads, saved on this machine."""

    def __init__(self, name, default, limits, unit=""):
        self.name, self.default, self.limits, self.unit = name, default, limits, unit
        self.path = os.path.join(STATE, name.lower() + "-speed")
        self.changed = False        # and no toast said it yet
        self.value = self.load()

    def load(self):
        try:
            with open(self.path) as f:
                value = float(f.read())
            if self.limits[0] <= value <= self.limits[1]:
                return value
        except (OSError, ValueError):
            pass
        return self.default

    def save(self, value):
        """None goes back to the default, also if that changes later."""
        self.value = value or self.default
        if value is None:
            if os.path.exists(self.path):
                os.unlink(self.path)
            return
        os.makedirs(STATE, exist_ok=True)
        with open(self.path + ".new", "w") as f:
            f.write(f"{value:g}\n")
        os.replace(self.path + ".new", self.path)

    def __str__(self):
        return f"{self.name} speed {self.value:g}{self.unit}"


class Service:
    def __init__(self, mouse, touchpad):
        self.speeds = {"mouse": Speed("Mouse", mouse, MOUSE_LIMITS),
                       "touchpad": Speed("Touchpad", touchpad, TOUCHPAD_LIMITS, "%")}
        self.links = {}
        self.pointers = {}
        self.toast_due = None
        self.rescan_due = time.monotonic()
        self.reapply_due = None
        self.reported = None
        self.select = selectors.DefaultSelector()

        folder = hypr_folder()
        self.hypr = os.path.join(folder, ".socket.sock")
        self.events = connect(os.path.join(folder, ".socket2.sock"))
        self.events.setblocking(False)
        self.events_rest = b""
        self.select.register(self.events, selectors.EVENT_READ, self.on_hyprland)

        # Plugged in and out, once udev is done with the permissions (group 2)
        self.udev = socket.socket(socket.AF_NETLINK, socket.SOCK_RAW, 15)
        self.udev.bind((0, 2))
        self.udev.setblocking(False)
        self.select.register(self.udev, selectors.EVENT_READ, self.on_udev)

        if os.path.exists(CONTROL):
            os.unlink(CONTROL)
        self.control = socket.socket(socket.AF_UNIX)
        self.control.bind(CONTROL)
        os.chmod(CONTROL, 0o600)
        self.control.listen()
        self.select.register(self.control, selectors.EVENT_READ, self.on_command)

    def devices(self, group=None):
        """Those with a speed to set. Logitech's that don't tell a DPI are among the pointers."""
        mice = [m for link in self.links.values() for m in link.mice.values() if not m.ignored]
        logitech = {name for m in mice for name in m.names}
        others = [p for p in self.pointers.values() if p.group != "mouse" or p.label not in logitech]
        return [d for d in mice + others if group in (None, d.group)]

    # Events
    def on_hyprland(self):
        data = self.events.recv(65536)
        if not data:
            sys.exit("Hyprland closed")
        *lines, self.events_rest = (self.events_rest + data).split(b"\n")
        if any(line.startswith(b"configreloaded") for line in lines):
            self.reapply_due = time.monotonic() + 0.2

    def on_udev(self):
        try:
            data = self.udev.recv(65536)
        except OSError:
            data = b"SUBSYSTEM=hidraw"      # too many at once, so some got lost
        if b"SUBSYSTEM=hidraw" in data or b"SUBSYSTEM=input" in data:
            self.rescan_due = time.monotonic() + 1     # Hyprland needs to notice it too

    def on_command(self):
        client, _ = self.control.accept()
        with client:
            client.settimeout(1)
            try:
                client.sendall(self.run(client.recv(256).decode().split()).encode())
            except (OSError, UnicodeDecodeError):
                pass

    def on_link(self, link):
        try:
            link.read()
        except OSError:
            self.drop(link)

    def drop(self, link):
        if self.links.pop(link.node, None):
            self.select.unregister(link.fd)
            os.close(link.fd)
            self.rescan_due = time.monotonic() + 1

    def run(self, words):
        speed = self.speeds["mouse"]
        if words[:1] == ["touchpad"]:
            speed = self.speeds[words.pop(0)]
        quiet = words[-1:] == ["quiet"]
        slowest, fastest = speed.limits
        match words[:-1] if quiet else words:
            case ["up"]:
                new = max(speed.value * STEP, speed.value + 1)
            case ["down"]:
                new = min(speed.value / STEP, speed.value - 1)
            case ["set", value]:
                try:
                    new = float(value)
                except ValueError:
                    new = math.nan
                if not slowest <= new <= fastest:
                    return f"error: the speed goes from {slowest} to {fastest}"
            case ["reset"]:
                new = None
            case _:
                return self.status()
        speed.save(new and round(min(max(new, slowest), fastest)))
        self.apply()
        if not quiet:
            speed.changed = True
            self.toast_due = time.monotonic() + TOAST_DELAY
        return self.status()

    # What it's all about
    def sensitivity(self, device):
        """The sensitivity, and whether it gives the speed that was asked for. None if not known."""
        speed = self.speeds[device.group]
        own = device.dpi if isinstance(device, Mouse) else speed.default
        if not own:
            return None
        want = speed.value / own - 1
        sens = min(max(want, -0.995), 1)
        return sens, math.isclose(sens, want, abs_tol=1e-9)

    def apply(self, again=False):
        names = None
        for device in self.devices():
            if not (result := self.sensitivity(device)):
                continue
            sens, exact = result
            if device.applied == sens and not again:
                continue
            if names is None:
                names = [m["name"] for m in json.loads(ask(self.hypr, "j/devices"))["mice"]]
            # Hyprland's names are like "logitech-g703-ls", plus "-1" if that is taken
            slugs = "|".join(re.escape(n.lower().replace(" ", "-")) for n in device.names)
            targets = [n for n in names if slugs and re.fullmatch(f"(?:{slugs})(?:-\\d+)?", n)]
            if not targets:
                if device.missing < RETRIES:
                    device.missing += 1
                    self.reapply_due = time.monotonic() + 1
                continue
            device.missing = 0
            code = "; ".join(
                f"hl.device({{ name = {json.dumps(n)}, sensitivity = {sens:.5f} }})" for n in targets)
            answer = ask(self.hypr, "/eval " + code)
            if answer != "ok":
                log(f"Hyprland: {answer}")
                continue
            device.applied = sens
            log(self.describe(device))

    def describe(self, device):
        result = self.sensitivity(device)
        if not result:
            return f"{device.label}: off or asleep"
        sens, exact = result
        dpi = f"{device.dpi} DPI, " if isinstance(device, Mouse) else ""
        return f"{device.label}: {dpi}sensitivity {sens:+.3f}" + ("" if exact else ", can't reach that speed")

    def status(self):
        lines = []
        for group, speed in self.speeds.items():
            devices = [d for d in self.devices(group) if not d.hidden]
            if devices or group == "mouse":
                lines.append(str(speed) + ("" if speed.value != speed.default else " (default)"))
                lines += ["  " + self.describe(d) for d in devices] or ["  No mouse"]
        return "\n".join(lines)

    def report(self):
        """Writes what Caelestia's page shows, if it changed."""
        data = {}
        for group, speed in self.speeds.items():
            devices = {}
            for d in self.devices(group):
                if d.hidden:
                    continue
                result = self.sensitivity(d)
                if not result and (d.label in devices or not d.names):
                    continue    # one of the places of a receiver, maybe empty
                devices[d.label] = {"name": d.label, "ready": bool(result), "exact": not result or result[1],
                                    "dpi": d.dpi if isinstance(d, Mouse) else None}
            data[group] = {"speed": speed.value, "default": speed.default, "slowest": speed.limits[0],
                           "fastest": speed.limits[1], "devices": list(devices.values())}
        text = json.dumps(data)
        if text == self.reported:
            return
        with open(REPORT + ".new", "w") as f:
            f.write(text)
        os.replace(REPORT + ".new", REPORT)
        self.reported = text

    def toast(self):
        """Says the new speed, or the new DPI if only that changed."""
        mice = [m for m in self.devices("mouse") if isinstance(m, Mouse) and m.dpi]
        new_dpi = [m for m in mice if m.announced not in (None, m.dpi)]
        for mouse in mice:
            mouse.announced = mouse.dpi
        changed = [(group, speed) for group, speed in self.speeds.items() if speed.changed]
        for group, speed in changed:
            speed.changed = False
            devices = [d for d in self.devices(group) if not d.hidden]
            title = str(speed) + ("" if speed.value != speed.default else " (default)")
            lines = [self.describe(d) for d in devices] or [f"No {group}"]
            fine = bool(devices) and all((self.sensitivity(d) or (0, False))[1] for d in devices)
            self.show(fine, title, lines, "mouse" if group == "mouse" else "trackpad_input")
        if new_dpi and not any(group == "mouse" for group, _ in changed):
            fine = all(self.sensitivity(m)[1] for m in new_dpi)
            lines = [] if fine else [f"Can't reach speed {self.speeds['mouse'].value:g} at this DPI"]
            self.show(fine, "Mouse DPI set to " + ", ".join(str(m.dpi) for m in new_dpi), lines, "mouse")

    def show(self, fine, title, lines, icon):
        args = "info" if fine else "warn", title, "\n".join(lines), icon
        threading.Thread(target=show_toast, args=args, daemon=True).start()

    def rescan(self):
        found = dict(find_links())
        for node, link in list(self.links.items()):
            try:
                now = os.stat(node)
                same = (now.st_rdev, now.st_ctime) == link.inode
            except OSError:
                same = False
            if not same or node not in found or set(found[node]) != set(link.mice):
                del self.links[node]
                self.select.unregister(link.fd)
                os.close(link.fd)
        for node, mice in found.items():
            if node in self.links:
                continue
            try:
                link = Link(node)
            except OSError as err:
                log(f"Can't open {node}: {err.strerror}")
                continue
            link.mice = {i: Mouse(link, i, names) for i, names in mice.items()}
            self.links[node] = link
            self.select.register(link.fd, selectors.EVENT_READ, lambda link=link: self.on_link(link))

        found = {key: rest for key, *rest in find_pointers()}
        self.pointers = {key: self.pointers.get(key) or Pointer(*rest) for key, rest in found.items()}
        for device in self.devices():
            device.missing = 0

    def loop(self):
        while True:
            now = time.monotonic()
            if self.rescan_due and now >= self.rescan_due:
                self.rescan_due = None
                self.rescan()
                self.reapply_due = now
            changed = False
            for link in list(self.links.values()):
                try:
                    for mouse in link.mice.values():
                        if mouse.due and now >= mouse.due:
                            mouse.refresh()
                            changed = True
                            mouse.announced = mouse.announced or mouse.dpi
                            if mouse.dpi and mouse.dpi != mouse.announced:
                                self.toast_due = time.monotonic() + TOAST_DELAY
                except OSError:
                    self.drop(link)
            if self.reapply_due and now >= self.reapply_due:
                self.reapply_due = None
                self.apply(again=True)
            elif changed:
                self.apply()
            if self.toast_due and now >= self.toast_due:
                self.toast_due = None
                self.toast()
            self.report()

            times = [self.rescan_due, self.reapply_due, self.toast_due]
            times += [m.due for link in self.links.values() for m in link.mice.values()]
            times = [t for t in times if t]
            wait = max(0, min(times) - time.monotonic()) if times else None
            for key, _ in self.select.select(wait):
                key.data()


COMMAND = re.compile(r"(touchpad )?(up|down|reset|set \S+)( quiet)?|touchpad|")


def main():
    match sys.argv[1:]:
        case ["daemon", mouse, touchpad]:
            try:
                Service(float(mouse), float(touchpad)).loop()
            except KeyboardInterrupt:
                pass
        case ["-h" | "--help" | "help"]:
            print(USAGE)
        case words if COMMAND.fullmatch(" ".join(words)):
            try:
                answer = ask(CONTROL, " ".join(sys.argv[1:]) or "status")
            except OSError:
                sys.exit("The service isn't running, see: systemctl --user status mouse-speed")
            if answer.startswith("error: "):
                sys.exit(answer)
            print(answer)
        case _:
            sys.exit(USAGE)


if __name__ == "__main__":
    main()
