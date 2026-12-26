# GTK theme, icons and cursor
{ lib, ... }:

{
  # Sets environment settings natively into the user's dconf database layout,
  # ensuring GTK apps fall back correctly onto dark styles and uniform assets.
  dconf.settings = {
    "org/gnome/desktop/interface" = {
      gtk-theme = "adw-gtk3-dark";
      color-scheme = "prefer-dark";
      icon-theme = "Papirus-Dark";
      cursor-theme = "Bibata-Modern-Classic";
      cursor-size = lib.hm.gvariant.mkInt32 24; # Explicitly typed 32-bit integer for GNOME API compatibility
    };
  };
}
