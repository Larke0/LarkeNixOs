# Your account and shell
{ pkgs, ... }:

{
  users.users.larke = {
    isNormalUser = true;
    extraGroups = [ "wheel" "networkmanager" "i2c" "video" "input" "uinput"];
  };

  users.users.larke.autoSubUidGidRange = true;

  programs.fish.enable = true;

  users.users.larke.shell = pkgs.fish;

  environment.variables = {
    SUDO_EDITOR = "nvim";
    VISUAL = "nvim";
    EDITOR = "nvim";

  };
}
