"""Reconnects Bluetooth headphones and speakers the way Android does.

Calls the last audio device that was used, for a few minutes, after logging in,
waking the computer, turning Bluetooth on, or losing the signal. Then it gives
up: devices call the computer themselves when they turn on.
One that was disconnected by hand isn't called again until it has been connected,
or the computer wakes, Bluetooth is turned on, or you log in.
Run by system/bluetooth-autoconnect.nix.
"""

import os
import time
from pathlib import Path

from gi.repository import Gio, GLib

BLUEZ = "org.bluez"
ADAPTER = "org.bluez.Adapter1"
DEVICE = "org.bluez.Device1"

# A shorter connection is a failed attempt, unless BlueZ said that it worked
LASTED = 5
# Anything else, like a timeout, means the signal was lost. "Remote" is also used
# when disconnecting here, as headphones hang up first once their audio is closed
BY_HAND = ("org.bluez.Reason.Local", "org.bluez.Reason.Remote")
# Sleeping also disconnects them, which can be reported just after waking
WAKING = 15
# The first try is quick, but leaves time for the audio to be ready
FIRST, DELAY, TRIES = 2, 10, 12


class AutoConnect:
    def __init__(self, bus, last_file):
        self.bus = bus
        self.last_file = last_file  # The address of the last device used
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
        for path, device in self.audio_devices().items():
            if device["Connected"]:
                self.remember(path)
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
            self.remember(path)
        elif interface == DEVICE and changed.get("Bonded"):
            self.remember(path)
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
            self.timer = None
        if self.tries < TRIES:
            self.timer = GLib.timeout_add_seconds(DELAY if self.tries else FIRST, self.attempt)

    def audio_devices(self):
        """Every known headphone or speaker whose Bluetooth adapter is on"""
        try:
            objects = self.bus.call_sync(
                BLUEZ, "/", "org.freedesktop.DBus.ObjectManager", "GetManagedObjects",
                None, None, Gio.DBusCallFlags.NO_AUTO_START, 5000, None,
            ).unpack()[0]
        except GLib.Error:
            return {}  # BlueZ isn't running: on_added notices when it is
        return {
            path: interfaces[DEVICE] for path, interfaces in objects.items()
            if interfaces.get(DEVICE, {}).get("Icon", "").startswith("audio-")
            and objects[interfaces[DEVICE]["Adapter"]][ADAPTER]["Powered"]
        }

    def remember(self, path):
        device = self.audio_devices().get(path)
        if device and device["Bonded"]:  # Not one that is only being tried
            self.last_file.write_text(device["Address"])

    def target(self):
        """The device to call, or None, also if another one is connected"""
        devices = self.audio_devices()
        if any(device["Connected"] for device in devices.values()):
            return None
        last = self.last_file.read_text() if self.last_file.exists() else None
        for path, device in devices.items():
            if device["Address"] == last and device["Paired"] and path not in self.paused:
                return path
        return None

    def attempt(self):
        self.timer = None
        if not self.connecting:
            path = self.target()
            if path:
                self.connecting = True
                self.tries += 1
                self.connect(path)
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
        # Checks again, and stops there if it is connected
        if self.timer is None:
            self.retry_later()


if __name__ == "__main__":
    last_file = Path(os.environ["STATE_DIRECTORY"]) / "last-device"
    AutoConnect(Gio.bus_get_sync(Gio.BusType.SYSTEM), last_file).start()
    GLib.MainLoop().run()
