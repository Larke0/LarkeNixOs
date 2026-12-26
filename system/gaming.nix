# Steam and other game settings
{ pkgs, ... }:

{
  systemd.user.services.joystickwake = {
    description = "Joystickwake Daemon";
    after = [ "graphical-session.target" ];
    partOf = [ "graphical-session.target" ];
    wantedBy = [ "graphical-session.target" ];
    serviceConfig = {
      ExecStart = "${pkgs.joystickwake}/bin/joystickwake";
      Restart = "on-failure";
    };
  };

  programs.steam = {
    enable = true;
    protontricks.enable = true;
    remotePlay.openFirewall = true;
    dedicatedServer.openFirewall = true;
    gamescopeSession.enable = false;
    extraCompatPackages = with pkgs; [
      proton-ge-bin
    ];

    # Steam with Millennium, which loads the plugins set in home/steam.nix
    package = pkgs.steamWithMillennium.override {
      extraPkgs = pkgs: [ pkgs.directx-shader-compiler ];
      extraBwrapArgs = [ "--unsetenv TZDIR" ];
      extraEnv = {
        TZ = "America/Fortaleza";
        # PROTON_ENABLE_WAYLAND = "1"; # Forces Proton to use Wayland natively
        # RADV_PERFTEST = "gpl";     # AMD-specific Vulkan optimizations
      };
    };
  };

  programs.hydra-launcher.enable = true; 

  programs.gpu-screen-recorder = {
    enable = true;
  };

  hardware.steam-hardware.enable = true;

  services.ananicy = {
    enable = true;
    package = pkgs.ananicy-cpp;
    rulesProvider = pkgs.ananicy-rules-cachyos;
  };

  environment.extraInit = ''
    # Fixes OBS plugins missing on native Wayland/Hyprland sessions
    export OBS_USE_EGL=1
  '';
}
