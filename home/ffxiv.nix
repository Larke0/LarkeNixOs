# Final Fantasy XIV:
#   "ffxiv"          opens XIVLauncher, or starts the game directly with --play
#   "ffxiv-reshade"  installs ReShade again. Presets are up to you
#   "ffxiv-fsr4"     sets up FSR 4 (OptiScaler) again, or --remove turns it off
{ config, osConfig, pkgs, ... }:

let
  reshade = pkgs.writeShellApplication {
    name = "ffxiv-reshade";
    runtimeInputs = with pkgs; [ coreutils curl diffutils gnugrep gnutar gzip _7zz procps ];
    text = builtins.readFile ../scripts/ffxiv-reshade.sh;
  };

  # FSR 4 needs Proton's wine, DXVK and vkd3d-proton (from Chaotic-Nyx)
  proton = pkgs.proton-cachyos-bin.steamcompattool;
  # Proton's wine set up for XIVLauncher on NixOS: see the script
  wineWrapper = pkgs.writeShellApplication {
    name = "xivlauncher-wine";
    runtimeInputs = with pkgs; [ coreutils gnugrep gnused procps ];
    runtimeEnv = {
      PROTON = "${proton}";
      # Steam's runtime, for the libraries Proton's wine expects
      RUNTIME = "${osConfig.programs.steam.package.run.fhsenv}/usr";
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
  xivWinePath = "${config.xdg.dataHome}/ffxiv-fsr4/wine";

  fsr4 = pkgs.writeShellApplication {
    name = "ffxiv-fsr4";
    runtimeInputs = with pkgs; [ coreutils diffutils findutils gnugrep gnused procps unzip xdg-user-dirs ];
    runtimeEnv = {
      PROTON = "${proton}";
      XIV_WINE = xivWinePath;
    };
    text = builtins.readFile ../scripts/ffxiv-fsr4.sh;
  };

  # XIVLauncher.Core, Steam and kitty come from the system's PATH
  ffxiv = pkgs.writeShellApplication {
    name = "ffxiv";
    runtimeInputs = with pkgs; [ bash binutils-unwrapped coreutils curl findutils gnugrep gnused jq libnotify procps reshade fsr4 util-linux ];
    text = builtins.readFile ../scripts/ffxiv.sh;
  };
in
{
  home.packages = [ ffxiv reshade fsr4 ];

  xdg.dataFile."ffxiv-fsr4/wine".source = xivWine;

  xdg.desktopEntries.ffxiv = {
    name = "Final Fantasy XIV";
    comment = "Log in and play";
    exec = "ffxiv --play";
    icon = "${../dots/icons/ffxiv.png}";
    categories = [ "Game" ];
    settings.StartupWMClass = "ffxiv_dx11.exe";
  };
}
