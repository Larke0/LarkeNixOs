{ config, lib, pkgs, pkgs-unstable, inputs, ... }:

{
  networking.hostName = "kohaku";


  # Gaming optimizations
  programs.gamemode = {
    enable = true;
    enableRenice = false;
    settings = {
      general = {
        renice = -10;
        softrealtime = "auto";
        inhibit_screensaver = 1;
      };
      gpu = {
        apply_gpu_optimisations = "accept-responsibility";
        gpu_device = 0;
      };
      cpu = {
        park_cores = "no";
        pin_cores = "no";
      };
    };
  };


  # Power profiles daemon — switches to performance during gaming
  services.power-profiles-daemon.enable = true;

  # KERNEL BOOT PARAMETERS
  boot.kernelParams = [
    "amd-pstate=active"
    "amdgpu.aspm=0"
    "nmi_watchdog=0"
    "nowatchdog"
    "transparent_hugepage=never"
    "audit=0"
    "pcie_aspm=off"
    "ignore_rlimit_data"
    "split_lock_detect=off"
    "split_lock_mitigate=0"
    "preempt=full"
    "libahci.ignore_sss=1"
    "loglevel=3"
    "rd.systemd.show_status=false"
    "transparent_hugepage_tmpfs=never"
    "amdgpu.dcdebugmask=0x4"
  ];

  # TCP BBR congestion control requires the kernel module to be loaded first
  boot.kernelModules = [ "tcp_bbr" ];

  # SYSCTL PARAMETERS
  boot.kernel.sysctl = {
    "vm.swappiness" = 1;
    "net.core.busy_read" = 50;
    "vm.max_map_count" = 2147483642; # Crucial for some Windows games via Proton/Wine
    "vm.vfs_cache_pressure" = 50;
    "vm.dirty_ratio" = 80;
    "vm.dirty_background_bytes" = 67108864;
    "net.ipv4.tcp_mtu_probing" = 1;
    "vm.page_lock_unfairness" = 3;
    "kernel.printk_devkmsg" = "off";
    "vm.stat_interval" = 10;
    "vm.zone_reclaim_mode" = 0;
    "vm.compaction_proactiveness" = 0;
    "vm.overcommit_memory" = 1;
    "kernel.threads-max" = 1073741823;
    "kernel.split_lock_mitigate" = 0;
    "vm.dirty_writeback_centisecs" = 60;
    
    # Network Tweaks
    "net.core.rmem_max" = 16777216;
    "net.core.wmem_max" = 16777216;
    "net.core.rmem_default" = 8388608;
    "net.core.wmem_default" = 8388608;
    "net.ipv4.tcp_congestion_control" = "bbr";
    "net.core.netdev_max_backlog" = 16384;

    # Security & Kernel Behavior
    "vm.unprivileged_userfaultfd" = 1;
    "kernel.nmi_watchdog" = 0;
    "kernel.unprivileged_userns_clone" = 1;
    "kernel.printk" = "3 3 2 3"; # Keep as a string since it has spaces
    "kernel.kptr_restrict" = 1;
  };



  services.scx-loader = {
    enable = true;
    config.default_sched = "scx_lavd";
  };

  # Virtualization 
  virtualisation.libvirtd.enable = true;

  # OpenCL for the AMD GPU
  hardware.graphics.extraPackages = [ pkgs.rocmPackages.clr.icd ];

  # Local AI, turned off: llama-server here, the rest below
  # systemd.user.services.llama-server = {
  #   description = "llama.cpp Vulkan inference server";
  #   after = [ "network.target" ];
  #   wantedBy = [ "default.target" ];
  #
  #   environment = {
  #     MANGOHUD = "0";
  #   };
  #
  #   serviceConfig = {
  #     ExecStart = ''
  #       ${pkgs.llama-cpp.override { vulkanSupport = true; }}/bin/llama-server \
  #         --models-preset %h/.ai/models.ini \
  #         --models-max 1 \
  #         --sleep-idle-seconds 900 \
  #         --parallel 1 \
  #         --host 127.0.0.1 \
  #         --port 8090
  #     '';
  #     Restart = "on-failure";
  #     RestartSec = 5;
  #   };
  # };


  programs.quartus.enable = true;

  
  # Local AI, turned off. Open WebUI's port 8080 is also the one Heroic uses to
  # talk to Steam, so give it another port when turning it back on.
  # services.ollama = {
  #   enable = true;
  #   # Tell the service to use the specific Vulkan-enabled build
  #   package = pkgs-unstable.ollama-vulkan;
  # };
  #
  #
  #  # Ensure the ollama user can access the hardware
  # users.groups.render.members = [ "ollama" ];
  # users.groups.video.members = [ "ollama" ];
  #
  # services.open-webui = {
  #   enable = true;
  #   port = 8080;
  #   environment = {
  #     WEBUI_AUTH = "False";
  #     OLLAMA_API_BASE_URL = "http://127.0.0.1:11434";
  #
  #     # Tell Open WebUI to allow web search
  #     ENABLE_RAG_WEB_SEARCH = "True";
  #     RAG_WEB_SEARCH_ENGINE = "searxng";
  #     RAG_WEB_SEARCH_RESULT_COUNT = "3";
  #     SEARXNG_QUERY_URL = "http://127.0.0.1:8081/search?q=<query>";
  #   };
  # };
  #
  # services.searx = {
  #   enable = true;
  #   settings = {
  #     server = {
  #       port = 8081;
  #       bind_address = "127.0.0.1";
  #       secret_key = "b013d6db3368b9c091fd2c8c923d400a63db4236834c16d2ee7eb9101043c0bc";
  #     };
  #     search = {
  #       # JSON format is required for the LLM to parse the results
  #       formats = [ "html" "json" ];
  #     };
  #   };
  # };
  #
  # # local llm
  # virtualisation.oci-containers = {
  #   backend = "podman";
  #   containers.lemonade-server = {
  #     image = "ghcr.io/lemonade-sdk/lemonade-server:latest";
  #     ports = [ "13305:13305" ];
  #     volumes = [ "lemonade-models:/opt/lemonade/.cache/lemonade" ];
  #     autoStart = true;
  #
  #     extraOptions = [
  #       # AMD ROCm Compute & Display Devices
  #       "--device=/dev/kfd"
  #       "--device=/dev/dri"
  #       "--security-opt=seccomp=unconfined"
  #     ];
  #   };
  # };

  # Sign Boot for secure boot
  boot.loader.systemd-boot.extraInstallCommands = ''
    for f in /boot/EFI/nixos/*.efi; do
      case "$f" in
        *cachyos-eac*) continue ;;
      esac
      ${pkgs.sbctl}/bin/sbctl sign -s "$f" 2>/dev/null || true
    done

    # Boot the newest generation's eac entry by default. The regular kernel's
    # entry stays in the menu: hold Space while booting to pick it.
    esp=${config.boot.loader.efi.efiSysMountPoint}
    default=$(${pkgs.gnused}/bin/sed -n 's/^default //p' "$esp/loader/loader.conf")
    system=$(${pkgs.gnused}/bin/sed -n 's|^options init=\(/nix/store/[^ ]*\)/init .*|\1|p' \
      "$esp/loader/entries/$default" 2>/dev/null || true)
    if [ -n "$system" ] && [ -e "$system/specialisation/eac" ]; then
      eac=$(${pkgs.coreutils}/bin/readlink -f "$system/specialisation/eac")
      eac_entry=$(${pkgs.gnugrep}/bin/grep -l "^options init=$eac/init " "$esp"/loader/entries/*.conf \
        | ${pkgs.coreutils}/bin/head -n 1 || true)
      if [ -n "$eac_entry" ]; then
        ${pkgs.gnused}/bin/sed -i "s|^default .*|default ''${eac_entry##*/}|" "$esp/loader/loader.conf"
      fi
    fi
  '';


  chaotic.cachyos-eac.enable = true;

  specialisation.eac.configuration = { pkgs, lib, ... }: {
    boot.extraModulePackages = lib.mkForce [ ];
    # Not empty: hardware.i2c's i2c-dev is what lets Caelestia's slider set the
    # monitor's brightness (ddcutil). v4l2loopback (the phone webcam) comes with
    # this kernel, so it needs no package from extraModulePackages.
    boot.kernelModules = lib.mkForce [ "i2c-dev" "kvm-amd" "tcp_bbr" "v4l2loopback" ];

    boot.kernelParams = [ "amd_iommu=on" ];

    #boot.initrd.allowMissingModules = true;

    services.journald.settings.Journal.SyncIntervalSec = "5s";

    boot.initrd.availableKernelModules = lib.mkForce (
      lib.subtractLists
        [ "aes" "ahci" "cbc" "ecb" "sd_mod" "sha1" "sha256" "sha512" "xts" ]
        config.boot.initrd.availableKernelModules
    );

    boot.kernelPackages = lib.mkForce pkgs.linuxPackages_cachyos-eac-bin;
  };
}

