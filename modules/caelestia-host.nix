# Lets each machine's home.nix add entries to Caelestia's lists.
# Caelestia's own settings can't combine lists from several files, so
# home/caelestia.nix appends these to the shared ones. Other settings can go straight in
# <host>/home.nix as programs.caelestia.settings, with lib.mkForce if
# home/caelestia.nix already sets them.
{ lib, ... }:

let
  entries = description: lib.mkOption {
    type = lib.types.listOf (lib.types.attrsOf lib.types.anything);
    default = [ ];
    inherit description;
  };
in
{
  options.caelestiaHost = {
    statusIcons = entries "Bar status icons added after the shared ones.";
    idleTimeouts = entries "Idle timeouts added after the shared ones.";
    mangohudGpu = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      example = "0000:01:00.0";
      description = "PCI address of the only GPU MangoHud shows. All of them if null.";
    };
    sleepAction = lib.mkOption {
      type = lib.types.str;
      # Only suspend: kohaku has no swap to hibernate to
      default = "suspend";
      description = "How the machine sleeps when idle.";
    };
  };
}
