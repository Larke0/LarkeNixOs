# Edit this configuration file to define what should be installed on
# your system. Help is available in the configuration.nix(5) man page, on
# https://search.nixos.org/options and in the NixOS manual (`nixos-help`).

{ config, lib, pkgs, pkgs-unstable, inputs, ... }:

{
  

  ###################
  ### BOOT        ###
  ###################

  boot.loader.systemd-boot.enable = true;
  boot.loader.systemd-boot.consoleMode = "max";
  boot.loader.efi.canTouchEfiVariables = true;

  #boot.kernelPackages = pkgs.linuxPackages;
  boot.kernelPackages = pkgs.linuxPackages_cachyos;

  # Load v4l2loopback for virtual camera support
  boot.extraModulePackages = with config.boot.kernelPackages; [ v4l2loopback ];
  boot.kernelModules = [ "v4l2loopback" ];

  # Configure virtual device creation
  # exclusive_caps=1 ensures Chromium/Firefox/Discord pick it up cleanly
  boot.extraModprobeConfig = ''
    softdep uvcvideo pre: snd_usb_audio
    options v4l2loopback exclusive_caps=1 card_label="Galaxy S24 Webcam"
  '';
 
  boot.plymouth = {
    enable = true;
    theme = "nixos-bgrt";
    themePackages = [ pkgs.nixos-bgrt-plymouth ];
  };


  boot.kernelParams = [
    "quiet"
    "splash"
    "rd.systemd.show_status=false"
    "rd.udev.log_level=3"
    "udev.log_priority=3"
    "video=1920x1080@60"
    "usbcore.autosuspend=-1"
    #"usbcore.old_scheme_first=1"
  ];

  boot.consoleLogLevel = 0;

  # TPM
  security.tpm2.enable = true;
  security.tpm2.pkcs11.enable = true;
  security.tpm2.tctiEnvironment.enable = true;

  services.logind = {
    settings = {
      Login = {
        HandlePowerKey = "suspend";
        HandlePowerKeyLongPress = "poweroff";
      };
    };
  };




  ###################
  ### NETWORKING  ###
  ###################

  networking.networkmanager.enable = true;

  ###################
  ### LOCALE      ###
  ###################

  time.timeZone = "America/Fortaleza";
  environment.etc."timezone".text = config.time.timeZone;

  i18n.defaultLocale = "en_US.UTF-8";
  console = {
    font = "Lat2-Terminus16";
    keyMap = "br-abnt2";
  };

  i18n.inputMethod = {
    enable = true;
    type = "fcitx5";
    fcitx5.addons = with pkgs; [
      fcitx5-mozc
      fcitx5-gtk
      qt6Packages.fcitx5-qt
      qt6Packages.fcitx5-configtool
    ];
  };

  ###################
  ### DISPLAY     ###
  ###################

  services.xserver = {
    enable = true;
    autoRepeatDelay = 200;
    autoRepeatInterval = 35;
  };

  # Disable High-Res Scrolling to fix double-scrolling in Wayland games
  environment.etc."libinput/local-overrides.quirks".text = ''
    [Disable High Res Scrolling]
    MatchUdevType=mouse
    AttrEventCode=-REL_WHEEL_HI_RES;-REL_HWHEEL_HI_RES;
  '';

  programs.hyprland = {
    enable = true;
    #package = pkgs-unstable.hyprland;
    xwayland.enable = true;
  };

  services.displayManager.sddm = {
    enable = true;
    wayland.enable = true;
  };

  services.displayManager.autoLogin = {
    enable = false;
    user = "larke";
  };

  hardware.graphics = {
    enable = true;
    enable32Bit = true;
    extraPackages = with pkgs; [
        rocmPackages.clr.icd
    ];
    extraPackages32 = [ pkgs.pkgsi686Linux.freetype ];
  };

  hardware.i2c.enable = true;

  ###################
  ### SOUND       ###
  ###################

  security.rtkit.enable = true;

  services.pipewire = {
    enable = true;
    alsa.enable = true;
    alsa.support32Bit = true;
    pulse.enable = true;
    wireplumber.enable = true;
    
    extraConfig.pipewire."92-low-latency" = {
      "context.properties" = {
        "default.clock.rate" = 48000;
        "default.clock.quantum" = 1024;
        "default.clock.min-quantum" = 1024;
        "default.clock.max-quantum" = 4096;
      };
    };
  };

  systemd.user.services.wireplumber = {
    serviceConfig = {
      ExecStartPre = "${pkgs.coreutils}/bin/sleep 5";
    };
  };

  systemd.user.services.joystickwake = {
    description = "Joystickwake Daemon";
    after = [ "graphical-session.target" ];
    partOf = [ "graphical-session.target" ];
    wantedBy = [ "graphical-session.target" ];
    serviceConfig = {
      ExecStart = "${pkgs.joystickwake}/bin/joystickwake";
      Restart = "on-failure";
    };
  };

  ###################
  ### BLUETOOTH   ###
  ###################

  hardware.bluetooth.enable = true;
  hardware.bluetooth.powerOnBoot = true;
  services.blueman.enable = true;

  programs.kdeconnect.enable = true;

  ###################
  ### USERS       ###
  ###################

  users.users.larke = {
    isNormalUser = true;
    extraGroups = [ "wheel" "networkmanager" "i2c" "video" "input" "uinput"];
    packages = with pkgs; [
      tree
    ];
  };

  hardware.uinput.enable = true;

  users.users.larke.autoSubUidGidRange = true;

  security.pam.services.hyprlock = {
    enableGnomeKeyring = true;
  };

  security.pam.services.caelestia = {
    enableGnomeKeyring = true;
  };
  security.pam.services.caelestia-shell = {
    enableGnomeKeyring = true;
  };
  security.pam.services.quickshell = {
    enableGnomeKeyring = true;
  };
  programs.fish.enable = true;
  users.users.larke.shell = pkgs.fish;



  systemd.user.services.polkit-gnome-authentication-agent-1 = {
    description = "polkit-gnome-authentication-agent-1";
    wantedBy = [ "graphical-session.target" ];
    wants = [ "graphical-session.target" ];
    after = [ "graphical-session.target" ];
    serviceConfig = {
      Type = "simple";
      ExecStart = "${pkgs.polkit_gnome}/libexec/polkit-gnome-authentication-agent-1";
      Restart = "on-failure";
      RestartSec = 1;
      TimeoutStopSec = 10;
    };
  };

  # Phone webcam stream bridge service
  systemd.user.services.phone-webcam = {
    description = "S24 IP Webcam Stream Bridge";
    wantedBy = [ "default.target" ];
    after = [ "network.target" ];
    
    serviceConfig = {
      ExecStart = "${pkgs.ffmpeg}/bin/ffmpeg -i http://192.168.15.13:8080/video -vf format=yuv420p -f rawvideo -pix_fmt yuv420p -f v4l2 /dev/video0";
      Restart = "always";
      RestartSec = "5s";
    };
  };

  ###################
  ### PROGRAMS    ###
  ###################

  services.udev.extraRules = ''
    SUBSYSTEM=="hidraw", ATTRS{idVendor}=="2dc8", MODE="0666", GROUP="users", TAG+="uaccess"
  '';


  systemd.tmpfiles.rules = [
    "L+ /bin/bash - - - - ${pkgs.bash}/bin/bash"
    "L+ /lib/ld-linux.so.2 - - - - ${pkgs.pkgsi686Linux.glibc}/lib/ld-linux.so.2"
    "L+ /lib/libfreetype.so.6 - - - - ${pkgs.pkgsi686Linux.freetype}/lib/libfreetype.so.6"
  ];


  programs.appimage = {
    enable = true;
    binfmt = true;
  };

  services.ratbagd.enable = true;

  virtualisation.containers.enable = true;

  # Enable Podman (For Distrobox)
  virtualisation.podman = {
    enable = true;
    dockerCompat = true; # Maps the 'docker' command to podman, helpful for distrobox
    defaultNetwork.settings.dns_enabled = true;
  };
  


  nixpkgs.config.allowUnfree = true;

  environment.variables = {
    SUDO_EDITOR = "nvim";
    VISUAL = "nvim";
    EDITOR = "nvim";

  };


  programs.steam = {
    enable = true;
    protontricks.enable = true;
    remotePlay.openFirewall = true;
    dedicatedServer.openFirewall = true;
    gamescopeSession.enable = false;
    extraCompatPackages = with pkgs; [
      proton-ge-bin
    ];

    package = pkgs.steam.override {
      extraPkgs = pkgs: [ pkgs.directx-shader-compiler ];
      extraBwrapArgs = [ "--unsetenv TZDIR" ];
      extraEnv = {
        TZ = "America/Fortaleza";
        # PROTON_ENABLE_WAYLAND = "1"; # Forces Proton to use Wayland natively
        # RADV_PERFTEST = "gpl";     # AMD-specific Vulkan optimizations
      };
    };
  };

  services.flatpak.enable = true;
  services.openssh.enable = true;


  xdg.portal = {
    enable = true;
    extraPortals = [ pkgs.xdg-desktop-portal-gtk ];
    config.common.default = "*";
    config.hyprland = {
      default = [ "hyprland" "gtk" ];
    };
  };

  services.gnome.gnome-keyring.enable = true;
  security.pam.services.login.enableGnomeKeyring = true;
  security.pam.services.sddm.enableGnomeKeyring = true;
  security.pam.services.sddm-autologin.enableGnomeKeyring = true;
  services.gvfs.enable = true;

  services.tailscale.enable = true;
  services.udisks2.enable = true;

  programs.hydra-launcher.enable = true; 

  # programs.spicetify = {
  #   enable = true;
  #   theme = inputs.spicetify-nix.legacyPackages.${pkgs.system}.themes.catppuccin;
  #   colorScheme = "mocha";
  #   spotifyPackage = pkgs.spotify;
  # };

  services.earlyoom = {
    enable = true;
    freeMemThreshold = 5;    # Kill at 5% remaining RAM
    freeSwapThreshold = 5;   # Kill at 5% remaining Swap
    enableNotifications = true; # Sends a desktop notification when a process is killed
  };

  programs.gpu-screen-recorder = {
    enable = true;
  };

  ###################
  ### GAMING      ###
  ###################


  # Proton-GE support
  environment.sessionVariables = {
    STEAM_EXTRA_COMPAT_TOOLS_PATHS = "~/.steam/root/compatibilitytools.d";
  };

  hardware.steam-hardware.enable = true;

  services.ananicy = {
    enable = true;
    package = pkgs.ananicy-cpp;
    rulesProvider = pkgs.ananicy-rules-cachyos;
  };

  ###################
  ### PACKAGES    ###
  ###################

  environment.systemPackages = (with pkgs; [
    # Core
    neovim
    wget
    git
    ffmpeg
    kitty
    (rofi.override { plugins = [ rofi-calc ]; })
    libnotify
    jq
    tpm2-tools
    gcc
    adw-gtk3
    sage
    psmisc
    amdgpu_top
    file
    distrobox
    firefox
    mullvad-browser
    zenity
    unrar
    hicolor-icon-theme
    joystickwake

    # Shell
    starship

    # Wayland / Desktop
    quickshell
    matugen
    gnome-keyring
    polkit_gnome
    wl-clipboard
    cliphist
    playerctl
    brightnessctl
    swappy
    grim
    slurp
    grimblast
    nautilus
    xdg-desktop-portal-hyprland
    xdg-desktop-portal-gtk
    pwvucontrol

    # Theming
    bibata-cursors
    papirus-icon-theme
    qtengine # Qt platform theme that Caelestia writes its colours for
    darkly   # Qt style used by the Caelestia qtengine config
    qt6Packages.qt6ct
    libsForQt5.qt5ct
    kdePackages.qtstyleplugin-kvantum

    # Media
    haruna
    mpv
    kdePackages.gwenview
    stremio-linux-shell
    davinci-resolve

    # Fetch
    fastfetch
    hyfetch

    # File management
    yazi
    fzf
    ripgrep
    zoxide

    # Gaming
    cabextract
    umu-launcher
    gamescope
    mangohud
    wineWow64Packages.staging
    winetricks
    lutris
    gamemode
    protonup-qt
    xivlauncher
    prismlauncher
    heroic
    (wrapOBS {
      plugins = with pkgs.obs-studio-plugins; [
        obs-pipewire-audio-capture
      ];
    })

    # Bluetooth
    bluez-tools
    bluetuith

    #Network
    networkmanagerapplet

    # Virtualization
    virt-manager
    qemu

    # Hardware & System Info
    usbutils       # lsusb
    pciutils       # lspci
    lsof           # list open files
    lm_sensors     # sensors (read CPU/motherboard temps)
    dmidecode      # read hardware/BIOS info
    sysstat        # iostat, mpstat (system performance metrics)
    
    # Network Diagnostics
    dnsutils       # dig, nslookup
    curl           # web requests (you have wget, but many scripts assume curl)
    
    # Archive Tools
    unzip
    zip
    p7zip          # 7z archives
    
    # System utils
    file-roller
    gnutar
    xz 
    onlyoffice-desktopeditors
    easyeffects
    deepfilternet
    btop
    ncdu
    fd
    imagemagick
    yt-dlp
    proton-vpn
    wireguard-tools
    zathura
    awww
    hyprlock
    hypridle
    ddcutil
    qpwgraph
    gst_all_1.gstreamer
    gst_all_1.gst-plugins-base
    gst_all_1.gst-plugins-good
    gst_all_1.gst-plugins-bad
    gst_all_1.gst-plugins-ugly
    (texlive.combine {
      inherit (texlive)
      scheme-medium
      latexmk
      ;
     })

    # Coding
    gh
  ]) ++ [
    inputs.helium.packages.${pkgs.stdenv.hostPlatform.system}.default
    inputs.zen-browser.packages.${pkgs.stdenv.hostPlatform.system}.twilight
    pkgs-unstable.gpu-screen-recorder-ui
    pkgs-unstable.claude-code
  ];

  ###################
  ### FONTS       ###
  ###################

  fonts.packages = with pkgs; [
    nerd-fonts.jetbrains-mono
    noto-fonts-cjk-sans
  ];

  ###################
  ### NIX         ###
  ###################
  security.polkit.extraConfig = ''
    polkit.addRule(function(action, subject) {
      if (
        subject.isInGroup("users") && (
          action.id == "org.freedesktop.login1.reboot" ||
          action.id == "org.freedesktop.login1.reboot-multiple-sessions" ||
          action.id == "org.freedesktop.login1.power-off" ||
          action.id == "org.freedesktop.login1.power-off-multiple-sessions" ||
          action.id == "org.freedesktop.login1.suspend" ||
          action.id == "org.freedesktop.login1.suspend-multiple-sessions"
        )
      ) {
        return polkit.Result.YES;
      }
    });
  '';  

  
  environment.extraInit = ''
    # Fixes OBS plugins missing on native Wayland/Hyprland sessions
    export OBS_USE_EGL=1
  '';
 

 
  system.activationScripts.flatpakSetup = ''
    ${pkgs.flatpak}/bin/flatpak remote-add --if-not-exists flathub https://flathub.org/repo/flathub.flatpakrepo
    ${pkgs.flatpak}/bin/flatpak remote-add --if-not-exists flathub-beta https://flathub.org/beta-repo/flathub-beta.flatpakrepo
  '';

  nix.settings = {
    experimental-features = [ "nix-command" "flakes" ];
  };


  nix.gc = {
      automatic = true;
      dates = "weekly";
      options = "--delete-older-than 30d";
  };

  nix.optimise = {
      automatic = true;
      dates = [ "weekly" ];
  };



  system.stateVersion = "26.05";
}
