# Spotify theme that follows Caelestia's colours, including while Spotify is open.
#
# Spicetify is built into the read-only Nix store, so its colors.css is replaced
# with a link to a file that Caelestia's post hook rewrites (see
# caelestia-theming.nix). A small extension reloads it when Spotify gets focus.
{ config, pkgs, lib, ... }:

let
  colours = "${config.xdg.stateHome}/caelestia/spotify-colors.css";

  userCss = pkgs.fetchurl {
    url = "https://raw.githubusercontent.com/caelestia-dots/caelestia/0cbe0a172f9a33782a9e37ea66a702688a51441b/spicetify/Themes/caelestia/user.css";
    hash = "sha256-qfIz6aPQf+W+kMhnWVe67q7JkQPM/kTNw1eLH2XdxJo=";
  };

  # Only used at build time, where Spicetify needs a colour scheme to exist
  themeSrc = pkgs.runCommandLocal "caelestia-spicetify-theme" { } ''
    mkdir $out
    cp ${userCss} $out/user.css
    printf '[caelestia]\ntext = ffffff\n' > $out/color.ini
  '';

  reloadColours = pkgs.writeTextDir "caelestia-colours.js" ''
    (() => {
      let current;
      const reload = async () => {
        try {
          const css = await (await fetch("/colors.css?t=" + Date.now(), { cache: "no-store" })).text();
          if (css === current || !css.includes("--spice-main:")) return;
          current = css;
          let style = document.getElementById("caelestia-colours");
          if (!style) {
            style = document.createElement("style");
            style.id = "caelestia-colours";
            document.head.append(style);
          }
          // Doubled so it wins over the copy Spotify loaded at startup
          style.textContent = css.replace(":root", ":root:root");
        } catch (e) {
          console.error("caelestia-colours:", e);
        }
      };
      window.addEventListener("focus", reload);
      document.addEventListener("visibilitychange", () => document.hidden || reload());
      reload();
    })();
  '';
in
{
  programs.spicetify = {
    theme = {
      name = "caelestia";
      src = themeSrc;
      injectThemeJs = false;
    };
    colorScheme = "caelestia";
    enabledExtensions = [ { src = reloadColours; name = "caelestia-colours.js"; } ];

    spotifyPackage = pkgs.spotify.overrideAttrs (old: {
      postFixup = (old.postFixup or "") + ''
        css=$out/share/spotify/Apps/xpui/colors.css
        [ -f "$css" ] || { echo "colors.css has moved, update caelestia-spicetify.nix" >&2; exit 1; }
        ln -sf ${lib.escapeShellArg colours} "$css"
      '';
    });
  };
}
