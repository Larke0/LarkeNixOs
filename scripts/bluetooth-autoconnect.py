"""Keeps trying to connect to the paired Bluetooth headphones.

Pauses when they are disconnected by hand, or turned off. Connecting them again
(which they do themselves when they turn on), waking the computer, turning
Bluetooth off and on, or logging in ends the pause.
Run by suika/bluetooth-autoconnect.nix.
"""

import time

from gi.repository import Gio, GLib

BLUEZ = "org.bluez"
ADAPTER = "org.bluez.Adapter1"
DEVICE = "org.bluez.Device1"

# A shorter connection is a failed attempt, unless BlueZ said that it worked
LASTED = 5
# Anything else, like a timeout, means they were lost. "Remote" is also used when
# disconnecting here, as the headphones hang up first once their audio is closed
BY_HAND = ("org.bluez.Reason.Local", "org.bluez.Reason.Remote")
# Sleeping also disconnects them, which can be reported just after waking
WAKING = 15
# Often in the first minutes, then once a minute to save battery
FAST, FAST_TRIES, SLOW = 10, 12, 60


class AutoConnect:
    def __init__(self, bus):
        self.bus = bus
        self.paused = set()
        self.connected_at = {}
        self.tries = 0
        self.timer = None
        self.connecting = False
        self.asleep = False
        self.woke_at = float("-inf")

    def start(self):
        self.listen(BLUEZ, "org.freedesktop.DBus.Properties", "PropertiesChanged", self.on_properties)
        self.listen(BLUEZ, "org.freedesktop.DBus.ObjectManager", "InterfacesAdded", self.on_added)
        self.listen(BLUEZ, DEVICE, "Disconnected", self.on_disconnected)
        self.listen("org.freedesktop.login1", "org.freedesktop.login1.Manager", "PrepareForSleep", self.on_sleep)
        self.retry_soon()

    def listen(self, sender, interface, signal, handler):
        self.bus.signal_subscribe(
            sender, interface, signal, None, None, Gio.DBusSignalFlags.NONE,
            lambda _bus, _sender, path, _interface, _signal, args: handler(path, *args.unpack()),
        )

    def on_properties(self, path, interface, changed, _invalidated):
        if interface == DEVICE and changed.get("Connected"):
            self.connected_at[path] = time.monotonic()
            self.paused.discard(path)
        elif interface == ADAPTER and changed.get("Powered"):
            self.paused.clear()
            self.retry_soon()

    def on_added(self, _path, _object, interfaces):
        if ADAPTER in interfaces:
            self.retry_soon()

    def on_disconnected(self, path, reason, _message):
        lasted = time.monotonic() - self.connected_at.get(path, float("-inf")) >= LASTED
        sleeping = self.asleep or time.monotonic() - self.woke_at < WAKING
        if lasted and not sleeping and reason in BY_HAND:
            self.paused.add(path)
            print(f"{path} was disconnected by hand ({reason}), pausing", flush=True)
        elif lasted:
            print(f"{path} was lost ({reason})", flush=True)
            self.retry_soon()
        else:
            self.retry_later()

    def on_sleep(self, _path, going_to_sleep):
        # BlueZ only tries once after waking, often before the adapter is back
        self.asleep = going_to_sleep
        if not going_to_sleep:
            self.woke_at = time.monotonic()
            self.paused.clear()
            self.retry_soon()

    def retry_soon(self):
        self.tries = 0
        self.retry_later()

    def retry_later(self):
        if self.timer is not None:
            GLib.source_remove(self.timer)
        # The first try is quick, but leaves time for the audio to be ready
        delay = 2 if self.tries == 0 else FAST if self.tries < FAST_TRIES else SLOW
        self.timer = GLib.timeout_add_seconds(delay, self.attempt)

    def targets(self):
        """The headphones to call, or none if some are already connected"""
        try:
            objects = self.bus.call_sync(
                BLUEZ, "/", "org.freedesktop.DBus.ObjectManager", "GetManagedObjects",
                None, None, Gio.DBusCallFlags.NO_AUTO_START, 5000, None,
            ).unpack()[0]
        except GLib.Error:
            return []  # BlueZ isn't running: on_added notices when it is
        devices = {
            path: interfaces[DEVICE] for path, interfaces in objects.items()
            if interfaces.get(DEVICE, {}).get("Icon", "").startswith("audio-")
        }
        if any(device["Connected"] for device in devices.values()):
            return []
        return [
            path for path, device in devices.items()
            if device["Paired"] and device["Trusted"] and path not in self.paused
            and objects[device["Adapter"]][ADAPTER]["Powered"]
        ]

    def attempt(self):
        self.timer = None
        if not self.connecting:
            targets = self.targets()
            if targets:
                self.connecting = True
                self.connect(targets[self.tries % len(targets)])
                self.tries += 1
        return GLib.SOURCE_REMOVE

    def connect(self, path):
        self.bus.call(
            BLUEZ, path, DEVICE, "Connect", None, None,
            Gio.DBusCallFlags.NO_AUTO_START, 30000, None, self.on_connect_done, path,
        )

    def on_connect_done(self, bus, result, path):
        self.connecting = False
        try:
            bus.call_finish(result)
            self.connected_at[path] = float("-inf")  # It worked, however short
            print(f"Connected to {path}", flush=True)
        except GLib.Error:
            pass  # Off or out of range
        # Checks again, and stops there if they are connected
        if self.timer is None:
            self.retry_later()


if __name__ == "__main__":
    AutoConnect(Gio.bus_get_sync(Gio.BusType.SYSTEM)).start()
    GLib.MainLoop().run()
