# Links the files in dots/ into ~/.config
{ config, lib, pkgs, ... }:

let
  # Links to a path on disk instead of copying it into the Nix store
  link = config.lib.file.mkOutOfStoreSymlink;
in

{
  # Home Manager directly maps these definitions to path targets in ~/.config. 
  # Old/dead entries are tracked, safely deleted, and handled automatically.
  xdg.configFile = {
    # Full Desktop/Terminal Environments Managed Directly
    # Linked file by file, so Neovim can write its lockfiles next to them
    "nvim" = {
      source = lib.cleanSourceWith {
        src = ../dots/nvim;
        filter = path: _: !(builtins.elem (baseNameOf path) [ "lazy-lock.json" "lazyvim.json" ]);
      };
      recursive = true;
    };
    "kitty".source      = ../dots/kitty;
    "fastfetch".source  = ../dots/fastfetch;
    # KDE apps read part of their palette from kdeglobals; without it they mix in light Breeze
    "kdeglobals".source = link "${config.home.homeDirectory}/.config/qtengine/caelestia.colors";
    # Only the config: Caelestia writes its theme to ~/.config/btop/themes
    "btop/btop.conf".source = ../dots/btop/btop.conf;

    # Hyprland Window Manager Architecture Modules
    "hypr/hyprland".source      = ../dots/hypr/hyprland;
    "hypr/hyprland.lua".source  = ../dots/hypr/hyprland.lua;
    # System bell, used by misc.bell_sound in dots/hypr/hyprland/general.lua.
    # Cuts the near silence at the start of the file, which made it sound late.
    "hypr/sounds/bell.oga".source = pkgs.runCommand "bell.oga" { nativeBuildInputs = [ pkgs.ffmpeg-headless ]; } ''
      ffmpeg -v error -ss 0.07 \
        -i ${pkgs.kdePackages.ocean-sound-theme}/share/sounds/ocean/stereo/dialog-error.oga \
        -af afade=t=in:d=0.004 -c:a libvorbis -q:a 6 -f ogg $out
    '';

    # Hyprland Root Core Configuration Files (Swapped to Lua)
    "hypr/xdph.conf".source     = ../dots/hypr/xdph.conf;
    "hypr/custom/hyprland.lua.example".source = ../dots/hypr/custom/hyprland.lua.example;

    # Desktop Toolkits Style Standard Overrides (GTK Theme Settings)
    "gtk-3.0/settings.ini".source = ../dots/gtk-3.0/settings.ini;
    "gtk-4.0/settings.ini".source = ../dots/gtk-4.0/settings.ini;
    
    # Starship Shell Prompt Configuration
    "starship.toml".source = ../dots/starship.toml;

    # Game overlay, hidden until you press Insert. Written by caelestia-theming.nix
    # from dots/MangoHud/MangoHud.conf
    "MangoHud/MangoHud.conf".source = link "${config.xdg.stateHome}/caelestia/mangohud.conf";
  };

  # Runs after the configuration state has been calculated and written (`writeBoundary`).
  # This hook handles items that *must* execute directly on the actual file system, 
  # such as cloning networks or preparing placeholder tracking logs.
  # These used to be symlinks to ~/Larke-shell. Home Manager would write through a
  # leftover link instead of replacing it, so drop it first.
  home.activation.dropOldDotLinks = lib.hm.dag.entryBefore [ "checkLinkTargets" ] ''
    for dir in nvim btop; do
      if [ -L "$HOME/.config/$dir" ]; then
        run rm "$HOME/.config/$dir"
      fi
    done
  '';

  # Files that have to stay writable, so they are created once instead of linked
  home.activation.writableDots = lib.hm.dag.entryAfter [ "linkGeneration" ] ''
    for file in lazy-lock.json lazyvim.json; do
      if [ ! -e "$HOME/.config/nvim/$file" ]; then
        run install -Dm644 ${../dots/nvim}/"$file" "$HOME/.config/nvim/$file"
      fi
    done
    run mkdir -p "$HOME/.config/btop/themes" "$HOME/.config/hypr/custom"
    run touch "$HOME/.config/hypr/custom/hyprland.lua"
  '';
}
