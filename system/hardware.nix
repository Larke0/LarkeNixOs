# Graphics, Bluetooth, disks, mice and controllers
{ pkgs, ... }:

{
  # Disable High-Res Scrolling to fix double-scrolling in Wayland games
  environment.etc."libinput/local-overrides.quirks".text = ''
    [Disable High Res Scrolling]
    MatchUdevType=mouse
    AttrEventCode=-REL_WHEEL_HI_RES;-REL_HWHEEL_HI_RES;
  '';

  hardware.graphics = {
    enable = true;
    enable32Bit = true;
    extraPackages32 = [ pkgs.pkgsi686Linux.freetype ];
  };

  hardware.i2c.enable = true;

  hardware.bluetooth.enable = true;
  hardware.bluetooth.powerOnBoot = true;

  services.blueman.enable = true;

  hardware.uinput.enable = true;

  services.udev.extraRules = ''
    SUBSYSTEM=="hidraw", ATTRS{idVendor}=="2dc8", MODE="0666", GROUP="users", TAG+="uaccess"
  '';

  services.ratbagd.enable = true;

  services.udisks2.enable = true;
}
