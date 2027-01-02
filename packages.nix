# Every app, font and Flatpak, for both machines.
#
#   btop             comes from stable (nixos-26.11)
#   unstable.btop    comes from unstable: newer, but less tested
#
# So to switch a package, add or remove "unstable." in front of its name, then
# run "rebuild". To look for packages: https://search.nixos.org/packages
#
# Programs that need settings are turned on in system/ and home/ instead: Steam,
# Hyprland, Discord, Spotify, Zen, Luciole and Caelestia.

{ config, lib, pkgs, pkgs-unstable, inputs, ... }:

let
  unstable = pkgs-unstable;
  onlyOn = host: lib.optionals (config.networking.hostName == host);
in
{
  environment.systemPackages = with pkgs; [
    # Core
    neovim
    wget
    git
    ffmpeg
    kitty
    libnotify
    jq
    tpm2-tools
    gcc
    adw-gtk3
    sage
    psmisc
    file
    distrobox
    firefox
    mullvad-browser
    # Helium browser, directly on Wayland instead of through XWayland
    (symlinkJoin {
      name = "helium-wayland";
      paths = [ inputs.helium.packages.${stdenv.hostPlatform.system}.default ];
      nativeBuildInputs = [ makeWrapper ];
      postBuild = "wrapProgram $out/bin/helium --add-flags --ozone-platform=wayland";
    })
    zenity
    unrar
    hicolor-icon-theme

    # Shell
    starship

    # Wayland / Desktop
    gnome-keyring
    wl-clipboard
    cliphist
    playerctl
    brightnessctl
    xdg-desktop-portal-hyprland
    xdg-desktop-portal-gtk
    pwvucontrol

    # Theming
    bibata-cursors
    papirus-icon-theme
    qtengine # Qt platform theme that Caelestia writes its colours for
    darkly   # Qt style used by the Caelestia qtengine config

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
    gamemode
    protonup-qt
    xivlauncher
    prismlauncher
    heroic
    sgdboop # Applies artwork from steamgriddb.com to games in Steam
    (wrapOBS {
      plugins = with obs-studio-plugins; [
        obs-pipewire-audio-capture
      ];
    })

    # Bluetooth
    bluez-tools
    bluetuith

    # Network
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
    qbittorrent
    gnutar
    xz
    onlyoffice-desktopeditors
    easyeffects
    deepfilternet
    btop
    ncdu
    fd
    tree
    imagemagick
    yt-dlp
    (proton-vpn.overrideAttrs (old: {
      patches = (old.patches or [ ]) ++ [ ./modules/proton-vpn-tray.patch ]; # Open from the launcher after starting hidden, and keep the tray icon when Caelestia restarts
    }))
    wireguard-tools
    zathura
    ddcutil
    qpwgraph
    gst_all_1.gstreamer
    gst_all_1.gst-plugins-base
    gst_all_1.gst-plugins-good
    gst_all_1.gst-plugins-bad
    gst_all_1.gst-plugins-ugly
    (texliveMedium.withPackages (ps: [ ps.latexmk ]))

    # Coding
    gh
    conda
    python3
    unstable.claude-code
  ]
  # Laptop only
  ++ onlyOn "suika" [
    powertop
    sbctl
  ]
  # Desktop only. Its AI servers (Ollama, llama-server) are turned off in kohaku/configuration.nix
  ++ onlyOn "kohaku" [
    # (unstable.llama-cpp.override { vulkanSupport = true; })
    wtype
    amdgpu_top
  ];

  fonts.packages = with pkgs; [
    nerd-fonts.jetbrains-mono
    noto-fonts-cjk-sans
  ];

  # From Flathub. Use the app ID, shown on its page at https://flathub.org
  home-manager.users.larke.services.flatpak.packages = [
    "io.github.kolunmi.Bazaar" # App store for more Flatpaks
  ];
}
