#!/usr/bin/env python3
# Tracks workspace changes on the main monitor only (the one games lives on).
#   last-normal-ws: last main-monitor workspace that isn't games or heroic (Super+G)
#   last-any-ws:    last main-monitor workspace that isn't games (games emptied)
import json
import os
import socket
import subprocess
import time

SKIP_NORMAL = {"games", "heroic"}
SKIP_ANY = {"games"}
runtime = os.environ.get("XDG_RUNTIME_DIR", "/run/user/1000")
normal_path = os.path.join(runtime, "last-normal-ws")
any_path = os.path.join(runtime, "last-any-ws")


def hypr_workspaces():
    try:
        out = subprocess.run(["hyprctl", "-j", "workspaces"],
                             capture_output=True, text=True, timeout=2).stdout
        return json.loads(out or "[]")
    except (OSError, subprocess.SubprocessError, json.JSONDecodeError):
        return []


def main_monitor():
    # The games workspace is pinned to the main monitor, so its monitor is the main one
    for ws in hypr_workspaces():
        if ws.get("name") == "games":
            return ws.get("monitor")
    return None


def write(path, value):
    tmp = path + ".tmp"
    with open(tmp, "w") as f:
        f.write(value)
    os.replace(tmp, path)


def remember(ws_id, name):
    if not name or name.startswith("special:"):
        return

    main = main_monitor()
    if not main:
        return

    # Ignore workspaces that aren't on the main monitor
    ws_mon = next((w.get("monitor") for w in hypr_workspaces()
                   if str(w.get("id")) == ws_id), None)
    if ws_mon != main:
        return

    if name not in SKIP_ANY:
        write(any_path, name)
    if name not in SKIP_NORMAL:
        write(normal_path, name)


def find_sock():
    base = os.path.join(runtime, "hypr")
    if not os.path.isdir(base):
        return None
    socks = [os.path.join(base, d, ".socket2.sock") for d in os.listdir(base)]
    socks = [s for s in socks if os.path.exists(s)]
    return max(socks, key=os.path.getmtime) if socks else None


def read_events(sock):
    buf = b""
    while True:
        data = sock.recv(4096)
        if not data:
            return
        buf += data
        while b"\n" in buf:
            line, buf = buf.split(b"\n", 1)
            text = line.decode(errors="replace")
            # Format: workspacev2>>ID,NAME
            if text.startswith("workspacev2>>"):
                payload = text.split(">>", 1)[1]
                ws_id, _, name = payload.partition(",")
                remember(ws_id, name)


while True:
    path = find_sock()
    if not path:
        time.sleep(2)
        continue
    s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    try:
        s.connect(path)
        read_events(s)
    except OSError:
        pass
    finally:
        s.close()
    time.sleep(1)
