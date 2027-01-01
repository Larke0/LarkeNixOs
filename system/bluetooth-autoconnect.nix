# Reconnect Bluetooth headphones and speakers like Android does: call the last one
# used for a few minutes after logging in, waking, turning Bluetooth on or losing
# the signal, but not after disconnecting it by hand. BlueZ never calls them by
# itself after a boot, and rarely after sleeping.
{ pkgs, ... }:

{
  systemd.user.services.bluetooth-autoconnect = {
    description = "Reconnect the last used Bluetooth audio device";
    wantedBy = [ "graphical-session.target" ];
    partOf = [ "graphical-session.target" ];
    after = [ "graphical-session.target" "wireplumber.service" ];
    unitConfig.ConditionUser = "!@system"; # not on the login screen
    environment.GI_TYPELIB_PATH = "${pkgs.glib.out}/lib/girepository-1.0";
    serviceConfig = {
      ExecStart = "${pkgs.python3.withPackages (ps: [ ps.pygobject3 ])}/bin/python3 ${../scripts/bluetooth-autoconnect.py}";
      StateDirectory = "bluetooth-autoconnect"; # remembers the last device
      Restart = "on-failure";
      RestartSec = 5;
    };
  };
}
