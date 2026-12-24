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

  syncScript = pkgs.writeShellScriptBin "caelestia-sddm-sync" ''
    set -euo pipefail
    # Replace with your actual colour generation / copy logic.
    # When called with --posthook, skip colour regeneration to avoid loops.
    if [ "''${1:-}" = "--posthook" ]; then
      exit 0
    fi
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

  # Boot: generate colours and copy assets before SDDM starts.
  systemd.services.caelestia-sddm-sync = {
    description = "Sync Caelestia colours into the SDDM theme (boot)";
    wantedBy = [ "multi-user.target" ];
    before = [ "display-manager.service" ];
    path = [
      "/run/wrappers/bin"
      "/etc/profiles/per-user/larke/bin"
      "/run/current-system/sw/bin"
    ];
    environment = {
      SUDO_USER = "larke";
    };
    serviceConfig = {
      Type = "oneshot";
      ExecStart = "${syncScript}/bin/caelestia-sddm-sync";
    };
  };

  # Runtime: when Caelestia writes its SDDM file, copy it over.
  systemd.services.caelestia-sddm-watch = {
    description = "Copy Caelestia SDDM colours when they change";
    path = [
      "/run/wrappers/bin"
      "/etc/profiles/per-user/larke/bin"
      "/run/current-system/sw/bin"
    ];
    environment = {
      SUDO_USER = "larke";
    };
    serviceConfig = {
      Type = "oneshot";
      ExecStart = "${syncScript}/bin/caelestia-sddm-sync --posthook";
    };
  };

  systemd.paths.caelestia-sddm-watch = {
    wantedBy = [ "multi-user.target" ];
    pathConfig.PathChanged = "/home/larke/.local/state/caelestia/theme";
  };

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
