# Your personal settings (Home Manager), for both machines
{ inputs, ... }:

{
  imports = [
    # From the flake's inputs
    inputs.nixcord.homeModules.nixcord # Discord
    inputs.spicetify-nix.homeManagerModules.default # Spotify
    inputs.caelestia-shell.homeManagerModules.default
    inputs.nixos-millennium.homeManagerModules.default # Steam plugins

    ./caelestia.nix
    ./controller.nix
    ./default-apps.nix
    ./discord.nix
    ./dotfiles.nix
    ./ffxiv.nix
    ./flatpak.nix
    ./mouse-speed.nix
    ./rebuild.nix
    ./recorder.nix
    ./screenshots.nix
    ./shell.nix
    ./spotify.nix
    ./steam.nix
    ./theme.nix

    ../modules/caelestia-host.nix
    ../modules/caelestia-luciole.nix
    ../modules/caelestia-nautilus.nix
    ../modules/caelestia-spicetify.nix
    ../modules/caelestia-theming.nix
    ../modules/caelestia-zen.nix
  ];

  home.username = "larke";
  home.homeDirectory = "/home/larke";

  # The release this was first set up with. Don't change it
  home.stateVersion = "25.11";
}
