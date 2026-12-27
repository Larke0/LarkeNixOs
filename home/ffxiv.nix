# Final Fantasy XIV:
#   "ffxiv"          opens XIVLauncher, or starts the game directly with --play
#   "ffxiv-reshade"  installs ReShade again. Presets are up to you
{ pkgs, ... }:

let
  reshade = pkgs.writeShellApplication {
    name = "ffxiv-reshade";
    runtimeInputs = with pkgs; [ coreutils curl diffutils gnugrep gnutar gzip p7zip procps ];
    text = builtins.readFile ../scripts/ffxiv-reshade.sh;
  };

  # XIVLauncher.Core, Steam and kitty come from the system's PATH
  ffxiv = pkgs.writeShellApplication {
    name = "ffxiv";
    runtimeInputs = with pkgs; [ bash binutils-unwrapped coreutils curl findutils gnugrep gnused jq libnotify procps reshade util-linux ];
    text = builtins.readFile ../scripts/ffxiv.sh;
  };
in
{
  home.packages = [ ffxiv reshade ];

  xdg.desktopEntries.ffxiv = {
    name = "Final Fantasy XIV";
    comment = "Log in and play";
    exec = "ffxiv --play";
    icon = "${../dots/icons/ffxiv.png}";
    categories = [ "Game" ];
    settings.StartupWMClass = "ffxiv_dx11.exe";
  };
}
