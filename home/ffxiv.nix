# Final Fantasy XIV:
#   "ffxiv"          opens XIVLauncher, or starts the game directly with --play. If Steam's
#                    version is installed, modules/steam-ffxiv makes it start this too
#   "ffxiv-reshade"  installs ReShade again. Presets are up to you
#   "ffxiv-proton"   puts XIVLauncher on Proton's wine, DXVK and vkd3d-proton, on Wayland (needed for
#                    FSR 4 with OptiScaler, which is installed by hand), or --remove undoes it
{ config, lib, osConfig, pkgs, ... }:

let
  reshade = pkgs.writeShellApplication {
    name = "ffxiv-reshade";
    runtimeInputs = with pkgs; [ coreutils curl diffutils gnugrep gnutar gzip _7zz procps ];
    text = builtins.readFile ../scripts/ffxiv-reshade.sh;
  };

  # Proton (from Chaotic-Nyx): OptiScaler's FSR 4 needs its wine, DXVK and vkd3d-proton
  proton = pkgs.proton-cachyos-bin.steamcompattool;
  # Proton's wine set up for XIVLauncher on NixOS: see the script
  wineWrapper = pkgs.writeShellApplication {
    name = "xivlauncher-wine";
    runtimeInputs = with pkgs; [ coreutils gnugrep gnused procps systemd ];
    runtimeEnv = {
      PROTON = "${proton}";
      # Steam's runtime, for the libraries Proton's wine expects
      RUNTIME = "${osConfig.programs.steam.package.run.fhsenv}/usr";
      # Not in that runtime, and wine only finds controllers with it
      SDL2 = "${lib.getLib pkgs.SDL2}";
    };
    text = builtins.readFile ../scripts/xivlauncher-wine.sh;
  };
  # The folder XIVLauncher's "Custom" wine points at. It looks for wine64 in it
  xivWine = pkgs.runCommand "xivlauncher-proton-wine" { } ''
    mkdir -p $out/bin
    ln -s ${wineWrapper}/bin/xivlauncher-wine $out/bin/wine
    ln -s ${wineWrapper}/bin/xivlauncher-wine $out/bin/wine64
    ln -s ${proton}/files/bin/wineserver $out/bin/wineserver
  '';
  # A path that stays the same across rebuilds, for launcher.ini
  xivWinePath = "${config.xdg.dataHome}/ffxiv-proton/wine";

  protonSetup = pkgs.writeShellApplication {
    name = "ffxiv-proton";
    runtimeInputs = with pkgs; [ coreutils diffutils findutils gawk gnugrep gnused procps ];
    runtimeEnv = {
      PROTON = "${proton}";
      XIV_WINE = xivWinePath;
    };
    text = builtins.readFile ../scripts/ffxiv-proton.sh;
  };

  # The script puts this in ~/.local/share/applications, and removes it when Steam has its own
  desktopEntry = pkgs.makeDesktopItem {
    name = "ffxiv";
    desktopName = "Final Fantasy XIV";
    comment = "Log in and play";
    exec = "ffxiv --play";
    icon = "${../dots/icons/ffxiv.png}";
    categories = [ "Game" ];
    startupWMClass = "ffxiv_dx11.exe";
  };

  # XIVLauncher.Core, Steam and kitty come from the system's PATH
  ffxiv = pkgs.writeShellApplication {
    name = "ffxiv";
    runtimeInputs = with pkgs; [ bash binutils-unwrapped coreutils curl diffutils findutils gnugrep gnused jq libnotify procps reshade protonSetup util-linux ];
    runtimeEnv.DESKTOP_ENTRY = "${desktopEntry}/share/applications/ffxiv.desktop";
    text = builtins.readFile ../scripts/ffxiv.sh;
  };
in
{
  home.packages = [ ffxiv reshade protonSetup ];

  xdg.dataFile."ffxiv-proton/wine".source = xivWine;

  home.activation.ffxivDesktopEntry = lib.hm.dag.entryAfter [ "linkGeneration" ] ''
    run ${ffxiv}/bin/ffxiv --desktop-entry || true
  '';

  # Replaces the xivlauncher package's own entry, so it goes through the script too
  xdg.desktopEntries.xivlauncher = {
    name = "XIVLauncher";
    comment = "Custom launcher for FFXIV";
    exec = "ffxiv";
    icon = "xivlauncher";
    categories = [ "Game" ];
    settings.StartupWMClass = "XIVLauncher.Core";
  };
}
