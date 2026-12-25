# Home Manager module: tints the Papirus folder icons with Caelestia's accent
# colour and keeps the colour scheme tied to the wallpaper.
{ config, pkgs, lib, ... }:

let
  caelestia = "${config.programs.caelestia.cli.package}/bin/caelestia";

  # Just the folder icons, with placeholders where Papirus has its blue. All other
  # icons still come from the system Papirus.
  folderTemplate = pkgs.runCommand "papirus-folder-template" { } ''
    src=${pkgs.papirus-icon-theme}/share/icons
    for theme in Papirus Papirus-Dark Papirus-Light; do
      mkdir -p $out/$theme
      cp $src/$theme/index.theme $out/$theme/
      touch $out/$theme/.caelestia-folders
      for size in 22x22 24x24 32x32 48x48 64x64; do
        if [ $theme = Papirus ]; then
          mkdir -p $out/Papirus/$size/places
          for icon in $src/Papirus/$size/places/*.svg; do
            case "$(basename "$(readlink -f "$icon")")" in
              folder-blue.svg|folder-blue-*.svg|user-blue.svg|user-blue-*.svg)
                sed -e 's/#5294e2/@MAIN@/gI' -e 's/#4877b1/@SHADE@/gI' -e 's/#1d344f/@GLYPH@/gI' \
                  "$icon" > "$out/Papirus/$size/places/$(basename "$icon")" ;;
            esac
          done
        else
          ln -s ../Papirus/$size $out/$theme/$size
        fi
        ln -s $size $out/$theme/$size@2x
      done
      ln -s 48x48 $out/$theme/96x96
      ln -s 64x64 $out/$theme/128x128
    done
    grep -q @MAIN@ $out/Papirus/48x48/places/folder.svg
  '';

  # Caelestia runs this after every scheme or wallpaper change
  tintFolders = pkgs.writeShellApplication {
    name = "caelestia-tint-folders";
    runtimeInputs = with pkgs; [ coreutils findutils gnused jq dconf util-linux ];
    text = ''
      scheme="''${XDG_STATE_HOME:-$HOME/.local/state}/caelestia/scheme.json"
      icons="''${XDG_DATA_HOME:-$HOME/.local/share}/icons"
      [ -e "$scheme" ] || exit 0
      mkdir -p "$icons"

      exec 9> "$icons/.caelestia-folders.lock"
      flock 9

      # Never touch a Papirus install that this script did not create
      for theme in Papirus Papirus-Dark Papirus-Light; do
        if [ -e "$icons/$theme" ] && [ ! -e "$icons/$theme/.caelestia-folders" ]; then
          echo "$icons/$theme already exists, leaving it alone" >&2
          exit 0
        fi
      done

      main=$(jq -r .colours.primary "$scheme")
      [[ $main =~ ^[0-9a-fA-F]{6}$ ]] || { echo "unexpected colour: $main" >&2; exit 1; }
      darker() {
        printf '%02x%02x%02x' $((16#''${main:0:2} * $1 / 100)) \
          $((16#''${main:2:2} * $1 / 100)) $((16#''${main:4:2} * $1 / 100))
      }

      new=$(mktemp -d "$icons/.caelestia-folders.XXXXXX")
      trap 'rm -rf "''${new:?}"' EXIT
      cp -r --no-preserve=mode,timestamps ${folderTemplate}/. "$new/"
      find "$new/Papirus" -name '*.svg' -type f -exec \
        sed -i -e "s/@MAIN@/#$main/g" -e "s/@SHADE@/#$(darker 76)/g" -e "s/@GLYPH@/#$(darker 35)/g" {} +
      for theme in Papirus Papirus-Dark Papirus-Light; do
        rm -rf "''${icons:?}/''${theme:?}"
        mv "$new/$theme" "$icons/$theme"
      done

      # Switch the icon theme away and back so open GTK apps reload it
      key=/org/gnome/desktop/interface/icon-theme
      current=$(dconf read "$key" 2>/dev/null || true)
      if [[ $current == "'Papirus"* ]]; then
        dconf write "$key" "'hicolor'" 2>/dev/null || true
        sleep 0.2
        dconf write "$key" "$current" 2>/dev/null || true
      fi
    '';
  };
in
{
  # programs.caelestia.cli.settings writes cli.json, but this Caelestia reads config.json
  xdg.configFile."caelestia/config.json".text = builtins.toJSON {
    theme.postHook = "${tintFolders}/bin/caelestia-tint-folders";
  };

  # "dynamic" generates the colours from the current wallpaper. A scheme picked by
  # hand lasts until the next rebuild or reboot.
  home.activation.caelestiaDynamicScheme = lib.hm.dag.entryAfter [ "linkGeneration" ] ''
    scheme="$HOME/.local/state/caelestia/scheme.json"
    if [ -e "$scheme" ] && [ "$(${pkgs.jq}/bin/jq -r .name "$scheme")" != dynamic ]; then
      run ${caelestia} scheme set -n dynamic || echo "could not set the dynamic Caelestia scheme" >&2
    fi
  '';

  home.activation.caelestiaFolders = lib.hm.dag.entryAfter [ "caelestiaDynamicScheme" ] ''
    run ${tintFolders}/bin/caelestia-tint-folders || echo "could not tint the folder icons" >&2
  '';
}
