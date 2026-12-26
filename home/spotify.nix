# Spotify (Spicetify)
{ inputs, pkgs, ... }:

{
  programs.spicetify =
    let
      # Point to package evaluation structures compiled by the spicetify flake input layer
      spicePkgs = inputs.spicetify-nix.legacyPackages.${pkgs.stdenv.hostPlatform.system};
    in
    {
      enable = true;

      # Function patches to append directly to the target Spotify running audio instance
      enabledExtensions = with spicePkgs.extensions; [
        adblock
        hidePodcasts
        shuffle
        catJamSynced
        beautifulLyrics
      ];
      
      # Additional pages to register into Spotify's sidebar
      enabledCustomApps = with spicePkgs.apps; [
        newReleases
        ncsVisualizer
      ];
      
      # Targeted script pieces to overwrite app behavior
      enabledSnippets = with spicePkgs.snippets; [
        rotatingCoverart
        pointer
      ];

      # The theme is set in modules/caelestia-spicetify.nix
  };
}
