# Caelestia, the desktop shell. Its themes for other apps are in modules/caelestia-*.nix
{ config, inputs, pkgs, ... }:

let
  system = pkgs.stdenv.hostPlatform.system;

  # Quickshell, which runs Caelestia, with the same options as Caelestia's flake.
  # The patch stops the panel from showing Bluetooth as off after hibernating.
  quickshellBase = inputs.caelestia-shell.inputs.quickshell.packages.${system}.default.override {
    withX11 = false;
    withI3 = false;
  };
  quickshellUnwrapped = quickshellBase.unwrapped.overrideAttrs (old: {
    patches = (old.patches or [ ]) ++ [ ../modules/quickshell-bluetooth-state.patch ];
  });
  quickshell = quickshellBase.overrideAttrs (old: {
    installPhase = ''
      mkdir -p $out
      cp -r ${quickshellUnwrapped}/* $out
    '';
    passthru = old.passthru // {
      unwrapped = quickshellUnwrapped;
      withModules = modules: quickshell.overrideAttrs (prev: {
        buildInputs = prev.buildInputs ++ modules;
      });
    };
  });
in
{
  programs.caelestia = {
    enable = true;

    # Start games from the launcher with MangoHud, make toasts see-through like
    # notifications and fade when hovered (more over fullscreen windows), show the
    # cover in the "Now playing" one, and remove the unfinished "Updates" page
    # and the power profile buttons
    package = (inputs.caelestia-shell.packages.${system}.with-cli.override { inherit quickshell; }).overrideAttrs (old: {
      patches = (old.patches or [ ]) ++ [
        ../modules/caelestia-toasts.patch
        ../modules/caelestia-mangohud.patch
        ../modules/caelestia-notifications.patch # System notifications as toasts
        ../modules/caelestia-battery-wallpaper.patch # Pause video wallpapers on battery
        ../modules/caelestia-brightness.patch # Notice brightness changes made by keybinds
        ../modules/caelestia-polkit.patch # Password prompts for polkit, in place of GNOME's
        ../modules/caelestia-hidden-tray.patch # Arrow in the tray that opens the hidden icons
        ../modules/caelestia-recorder.patch # Game recorder overlay (see recorder.nix)
        ../modules/caelestia-bluetooth-pairing.patch # Save, trust and connect newly paired devices
        ../modules/caelestia-unplugged-audio.patch # Hide sound devices with nothing plugged in
        ../modules/caelestia-click-popouts.patch # Open the bar's menus and the panels at the screen edges on click. Those edges glow on hover
        ../modules/caelestia-battery-percentage.patch # Show the percentage on the battery icon on hover
        ../modules/caelestia-bar-glow.patch # Glow behind the bar's buttons on hover, in their shape
        ../modules/caelestia-workspace-scroll.patch # Scrolling over the bar's workspaces wraps around, like SUPER + scroll
        ../modules/caelestia-mouse-page.patch # Mouse & touchpad page in the settings (see mouse-speed.nix), and a toast when the mouse battery is low
        ../modules/caelestia-launcher-scope.patch # Apps opened from the launcher stay open when Caelestia restarts
      ];
      postPatch = (old.postPatch or "") + ''
        for f in PageRegistry PageCompRegistry; do
          grep -q '// System$' modules/nexus/$f.qml
          sed -i '/\/\/ System$/,/^        },/d' modules/nexus/$f.qml
        done
        ! grep -q '"Updates"' modules/nexus/PageRegistry.qml

        # Remove the power profile buttons from the battery popout: TLP switches
        # by itself. They are the last thing in the file.
        battery=modules/bar/popouts/Battery.qml
        start=$(grep -n '^        id: profiles$' $battery | cut -d: -f1)
        sed -i "$((start - 2)),\$d" $battery
        echo "}" >> $battery
        ! grep -q 'profiles\.' $battery
      '';
    });

    # Set to false if you start the shell from Hyprland instead of systemd
    systemd.enable = true;

    settings = {
      appearance.transparency = {
        base = 0.7;
        enabled = true;
        layers = 0.4;
      };

      paths.sessionGif = "";

      background.wallpaperEnabled = true;

      bar = {
        activeWindow = {
          compact = true;
          inverted = true;
          showOnHover = false;
        };
        clock.showDate = true;
        dragThreshold = 0;
        persistent = true;
        popouts.statusIcons = true;
        scrollActions.workspaces = true;
        showOnHover = false;
        statusIcons = [
          { id = "lockStatus"; enabled = true; }
          { id = "audio"; enabled = true; }
          { id = "microphone"; enabled = false; }
          { id = "kbLayout"; enabled = false; }
          { id = "bluetooth"; enabled = true; }
          { id = "network"; enabled = true; }
        ] ++ config.caelestiaHost.statusIcons;
        tray = {
          background = false;
          compact = false;
          # Apps whose icons start in the hidden tray. To add one, write its name
          # on a new line, in upper or lower case. Apps that say their icon is
          # passive (nothing to show) start there too. Icons moved by hand keep
          # their place instead, remembered on each machine in
          # ~/.local/state/caelestia/tray.json
          hiddenIcons = [
            "Steam"
            "Spotify"
            "Sunshine" # Still sends its notifications, as toasts
          ];
          recolour = false;
        };
        workspaces.shown = 5;
      };

      dashboard = {
        dragThreshold = 20;
        enabled = true;
        showOnHover = false;
      };

      general = {
        showOverFullscreen = true;
        apps = {
          explorer = [ "luciole" ];
          terminal = [ "kitty" ];
        };
        idle = {
          inhibitWhenAudio = true;
          inhibitWhenCharging = false;
          lockBeforeSleep = true;
          timeouts = [
            {
              enabled = true;
              idleAction = "lock";
              inhibitWhenAudio = false;
              inhibitWhenCharging = false;
              respectInhibitors = true;
              timeout = 1500;
            }
            {
              enabled = true;
              idleAction = "dpms off";
              returnAction = "dpms on";
              inhibitWhenAudio = false;
              inhibitWhenCharging = false;
              respectInhibitors = true;
              timeout = 300;
            }
            {
              enabled = true;
              idleAction = [ config.caelestiaHost.sleepAction ];
              inhibitWhenAudio = false;
              inhibitWhenCharging = false;
              respectInhibitors = true;
              timeout = 4500;
            }
          ] ++ config.caelestiaHost.idleTimeouts;
        };
      };

      launcher = {
        dragThreshold = 20;
        enabled = true;
        hiddenApps = [
          "amdgpu_top-tui"
          "chrome-pjibgclleladliembfgfagdaldikeohf-Default"
          "nvim-kitty"
          "nvim"
          "org.fcitx.fcitx5-migrator"
        ];
        showOnHover = false;
      };

      lock.hideNotifs = true;

      osd.showOnHover = false; # Volume and brightness popup, only when they change

      services = {
        audioIncrement = 0.02; # Volume change per scroll step
        brightnessIncrement = 0.02;
        maxVolume = 1.5;
        sensorUnits = "Celsius";
        weatherUnits = "Celsius";
      };

      sidebar = {
        dragThreshold = 30;
        enabled = true;
        showOnHover = false;
      };

      utilities = {
        enabled = false;
        quickToggles = [
          { id = "wifi"; enabled = true; }
          { id = "bluetooth"; enabled = true; }
          { id = "mic"; enabled = true; }
          { id = "settings"; enabled = true; }
          { id = "gameMode"; enabled = false; }
          { id = "dnd"; enabled = true; }
          { id = "vpn"; enabled = false; }
        ];
        toasts = {
          capsLockChanged = false;
          numLockChanged = false;
          kbLayoutChanged = false;
          fullscreen = "all"; # show toasts over fullscreen games too
          nowPlaying = true;
        };
      };
    };

    cli.enable = true;
  };
}
