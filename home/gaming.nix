{ config, pkgs, lib, ... }:

let
  # Turns scripts/game/<name>.sh into a command on PATH.
  # runtimeInputs adds the listed tools to PATH, so the scripts don't need
  # their own PATH line.
  mkGameScript = name: deps:
    pkgs.writeShellApplication {
      inherit name;
      runtimeInputs = deps;
      # Keep the current behavior. The default strict mode (errexit, nounset)
      # would stop scripts on normal non-zero exits, such as grep finding nothing.
      bashOptions = [ ];
      # Skips shellcheck so existing scripts don't fail the build. Remove this
      # line if you want the warnings.
      checkPhase = "";
      text = builtins.readFile (../scripts/game + "/${name}.sh");
    };
in
{
  home.packages = [
    (mkGameScript "ws-back"       [ pkgs.jq pkgs.coreutils ])
    (mkGameScript "game-toggle"   [ pkgs.jq pkgs.libnotify ])
    (mkGameScript "game-slot"     [ pkgs.jq pkgs.libnotify pkgs.coreutils pkgs.gnugrep ])
    (mkGameScript "game-key"      [ ])
    (mkGameScript "heroic-toggle" [ pkgs.jq pkgs.libnotify pkgs.coreutils pkgs.util-linux pkgs.glib ])
  ];

  systemd.user.services.controller-home = {
    Unit = {
      Description = "Controller home button toggles the games workspace";
      PartOf = [ "graphical-session.target" ];
      After = [ "graphical-session.target" ];
    };
    Service = {
      ExecStart = "${pkgs.python3.withPackages (ps: [ ps.evdev ])}/bin/python3 ${../scripts/controller-home.py}";
      Restart = "always";
      RestartSec = 2;
    };
    Install.WantedBy = [ "graphical-session.target" ];
  };

  systemd.user.services.workspace-memory = {
    Unit = {
      Description = "Remember the last non-games, non-heroic workspace";
      PartOf = [ "graphical-session.target" ];
      After = [ "graphical-session.target" ];
    };
    Service = {
      ExecStart = "${pkgs.python3}/bin/python3 ${../scripts/workspace-memory.py}";
      Restart = "always";
      RestartSec = 2;
    };
    Install.WantedBy = [ "graphical-session.target" ];
  };


  home.file.".local/share/millennium/plugins/me.tysmith.steam-native-notifications.star".source =
    pkgs.fetchurl {
      url = "https://github.com/tyvsmith/steam-native-notifications/releases/latest/download/me.tysmith.steam-native-notifications.star";
      hash = "sha256-zVTKOqSc2u4eci6XjdRWOVLWEYlbTz3C/oWlWiYiBEA=";
    };
}
