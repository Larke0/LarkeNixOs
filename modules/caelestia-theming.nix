# Home Manager module: applies Caelestia's colours to kitty, starship, rofi, Spotify, Zen, Steam, MangoHud and the
# Papirus folder icons, and keeps the colour scheme tied to the wallpaper.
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
  # Kitty's palette. Starship takes its colours from slots 232-255.
  kittyTheme = pkgs.writeShellApplication {
    name = "caelestia-kitty-theme";
    runtimeInputs = with pkgs; [ coreutils jq procps ];
    text = ''
      state="''${XDG_STATE_HOME:-$HOME/.local/state}/caelestia"
      [ -e "$state/scheme.json" ] || exit 0
      tmp=$(mktemp "$state/kitty-theme.XXXXXX")
      trap 'rm -f "$tmp"' EXIT
      jq -er '.colours as $c
        | { foreground: "onSurface", background: "surface", cursor: "secondary",
            selection_background: "secondaryContainer", selection_foreground: "onSecondaryContainer",
            color16: "primary", color17: "secondary", color18: "tertiary",
            color232: "onPrimary", color233: "onPrimaryContainer",
            color234: "onSecondary", color235: "onSecondaryContainer",
            color236: "onTertiary", color237: "onTertiaryContainer",
            color238: "onError", color239: "onErrorContainer",
            color244: "outline", color245: "outlineVariant",
            color248: "errorContainer", color249: "error",
            color250: "tertiaryContainer", color251: "tertiary",
            color252: "secondaryContainer", color253: "secondary",
            color254: "primaryContainer", color255: "primary" }
          + ([range(16) | { "color\(.)": "term\(.)" }] | add)
        | to_entries[] | "\(.key) #\($c[.value] // error("missing \(.value)"))"' \
        "$state/scheme.json" > "$tmp"
      mv "$tmp" "$state/kitty-theme.conf"
      # Tell open kitty windows to reload. One that is still starting would be killed
      # by the signal, so skip any that do not handle SIGUSR1 (bit 0x200) yet; those
      # read the new file anyway.
      for pid in $(pgrep -u "$(id -u)" -x 'kitty|\.kitty-wrapped' || true); do
        while read -r field mask; do
          case $field in
            SigBlk:|SigCgt:)
              if (( 16#$mask & 0x200 )); then kill -USR1 "$pid" 2>/dev/null || true; break; fi ;;
          esac
        done 2>/dev/null < "/proc/$pid/status" || true
      done
    '';
  };

  rofiTheme = pkgs.writeShellApplication {
    name = "caelestia-rofi-theme";
    runtimeInputs = with pkgs; [ coreutils jq ];
    text = ''
      state="''${XDG_STATE_HOME:-$HOME/.local/state}/caelestia"
      [ -e "$state/scheme.json" ] || exit 0
      tmp=$(mktemp "$state/rofi-colors.XXXXXX")
      trap 'rm -f "$tmp"' EXIT
      jq -er '.colours as $c
        | { bg0: "surface", bg1: "surfaceContainerHigh", bg2: "secondaryContainer", bg3: "primary",
            fg0: "onSurface", fg1: "onSurface", fg2: "onSurfaceVariant", fg3: "outline" }
        | to_entries
        | "* {", (.[] | "    \(.key): #\($c[.value] // error("missing \(.value)"));"), "}"' \
        "$state/scheme.json" > "$tmp"
      mv "$tmp" "$state/rofi-colors.rasi"
    '';
  };

  # Spotify's palette, from the one Caelestia writes for Spicetify
  spotifyTheme = pkgs.writeShellApplication {
    name = "caelestia-spotify-theme";
    runtimeInputs = with pkgs; [ coreutils gawk ];
    text = ''
      state="''${XDG_STATE_HOME:-$HOME/.local/state}/caelestia"
      ini="''${XDG_CONFIG_HOME:-$HOME/.config}/spicetify/Themes/caelestia/color.ini"
      [ -e "$ini" ] || exit 0
      tmp=$(mktemp "$state/spotify-colors.XXXXXX")
      trap 'rm -f "$tmp"' EXIT
      awk '
        BEGIN { print ":root {" }
        $2 == "=" && $3 ~ /^[0-9a-fA-F]+$/ && length($3) == 6 {
          printf "  --spice-%s: #%s;\n", $1, $3
          printf "  --spice-rgb-%s: %d,%d,%d;\n", $1, strtonum("0x" substr($3, 1, 2)),
            strtonum("0x" substr($3, 3, 2)), strtonum("0x" substr($3, 5, 2))
          n++
        }
        END { print "}"; exit n == 0 }' "$ini" > "$tmp"
      mv "$tmp" "$state/spotify-colors.css"
    '';
  };

  # Zen's interface colours, loaded by caelestia-zen.nix. Private windows keep their own.
  zenTheme = pkgs.writeShellApplication {
    name = "caelestia-zen-theme";
    runtimeInputs = with pkgs; [ coreutils jq ];
    text = ''
      state="''${XDG_STATE_HOME:-$HOME/.local/state}/caelestia"
      [ -e "$state/scheme.json" ] || exit 0
      tmp=$(mktemp "$state/zen-colors.XXXXXX")
      trap 'rm -f "$tmp"' EXIT
      jq -er '.mode as $mode | .colours as $c
        # "name+20" mixes 20% of the accent into that colour, then makes it more saturated
        | def hex: "#\($c[.] // error("missing \(.)"))";
          def colour: split("+") | if .[1] then "oklch(from color-mix(in oklab, \("primaryContainer" | hex) \(.[1])%, \(.[0] | hex)) l calc(c * 1.25) h)" else .[0] | hex end;
          def vars: to_entries[] | "    \(.key): \(.value | colour) !important;";
          "@-moz-document url-prefix(\"chrome://browser/content/browser.xhtml\") {",
          "  :root:not([privatebrowsingmode]) {",
          "    --toolbar-color-scheme: \($mode) !important;",
          "    color-scheme: \($mode) !important;",
          ({ "--zen-primary-color": "primary",
             "--zen-branding-bg": "surface+20",
             "--zen-themed-toolbar-bg-transparent": "surface+20",
             "--zen-compact-mode-toolbar-background": "surface+20",
             "--zen-compact-mode-toolbar-acrylic-background": "surface+20",
             "--zen-urlbar-background": "surfaceContainer+28",
             "--zen-dialog-background": "surfaceContainer+28",
             "--arrowpanel-background": "surfaceContainer+28",
             "--arrowpanel-color": "onSurface",
             "--toolbox-textcolor": "onSurface",
             "--toolbar-text-color": "onSurface" } | vars),
          "  }",
          "  :root:not([privatebrowsingmode]) :is(#urlbar, #urlbar *) {",
          "    color-scheme: \($mode) !important;",
          ({ "--zen-urlbar-background-base": "surfaceContainer+28",
             "--toolbar-field-color": "onSurface",
             "--toolbar-field-focus-color": "onSurface",
             "--zen-selected-bg": "primaryContainer",
             "--zen-selected-color": "onPrimaryContainer",
             "--zen-urlbar-background-transparent": "surfaceContainer+28" } | vars),
          "  }",
          "  :root:not([privatebrowsingmode]) #urlbar {",
          ({ "color": "onSurface" } | vars),
          "  }",
          "  :root:not([privatebrowsingmode]) .urlbarView-row[selected] * {",
          ({ "color": "onPrimaryContainer" } | vars),
          "  }",
          "  :root:not([privatebrowsingmode]) .tabbrowser-tab[visuallyselected] {",
          ({ "--tab-background-color-selected": "primaryContainer",
             "--tab-selected-bgcolor": "primaryContainer",
             "--toolbox-textcolor": "onPrimaryContainer",
             "color": "onPrimaryContainer" } | vars),
          "  }",
          "  :root:not([privatebrowsingmode]) .zen-browser-generic-background {",
          ({ "--zen-main-browser-background": "surface+20",
             "--zen-main-browser-background-old": "surface+20",
             "--zen-main-browser-background-toolbar": "surface+20",
             "--zen-main-browser-background-toolbar-old": "surface+20" } | vars),
          "  }",
          "}"' "$state/scheme.json" > "$tmp"
      mv "$tmp" "$state/zen-colors.css"
    '';
  };

  # Steam's palette, loaded by caelestia-steam.nix. "surfaceContainer" becomes
  # "--md-sys-color-surface-container".
  steamTheme = pkgs.writeShellApplication {
    name = "caelestia-steam-theme";
    runtimeInputs = with pkgs; [ coreutils jq ];
    text = ''
      state="''${XDG_STATE_HOME:-$HOME/.local/state}/caelestia"
      [ -e "$state/scheme.json" ] || exit 0
      tmp=$(mktemp "$state/steam-colors.XXXXXX")
      trap 'rm -f "$tmp"' EXIT
      jq -er '(.mode == "light") as $light | .colours as $c
        | def role: "  --md-sys-color-\(gsub("(?<u>[A-Z])"; "-\(.u | ascii_downcase)")): #\($c[.] // error("missing \(.)"));";
          ":root:root {",
          "  --theme-color: \"Matugen\";",
          "  --hue-rotate: 220deg;",
          "  color-scheme: only \(if $light then "light" else "dark" end) !important;",
          "  --scheme: \(if $light then "light" else "dark" end);",
          "  --scheme-light: var(\(if $light then "--ON" else "--OFF" end));",
          "  --scheme-dark: var(\(if $light then "--OFF" else "--ON" end));",
          "  --scheme-color: \(if $light then "white" else "black" end);",
          "  --scheme-color-inverse: \(if $light then "black" else "white" end);",
          "  --md-sys-color-source-color: #\($c.primary);",
          "  --md-sys-color-surface-variant: #\($c.surfaceVariant // $c.surfaceContainerHighest);",
          (("primary", "secondary", "tertiary") as $r | ($r[:1] | ascii_upcase) + $r[1:] as $R
            | $r, "\($r)Container", "\($r)Fixed", "\($r)FixedDim",
              "on\($R)", "on\($R)Container", "on\($R)Fixed", "on\($R)FixedVariant" | role),
          ("error", "errorContainer", "onError", "onErrorContainer",
           "background", "onBackground", "surface", "onSurface", "onSurfaceVariant",
           "surfaceDim", "surfaceBright", "surfaceContainerLowest", "surfaceContainerLow",
           "surfaceContainer", "surfaceContainerHigh", "surfaceContainerHighest",
           "inverseSurface", "inverseOnSurface", "inversePrimary",
           "outline", "outlineVariant" | role),
          "}"' "$state/scheme.json" > "$tmp"
      mv "$tmp" "$state/steam-colors.css"
    '';
  };

  # MangoHud's settings: the layout from dots/MangoHud plus these colours. Open games
  # pick up the new file by themselves.
  mangohudTheme = pkgs.writeShellApplication {
    name = "caelestia-mangohud-theme";
    runtimeInputs = with pkgs; [ coreutils diffutils jq ];
    text = ''
      state="''${XDG_STATE_HOME:-$HOME/.local/state}/caelestia"
      [ -e "$state/scheme.json" ] || exit 0
      tmp=$(mktemp "$state/mangohud.XXXXXX")
      trap 'rm -f "$tmp"' EXIT
      {
        cat ${../dots/MangoHud/MangoHud.conf}
        echo
        echo "font_file=${pkgs.rubik}/share/fonts/truetype/Rubik-Medium.ttf"
        ${lib.optionalString (config.caelestiaHost.mangohudGpu != null)
          ''echo "pci_dev=${config.caelestiaHost.mangohudGpu}"''}
        jq -er '.colours as $c
          | { background_color: "surface", text_color: "onSurface",
              engine_color: "primary", gpu_color: "tertiary", cpu_color: "secondary", ram_color: "primary" }
          | to_entries[] | "\(.key)=\($c[.value] // error("missing \(.value)"))"' "$state/scheme.json"
      } > "$tmp"
      # Open games go back to these settings when the file changes, so leave it if it's the same
      cmp -s "$tmp" "$state/mangohud.conf" || mv "$tmp" "$state/mangohud.conf"
    '';
  };

  postHook = pkgs.writeShellScript "caelestia-post-hook" ''
    ${kittyTheme}/bin/caelestia-kitty-theme || true
    ${rofiTheme}/bin/caelestia-rofi-theme || true
    ${spotifyTheme}/bin/caelestia-spotify-theme || true
    ${zenTheme}/bin/caelestia-zen-theme || true
    ${steamTheme}/bin/caelestia-steam-theme || true
    ${mangohudTheme}/bin/caelestia-mangohud-theme || true
    ${tintFolders}/bin/caelestia-tint-folders
  '';
in
{
  # The shell compiles its Discord theme with sass, but isn't packaged with it
  home.packages = [ pkgs.dart-sass ];

  # The shell only reads config.json at startup, so restart it when the hook changes
  systemd.user.services.caelestia.Unit.X-Restart-Triggers = [
    "${config.xdg.configFile."caelestia/config.json".source}"
  ];

  # programs.caelestia.cli.settings writes cli.json, but this Caelestia reads config.json
  xdg.configFile."caelestia/config.json".text = builtins.toJSON {
    theme.postHook = "${postHook}";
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
    run ${postHook} || echo "could not apply the Caelestia theme hook" >&2
  '';
}
