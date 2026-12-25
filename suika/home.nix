# Laptop-only Home Manager settings. Shared ones are in ../home.nix.
{ ... }:

{
  caelestiaHost = {
    statusIcons = [ { id = "battery"; enabled = true; } ];

    # Suspend after 15 minutes on battery. When plugged in, only the shared
    # 75-minute timeout applies.
    idleTimeouts = [
      {
        enabled = true;
        idleAction = [ "suspendThenHibernate" ];
        inhibitWhenAudio = false;
        inhibitWhenCharging = true;
        respectInhibitors = true;
        timeout = 900;
      }
    ];
  };
}
