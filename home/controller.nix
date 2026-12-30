# The games workspace itself is in dots/hypr/hyprland/gameworkspace.lua
{ pkgs, ... }:

{
  systemd.user.services.controller-home = {
    Unit = {
      Description = "Controller home button opens games or Steam Big Picture";
      PartOf = [ "graphical-session.target" ];
      After = [ "graphical-session.target" ];
    };
    Service = {
      ExecStart = "${pkgs.python3.withPackages (ps: [ ps.evdev ])}/bin/python3 ${../scripts/controller-home.py}";
      Restart = "always";
      RestartSec = 2;
    };
    Install.WantedBy = [ "graphical-session.target" ];
  };
}
