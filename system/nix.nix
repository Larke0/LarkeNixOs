# Nix itself: cleanup and settings
{ ... }:

{
  nixpkgs.config.allowUnfree = true;

  nix.settings = {
    experimental-features = [ "nix-command" "flakes" ];
  };

  nix.gc = {
      automatic = true;
      dates = "weekly";
      options = "--delete-older-than 14d";
  };

  nix.optimise = {
      automatic = true;
      dates = [ "weekly" ];
  };

  system.stateVersion = "26.05";
}
