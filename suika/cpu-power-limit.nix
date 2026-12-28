# Limits the CPU to 15 W on battery, with bursts up to 30 W so opening apps still
# feels fast. Puts the previous limits back when plugged in. TLP can't set this.
{ pkgs, ... }:

let
  cpuPowerLimit = pkgs.writeShellApplication {
    name = "cpu-power-limit";
    runtimeInputs = [ pkgs.coreutils ];
    text = ''
      sustained=15000000 # microwatts
      burst=30000000

      ac=/sys/class/power_supply/ACAD
      cpu=/sys/class/powercap/intel-rapl:0
      long=$cpu/constraint_0_power_limit_uw
      short=$cpu/constraint_1_power_limit_uw
      # Exists only while limited: the limits from before. Cleared by a reboot, like
      # the limits themselves
      saved=''${RUNTIME_DIRECTORY:?}/limits

      if [ "$(cat "$ac/online")" = 0 ]; then
        [ -e "$saved" ] || cat "$long" "$short" > "$saved"
        echo "$sustained" > "$long"
        echo "$burst" > "$short"
      elif [ -e "$saved" ]; then
        { read -r old_long; read -r old_short; } < "$saved"
        echo "$old_short" > "$short"
        echo "$old_long" > "$long"
        rm "$saved"
      fi
    '';
  };
in
{
  # Also runs at boot, in case it starts on battery
  systemd.services.cpu-power-limit = {
    description = "Limit CPU power on battery";
    wantedBy = [ "multi-user.target" ];
    startLimitIntervalSec = 0;
    serviceConfig = {
      Type = "oneshot";
      RuntimeDirectory = "cpu-power-limit";
      RuntimeDirectoryPreserve = true;
      ExecStart = "${cpuPowerLimit}/bin/cpu-power-limit";
    };
  };

  services.udev.extraRules = ''
    ACTION=="change", SUBSYSTEM=="power_supply", KERNEL=="ACAD", RUN+="${pkgs.systemd}/bin/systemctl --no-block start cpu-power-limit.service"
  '';
}
