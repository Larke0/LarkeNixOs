# Flatpak settings. The apps are listed in packages.nix
{ ... }:

{
  services.flatpak = {
    enable = true;

    # Sandboxed apps can't see ~/.config, so let them read Caelestia's colours
    overrides.global.Context.filesystems = [
      "xdg-config/gtk-3.0:ro"
      "xdg-config/gtk-4.0:ro"
    ];
  };
}
