{
  description = "Hydra Launcher";

  inputs.nixpkgs.url = "nixpkgs/nixos-25.11";

  # To upgrade, change the version in this URL and in `version` below
  inputs.hydra-appimage = {
    url = "file+https://github.com/hydralauncher/hydra/releases/download/v4.4.3/hydralauncher-4.4.3.AppImage";
    flake = false;
  };

  inputs.hydra-icon = {
    url = "file+https://raw.githubusercontent.com/hydralauncher/hydra/main/resources/icon.png";
    flake = false;
  };

  outputs = { self, nixpkgs, hydra-appimage, hydra-icon }: {
    nixosModules.hydra-launcher = { pkgs, lib, config, ... }: {
      options.programs.hydra-launcher.enable = lib.mkEnableOption "Hydra Launcher";

      config = lib.mkIf config.programs.hydra-launcher.enable {
        environment.systemPackages = [
          (pkgs.appimageTools.wrapType2 {
            pname = "hydra-launcher";
            version = "4.4.3";
            src = hydra-appimage.outPath;
            extraInstallCommands = ''
              mkdir -p $out/share/applications
              mkdir -p $out/share/icons/hicolor/256x256/apps
              cp ${hydra-icon.outPath} $out/share/icons/hicolor/256x256/apps/hydra-launcher.png
              cat > $out/share/applications/hydra-launcher.desktop <<EOF
              [Desktop Entry]
              Name=Hydra Launcher
              Exec=hydra-launcher
              Icon=hydra-launcher
              Type=Application
              Categories=Game;
              EOF
            '';
          })
        ];
      };
    };
  };
}
