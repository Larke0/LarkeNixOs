{ config, lib, pkgs, pkgs-unstable, inputs, ... }:

{
  imports = [ ./audio-names.nix ./bluetooth-autoconnect.nix ./cpu-power-limit.nix ./unplug-dim.nix ];

  networking.hostName = "suika";


  # Nvidia + Intel hybrid GPU
  services.xserver.videoDrivers = [ "nvidia" ];



  hardware.nvidia = {
    modesetting.enable = true;
    powerManagement.enable = true;
    open = false;
    nvidiaSettings = true;
    dynamicBoost.enable = true;  # Gives the GPU power the CPU is not using (when plugged in)
    package = config.boot.kernelPackages.nvidiaPackages.stable;
    prime = {
      offload = {
        enable = true;
        enableOffloadCmd = true;
      };
      intelBusId = "PCI:0:2:0";    # verify with lspci on the laptop
      nvidiaBusId = "PCI:1:0:0";   # verify with lspci on the laptop
    };
  };

  # Load the Intel driver first. Otherwise NVIDIA may become the first graphics
  # device, and video players then decode on it and keep it awake.
  boot.initrd.kernelModules = [ "i915" ];

  boot.extraModprobeConfig = ''
    options nvidia NVreg_DynamicPowerManagement=0x02
  '';

  hardware.graphics.extraPackages = with pkgs; [
    intel-media-driver
    intel-vaapi-driver
    libva-vdpau-driver
    libvdpau-va-gl
  ];

  # Laptop power management

  services.thermald.enable = true;
  services.upower.enable = true;

  # TLP is the only power manager. Do not add auto-cpufreq back: it overrides
  # the energy policy set here on battery, and polls constantly.
  services.tlp = {
    enable = true;
    settings = {
      CPU_SCALING_GOVERNOR_ON_BAT = "powersave";
      CPU_SCALING_GOVERNOR_ON_AC = "performance";

      # Turbo. On battery it is allowed for short bursts, but capped below
      CPU_BOOST_ON_BAT = 1;
      CPU_BOOST_ON_AC = 1;
      CPU_HWP_DYN_BOOST_ON_BAT = 0;
      CPU_HWP_DYN_BOOST_ON_AC = 1;

      # The limit can stay at the base clock (3.1 GHz) after boot, so ask for full turbo
      CPU_SCALING_MIN_FREQ_ON_AC = 400000;
      CPU_SCALING_MAX_FREQ_ON_AC = 4400000;
      # On battery, skip the last and least efficient 600 MHz
      CPU_SCALING_MIN_FREQ_ON_BAT = 400000;
      CPU_SCALING_MAX_FREQ_ON_BAT = 3800000;

      CPU_ENERGY_PERF_POLICY_ON_BAT = "balance_power";
      CPU_ENERGY_PERF_POLICY_ON_AC = "performance";

      PLATFORM_PROFILE_ON_BAT = "low-power";
      PLATFORM_PROFILE_ON_AC = "performance";

      RUNTIME_PM_ON_BAT = "auto";
      RUNTIME_PM_ON_AC = "on";
      USB_AUTOSUSPEND = 1;

      WIFI_PWR_ON_BAT = "on";
      WIFI_PWR_ON_AC = "off";

      SATA_LINKPWR_ON_BAT = "med_power_with_dipm";
      SATA_LINKPWR_ON_AC = "max_performance";

      SOUND_POWER_SAVE_ON_BAT = 1;
      SOUND_POWER_SAVE_ON_AC = 0;
      
      #Exclude touchpad
      USB_DENYLIST = "048d:c966";
  
    };
  };


  # Final Fantasy alone fills NVIDIA's default 1 GB shader cache, and what doesn't
  # fit is compiled again every time the game starts
  environment.sessionVariables.__GL_SHADER_DISK_CACHE_SIZE = "8589934592"; # 8 GB

  # Nvidia power management (turn off GPU when not in use)
  hardware.nvidia.powerManagement.finegrained = true;

  # NVIDIA's suspend script also switches to another virtual console, which can
  # leave Hyprland's picture frozen after resume. The screen is wired to the
  # Intel GPU, so only tell the driver to suspend. Resume needs no change: it
  # only switches back if the suspend script switched away.
  systemd.services.nvidia-hibernate = lib.mkIf (!config.hardware.nvidia.powerManagement.kernelSuspendNotifier) {
    serviceConfig.ExecStart = lib.mkForce
      "${pkgs.runtimeShell} -c 'echo hibernate > /proc/driver/nvidia/suspend'";
  };
  systemd.services.nvidia-suspend = lib.mkIf (!config.hardware.nvidia.powerManagement.kernelSuspendNotifier) {
    serviceConfig.ExecStart = lib.mkForce
      "${pkgs.runtimeShell} -c 'echo suspend > /proc/driver/nvidia/suspend'";
    # Also before suspend-then-hibernate, see below
    before = [ "systemd-suspend-then-hibernate.service" ];
    requiredBy = [ "systemd-suspend-then-hibernate.service" ];
  };

  # Closing the lid suspends, then hibernates if it's still closed after 15
  # minutes. Nothing happens with an external monitor connected.
  services.logind.settings.Login.HandleLidSwitch = "suspend-then-hibernate";
  systemd.sleep.settings.Sleep = {
    HibernateDelaySec = "15min";
    # For plain suspend, like the power button. Without this it would keep using
    # the mode of the last sleep, which hibernate-delay below sets to s2idle.
    MemorySleepMode = "deep";
  };

  # Caelestia does the same when idle, but hibernates 5 minutes after suspending
  # on battery, 45 when plugged in. systemd only has one delay, so this sets it
  # just before each sleep, and removes it afterwards. If it fails, the settings
  # above apply.
  # It also picks the light sleep mode (s2idle). In the default one (deep), the
  # firmware takes about 10 seconds to wake up. s2idle uses more battery, so
  # plain suspend, which never hibernates, stays on deep.
  systemd.services.hibernate-delay = {
    description = "Choose how long to suspend before hibernating";
    wantedBy = [ "systemd-suspend-then-hibernate.service" ];
    before = [ "systemd-suspend-then-hibernate.service" ];
    path = [ config.systemd.package ];
    unitConfig.StopWhenUnneeded = true;
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
    };
    preStop = "rm -f /run/systemd/sleep.conf.d/delay.conf";
    script = ''
      dir=''${CONF_DIR:-/run/systemd/sleep.conf.d}
      rm -f "$dir/delay.conf"
      logind() {
        busctl get-property org.freedesktop.login1 /org/freedesktop/login1 \
          org.freedesktop.login1.Manager "$1"
      }
      # "Docked" includes having an external monitor, where the lid doesn't count
      if [ "$(logind LidClosed)" = "b true" ] && [ "$(logind Docked)" = "b false" ]; then
        delay=15min
      elif [ "$(logind OnExternalPower)" = "b true" ]; then
        delay=45min
      else
        delay=5min
      fi
      mkdir -p "$dir"
      printf '[Sleep]\nHibernateDelaySec=%s\nMemorySleepMode=s2idle\n' "$delay" > "$dir/delay.conf"
      echo "Hibernating after $delay"
    '';
  };

  # NixOS only tells the NVIDIA driver about plain suspend and hibernate, and
  # without that it refuses to sleep. The services cover the first suspend and
  # the final resume, and NVIDIA's own script the switch to hibernation between.
  # The open driver on the eac entry handles sleep by itself.
  systemd.services.nvidia-resume = lib.mkIf (!config.hardware.nvidia.powerManagement.kernelSuspendNotifier) {
    after = [ "systemd-suspend-then-hibernate.service" ];
    requiredBy = [ "systemd-suspend-then-hibernate.service" ];
  };
  environment.etc."systemd/system-sleep/nvidia" = lib.mkIf (!config.hardware.nvidia.powerManagement.kernelSuspendNotifier) {
    source = "${config.hardware.nvidia.package.out}/lib/systemd/system-sleep/nvidia";
  };

  # Do not retry the phone webcam forever in the background. When needed:
  #   systemctl --user start phone-webcam
  systemd.user.services.phone-webcam.wantedBy = lib.mkForce [ ];

  # Swap. Hibernation saves memory to the swapfile, including the disk's
  # encryption key, so it has to stay on the encrypted disk. /swap is its own
  # btrfs subvolume, which keeps the file out of snapshots of the main one.
  # systemd remembers where the file is, so no resume settings are needed.
  swapDevices = [ { device = "/swap/swapfile"; size = 12 * 1024; } ];

  zramSwap = {
    enable = true;
    algorithm = "zstd";
    memoryPercent = 100;
  };

  boot.kernel.sysctl = {
    "vm.swappiness" = 60;
  };

  environment.sessionVariables = {
    WLR_NO_HARDWARE_CURSORS = "1";
    LIBVA_DRIVER_NAME = "iHD";
    #LIBVA_DRIVER_NAME = "nvidia";
    #__GLX_VENDOR_LIBRARY_NAME = "nvidia";
    #GBM_BACKEND = "nvidia_drm";
  };

  boot.kernelParams = [
    "zswap.enabled=0" # zram already compresses swap, doing it twice wastes CPU and memory
    "i915.enable_psr=1"       # Intel panel self-refresh
    "i915.enable_fbc=1"       # framebuffer compression
    "iwlwifi.power_save=1"    # Intel wifi power save

    "nvidia-drm.modeset=1"
    "nvidia-drm.fbdev=1"
  ];

  # BIOS flash chip driver: on kernel 7.4 its two chips each hang for 5s on
  # resume, freezing everything for 10s. Not needed for normal use.
  boot.blacklistedKernelModules = [ "spi_intel_pci" ];

  # Touchpad
  services.libinput = {
    enable = true;
    touchpad = {
      tapping = true;
      naturalScrolling = true;
      disableWhileTyping = false;
    };
  };

  programs.quartus.enable = true;

  # Sign the regular kernels with this laptop's own key, so they still boot
  # with Secure Boot on. The EAC kernel is already signed by CachyOS.
  boot.loader.systemd-boot.extraInstallCommands = ''
    for f in /boot/EFI/nixos/*.efi; do
      case "$f" in
        *cachyos-eac*) continue ;;
      esac
      ${pkgs.sbctl}/bin/sbctl sign -s "$f" 2>/dev/null || true
    done

    # Always boot the regular kernel by default, because the eac one can't
    # hibernate. "nixos-rebuild switch --specialisation eac" makes eac the
    # default, so this puts it back on the current generation's regular entry.
    # For eac, run reboot-eac, or hold Space while booting to pick it.
    esp=${config.boot.loader.efi.efiSysMountPoint}
    default=$(${pkgs.gnused}/bin/sed -n 's/^default //p' "$esp/loader/loader.conf")
    if ${pkgs.gnugrep}/bin/grep -q '^title .*(eac)$' "$esp/loader/entries/$default" 2>/dev/null; then
      system=$(${pkgs.coreutils}/bin/readlink -f /nix/var/nix/profiles/system)
      normal_entry=$(${pkgs.gnugrep}/bin/grep -l "^options init=$system/init " "$esp"/loader/entries/*.conf \
        | ${pkgs.coreutils}/bin/head -n 1 || true)
      if [ -n "$normal_entry" ]; then
        ${pkgs.gnused}/bin/sed -i "s|^default .*|default ''${normal_entry##*/}|" "$esp/loader/loader.conf"
      fi
    fi
  '';

  # Easy Anti-Cheat: adds an "eac" entry to the boot menu
  chaotic.cachyos-eac.enable = true;

  specialisation.eac.configuration = let
    normalInitrdModules = config.boot.initrd.availableKernelModules;
  in { config, pkgs, lib, ... }: {
    boot.kernelPackages = lib.mkForce pkgs.linuxPackages_cachyos-eac-bin;

    # Easy Anti-Cheat needs lockdown=integrity, which blocks hibernation
    services.logind.settings.Login.HandleLidSwitch = lib.mkForce "suspend";
    home-manager.users.larke.caelestiaHost.sleepAction = lib.mkForce "suspend";

    # Only signed modules can load, so use the signed open NVIDIA driver.
    # v4l2loopback is already built into this kernel's module set.
    hardware.nvidia.open = lib.mkForce true;
    boot.extraModulePackages = lib.mkForce [ config.hardware.nvidia.package.open ];

    # These are built into the EAC kernel, so they don't exist as modules.
    boot.initrd.availableKernelModules = lib.mkForce (
      lib.subtractLists
        [ "aes" "ahci" "cbc" "ecb" "sd_mod" "sha1" "sha256" "sha512" "xts" ]
        normalInitrdModules
    );
  };
}
