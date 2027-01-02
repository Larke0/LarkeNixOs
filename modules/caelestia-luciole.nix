# Luciole, the default file manager. Its colours come from caelestia-theming.nix.
#
# It's what opens folders and .zip files (home/default-apps.nix), SUPER + E
# (dots/hypr/hyprland/keybinds.lua), Caelestia's file manager (home/caelestia.nix) and
# "show in folder" in other apps.
{ inputs, pkgs, ... }:

{
  home.packages = [
    inputs.nixpkgs-luciole.legacyPackages.${pkgs.stdenv.hostPlatform.system}.luciole
  ];

  # Defaults. What you change in Luciole's own settings is saved in settings.toml and wins
  xdg.configFile."luciole/config.toml".text = ''
    [browser]
    terminal_command = "kitty"
    corner_radius_scale = 2.0
    background_opacity = 0.7 # Blurred by dots/hypr/hyprland/rules.lua
  '';
}
