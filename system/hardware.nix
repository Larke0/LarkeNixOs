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

  # Lets whoever is logged in talk to Logitech mice, for home/mouse-speed.nix. In a
  # file of its own because uaccess only works before 73-seat-late.rules
  services.udev.packages = [
    (pkgs.writeTextDir "lib/udev/rules.d/70-logitech-hidpp.rules" ''
      SUBSYSTEM=="hidraw", KERNELS=="0003:046D:*|0005:046D:*", TAG+="uaccess"
    '')
  ];

  services.udisks2.enable = true;
}
