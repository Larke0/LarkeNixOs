# Zen Browser that follows Caelestia's colours, including while it is open.
#
# Zen ignores extension themes and only reads userChrome.css at startup, so a
# startup script loads the stylesheet that Caelestia's post hook writes (see
# caelestia-theming.nix) and watches it for changes. It also checks when a window
# gets focus, in case the watcher is not running.
#
# The script also names pop-up windows, so Hyprland can recognise them.
{ config, pkgs, inputs, ... }:

let
  colours = "${config.xdg.stateHome}/caelestia/zen-colors.css";

  loadColours = pkgs.writeText "caelestia-zen.js" ''
    // Caelestia colours
    try {
      const path = ${builtins.toJSON colours};
      const sheets = Cc["@mozilla.org/content/style-sheet-service;1"].getService(Ci.nsIStyleSheetService);
      const io = Cc["@mozilla.org/network/io-service;1"].getService(Ci.nsIIOService);
      const observers = Cc["@mozilla.org/observer-service;1"].getService(Ci.nsIObserverService);
      let css, sheet;

      const read = () => {
        const file = Cc["@mozilla.org/file/local;1"].createInstance(Ci.nsIFile);
        file.initWithPath(path);
        if (!file.exists()) return null;
        const raw = Cc["@mozilla.org/network/file-input-stream;1"].createInstance(Ci.nsIFileInputStream);
        raw.init(file, -1, -1, 0);
        const text = Cc["@mozilla.org/scriptableinputstream;1"].createInstance(Ci.nsIScriptableInputStream);
        text.init(raw);
        try {
          return text.read(text.available());
        } finally {
          text.close();
        }
      };

      const reload = () => {
        try {
          const latest = read();
          if (!latest || latest === css) return;
          const next = io.newURI("data:text/css;charset=utf-8," + encodeURIComponent(latest));
          sheets.loadAndRegisterSheet(next, sheets.USER_SHEET);
          if (sheet) sheets.unregisterSheet(sheet, sheets.USER_SHEET);
          sheet = next;
          css = latest;
        } catch (e) {
          Components.utils.reportError(e);
        }
      };


      // Reload as soon as the file changes. inotifywait sleeps until the kernel wakes it.
      let watching = false;
      const watch = async () => {
        if (watching) return;
        watching = true;
        const { Subprocess } = ChromeUtils.importESModule("resource://gre/modules/Subprocess.sys.mjs");
        const watcher = await Subprocess.call({
          // setpriv makes the kernel stop inotifywait when Zen closes or crashes
          command: "${pkgs.util-linux}/bin/setpriv",
          arguments: ["--pdeathsig", "TERM", "${pkgs.inotify-tools}/bin/inotifywait", "-mq", "-e", "close_write,moved_to", "--include", "/zen-colors\\.css$", path.replace(/\/[^/]*$/, "")],
        });
        while (await watcher.stdout.readString()) reload();
      };
      reload();
      observers.addObserver(win => {
        reload();
        win.addEventListener("activate", reload);
        watch().catch(e => Components.utils.reportError(e));
      }, "browser-delayed-startup-finished");
    } catch (e) {
      Components.utils.reportError(e);
    }

    // Pop-up windows, such as Google logins and Bitwarden, get their own name before
    // they appear, so Hyprland can make them float (see dots/hypr/hyprland/rules.lua)
    try {
      Cc["@mozilla.org/observer-service;1"].getService(Ci.nsIObserverService).addObserver(win => {
        win.addEventListener("DOMContentLoaded", () => {
          const doc = win.document;
          if (doc.documentURI !== "chrome://browser/content/browser.xhtml") return;
          if (win.toolbar.visible || doc.documentElement.hasAttribute("zen-little-window")) return;
          doc.querySelector("title")?.removeAttribute("data-l10n-id");
          doc.title = "Zen Popup";
        }, { once: true });
      }, "domwindowopened");
    } catch (e) {
      Components.utils.reportError(e);
    }
  '';

  zen = inputs.zen-browser.packages.${pkgs.stdenv.hostPlatform.system}.twilight.override {
    extraPrefsFiles = [ loadColours ];
  };
in
{
  home.packages = [
    (zen.overrideAttrs (old: {
      buildCommand = old.buildCommand + ''
        cd "$out"/lib/zen-bin-*
        # The startup script needs more than the preference functions it gets by default
        echo 'pref("general.config.sandbox_enabled", false);' >> defaults/pref/autoconfig.js
        # Zen looks for its settings next to the real binary. As links, these would
        # lead it to the unwrapped package, which doesn't have the script.
        # Its policies are over there too (they make Zen trust the system certificates).
        cp --remove-destination "$(dirname "$(readlink -f zen)")"/distribution/policies.json distribution/
        for exe in zen zen-bin; do
          cp --remove-destination "$(readlink -f "$exe")" "$exe"
        done
      '';
    }))
  ];
}
