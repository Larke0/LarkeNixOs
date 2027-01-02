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
    # Read-only, so "hyfetch -c" can't save: edit it in dots/ instead.
    # Uses the logo from dots/fastfetch
    "hyfetch.json".source = ../dots/hyfetch/hyfetch.json;
    # KDE apps read part of their palette from kdeglobals; without it they mix in light Breeze
    "kdeglobals".source = link "${config.home.homeDirectory}/.config/qtengine/caelestia.colors";
    # Only the config: Caelestia writes its theme to ~/.config/btop/themes
    "btop/btop.conf".source = ../dots/btop/btop.conf;

    # Hyprland Window Manager Architecture Modules
    "hypr/hyprland".source      = ../dots/hypr/hyprland;
    "hypr/hyprland.lua".source  = ../dots/hypr/hyprland.lua;
    # System bell, used by misc.bell_sound in dots/hypr/hyprland/general.lua.
    # KDE's Ocean "dialog-error" without the near silence at the start.
    "hypr/sounds/bell.oga".source = ../dots/hypr/sounds/bell.oga;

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

  # Instructions Claude Code reads in every chat. Linked to the repo itself, so edits
  # apply without a rebuild
  home.file.".claude/CLAUDE.md".source = link "/etc/nixos/dots/claude/CLAUDE.md";

  # Where Claude puts patches and preview images (see dots/claude/CLAUDE.md). Files
  # not used for 7 days are deleted, checked once a day
  systemd.user.tmpfiles.rules = [
    "d %C/claude-tmp 0700 - - 7d"
    # MangoHud's performance logs (Left Shift + F2), never deleted. Set in
    # modules/caelestia-theming.nix
    "d %h/Documents/MangoHud 0755 - - -"
  ];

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

  # Claude Code saves its own choices (theme, model) in settings.json, so it has to
  # stay writable. Only what's in dots/claude/settings.json is set again on each
  # rebuild, the rest is kept. Removing a setting there doesn't remove it here.
  home.activation.claudeSettings = lib.hm.dag.entryAfter [ "linkGeneration" ] ''
    claudeSettings="$HOME/.claude/settings.json"
    if [ ! -s "$claudeSettings" ]; then
      run install -Dm644 ${../dots/claude/settings.json} "$claudeSettings"
    elif claudeMerged=$(${pkgs.jq}/bin/jq -s '.[0] * .[1]' "$claudeSettings" ${../dots/claude/settings.json}); then
      if [ ! -v DRY_RUN ]; then
        printf '%s\n' "$claudeMerged" > "$claudeSettings.new"
        mv "$claudeSettings.new" "$claudeSettings"
      fi
    else
      warnEcho "$claudeSettings isn't valid JSON, left as it is"
    fi
  '';
}
