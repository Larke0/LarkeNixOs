# =============================================================================
# HOME MANAGER CONFIGURATION (home.nix)
# =============================================================================
# Version Tracker: VERSION 10
# This file manages user-level environment, dotfiles, and applications 
# declaratively. Updates take effect via your 'rebuild' shell alias.
# =============================================================================

{ config, pkgs, inputs, lib, ... }:

let
  # ---------------------------------------------------------------------------
  # Local Variables & Helper Functions (Let Block)
  # ---------------------------------------------------------------------------
  
  # Lists of common media MIME types used to batch-assign default applications
  # instead of writing a repetitive line for every single file extension.
  
  videoTypes = [
    "video/mp4"
    "video/x-matroska" # .mkv
    "video/webm"
    "video/quicktime"  # .mov
    "video/x-msvideo"  # .avi
    "video/x-flv"
    "video/ogg"
  ];

  imageTypes = [
    "image/png"
    "image/jpeg"        # .jpg / .jpeg
    "image/gif"
    "image/webp"
    "image/svg+xml"
    "image/bmp"
    "image/tiff"
  ];

  docTypes = [
    "application/vnd.openxmlformats-officedocument.wordprocessingml.document" # .docx
    "application/msword" # .doc
    "application/vnd.oasis.opendocument.text" # .odt
    "application/rtf" # .rtf
  ];

  sheetTypes = [
    "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet" # .xlsx
    "application/vnd.ms-excel" # .xls
    "application/vnd.oasis.opendocument.spreadsheet" # .ods
    "text/csv" # .csv
  ];

  # Short helper alias for generating out-of-store symbolic links.
  # Links straight to a path on disk instead of
  # copying files into the immutable, read-only Nix store (/nix/store).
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
  # ---------------------------------------------------------------------------
  # User Profile & Environment Core
  # ---------------------------------------------------------------------------
  home.username = "larke";
  home.homeDirectory = "/home/larke";
  
  # Home Manager Release Version. This ensures backwards compatibility with internal 
  # module changes. Do not change unless you intend to migrate your state files.
  home.stateVersion = "25.11";
  
  # ---------------------------------------------------------------------------
  # Core Applications & Shell Configurations
  # ---------------------------------------------------------------------------

  # Declarative Git configuration for user tracking
  programs.git = {
    enable = true;
    settings.user.name = "Larke0";
    settings.user.email = "larke850@gmail.com";
  };
  
  # Fish Shell Configuration
  programs.fish = {
    enable = true;
    
    # Logic loaded into every interactive terminal session
    interactiveShellInit = ''
        # Initialize and load Starship prompt styling
        if type -q starship
            starship init fish | source

            # Enable transient prompt support (hides old prompts upon hitting enter
            # to maximize terminal vertical scannability)
            function starship_transient_prompt_func
                starship module character
            end
            enable_transience
        end

        # Mute the default greeting banner for a clean look
        set -g fish_greeting
    '';
    
    # Custom functions that behave like scripts but compile natively in shell memory
    functions = {
        # Quick inline terminal calculator using SageMath
        calc = "sage -c \"print($argv)\"";

        # Single command to add, commit, and push /etc/nixos changes
        npush = ''
            if test (count $argv) -eq 0
                echo "Error: Please provide a commit message."
                echo "Usage: npush \"Your commit message here\""
                return 1
            end
            
            ngit add -A
            # $argv captures all the text you pass after the command
            ngit commit -m "$argv"
            ngit push
        '';

        # Single command to pull the latest /etc/nixos changes
        npull = ''
            echo "Pulling latest changes for /etc/nixos..."
            ngit pull
        '';

        # Rebuild and switch, staying on the "eac" boot entry if it's the one running
        rebuild = ''
            set -l flags --fallback
            if string match -q '*-eac' (uname -r)
                set -a flags --specialisation eac
            end
            sudo nixos-rebuild switch --flake /etc/nixos#(hostname) $flags $argv
        '';
    }; 
    
    # Terminal shorthand commands mapped to long utilities
    shellAliases = {
      btw = "echo I use nixos, btw";
     

      #Update the flake and rebuild
      update = "sudo nix flake update --flake /etc/nixos && rebuild";

      
      
      
      
      zen-browser = "zen-twilight";
      zen = "zen-twilight";

      # Wrapper to handle system-level Git updates inside the restricted /etc/nixos profile utilizing your secure user SSH keys
      ngit = "sudo GIT_SSH_COMMAND='ssh -i /home/larke/.ssh/id_ed25519' git -C /etc/nixos";

      
    };
  };
  
  # ---------------------------------------------------------------------------
  # Declarative XDG Config Symlinking (The Native Nix Way)
  # ---------------------------------------------------------------------------
  # Home Manager directly maps these definitions to path targets in ~/.config. 
  # Old/dead entries are tracked, safely deleted, and handled automatically.
  xdg.configFile = {
    # Full Desktop/Terminal Environments Managed Directly
    # Linked file by file, so Neovim can write its lockfiles next to them
    "nvim" = {
      source = lib.cleanSourceWith {
        src = ./dots/nvim;
        filter = path: _: !(builtins.elem (baseNameOf path) [ "lazy-lock.json" "lazyvim.json" ]);
      };
      recursive = true;
    };
    "kitty".source      = ./dots/kitty;
    "fastfetch".source  = ./dots/fastfetch;
    "rofi".source       = ./dots/rofi;
    # KDE apps read part of their palette from kdeglobals; without it they mix in light Breeze
    "kdeglobals".source = link "${config.home.homeDirectory}/.config/qtengine/caelestia.colors";
    # Only the config: Caelestia writes its theme to ~/.config/btop/themes
    "btop/btop.conf".source = ./dots/btop/btop.conf;

    # Hyprland Window Manager Architecture Modules
    "hypr/hyprland".source      = ./dots/hypr/hyprland;
    "hypr/scripts".source       = ./dots/hypr/scripts;
    "hypr/hyprland.lua".source  = ./dots/hypr/hyprland.lua;

    # Hyprland Root Core Configuration Files (Swapped to Lua)
    "hypr/hypridle.conf".source = ./dots/hypr/hypridle.conf;
    "hypr/hyprlock.conf".source = ./dots/hypr/hyprlock.conf;
    "hypr/xdph.conf".source     = ./dots/hypr/xdph.conf;
    "hypr/custom/hyprland.lua.example".source = ./dots/hypr/custom/hyprland.lua.example;

    # Desktop Toolkits Style Standard Overrides (GTK Theme Settings)
    "gtk-3.0/settings.ini".source = ./dots/gtk-3.0/settings.ini;
    "gtk-4.0/settings.ini".source = ./dots/gtk-4.0/settings.ini;
    
    # Starship Shell Prompt Configuration
    "starship.toml".source = ./dots/starship.toml;
  };

  # ---------------------------------------------------------------------------
  # Desktop Environment & Theme Settings (Gsettings / Dconf)
  # ---------------------------------------------------------------------------
  # Sets environment settings natively into the user's dconf database layout,
  # ensuring GTK apps fall back correctly onto dark styles and uniform assets.
  dconf.settings = {
    "org/gnome/desktop/interface" = {
      gtk-theme = "adw-gtk3-dark";
      color-scheme = "prefer-dark";
      icon-theme = "Papirus-Dark";
      cursor-theme = "Bibata-Modern-Classic";
      cursor-size = lib.hm.gvariant.mkInt32 24; # Explicitly typed 32-bit integer for GNOME API compatibility
    };
  };
  
  # ---------------------------------------------------------------------------
  # Imperative Activation Scripts (Fallback Hooks)
  # ---------------------------------------------------------------------------
  # Runs after the configuration state has been calculated and written (`writeBoundary`).
  # This hook handles items that *must* execute directly on the actual file system, 
  # such as cloning networks or preparing placeholder tracking logs.
  # These used to be symlinks to ~/Larke-shell. Home Manager would write through a
  # leftover link instead of replacing it, so drop it first.
  home.activation.dropOldDotLinks = lib.hm.dag.entryBefore [ "checkLinkTargets" ] ''
    for dir in nvim btop; do
      if [ -L "$HOME/.config/$dir" ]; then
        run rm "$HOME/.config/$dir"
      fi
    done
  '';

  # Files that have to stay writable, so they are created once instead of linked
  home.activation.writableDots = lib.hm.dag.entryAfter [ "linkGeneration" ] ''
    for file in lazy-lock.json lazyvim.json; do
      if [ ! -e "$HOME/.config/nvim/$file" ]; then
        run install -Dm644 ${./dots/nvim}/"$file" "$HOME/.config/nvim/$file"
      fi
    done
    run mkdir -p "$HOME/.config/btop/themes" "$HOME/.config/hypr/custom"
    run touch "$HOME/.config/hypr/custom/hyprland.lua"
  '';

  # ---------------------------------------------------------------------------
  # XDG Client Applications & File Associations
  # ---------------------------------------------------------------------------
  xdg.mimeApps = {
    enable = true;
    defaultApplications = 
    # 'genAttrs' takes an array of extensions and dynamically generates matching 
    # target properties mapping them all cleanly to specific viewer desktops.
    (lib.genAttrs videoTypes (_: "org.kde.haruna.desktop")) // # Maps all videoTypes to Haruna Media Player
    (lib.genAttrs imageTypes (_: "org.kde.gwenview.desktop")) // # Maps all imageTypes to Gwenview Image Viewer
    (lib.genAttrs docTypes (_: "onlyoffice-desktopeditors.desktop")) //   # Maps all the doc types to Onlyoffice
    (lib.genAttrs sheetTypes (_: "onlyoffice-desktopeditors.desktop")) // # Maps all the sheet types to Onlyoffice
    {
      "inode/directory" = "org.gnome.Nautilus.desktop";
      "text/plain" = "nvim-kitty.desktop";
      "x-scheme-handler/http" = "zen-twilight.desktop";
      "x-scheme-handler/https" = "zen-twilight.desktop";
      "x-scheme-handler/about" = "zen-twilight.desktop";
      "x-scheme-handler/unknown" = "zen-twilight.desktop";
      "application/zip" = "org.gnome.Nautilus.desktop";
      "application/pdf" = "onlyoffice-desktopeditors.desktop";
    };
  };

  # Custom app menu listings wrapper definitions (.desktop generator)
  xdg.desktopEntries = {
    # Custom desktop entry launcher to force Neovim to load up natively inside a Kitty instance
    nvim-kitty = {
      name = "Neovim";
      exec = "kitty nvim %F";
      terminal = false;
      mimeType = [ "text/plain" ];
    };

    # Web app instance shorthand target grouping for YouTube Music running inside Helium
    ytmusic = {
      name = "Youtube Music";
      exec = "helium --app=https://music.youtube.com/";
      terminal = false;
      icon = "youtube-music";
    };
  };

  # ---------------------------------------------------------------------------
  # User Directory Standards Configuration
  # ---------------------------------------------------------------------------
  # Explicitly standardizes location setups for personal folders to guarantee apps 
  # don't create unorganized directories randomly inside the primary home directory.
  xdg.userDirs = {
    enable = true;
    setSessionVariables = false;
    createDirectories = true;
    desktop     = "${config.home.homeDirectory}/Desktop";
    documents   = "${config.home.homeDirectory}/Documents";
    download    = "${config.home.homeDirectory}/Downloads";
    music       = "${config.home.homeDirectory}/Music";
    pictures    = "${config.home.homeDirectory}/Pictures";
    videos      = "${config.home.homeDirectory}/Videos";
    templates   = "${config.home.homeDirectory}/Templates";
    publicShare = "${config.home.homeDirectory}/Public";
  };

  # ---------------------------------------------------------------------------
  # Package sandboxing support structures (Flatpak Integration)
  # ---------------------------------------------------------------------------
  services.flatpak = {
    enable = true;
    packages = [
        "io.github.kolunmi.Bazaar" # System Flatpak app injection hook
    ];
  };

  # ---------------------------------------------------------------------------
  # Flake Extensions & External Home Manager Modules Loading
  # ---------------------------------------------------------------------------
  imports = [
      inputs.nixcord.homeModules.nixcord          # Discord styling framework extension module
      inputs.spicetify-nix.homeManagerModules.default # Spotify custom optimization client expansion module
      inputs.caelestia-shell.homeManagerModules.default
      inputs.nixos-millennium.homeManagerModules.default # Millennium (Steam) plugins
      ./modules/caelestia-theming.nix
      ./modules/caelestia-host.nix
      ./modules/caelestia-spicetify.nix
      ./modules/caelestia-zen.nix
      ./modules/caelestia-steam.nix
      ./modules/caelestia-nautilus.nix
      ./home/gaming.nix
  ];

  # ---------------------------------------------------------------------------
  # Extension Module Configuration: Nixcord (Discord Setup)
  # ---------------------------------------------------------------------------
  programs.nixcord = {
    enable = true;
    
    # Core framework settings
    discord.electron = {
      enable = true;
      clientMod = "vencord";
    };
    
    # Custom interface overrides styling insertion zone
    quickCss = "/* css goes here */";
    
    config = {
      useQuickCss = true;
      # Written by Caelestia, and follows its colours
      enabledThemes = [ "caelestia.theme.css" ];
      frameless = true; # Strip decoration borders off system graphical client structures

      # Declarative Plugin Activation Engine Flags
      plugins = {
        betterGifPicker.enable = true;
        #favoriteGifSearch.enable = true;
        gifPaste.enable = true;
        petpet.enable = true;
        imageZoom.enable = true;
        betterGifAltText.enable = true;
        callTimer.enable = true;
        copyEmojiMarkdown.enable = true;
        crashHandler.enable = true;
        disableCallIdle.enable = false;
        fixImagesQuality.enable = true;
        fixSpotifyEmbeds.enable = true;
        #friendsSince.enable = true;
        fullSearchContext.enable = true;
        gameActivityToggle.enable = true;
        greetStickerPicker.enable = true;
        mentionAvatars.enable = true;
        messageLogger.enable = true;
        noF1.enable = true;
        notificationVolume.enable = true;
        onePingPerDm.enable = true;
        openInApp.enable = true;
        silentTyping.enable = true;
        spotifyCrack.enable = true;
        translate.enable = true;
        volumeBooster.enable = true;
        voiceMessages.enable = true;
      };
    };
  };

  # ---------------------------------------------------------------------------
  # Extension Module Configuration: Spicetify (Spotify Customization)
  # ---------------------------------------------------------------------------
  programs.spicetify =
    let
      # Point to package evaluation structures compiled by the spicetify flake input layer
      spicePkgs = inputs.spicetify-nix.legacyPackages.${pkgs.stdenv.hostPlatform.system};
    in
    {
      enable = true;

      # Function patches to append directly to the target Spotify running audio instance
      enabledExtensions = with spicePkgs.extensions; [
        adblock
        hidePodcasts
        shuffle
        catJamSynced
        beautifulLyrics
      ];
      
      # Additional pages to register into Spotify's sidebar
      enabledCustomApps = with spicePkgs.apps; [
        newReleases
        ncsVisualizer
      ];
      
      # Targeted script pieces to overwrite app behavior
      enabledSnippets = with spicePkgs.snippets; [
        rotatingCoverart
        pointer
      ];

      # The theme is set in modules/caelestia-spicetify.nix
  };

  # Shows Steam's notifications through Caelestia instead of Steam's own popups
  programs.steam.plugins = [
    inputs.nixos-millennium.packages.${pkgs.stdenv.hostPlatform.system}.steam-native-notifications
  ];

  programs.caelestia = {
    enable = true;

    # Make toasts see-through like notifications, show the cover in the "Now
    # playing" one, and remove the unfinished
    # "Updates" page and the power profile buttons
    package = inputs.caelestia-shell.packages.${pkgs.stdenv.hostPlatform.system}.with-cli.overrideAttrs (old: {
      patches = (old.patches or [ ]) ++ [ ./modules/caelestia-toasts.patch ];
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
          hiddenIcons = [ "gpu-screen-recorder-ui" ];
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
          explorer = [ "nautilus" "--new-window" ];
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
          "rofi-theme-selector"
          "rofi"
          "chrome-pjibgclleladliembfgfagdaldikeohf-Default"
          "nvim-kitty"
          "nvim"
          "org.fcitx.fcitx5-migrator"
        ];
        showOnHover = false;
      };

      lock.hideNotifs = true;

      services = {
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
          kbLayoutChanged = false;
          fullscreen = "all"; # show toasts over fullscreen games too
          nowPlaying = true;
        };
      };
    };

    cli.enable = true;
  };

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



