# Connect to the Bluetooth headphones after logging in, if they are already on.
# Headphones only call the laptop when they turn on, and BlueZ never calls them
# by itself after a boot. Only on suika, so that kohaku doesn't fight over them.
{ config, pkgs, ... }:

{
  systemd.user.services.bluetooth-autoconnect = {
    description = "Connect to paired Bluetooth headphones";
    wantedBy = [ "graphical-session.target" ];
    partOf = [ "graphical-session.target" ];
    after = [ "graphical-session.target" "wireplumber.service" ];
    unitConfig.ConditionUser = "!@system"; # not on the login screen
    path = [ config.hardware.bluetooth.package pkgs.coreutils pkgs.gawk pkgs.gnugrep ];

    # Stops at the first connection, so disconnecting by hand is respected
    # until the next login.
    script = ''
      headphones() {
        bluetoothctl devices Trusted | awk '$1 == "Device" { print $2 }' |
          while read -r mac; do
            if bluetoothctl info "$mac" | grep -q 'Icon: audio-'; then echo "$mac"; fi
          done
      }
      connected() { bluetoothctl info "$1" | grep -q 'Connected: yes'; }

      tries=0
      while true; do
        for mac in $(headphones); do
          connected "$mac" || timeout 20 bluetoothctl connect "$mac" >/dev/null 2>&1 || true
          if connected "$mac"; then
            sleep 5 # make sure that it lasts
            if connected "$mac"; then
              echo "Connected to $mac"
              exit 0
            fi
          fi
        done
        # Often in the first minutes, then once a minute to save battery
        tries=$((tries + 1))
        if [ "$tries" -lt 12 ]; then sleep 10; else sleep 60; fi
      done
    '';
  };
}
