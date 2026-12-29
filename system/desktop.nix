# Hyprland, login screen, portals, keyring and permission prompts
{ pkgs, ... }:

{
  services.logind = {
    settings = {
      Login = {
        HandlePowerKey = "suspend";
        HandlePowerKeyLongPress = "poweroff";
      };
    };
  };

  services.xserver = {
    enable = true;
    autoRepeatDelay = 200;
    autoRepeatInterval = 35;
  };

  programs.hyprland = {
    enable = true;
    xwayland.enable = true;
  };

  # The cursor for everything, including apps opened from Caelestia. Caelestia is
  # started by systemd, so it doesn't get what's set in dots/hypr/hyprland/env.lua
  environment.sessionVariables = {
    XCURSOR_THEME = "Bibata-Modern-Classic";
    XCURSOR_SIZE = "24";
  };

  services.displayManager.sddm = {
    enable = true;
    wayland.enable = true;
  };

  services.displayManager.autoLogin = {
    enable = false;
    user = "larke";
  };

  # Password prompts for polkit are Caelestia's (modules/caelestia-polkit.patch).
  # GNOME's is kept for when Caelestia isn't running: it doesn't start by
  # itself, so start it with systemctl --user start polkit-gnome-authentication-agent-1
  # (only one prompt agent can be registered at a time)
  systemd.user.services.polkit-gnome-authentication-agent-1 = {
    description = "polkit-gnome-authentication-agent-1";
    after = [ "graphical-session.target" ];
    serviceConfig = {
      Type = "simple";
      ExecStart = "${pkgs.polkit_gnome}/libexec/polkit-gnome-authentication-agent-1";
      Restart = "on-failure";
      RestartSec = 1;
      TimeoutStopSec = 10;
    };
  };

  # Who asked polkit for root, for Caelestia's password prompt. Apps like
  # Nautilus (through gvfs) ask polkit over D-Bus, and only polkitd knows who is
  # asking. It tells the prompt agent in BeginAuthentication, and only root can
  # watch that, so this watches those calls alone and writes who asked to
  # /run/polkit-asker/asker. See polkit-asker.sh
  systemd.services.polkit-asker = {
    description = "Record which process asks polkit for root";
    wantedBy = [ "multi-user.target" ];
    after = [ "dbus.service" ];
    path = [ pkgs.systemd pkgs.jq pkgs.coreutils ];
    script = builtins.readFile ./polkit-asker.sh;
    serviceConfig = {
      RuntimeDirectory = "polkit-asker";
      RuntimeDirectoryMode = "0755";
      Restart = "always";
      RestartSec = 2;
      ProtectSystem = "strict";
      ProtectHome = true;
      PrivateTmp = true;
      NoNewPrivileges = true;
    };
  };

  xdg.portal = {
    enable = true;
    extraPortals = [ pkgs.xdg-desktop-portal-gtk ];
    config.common.default = "*";
    config.hyprland = {
      default = [ "hyprland" "gtk" ];
    };
  };

  services.gnome.gnome-keyring.enable = true;

  security.pam.services.login.enableGnomeKeyring = true;
  security.pam.services.sddm.enableGnomeKeyring = true;
  security.pam.services.sddm-autologin.enableGnomeKeyring = true;

  security.pam.services.hyprlock = { };
  security.pam.services.quickshell = { };

  services.gvfs.enable = true;

  security.polkit.extraConfig = ''
    polkit.addRule(function(action, subject) {
      if (
        subject.isInGroup("users") && (
          action.id == "org.freedesktop.login1.reboot" ||
          action.id == "org.freedesktop.login1.reboot-multiple-sessions" ||
          action.id == "org.freedesktop.login1.power-off" ||
          action.id == "org.freedesktop.login1.power-off-multiple-sessions" ||
          action.id == "org.freedesktop.login1.suspend" ||
          action.id == "org.freedesktop.login1.suspend-multiple-sessions"
        )
      ) {
        return polkit.Result.YES;
      }
    });
  '';  
}
