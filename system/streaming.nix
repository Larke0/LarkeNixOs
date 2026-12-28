# Game streaming: Moonlight (client) on both machines, Sunshine (host) on kohaku.
# Connect from suika with Moonlight to "kohaku" (or 100.98.240.121) over Tailscale.
# First time: open https://localhost:47990 on kohaku to set a login and pair.
# To turn kohaku on from afar, run "wake-kohaku" (kaseki sends the Wake-on-LAN packet).
{ config, lib, pkgs, ... }:

let
  isHost = config.networking.hostName == "kohaku";

  # kaseki is always on and on the same network as kohaku, so it sends the
  # packet: a computer that is off can't be reached through Tailscale.
  # Then it offers to log in on kohaku (remote-login), so Sunshine starts.
  wake-kohaku = pkgs.writeShellScriptBin "wake-kohaku" ''
    set -u
    gum=${pkgs.gum}/bin/gum
    ssh=${pkgs.openssh}/bin/ssh
    mac=a8a1597ca75f # kohaku's ethernet, enp5s0

    ok()   { $gum style --foreground 2 "✓ $*"; }
    warn() { $gum style --foreground 3 "! $*"; }
    fail() { $gum style --foreground 1 "✗ $*"; }
    step() { $gum style --faint "› $*"; }
    up()   { ${pkgs.coreutils}/bin/timeout 2 ${pkgs.bash}/bin/bash -c '</dev/tcp/kohaku/22' 2>/dev/null; }

    $gum style --border rounded --border-foreground 4 --padding "0 2" --margin "1 0" --bold "kohaku"

    if up; then
      ok "kohaku is already on"
    else
      $gum spin --spinner dot --title "Asking kaseki to wake kohaku..." -- \
        $ssh -o BatchMode=yes -o ConnectTimeout=10 larke@kaseki "python3 -c \"
    import socket, time
    packet = bytes.fromhex('ff' * 6 + '$mac' * 16)
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.setsockopt(socket.SOL_SOCKET, socket.SO_BROADCAST, 1)
    for _ in range(3):
        s.sendto(packet, ('255.255.255.255', 9))
        time.sleep(0.5)
    \"" || { fail "Couldn't reach kaseki"; exit 1; }
      ok "Wake-up packet sent through kaseki"

      if ! $gum spin --spinner dot --title "Waiting for kohaku to start..." -- \
          ${pkgs.bash}/bin/bash -c 'for _ in $(seq 90); do
            ${pkgs.coreutils}/bin/timeout 2 ${pkgs.bash}/bin/bash -c "</dev/tcp/kohaku/22" 2>/dev/null && exit 0
            sleep 2
          done; exit 1'; then
        fail "kohaku didn't start in 3 minutes"
        step "Is Wake-on-LAN on in its BIOS, and is the ethernet cable in?"
        exit 1
      fi
      $gum spin --spinner dot --title "Letting SSH finish starting..." -- sleep 5
      ok "kohaku is on"
    fi

    if $ssh kohaku remote-login --status; then
      ok "Already logged in, connect with Moonlight"
      exit 0
    fi

    echo
    if ! $gum confirm "Log in on kohaku now?" --affirmative "Yes" --negative "No"; then
      step "Left at the login screen"
      exit 0
    fi

    for _ in 1 2 3; do
      pw=$($gum input --password --prompt "Password › " --placeholder "kohaku password") || exit 1
      printf '%s\n' "$pw" | $ssh kohaku remote-login |
        while read -r kind msg; do
          case $kind in
            ok) ok "$msg" ;; warn) warn "$msg" ;; fail) fail "$msg" ;; *) step "$msg" ;;
          esac
        done
      status=''${PIPESTATUS[1]}
      unset pw
      [ "$status" = 2 ] || exit "$status" # 2: wrong password, ask again
    done
    exit 1
  '';

  # Unlocks the running GNOME Keyring's login keyring with the password on stdin.
  # "gnome-keyring-daemon --unlock" can't: it starts a new daemon instead.
  unlock-keyring = pkgs.writeScript "unlock-keyring" ''
    #!${pkgs.python3.withPackages (ps: [ ps.dbus-python ])}/bin/python3
    import sys
    import dbus

    password = sys.stdin.buffer.readline().rstrip(b"\n")
    bus = dbus.SessionBus()
    service = bus.get_object("org.freedesktop.secrets", "/org/freedesktop/secrets")
    login = "/org/freedesktop/secrets/collection/login"

    def locked():
        return bool(bus.get_object("org.freedesktop.secrets", login).Get(
            "org.freedesktop.Secret.Collection", "Locked",
            dbus_interface="org.freedesktop.DBus.Properties"))

    if not locked():
        sys.exit(0)

    # "plain": the secret isn't encrypted on the bus, which only this user can use
    _, session = dbus.Interface(service, "org.freedesktop.Secret.Service").OpenSession(
        "plain", dbus.String("", variant_level=1))
    try:
        dbus.Interface(service, "org.gnome.keyring.InternalUnsupportedGuiltRiddenInterface") \
            .UnlockWithMasterPassword(login, (session, dbus.ByteArray(b""), dbus.ByteArray(password), "text/plain"))
    except dbus.DBusException:
        pass
    sys.exit(1 if locked() else 0)
  '';

  # Logs in once from SDDM over SSH, so Sunshine starts: a temporary autologin
  # file, which is deleted right after. The password also unlocks GNOME Keyring,
  # which an autologin can't do by itself. Then it locks the screen right away:
  # unlock it through Moonlight. The password is never put on a command line
  # (printf is a builtin) or logged: it only goes through pipes to sudo and
  # unlock-keyring, and isn't exported.
  #   remote-login            asks for the password and logs in
  #   remote-login --no-lock  same, but leaves the screen unlocked
  #   remote-login --status   exits 0 if already logged in
  # Exit code 2 means a wrong password. Without a terminal it reads the password
  # from stdin and prints "ok|warn|fail|step message" lines, for wake-kohaku.
  remote-login = pkgs.writeShellScriptBin "remote-login" ''
    set -u
    conf=/etc/sddm.conf.d/50-remote-login.conf
    me=$(id -un)
    lock=1

    say() { # kind, message
      if [ -t 1 ]; then
        case $1 in ok) printf '✓ %s\n' "$2" ;; warn) printf '! %s\n' "$2" ;; fail) printf '✗ %s\n' "$2" ;; *) printf '› %s\n' "$2" ;; esac
      else
        printf '%s %s\n' "$1" "$2"
      fi
    }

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
    has_session() { [ -n "$(session_id)" ]; }

    wait_for() { # seconds, command...
      local n=$1; shift
      for _ in $(seq "$n"); do "$@" >/dev/null 2>&1 && return 0; sleep 1; done
      return 1
    }

    case "''${1:-}" in
      --status) has_session; exit ;;
      --no-lock) lock=0 ;;
    esac

    if has_session; then
      say ok "Already logged in on kohaku"
      exit 0
    fi

    if [ -t 0 ]; then
      read -rsp "Password for $me on kohaku: " pw; echo
    else
      read -r pw
    fi
    # sudo reads the password from stdin, so commands run through root() must
    # not read stdin themselves
    root() { printf '%s\n' "$pw" | /run/wrappers/bin/sudo -S -p "" "$@"; }
    root true 2>/dev/null || { say fail "Wrong password"; exit 2; }

    say step "Logging in..."
    root sh -c 'printf "[Autologin]\nUser=%s\nSession=hyprland.desktop\nRelogin=false\n" "$1" > "$2"' \
      sh "$me" "$conf"
    trap 'root rm -f "$conf"' EXIT
    if ! root grep -qx "User=$me" "$conf"; then
      say fail "Couldn't write the autologin file"
      exit 1
    fi
    root systemctl restart display-manager

    if ! wait_for 60 has_session; then
      say fail "The desktop didn't start, check SDDM on kohaku"
      exit 1
    fi
    root rm -f "$conf"
    trap - EXIT
    say ok "Logged in"

    # Lock first, so kohaku's own screen is unlocked for as short as possible
    if [ "$lock" = 1 ]; then
      if wait_for 30 caelestia shell ipc call lock lock; then
        say ok "Screen locked, unlock it through Moonlight"
      else
        say warn "Couldn't lock the screen"
      fi
    fi

    unlock_keyring() {
      printf '%s\n' "$pw" |
        DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/$(id -u)/bus" ${unlock-keyring}
    }
    if wait_for 30 unlock_keyring; then
      say ok "Keyring unlocked"
    else
      say warn "Couldn't unlock the keyring, it may ask for the password later"
    fi
    unset pw

    if wait_for 60 systemctl --user is-active sunshine; then
      say ok "Sunshine is running, connect with Moonlight"
    else
      say warn "Sunshine didn't start: systemctl --user status sunshine"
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
