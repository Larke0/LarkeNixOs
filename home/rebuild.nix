# "rebuild" and "update" commands that keep their output in a log file,
# "nixgit" (npush, npull) to keep both machines' configs in step through GitHub,
# and "reboot-eac" to restart into the eac boot entry once
{ pkgs, ... }:

let
  nixgit = pkgs.writeShellApplication {
    name = "nixgit";
    runtimeInputs = with pkgs; [ coreutils getent git gnused jq openssh ];
    text = builtins.readFile ../scripts/nixgit.sh;
  };
in
{
  # sudo, nixos-rebuild, nix and caelestia come from the system's PATH
  home.packages = [
    nixgit
    (pkgs.writeShellApplication {
      name = "rebuild";
      runtimeInputs = with pkgs; [ coreutils findutils gawk git gnugrep gnused jq less libnotify util-linux nixgit ];
      text = builtins.readFile ../scripts/rebuild.sh;
    })
    # Restart into the newest "eac" boot entry, just this once
    (pkgs.writeShellApplication {
      name = "reboot-eac";
      runtimeInputs = with pkgs; [ jq systemd ];
      text = ''
        entry=$(bootctl list --json=short 2> /dev/null \
          | jq -r 'first(.[] | select(.title | endswith("(eac)"))) | .id // empty')
        [ -n "$entry" ] || { echo "No eac boot entry found"; exit 1; }
        systemctl reboot --boot-loader-entry="$entry"
      '';
    })
  ];

  programs.fish.shellAliases.update = "rebuild update";
}
