# Bootloader, kernel, boot screen and TPM
{ config, pkgs, ... }:

{
  boot.loader.systemd-boot.enable = true;
  boot.loader.systemd-boot.consoleMode = "max";
  boot.loader.efi.canTouchEfiVariables = true;
  # Hides the boot menu. To see it, hold Space while starting up, or run "bootmenu"
  boot.loader.timeout = 0;

  boot.kernelPackages = pkgs.linuxPackages_cachyos;

  # Load v4l2loopback for virtual camera support
  boot.extraModulePackages = with config.boot.kernelPackages; [ v4l2loopback ];

  boot.kernelModules = [ "v4l2loopback" ];

  # Configure virtual device creation
  # exclusive_caps=1 ensures Chromium/Firefox/Discord pick it up cleanly
  # video_nr=10: always /dev/video10, so it never swaps numbers with real cameras
  boot.extraModprobeConfig = ''
    softdep uvcvideo pre: snd_usb_audio
    options v4l2loopback exclusive_caps=1 video_nr=10 card_label="Galaxy S24 Webcam"
  '';

  boot.plymouth = {
    enable = true;
    theme = "nixos-bgrt";
    themePackages = [ pkgs.nixos-bgrt-plymouth ];
  };

  boot.kernelParams = [
    "quiet"
    "splash"
    "rd.systemd.show_status=false"
    "rd.udev.log_level=3"
    "udev.log_priority=3"
    "video=1920x1080@60"
    "usbcore.autosuspend=-1"
  ];

  boot.consoleLogLevel = 0;

  # TPM
  security.tpm2.enable = true;

  security.tpm2.pkcs11.enable = true;
  security.tpm2.tctiEnvironment.enable = true;
}
