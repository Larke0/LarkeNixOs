# Same pointer speed at any DPI of a Logitech mouse, on both machines. Adjust it
# with SUPER + ALT + = and - (dots/hypr/hyprland/keybinds.lua) or mouse-speed
{ pkgs, ... }:

let
  # Pixels for each inch the mouse moves. What you set with mouse-speed wins
  speed = 640;

  mouse-speed = pkgs.writeScriptBin "mouse-speed" ''
    #!${pkgs.python3}/bin/python3
    ${builtins.readFile ../scripts/mouse-speed.py}'';
in

{
  home.packages = [ mouse-speed ];

  # It can talk to the mouse because of the udev rule in system/hardware.nix
  systemd.user.services.mouse-speed = {
    Unit = {
      Description = "Same pointer speed at any mouse DPI";
      PartOf = [ "graphical-session.target" ];
      After = [ "graphical-session.target" ];
      StartLimitIntervalSec = 0;
    };
    Service = {
      ExecStart = "${mouse-speed}/bin/mouse-speed daemon ${toString speed}";
      Restart = "always";
      RestartSec = 2;
    };
    Install.WantedBy = [ "graphical-session.target" ];
  };
}
