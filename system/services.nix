# Containers, Flatpak, compatibility and background services
{ pkgs, ... }:

{
  # Phone webcam stream bridge service
  systemd.user.services.phone-webcam = {
    description = "S24 IP Webcam Stream Bridge";
    wantedBy = [ "default.target" ];
    after = [ "network.target" ];
    
    serviceConfig = {
      ExecStart = "${pkgs.ffmpeg}/bin/ffmpeg -i http://192.168.15.13:8080/video -vf format=yuv420p -f rawvideo -pix_fmt yuv420p -f v4l2 /dev/video10"; # video_nr in boot.nix
      Restart = "always";
      RestartSec = "5s";
    };
  };

  systemd.tmpfiles.rules = [
    "L+ /bin/bash - - - - ${pkgs.bash}/bin/bash"
    "L+ /lib/ld-linux.so.2 - - - - ${pkgs.pkgsi686Linux.glibc}/lib/ld-linux.so.2"
    "L+ /lib/libfreetype.so.6 - - - - ${pkgs.pkgsi686Linux.freetype}/lib/libfreetype.so.6"
  ];

  programs.appimage = {
    enable = true;
    binfmt = true;
  };

  virtualisation.containers.enable = true;

  # Enable Podman (For Distrobox)
  virtualisation.podman = {
    enable = true;
    dockerCompat = true; # Maps the 'docker' command to podman, helpful for distrobox
    defaultNetwork.settings.dns_enabled = true;
  };

  services.flatpak.enable = true;

  services.earlyoom = {
    enable = true;
    freeMemThreshold = 5;    # Kill at 5% remaining RAM
    freeSwapThreshold = 5;   # Kill at 5% remaining Swap
    enableNotifications = true; # Sends a desktop notification when a process is killed
  };

  system.activationScripts.flatpakSetup = ''
    ${pkgs.flatpak}/bin/flatpak remote-add --if-not-exists flathub https://flathub.org/repo/flathub.flatpakrepo
    ${pkgs.flatpak}/bin/flatpak remote-add --if-not-exists flathub-beta https://flathub.org/beta-repo/flathub-beta.flatpakrepo
  '';

  # Lets programs that weren't built for NixOS, such as Conda's, find these
  programs.nix-ld.enable = true;
  programs.nix-ld.libraries = with pkgs; [
    zlib
    stdenv.cc.cc.lib
    libGL
    glib
  ];
}
