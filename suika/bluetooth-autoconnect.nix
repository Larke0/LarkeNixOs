# Keep trying to connect to the Bluetooth headphones while they aren't connected.
# Headphones only call the laptop when they turn on, and BlueZ never calls them
# by itself after a boot, and rarely after sleeping. Disconnecting by hand, or
# turning them off, pauses it until they connect again, you wake the laptop or log in.
# Only on suika, so that kohaku doesn't fight over them.
{ pkgs, ... }:

{
  systemd.user.services.bluetooth-autoconnect = {
    description = "Connect to paired Bluetooth headphones";
    wantedBy = [ "graphical-session.target" ];
    partOf = [ "graphical-session.target" ];
    after = [ "graphical-session.target" "wireplumber.service" ];
    unitConfig.ConditionUser = "!@system"; # not on the login screen
    environment.GI_TYPELIB_PATH = "${pkgs.glib.out}/lib/girepository-1.0";
    serviceConfig = {
      ExecStart = "${pkgs.python3.withPackages (ps: [ ps.pygobject3 ])}/bin/python3 ${../scripts/bluetooth-autoconnect.py}";
      Restart = "on-failure";
      RestartSec = 5;
    };
  };
}
