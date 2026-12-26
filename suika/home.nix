# Laptop-only Home Manager settings. Shared ones are in ../home.nix.
{ config, ... }:

{
  caelestiaHost = {
    # The NVIDIA driver is not set up for suspend-then-hibernate, so that fails
    sleepAction = "suspend";

    statusIcons = [ { id = "battery"; enabled = true; } ];

    # Only show the NVIDIA GPU in the game overlay, not the Intel one
    mangohudGpu = "0000:01:00.0";

    # Suspend after 15 minutes on battery. When plugged in, only the shared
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
}
