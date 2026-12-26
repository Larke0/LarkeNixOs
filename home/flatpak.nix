# Flatpak settings. The apps are listed in packages.nix
{ ... }:

{
  services.flatpak = {
    enable = true;

    overrides.global = {
      Context.filesystems = [
        # Sandboxed apps can't see ~/.config, so let them read Caelestia's colours
        "xdg-config/gtk-3.0:ro"
        "xdg-config/gtk-4.0:ro"
        # The GTK settings in there, such as the cursor's name, are links to here
        "/nix/store:ro"
      ];

      # Where Flatpak puts the cursor themes. Chromium apps don't look there themselves
      Environment.XCURSOR_PATH = "/run/host/user-share/icons:/run/host/share/icons:/app/share/icons:/usr/share/icons";
    };
  };
}
