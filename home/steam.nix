# Steam plugins
{ inputs, pkgs, ... }:

{
  # Shows Steam's notifications through Caelestia instead of Steam's own popups
  programs.steam.plugins = [
    inputs.nixos-millennium.packages.${pkgs.stdenv.hostPlatform.system}.steam-native-notifications
  ];
}
