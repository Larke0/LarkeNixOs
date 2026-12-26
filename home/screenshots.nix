# Keeps Caelestia's screenshots in ~/Pictures/Screenshots, with a .png extension
{ config, pkgs, ... }:

let
  # Links to a path on disk instead of copying it into the Nix store
  link = config.lib.file.mkOutOfStoreSymlink;

  # Renames extensionless Caelestia screenshots to .png when they're PNG images
  screenshotExt = pkgs.writeShellApplication {
    name = "screenshot-ext";
    runtimeInputs = [ pkgs.file pkgs.coreutils ];
    text = ''
      dir="$HOME/Pictures/Screenshots"
      for f in "$dir"/*; do
        [ -f "$f" ] || continue
        case "$(basename -- "$f")" in
          *.*) continue ;;
        esac
        if [ "$(file -b --mime-type -- "$f")" = "image/png" ]; then
          mv -n -- "$f" "$f.png"
        fi
      done
    '';
  };
in

{
  # Caelestia screenshots: link its screenshot folder to ~/Pictures/Screenshots
  home.file.".cache/caelestia/screenshots".source = link "/home/larke/Pictures/Screenshots";

  # Runs the rename whenever the screenshot folder changes
  systemd.user.services.screenshot-ext = {
    Unit.Description = "Add .png to extensionless Caelestia screenshots";
    Service = {
      Type = "oneshot";
      ExecStart = "${screenshotExt}/bin/screenshot-ext";
    };
  };

  systemd.user.paths.screenshot-ext = {
    Unit.Description = "Watch the Caelestia screenshot folder";
    Path.PathChanged = "/home/larke/Pictures/Screenshots";
    Install.WantedBy = [ "default.target" ];
  };
}
