# Steam theme that follows Caelestia's colours, including while Steam is open.
#
# Uses the Material theme for Millennium. Its "Matugen" mode re-reads matugen.css
# every 1.5 seconds, so that file is replaced with a link to one that Caelestia's
# post hook rewrites (see caelestia-theming.nix).
{ config, pkgs, lib, inputs, ... }:

let
  colours = "${config.xdg.stateHome}/caelestia/steam-colors.css";

  # The theme's scripts expect to be in a folder with exactly this name, which
  # the Millennium module takes from pname
  name = "Material-Theme";
in
{
  programs.steam = {
    theme = inputs.nixos-millennium.packages.${pkgs.stdenv.hostPlatform.system}.material-theme.overrideAttrs (old: {
      pname = name;
      installPhase = old.installPhase + ''
        css=$out/css/main/colors/matugen.css
        [ -f "$css" ] && grep -q '/${name}/css/main/colors/matugen.css' $out/js/main/colors/matugen.js \
          || { echo "matugen.css has moved, update caelestia-steam.nix" >&2; exit 1; }
        ln -sf ${lib.escapeShellArg colours} "$css"
      '';
    });
    millenniumConfig.themes.conditions.${name} = {
      Color = "Matugen";
      # The theme hides or moves these by default
      "Hide Big Picture Mode Button" = "no";
      "Hide Add Shelf" = "no";
      "What's New" = "Show";
      "Hide Activity Posting" = "no";
      "Hide Scrollbar" = "no";
      "Swap Dialog Buttons" = "no";
      "Experimental Settings Variant" = "no";
    };
  };
}
