{ pkgs, ... }:
let
  themeDir = "/var/lib/sddm/themes";

  src = pkgs.fetchFromGitHub {
    owner = "ItsABigIgloo";
    repo = "caelestia-sddm";
    rev = "main";
    sha256 = "sha256-gtOB+NKD8Ixxbqwz/fYhLU68ldnDLiMtyR7Rz2cz9Go=";
  };

  caelestiaSddm = pkgs.stdenvNoCC.mkDerivation {
    pname = "caelestia-sddm";
    version = "unstable";
    inherit src;
    installPhase = ''
      runHook preInstall
      mkdir -p $out/share/sddm/themes
      cp -r themes/locklike $out/share/sddm/themes/caelestia
      sed -i 's/^os=.*/os=NixOS/' $out/share/sddm/themes/caelestia/theme.conf
      runHook postInstall
    '';
  };

  # The repo's sync script, with its hardcoded theme path redirected
  # to the writable copy. --replace-fail stops the build if the path changed upstream.
  syncScript = pkgs.runCommand "caelestia-sddm-sync" { } ''
    mkdir -p $out/bin
    cp ${src}/scripts/sync.sh $out/bin/caelestia-sddm-sync
    chmod +x $out/bin/caelestia-sddm-sync
    substituteInPlace $out/bin/caelestia-sddm-sync \
      --replace-fail 'THEME_DIR="/usr/share/sddm/themes/caelestia"' 'THEME_DIR="${themeDir}/caelestia"'
  '';
in
{
  environment.systemPackages = [ syncScript ];

  services.displayManager.sddm = {
    settings.Theme.ThemeDir = themeDir;
    theme = "caelestia";
    extraPackages = with pkgs.qt6; [
      qt5compat
      qtsvg
      qtmultimedia
    ];
  };

  # Copy the theme into the writable directory on each rebuild,
  # but only when the theme itself changed, so synced files survive.
  system.activationScripts.caelestiaSddmTheme.text = ''
    install -d -m 0755 ${themeDir}

    # Keep the other installed themes visible to SDDM
    for t in /run/current-system/sw/share/sddm/themes/*; do
      [ -e "$t" ] || continue
      ln -sfn "$t" ${themeDir}/$(basename "$t")
    done

    if [ "$(readlink /var/lib/sddm/caelestia-source 2>/dev/null)" != "${caelestiaSddm}" ]; then
      rm -rf ${themeDir}/caelestia
      cp -rL ${caelestiaSddm}/share/sddm/themes/caelestia ${themeDir}/caelestia
      chmod -R u+w ${themeDir}/caelestia
      ln -sfn ${caelestiaSddm} /var/lib/sddm/caelestia-source
    fi
  '';

  fonts.packages = with pkgs; [
    rubik
    roboto
    material-symbols
    nerd-fonts.caskaydia-cove
  ];
}
