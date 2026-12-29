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

  systemd.user.services.polkit-gnome-authentication-agent-1 = {
    description = "polkit-gnome-authentication-agent-1";
    wantedBy = [ "graphical-session.target" ];
    wants = [ "graphical-session.target" ];
    after = [ "graphical-session.target" ];
    serviceConfig = {
      Type = "simple";
      ExecStart = "${pkgs.polkit_gnome}/libexec/polkit-gnome-authentication-agent-1";
      Restart = "on-failure";
      RestartSec = 1;
      TimeoutStopSec = 10;
    };
  };

  # Who asked polkit for root, for the toast in dots/hypr/hyprland/polkit.lua.
  # Apps like Nautilus (through gvfs) ask polkit over D-Bus, and only polkitd
  # knows who is asking. It tells the password prompt agent in BeginAuthentication,
  # and only root can watch that, so this watches those calls alone and writes
  # the time, the asker's pid and the prompt's message to /run/polkit-asker/asker
  systemd.services.polkit-asker = {
    description = "Record which process asks polkit for root";
    wantedBy = [ "multi-user.target" ];
    after = [ "dbus.service" ];
    path = [ pkgs.systemd pkgs.jq pkgs.coreutils ];
    script = ''
      busctl --system monitor --json=short \
        --match "type='method_call',interface='org.freedesktop.PolicyKit1.AuthenticationAgent',member='BeginAuthentication'" |
        jq --unbuffered -R -r 'fromjson? | .payload.data? // empty
          | [(.[3]["polkit.subject-pid"] // "0"), (.[1] // "")] | @tsv' |
        while IFS=$'\t' read -r pid message; do
          printf '%s\n%s\n%s\n' "$(date +%s)" "$pid" "$message" > "$RUNTIME_DIRECTORY/asker.new"
          mv "$RUNTIME_DIRECTORY/asker.new" "$RUNTIME_DIRECTORY/asker"
        done
    '';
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
