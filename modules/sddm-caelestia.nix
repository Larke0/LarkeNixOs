{ config, pkgs, ... }:
let
  themeDir = "/var/lib/sddm/themes";

  src = pkgs.fetchFromGitHub {
    owner = "ItsABigIgloo";
    repo = "caelestia-sddm";
    rev = "main";
    sha256 = "sha256-gtOB+NKD8Ixxbqwz/fYhLU68ldnDLiMtyR7Rz2cz9Go=";
  };

  caelestiaSddm = pkgs.stdenvNoCC.mkDerivation {
    pname = "caelestia-sddm";
    version = "unstable";
    inherit src;
    patches = [ ./sddm-battery-wallpaper.patch ]; # Pause the video wallpaper and logo on battery
    installPhase = ''
      runHook preInstall
      mkdir -p $out/share/sddm/themes
      cp -r themes/locklike $out/share/sddm/themes/caelestia
      sed -i 's/^os=.*/os=NixOS/' $out/share/sddm/themes/caelestia/theme.conf
      runHook postInstall
    '';
  };

  # Copies the user's current Caelestia colours, wallpaper and profile picture into the theme.
  syncScript = pkgs.writeShellApplication {
    name = "caelestia-sddm-sync";
    runtimeInputs = with pkgs; [ coreutils gnused jq util-linux ];
    text = ''
      user=larke
      state=/home/$user/.local/state/caelestia
      theme=${themeDir}/caelestia
      defaults=${caelestiaSddm}/share/sddm/themes/caelestia/theme.conf

      # Read files as the user, so root never follows a path they can't read.
      as_user() { runuser -u "$user" -- "$@"; }

      tmp=$(mktemp -d)
      trap 'rm -rf "$tmp"' EXIT

      # Colours: theme.conf key <- scheme.json colour
      if as_user cat "$state/scheme.json" > "$tmp/scheme.json"; then
        jq -r '
          .colours as $c
          | {
              background: $c.background,
              mainCard: $c.background,
              subComponents: $c.surfaceContainer,
              text: $c.onSurface,
              textDark: $c.tertiary,
              primary: $c.primaryPaletteKeyColour,
              onPrimary: $c.onPrimary,
              secondary: $c.secondary,
              onSecondary: $c.onSecondary,
              tertiary: $c.tertiary,
              onTertiary: $c.onTertiary,
              onSuccess: $c.onSuccess,
              inverseOnSurface: $c.inverseOnSurface,
              surface: $c.surface,
              surfaceVariant: $c.surfaceContainerHighest,
              surfaceContainerLow: $c.surfaceContainerLow,
              surfaceContainer: $c.surfaceContainer,
              surfaceContainerHigh: $c.surfaceContainerHigh,
              outline: $c.outline,
              error: $c.error
            }
          | to_entries[]
          | select(.value // "" | test("^[0-9a-fA-F]{6}$"))
          | "s/^\(.key)=.*/\(.key)=#\(.value)/"
        ' "$tmp/scheme.json" > "$tmp/colours.sed"
        echo "s/^host=.*/host=${config.networking.hostName}/" >> "$tmp/colours.sed"
        sed -f "$tmp/colours.sed" "$defaults" > "$tmp/theme.conf"
        install -m 0644 "$tmp/theme.conf" "$theme/theme.conf"
        echo "synced colours"
      fi

      # Wallpaper: images need no extension, videos are found by theirs.
      if wallpaper=$(as_user cat "$state/wallpaper/path.txt") \
        && as_user cat "$wallpaper" > "$tmp/wallpaper"; then
        dest=background
        ext=''${wallpaper##*.}
        case "''${ext,,}" in
          mp4|m4v|webm|mkv|mov|avi) dest=background.''${ext,,} ;;
        esac
        rm -f "$theme"/assets/background "$theme"/assets/background.*
        install -m 0644 "$tmp/wallpaper" "$theme/assets/$dest"
        echo "synced wallpaper"
      fi

      # Profile picture: avatar.face.icon is the first name the theme tries.
      if as_user cat "/home/$user/.face" > "$tmp/face"; then
        install -m 0644 "$tmp/face" "$theme/assets/avatar.face.icon"
        echo "synced profile picture"
      fi
    '';
  };
in
{
  environment.systemPackages = [ syncScript ];

  services.displayManager.sddm = {
    settings.Theme.ThemeDir = themeDir;
    # Lets the theme read the charger state, see sddm-battery-wallpaper.patch
    settings.General.GreeterEnvironment = "QML_XHR_ALLOW_FILE_READ=1";
    theme = "caelestia";
    extraPackages = with pkgs.qt6; [
      qt5compat
      qtsvg
      qtmultimedia
    ];
  };

  # Boot: copy colours, wallpaper and profile picture before SDDM starts.
  systemd.services.caelestia-sddm-sync = {
    description = "Sync Caelestia colours into the SDDM theme (boot)";
    wantedBy = [ "multi-user.target" ];
    before = [ "display-manager.service" ];
    serviceConfig = {
      Type = "oneshot";
      ExecStart = "${syncScript}/bin/caelestia-sddm-sync";
    };
  };

  # Runtime: re-sync when the Caelestia scheme, wallpaper or profile picture changes.
  systemd.services.caelestia-sddm-watch = {
    description = "Copy Caelestia SDDM colours when they change";
    startLimitIntervalSec = 0;
    serviceConfig = {
      Type = "oneshot";
      # Wallpaper and scheme are written moments apart; let both land.
      ExecStartPre = "${pkgs.coreutils}/bin/sleep 2";
      ExecStart = "${syncScript}/bin/caelestia-sddm-sync";
    };
  };

  systemd.paths.caelestia-sddm-watch = {
    wantedBy = [ "multi-user.target" ];
    pathConfig.PathChanged = [
      "/home/larke/.local/state/caelestia/scheme.json"
      "/home/larke/.local/state/caelestia/wallpaper/path.txt"
      "/home/larke/.face"
    ];
  };

  system.activationScripts.caelestiaSddmTheme.text = ''
    install -d -m 0755 ${themeDir}

    # Keep the other installed themes visible to SDDM
    for t in /run/current-system/sw/share/sddm/themes/*; do
      [ -e "$t" ] || continue
      ln -sfn "$t" ${themeDir}/$(basename "$t")
    done

    if [ "$(readlink /var/lib/sddm/caelestia-source 2>/dev/null)" != "${caelestiaSddm}" ]; then
      rm -rf ${themeDir}/caelestia
      cp -rL ${caelestiaSddm}/share/sddm/themes/caelestia ${themeDir}/caelestia
      chmod -R u+w ${themeDir}/caelestia
      ln -sfn ${caelestiaSddm} /var/lib/sddm/caelestia-source
    fi
  '';

  fonts.packages = with pkgs; [
    rubik
    roboto
    material-symbols
    nerd-fonts.caskaydia-cove
  ];
}
