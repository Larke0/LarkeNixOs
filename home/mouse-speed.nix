# Pointer speed of the mice and the touchpads, on both machines. The mice's stays the
# same at any DPI of a Logitech mouse. Adjust them in Caelestia's settings, on the
# Mouse & touchpad page (modules/caelestia-mouse-page.patch), with mouse-speed, or
# the mice's with SUPER + ALT + = and - (dots/hypr/hyprland/keybinds.lua). Each
# machine saves its own in ~/.local/state/mouse-speed and touchpad-speed
{ pkgs, ... }:

let
  # The defaults. What you set wins
  mouse = 640; # Pixels for each inch the mouse moves
  touchpad = 100; # Percent of its normal speed

  mouse-speed = pkgs.writeScriptBin "mouse-speed" ''
    #!${pkgs.python3}/bin/python3
    ${builtins.readFile ../scripts/mouse-speed.py}'';
in

{
  home.packages = [ mouse-speed ];

  # It can talk to the mouse because of the udev rule in system/hardware.nix
  systemd.user.services.mouse-speed = {
    Unit = {
      Description = "Pointer speed of the mice and touchpads";
      PartOf = [ "graphical-session.target" ];
      After = [ "graphical-session.target" ];
      StartLimitIntervalSec = 0;
    };
    Service = {
      ExecStart = "${mouse-speed}/bin/mouse-speed daemon ${toString mouse} ${toString touchpad}";
      Restart = "always";
      RestartSec = 2;
    };
    Install.WantedBy = [ "graphical-session.target" ];
  };
}
