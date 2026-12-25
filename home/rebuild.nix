# "rebuild" and "update" commands that keep their output in a log file
{ pkgs, ... }:

{
  # sudo, nixos-rebuild, nix and caelestia come from the system's PATH
  home.packages = [
    (pkgs.writeShellApplication {
      name = "rebuild";
      runtimeInputs = with pkgs; [ coreutils findutils gawk git gnugrep gnused jq less libnotify util-linux ];
      text = builtins.readFile ../scripts/rebuild.sh;
    })
  ];

  programs.fish.shellAliases.update = "rebuild update";
}
