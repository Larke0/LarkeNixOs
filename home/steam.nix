# Steam plugins
{ inputs, pkgs, ... }:

let
  millennium = inputs.nixos-millennium.packages.${pkgs.stdenv.hostPlatform.system};
in
{
  # Shows Steam's notifications through Caelestia instead of Steam's own popups
  programs.steam.plugins = [
    millennium.steam-native-notifications

    # Asks to close the open game before starting another one in Big Picture
    (millennium.starlight.buildStarlightPlugin {
      pname = "steam-one-game";
      version = "1.0.0";
      src = ../modules/steam-one-game;
    })

    # Big Picture ignores the controller while another window has the focus
    (millennium.starlight.buildStarlightPlugin {
      pname = "steam-background-input";
      version = "1.0.0";
      src = ../modules/steam-background-input;
    })

    # Makes Steam's Final Fantasy XIV start the ffxiv script (see ffxiv.nix)
    (millennium.starlight.buildStarlightPlugin {
      pname = "steam-ffxiv";
      version = "1.0.0";
      src = ../modules/steam-ffxiv;
    })
  ];
}
