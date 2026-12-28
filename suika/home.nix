# Laptop-only Home Manager settings. Shared ones are in ../home.
{ config, osConfig, ... }:

{
  caelestiaHost = {
    # Same as closing the lid: "hibernate", or "suspend" on the eac entry.
    # The NVIDIA driver is not set up for suspend-then-hibernate, so that fails
    sleepAction = osConfig.services.logind.settings.Login.HandleLidSwitch;

    statusIcons = [ { id = "battery"; enabled = true; } ];

    # Only show the NVIDIA GPU in the game overlay, not the Intel one
    mangohudGpu = "0000:01:00.0";

    # Sleep after 15 minutes on battery. When plugged in, only the shared
    # 75-minute timeout applies.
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
