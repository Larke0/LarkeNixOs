# Game recorder: replay and recordings, made with gpu-screen-recorder. Its
# overlay is part of Caelestia (modules/caelestia-recorder.patch), and it's told
# about games by dots/hypr/hyprland/gameworkspace.lua
{ config, lib, pkgs, ... }:

{
  options.gameRecorder = lib.mkOption {
    type = lib.types.attrsOf lib.types.anything;
    default = { };
    description = "Default settings that differ on this machine. What's changed in the overlay wins.";
  };

  config = {
    home.packages = [
      # gpu-screen-recorder itself is in system/gaming.nix. hyprctl, systemctl and
      # caelestia come from the PATH too
      (pkgs.writeShellApplication {
        name = "game-recorder";
        runtimeInputs = with pkgs; [ coreutils gnugrep gnused jq libnotify slurp util-linux ];
        excludeShellChecks = [ "SC2016" ]; # jq's own $variables
        text = builtins.readFile ../scripts/game-recorder.sh;
      })
    ];

    xdg.configFile."game-recorder/defaults.json".text = builtins.toJSON ({
      autoReplay = true; # Turn replay on while there is a game on the games workspace
      replaySeconds = 60;
      replayStorage = "ram"; # or "disk", which writes all the time: not for SSDs
      replayKbps = 40000; # 1 minute takes about 300 MB
      replayDir = "${config.home.homeDirectory}/Videos";
      recordDir = "${config.home.homeDirectory}/Videos";
      recordQuality = "very_high";
      fps = 60;
      mic = false;
    } // config.gameRecorder);
  };
}
