# Laptop-only Home Manager settings. Shared ones are in ../home.
{ config, osConfig, ... }:

{
  caelestiaHost = {
    # Has a swapfile to hibernate to (the eac entry only suspends)
    sleepAction = "suspendThenHibernate";

    statusIcons = [ { id = "battery"; enabled = true; } ];

    # Only show the NVIDIA GPU in the game overlay, not the Intel one
    mangohudGpu = "0000:01:00.0";

    # Suspend after 15 minutes on battery. When plugged in, only the shared
    # 75-minute timeout applies. How long until it then hibernates is set in
    # configuration.nix (hibernate-delay). The eac entry only suspends.
    idleTimeouts = [
      {
        enabled = true;
        idleAction = [ config.caelestiaHost.sleepAction ];
        inhibitWhenAudio = false;
        inhibitWhenCharging = true;
        respectInhibitors = true;
        timeout = 900;
      }
    ];
  };

  services.flatpak = {
    # Flatpak apps need their own copy of the NVIDIA driver, in the same version
    # as the system's, so this follows it when it updates
    packages = [
      "runtime/org.freedesktop.Platform.GL.nvidia-${
        builtins.replaceStrings [ "." ] [ "-" ] osConfig.hardware.nvidia.package.version
      }/x86_64/1.4"
    ];

    # Runs Bolt and its games on the NVIDIA GPU. Copy this for other Flatpak games
    overrides."com.adamcake.Bolt".Environment = {
      __NV_PRIME_RENDER_OFFLOAD = "1";
      __GLX_VENDOR_LIBRARY_NAME = "nvidia";
      __VK_LAYER_NV_optimus = "NVIDIA_only";
    };
  };
}
