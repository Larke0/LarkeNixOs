# Keeps Hyprland and Caelestia responsive while other programs use a lot of CPU
{ config, lib, pkgs, ... }:

let
  desktopPriority = pkgs.writeShellApplication {
    name = "desktop-priority";
    runtimeInputs = [ pkgs.coreutils pkgs.gawk pkgs.procps pkgs.util-linux ];
    text = ''
      # raise <nice> <process name>
      raise() {
        local pid tid
        for pid in $(pgrep -x "$2" || true); do
          # Background threads use another scheduling class (B), so leave those alone
          for tid in $(ps -L -o tid=,cls= -p "$pid" | awk '$2 == "TS" { print $1 }'); do
            # Reset on fork: programs opened from here start at normal priority
            # instead of inheriting this one. Threads can end at any time.
            if chrt --reset-on-fork --other --pid 0 "$tid" 2> /dev/null; then
              renice -n "$1" -p "$tid" > /dev/null 2>&1 || true
              ionice -c 2 -n 4 -p "$tid" 2> /dev/null || true
            fi
          done
        done
      }

      # Process names are cut to 15 characters
      raise_all() {
        raise -15 '\.Hyprland-wrapp|Hyprland'
        raise -10 '\.quickshell-wra|quickshell'
      }

      raise_all
      # Again for what Caelestia started while loading
      sleep 10
      raise_all
    '';
  };
in
{
  # The CachyOS rules give SDDM a low priority, and the whole session inherits it
  services.ananicy.rulesProvider = pkgs.runCommand "ananicy-rules-without-sddm" { } ''
    cp -r ${pkgs.ananicy-rules-cachyos} $out
    chmod -R u+w $out
    find $out -name sddm.rules -delete
  '';

  # Raising priority needs root, so this runs as a system service...
  systemd.services.desktop-priority = {
    description = "Raise the priority of Hyprland and Caelestia";
    startLimitIntervalSec = 0;
    serviceConfig = {
      Type = "oneshot";
      ExecStart = lib.getExe desktopPriority;
    };
  };

  # ...which your session starts every time Caelestia starts
  systemd.user.services.desktop-priority = {
    description = "Ask for a higher priority for Hyprland and Caelestia";
    wantedBy = [ "caelestia.service" ];
    after = [ "caelestia.service" ];
    startLimitIntervalSec = 0;
    serviceConfig = {
      Type = "oneshot";
      ExecStart = "${config.systemd.package}/bin/systemctl --system --no-ask-password --no-block restart desktop-priority.service";
    };
  };

  security.polkit.extraConfig = ''
    polkit.addRule(function(action, subject) {
      if (
        action.id == "org.freedesktop.systemd1.manage-units" &&
        action.lookup("unit") == "desktop-priority.service" &&
        action.lookup("verb") == "restart" &&
        subject.isInGroup("users")
      ) {
        return polkit.Result.YES;
      }
    });
  '';

  # Caelestia and audio against regular apps, when both want the CPU. Normal is 100
  systemd.user.slices.session.sliceConfig.CPUWeight = 500;
}
