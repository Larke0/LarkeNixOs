{
	description = "LarkeOS config";

	inputs = {
		nixpkgs.url = "nixpkgs/nixos-26.11";
    nixpkgs-unstable.url = "nixpkgs/nixos-unstable";
    # Only for Luciole 1.3.0. Once nixpkgs-unstable has it too, remove this and use
    # unstable's in modules/caelestia-luciole.nix
    nixpkgs-luciole.url = "github:NixOS/nixpkgs/11059ad89cac3bcc4be50a035eeceb52e0545eec";
    nix-flatpak.url = "github:gmodena/nix-flatpak/?ref=v0.7.0";
    hydra-launcher.url = "path:/etc/nixos/modules/hydra-launcher";
    nixcord.url = "github:FlameFlag/nixcord";
    caelestia-shell = {
      url = "github:caelestia-dots/shell";
    };
    helium = {
      url = "github:AlvaroParker/helium-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
		home-manager = {
			url = "github:nix-community/home-manager/release-26.11";
			inputs.nixpkgs.follows = "nixpkgs";
		};

    zen-browser = {
        url = "github:0xc000022070/zen-browser-flake";
        inputs.nixpkgs.follows = "nixpkgs";
    };

    spicetify-nix = {
      url = "github:Gerg-L/spicetify-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    # Steam notification plugin, and the Home Manager module that installs it
    nixos-millennium = {
      url = "github:re1n0/nixos-millennium/release";
      inputs.nixpkgs.follows = "nixpkgs-unstable";
    };
    chaotic = {
      url = "github:chaotic-cx/nyx/nyxpkgs-unstable";
    };
	};

  outputs = inputs@{ self, nixpkgs, home-manager, nix-flatpak, ... }:
  let
    system = "x86_64-linux";
    pkgs-unstable = import inputs.nixpkgs-unstable {
      inherit system;
      config.allowUnfree = true;
    };
    mkHost = hostname: nixpkgs.lib.nixosSystem {
      inherit system;
      specialArgs = { inherit inputs pkgs-unstable; };
      modules = [
        ./${hostname}/hardware-configuration.nix
        ./packages.nix
        ./system
        ./${hostname}/configuration.nix
        ./modules/quartus.nix
        ./modules/sddm-caelestia.nix
        inputs.hydra-launcher.nixosModules.hydra-launcher
        inputs.chaotic.nixosModules.default
        home-manager.nixosModules.home-manager
        {
          home-manager = {
            useGlobalPkgs = true;
            useUserPackages = true;
            users.larke.imports = [ ./home ./${hostname}/home.nix ];
            backupFileExtension = "backup";
            extraSpecialArgs = { inherit inputs; };
            sharedModules = [
              inputs.nix-flatpak.homeManagerModules.nix-flatpak
            ];
          };
        }
      ];
    };
  in {
    nixosConfigurations = {
      kohaku = mkHost "kohaku";
      suika  = mkHost "suika";
    };
  };
}
