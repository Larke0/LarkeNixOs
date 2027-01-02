# Keeps the pointer speed the same when a Logitech mouse changes its DPI, and
# lets you adjust it. Packaged in home/mouse-speed.nix.
#
# The speed is saved as an effective DPI: how many pixels the pointer moves for
# each inch of the mouse. It works with accel_profile = "flat", where that is
# DPI * (1 + sensitivity), so the sensitivity follows from the mouse's DPI.
#
# The mouse says when its DPI changes, over Logitech's HID++ 2.0 protocol. Only
# mice that speak it are touched. Everything else keeps Hyprland's sensitivity.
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
mouse-speed              Show the speed, and the DPI of each mouse
mouse-speed up | down    5% faster or slower
mouse-speed set 700      As fast as a mouse at 700 DPI with sensitivity 0
mouse-speed reset        Back to the default of home/mouse-speed.nix
mouse-speed daemon 640   Run the service, with this default"""

RUNTIME = os.environ.get("XDG_RUNTIME_DIR", f"/run/user/{os.getuid()}")
CONTROL = os.path.join(RUNTIME, "mouse-speed.sock")
STATE = os.path.join(os.environ.get("XDG_STATE_HOME") or os.path.expanduser("~/.local/state"), "mouse-speed")

SLOWEST, FASTEST = 50, 20000    # limits of the speed you can set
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
    def __init__(self, link, index, names):
        self.link, self.index, self.names = link, index, names
        self.label = names[0] if names else "Logitech mouse"
        self.features = None        # (number of the DPI feature, its function), once known
        self.watched = set()
        self.ignored = False        # a keyboard, for example
        self.dpi = None
        self.applied = None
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
class Service:
    def __init__(self, default):
        self.default = default
        self.speed = self.load()
        self.links = {}
        self.toast_due = None
        self.speed_changed = False
        self.rescan_due = time.monotonic()
        self.reapply_due = None
        self.missing = 0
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

    def load(self):
        try:
            with open(STATE) as f:
                speed = float(f.read())
            if SLOWEST <= speed <= FASTEST:
                return speed
        except (OSError, ValueError):
            pass
        return self.default

    def save(self, speed):
        """None goes back to the default, also if that changes later."""
        self.speed = speed or self.default
        if speed is None:
            if os.path.exists(STATE):
                os.unlink(STATE)
            return
        os.makedirs(os.path.dirname(STATE), exist_ok=True)
        with open(STATE + ".new", "w") as f:
            f.write(f"{speed:g}\n")
        os.replace(STATE + ".new", STATE)

    def mice(self):
        return [m for link in self.links.values() for m in link.mice.values() if not m.ignored]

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
        if b"SUBSYSTEM=hidraw" in data:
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
        match words:
            case ["up"]:
                new = self.speed * STEP
            case ["down"]:
                new = self.speed / STEP
            case ["set", value]:
                try:
                    new = float(value)
                except ValueError:
                    new = math.nan
                if not SLOWEST <= new <= FASTEST:
                    return f"error: the speed goes from {SLOWEST} to {FASTEST}"
            case ["reset"]:
                new = None
            case _:
                return self.status()
        self.save(new and round(min(max(new, SLOWEST), FASTEST)))
        self.apply()
        self.speed_changed = True
        self.toast_due = time.monotonic() + TOAST_DELAY
        return self.status()

    # What it's all about
    def sensitivity(self, mouse):
        """The sensitivity, and whether it gives the speed that was asked for."""
        want = self.speed / mouse.dpi - 1
        sens = min(max(want, -0.995), 1)
        return sens, math.isclose(sens, want, abs_tol=1e-9)

    def apply(self, again=False):
        names = None
        for mouse in self.mice():
            if not mouse.dpi:
                continue
            sens, exact = self.sensitivity(mouse)
            if mouse.applied == (mouse.dpi, sens) and not again:
                continue
            if names is None:
                names = [m["name"] for m in json.loads(ask(self.hypr, "j/devices"))["mice"]]
            # Hyprland's names are like "logitech-g703-ls", plus "-1" if that is taken
            slugs = "|".join(re.escape(n.lower().replace(" ", "-")) for n in mouse.names)
            targets = [n for n in names if slugs and re.fullmatch(f"(?:{slugs})(?:-\\d+)?", n)]
            if not targets:
                if self.missing < RETRIES:
                    self.missing += 1
                    self.reapply_due = time.monotonic() + 1
                continue
            self.missing = 0
            code = "; ".join(
                f"hl.device({{ name = {json.dumps(n)}, sensitivity = {sens:.5f} }})" for n in targets)
            answer = ask(self.hypr, "/eval " + code)
            if answer != "ok":
                log(f"Hyprland: {answer}")
                continue
            mouse.applied = mouse.dpi, sens
            log(f"{mouse.label}: {mouse.dpi} DPI, sensitivity {sens:+.3f}" + ("" if exact else " (at the limit)"))

    def status(self):
        lines = [f"Speed {self.speed:g}" + ("" if self.speed != self.default else " (default)")]
        for mouse in self.mice():
            if mouse.dpi:
                sens, exact = self.sensitivity(mouse)
                lines.append(f"{mouse.label}: {mouse.dpi} DPI, sensitivity {sens:+.3f}"
                             + ("" if exact else ", can't reach that speed at this DPI"))
        if len(lines) == 1:
            lines.append("No Logitech mouse that tells its DPI, so nothing to adjust")
        return "\n".join(lines)

    def toast(self):
        """Says the new speed, or the new DPI if only that changed."""
        mice = [m for m in self.mice() if m.dpi]
        changed = [m for m in mice if m.announced not in (None, m.dpi)]
        for mouse in mice:
            mouse.announced = mouse.dpi
        if self.speed_changed:
            self.speed_changed = False
            title, *lines = self.status().split("\n")
            title = "Mouse " + title.lower()
        elif changed:
            title = "Mouse at " + ", ".join(f"{m.dpi} DPI" for m in changed)
            limited = not all(self.sensitivity(m)[1] for m in changed)
            lines = [f"Can't reach speed {self.speed:g} at this DPI" if limited
                     else f"Pointer speed still {self.speed:g}"]
        else:
            return
        fine = bool(mice) and all(self.sensitivity(m)[1] for m in mice)
        args = "info" if fine else "warn", title, "\n".join(lines), "mouse"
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

    def loop(self):
        while True:
            now = time.monotonic()
            if self.rescan_due and now >= self.rescan_due:
                self.rescan_due = None
                self.missing = 0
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

            times = [self.rescan_due, self.reapply_due, self.toast_due]
            times += [m.due for link in self.links.values() for m in link.mice.values()]
            times = [t for t in times if t]
            wait = max(0, min(times) - time.monotonic()) if times else None
            for key, _ in self.select.select(wait):
                key.data()


def main():
    match sys.argv[1:]:
        case ["daemon", default]:
            try:
                Service(float(default)).loop()
            except KeyboardInterrupt:
                pass
        case [] | ["up" | "down" | "reset"] | ["set", _]:
            try:
                answer = ask(CONTROL, " ".join(sys.argv[1:]) or "status")
            except OSError:
                sys.exit("The service isn't running, see: systemctl --user status mouse-speed")
            if answer.startswith("error: "):
                sys.exit(answer)
            print(answer)
        case ["-h" | "--help" | "help"]:
            print(USAGE)
        case _:
            sys.exit(USAGE)


if __name__ == "__main__":
    main()
