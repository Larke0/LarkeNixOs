# Game streaming: Moonlight (client) on both machines, Sunshine (host) on kohaku.
# Connect from suika with Moonlight to "kohaku" (or 100.98.240.121) over Tailscale.
# First time: open https://localhost:47990 on kohaku to set a login and pair.
# To turn kohaku on from afar, run "wake-kohaku" (kaseki sends the Wake-on-LAN packet).
{ config, lib, pkgs, ... }:

let
  isHost = config.networking.hostName == "kohaku";

  # kaseki is always on and on the same network as kohaku, so it sends the
  # packet: a computer that is off can't be reached through Tailscale.
  wake-kohaku = pkgs.writeShellScriptBin "wake-kohaku" ''
    set -u
    mac=a8a1597ca75f # kohaku's ethernet, enp5s0
    echo "Asking kaseki to wake kohaku..."
    ${pkgs.openssh}/bin/ssh larke@kaseki "python3 -c \"
    import socket, time
    packet = bytes.fromhex('ff' * 6 + '$mac' * 16)
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.setsockopt(socket.SOL_SOCKET, socket.SO_BROADCAST, 1)
    for _ in range(3):
        s.sendto(packet, ('255.255.255.255', 9))
        time.sleep(0.5)
    \"" || { echo "Couldn't reach kaseki"; exit 1; }

    echo "Packet sent, waiting for kohaku to come up (up to 3 minutes)..."
    for _ in $(seq 90); do
      if ${pkgs.coreutils}/bin/timeout 2 ${pkgs.bash}/bin/bash -c '</dev/tcp/kohaku/22' 2>/dev/null; then
        echo "kohaku is up, logging in."
        sleep 5 # let SSH finish starting
        exec ${pkgs.openssh}/bin/ssh -t kohaku remote-login
      fi
      sleep 2
    done
    echo "kohaku didn't come up. Is Wake-on-LAN on in its BIOS, and is the ethernet cable in?"
    exit 1
  '';

  # Logs in once from SDDM over SSH, so Sunshine starts: a temporary autologin
  # file, which is deleted right after. The password also unlocks GNOME Keyring,
  # which an autologin can't do by itself. Then it locks the screen: unlock it
  # through Moonlight. "remote-login --no-lock" leaves it unlocked.
  remote-login = pkgs.writeShellScriptBin "remote-login" ''
    set -u
    conf=/etc/sddm.conf.d/50-remote-login.conf
    me=$(id -un)
    lock=1
    [ "''${1:-}" = --no-lock ] && lock=0

    # The user's desktop session on the screen, if there is one
    session_id() {
      local id uid user seat rest
      while read -r id uid user seat rest; do
        if [ "$user" = "$me" ] && [ "$seat" = seat0 ] &&
           [ "$(loginctl show-session "$id" -p Type --value)" = wayland ]; then
          echo "$id"
          return
        fi
      done < <(loginctl list-sessions --no-legend)
    }

    wait_for() { # seconds, command...
      local n=$1; shift
      for _ in $(seq "$n"); do "$@" >/dev/null 2>&1 && return 0; sleep 1; done
      return 1
    }
    has_session() { [ -n "$(session_id)" ]; }

    if has_session; then
      echo "Already logged in on kohaku."
      exit 0
    fi

    read -rsp "Password for $me on kohaku: " pw; echo
    root() { printf '%s\n' "$pw" | /run/wrappers/bin/sudo -S -p "" "$@"; }
    root true 2>/dev/null || { echo "Wrong password."; exit 1; }

    echo "Logging in..."
    printf '[Autologin]\nUser=%s\nSession=hyprland.desktop\nRelogin=false\n' "$me" |
      root tee "$conf" >/dev/null
    trap 'root rm -f "$conf"' EXIT
    root systemctl restart display-manager

    if ! wait_for 60 has_session; then
      echo "The desktop didn't start. Check SDDM on kohaku."
      exit 1
    fi
    root rm -f "$conf"
    trap - EXIT

    if wait_for 30 pgrep -u "$me" -x gnome-keyring-d &&
       printf '%s' "$pw" | gnome-keyring-daemon --unlock >/dev/null 2>&1; then
      echo "Keyring unlocked."
    else
      echo "Couldn't unlock the keyring, it may ask for the password later."
    fi
    unset pw

    if wait_for 60 systemctl --user is-active sunshine; then
      echo "Sunshine is running, connect with Moonlight."
    else
      echo "Sunshine didn't start: systemctl --user status sunshine"
    fi

    if [ "$lock" = 1 ]; then
      if wait_for 30 caelestia shell ipc call lock lock; then
        echo "Screen locked, unlock it through Moonlight."
      else
        echo "Couldn't lock the screen."
      fi
    fi
  '';
in
{
  environment.systemPackages = [ pkgs.moonlight-qt ]
    ++ (if isHost then [ remote-login ] else [ wake-kohaku ]);

  # In case remote-login was interrupted, don't keep logging in by itself
  systemd.tmpfiles.rules = lib.mkIf isHost [ "r /etc/sddm.conf.d/50-remote-login.conf" ];

  services.sunshine = lib.mkIf isHost {
    enable = true;
    autoStart = true;   # starts with the graphical session
    capSysAdmin = true; # needed to capture the screen on Wayland (KMS)
    openFirewall = false;
  };

  # Like SSH: only reachable through Tailscale, not from the local network.
  # Base port 47989; these are the offsets Sunshine uses.
  networking.firewall.interfaces.tailscale0 = lib.mkIf isHost {
    allowedTCPPorts = [ 47984 47989 47990 48010 ];
    allowedUDPPorts = [ 47998 47999 48000 48002 48010 ];
  };

  # Wake-on-LAN for wired connections (64 = wake on magic packet). Set through
  # NetworkManager: a networking.interfaces wakeOnLan .link file would replace
  # systemd's default one for the card, and with it the enp5s0 name.
  # Also needs Wake-on-LAN turned on in the BIOS.
  networking.networkmanager.connectionConfig = lib.mkIf isHost {
    "ethernet.wake-on-lan" = 64;
  };
}
