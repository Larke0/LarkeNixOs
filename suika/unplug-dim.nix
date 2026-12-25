# Dims the screen to 40% on battery, and restores the previous brightness when
# plugged in. Brightness changed by hand while on battery is left alone.
{ pkgs, ... }:

let
  unplugDim = pkgs.writeShellApplication {
    name = "unplug-dim";
    runtimeInputs = [ pkgs.coreutils ];
    text = ''
      ac=''${AC_DIR:-/sys/class/power_supply/ACAD}
      screen=''${SCREEN_DIR:-/sys/class/backlight/intel_backlight}
      # Exists only while on battery: the brightness from before unplugging
      saved=''${STATE_DIRECTORY:?}/brightness

      if [ "$(cat "$ac/online")" = 0 ]; then
        # Already handled this unplug
        [ ! -e "$saved" ] || exit 0
        now=$(cat "$screen/brightness")
        dim=$(( $(cat "$screen/max_brightness") * 40 / 100 ))
        echo "$now" > "$saved"
        if [ "$now" -gt "$dim" ]; then echo "$dim" > "$screen/brightness"; fi
      elif [ -e "$saved" ]; then
        cat "$saved" > "$screen/brightness"
        rm "$saved"
      fi
    '';
  };
in
{
  # Also runs at boot, in case the charger changed while the laptop was off
  systemd.services.unplug-dim = {
    description = "Dim the screen on battery";
    wantedBy = [ "multi-user.target" ];
    after = [ "systemd-backlight@backlight:intel_backlight.service" ];
    startLimitIntervalSec = 0;
    serviceConfig = {
      Type = "oneshot";
      StateDirectory = "unplug-dim";
      ExecStart = "${unplugDim}/bin/unplug-dim";
    };
  };

  services.udev.extraRules = ''
    ACTION=="change", SUBSYSTEM=="power_supply", KERNEL=="ACAD", RUN+="${pkgs.systemd}/bin/systemctl --no-block start unplug-dim.service"
  '';
}
