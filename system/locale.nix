# Time zone, language, keyboard and Japanese input
{ config, pkgs, ... }:

{
  time.timeZone = "America/Fortaleza";

  environment.etc."timezone".text = config.time.timeZone;

  i18n.defaultLocale = "en_US.UTF-8";

  console = {
    font = "Lat2-Terminus16";
    keyMap = "br-abnt2";
  };

  i18n.inputMethod = {
    enable = true;
    type = "fcitx5";
    fcitx5.addons = with pkgs; [
      fcitx5-mozc
      fcitx5-gtk
      qt6Packages.fcitx5-qt
      qt6Packages.fcitx5-configtool
    ];
  };
}
