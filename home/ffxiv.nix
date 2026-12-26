# "ffxiv-reshade": installs ReShade in Final Fantasy XIV again. Presets are up to you
{ pkgs, ... }:

{
  home.packages = [
    (pkgs.writeShellApplication {
      name = "ffxiv-reshade";
      runtimeInputs = with pkgs; [ coreutils curl diffutils gnugrep gnutar gzip p7zip procps ];
      text = builtins.readFile ../scripts/ffxiv-reshade.sh;
    })
  ];
}
