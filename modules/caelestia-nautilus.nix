# Nautilus that follows Caelestia's colours while it is open. Luciole is the default file
# manager (caelestia-luciole.nix), this one is the spare.
#
# Caelestia writes its colours to ~/.config/gtk-4.0/gtk.css, but GTK apps only read
# that at startup. This Nautilus extension loads the file again when it changes.
{ pkgs, ... }:

let
  # Nautilus looks for extensions in one folder, so keep its own next to the Python one
  extensions = pkgs.symlinkJoin {
    name = "nautilus-extensions";
    paths = [ pkgs.nautilus pkgs.nautilus-python ];
    postBuild = "test -e $out/lib/nautilus/extensions-4/libnautilus-python.so";
  };

  nautilus = pkgs.symlinkJoin {
    name = "nautilus-caelestia";
    paths = [ pkgs.nautilus ];
    nativeBuildInputs = [ pkgs.makeWrapper ];
    postBuild = ''
      wrapProgram $out/bin/nautilus \
        --set NAUTILUS_4_EXTENSION_DIR ${extensions}/lib/nautilus/extensions-4
      # Other apps start Nautilus through these, so point them at the wrapper too
      for service in $out/share/dbus-1/services/*.service; do
        sed "s|${pkgs.nautilus}/bin/nautilus|$out/bin/nautilus|" "$(readlink -f "$service")" > tmp.service
        rm "$service"
        mv tmp.service "$service"
      done
      # "Show in folder" in other apps goes through this name: leave it to Luciole
      rm $out/share/dbus-1/services/org.freedesktop.FileManager1.service
    '';
  };
in
{
  home.packages = [ nautilus ];

  xdg.dataFile."nautilus-python/extensions/caelestia-colours.py".text = ''
    import os

    import gi

    gi.require_version("Gdk", "4.0")
    gi.require_version("Gtk", "4.0")
    from gi.repository import Gdk, Gio, GLib, Gtk

    # Set by the preload in execs.lua, and only needed at startup. Running "nautilus" from an
    # app that inherited it would never exit
    os.environ.pop("NAUTILUS_PERSIST", None)

    PATH = os.path.join(GLib.get_user_config_dir(), "gtk-4.0", "gtk.css")

    provider = Gtk.CssProvider()
    pending = 0


    def reload():
        global pending
        pending = 0
        if os.path.exists(PATH):
            provider.load_from_path(PATH)
        return GLib.SOURCE_REMOVE


    def changed(*_):
        # One save causes several events, so wait for them to settle
        global pending
        if pending:
            GLib.source_remove(pending)
        pending = GLib.timeout_add(200, reload)


    display = Gdk.Display.get_default()
    if display:
        # Just above the copy of gtk.css that GTK loaded at startup
        Gtk.StyleContext.add_provider_for_display(
            display, provider, Gtk.STYLE_PROVIDER_PRIORITY_USER + 1
        )
        monitor = Gio.File.new_for_path(PATH).monitor_file(Gio.FileMonitorFlags.WATCH_MOVES, None)
        monitor.connect("changed", changed)
  '';

  # Right-click "Open as Administrator" on folders. It reopens them as admin://, which asks
  # for root through polkit (gvfs's admin backend)
  xdg.dataFile."nautilus-python/extensions/open-as-admin.py".text = ''
    import subprocess

    from gi.repository import GObject, Nautilus


    def admin_uri(folder):
        # file:///some%20dir -> admin:///some%20dir
        return "admin" + folder.get_uri()[len("file"):]


    def item(name, folder):
        menu = Nautilus.MenuItem(name=name, label="Open as Administrator")
        menu.connect(
            "activate",
            lambda *_: subprocess.Popen(["nautilus", "--new-window", admin_uri(folder)]),
        )
        return menu


    class OpenAsAdmin(GObject.GObject, Nautilus.MenuProvider):
        def get_file_items(self, files):
            if len(files) != 1:
                return []
            folder = files[0]
            if folder.get_uri_scheme() != "file" or not folder.is_directory():
                return []
            return [item("OpenAsAdmin::Folder", folder)]

        def get_background_items(self, folder):
            if folder.get_uri_scheme() != "file":
                return []
            return [item("OpenAsAdmin::Background", folder)]
  '';
}
