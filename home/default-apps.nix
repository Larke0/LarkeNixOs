# Which app opens what, launcher entries and personal folders
{ config, lib, ... }:

let
  videoTypes = [
    "video/mp4"
    "video/x-matroska" # .mkv
    "video/webm"
    "video/quicktime"  # .mov
    "video/x-msvideo"  # .avi
    "video/x-flv"
    "video/ogg"
  ];

  imageTypes = [
    "image/png"
    "image/jpeg"        # .jpg / .jpeg
    "image/gif"
    "image/webp"
    "image/svg+xml"
    "image/bmp"
    "image/tiff"
  ];

  docTypes = [
    "application/vnd.openxmlformats-officedocument.wordprocessingml.document" # .docx
    "application/msword" # .doc
    "application/vnd.oasis.opendocument.text" # .odt
    "application/rtf" # .rtf
  ];

  sheetTypes = [
    "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet" # .xlsx
    "application/vnd.ms-excel" # .xls
    "application/vnd.oasis.opendocument.spreadsheet" # .ods
    "text/csv" # .csv
  ];

  archiveTypes = [
    "application/zip"
    "application/x-7z-compressed" # .7z
    "application/vnd.rar" # .rar
    "application/x-rar"
    "application/x-rar-compressed"
    "application/x-tar" # .tar
    "application/x-compressed-tar" # .tar.gz
    "application/x-bzip-compressed-tar" # .tar.bz2
    "application/x-bzip2-compressed-tar"
    "application/x-xz-compressed-tar" # .tar.xz
    "application/x-zstd-compressed-tar" # .tar.zst
    "application/gzip" # .gz
    "application/x-bzip2" # .bz2
    "application/x-xz" # .xz
    "application/zstd" # .zst
  ];
in

{
  xdg.mimeApps = {
    enable = true;
    defaultApplications = 
    # 'genAttrs' takes an array of extensions and dynamically generates matching 
    # target properties mapping them all cleanly to specific viewer desktops.
    (lib.genAttrs videoTypes (_: "org.kde.haruna.desktop")) // # Maps all videoTypes to Haruna Media Player
    (lib.genAttrs imageTypes (_: "org.kde.gwenview.desktop")) // # Maps all imageTypes to Gwenview Image Viewer
    (lib.genAttrs docTypes (_: "onlyoffice-desktopeditors.desktop")) //   # Maps all the doc types to Onlyoffice
    (lib.genAttrs sheetTypes (_: "onlyoffice-desktopeditors.desktop")) // # Maps all the sheet types to Onlyoffice
    (lib.genAttrs archiveTypes (_: "dev.noctalia.luciole.desktop")) // # Maps all the archive types to Luciole
    {
      "inode/directory" = "dev.noctalia.luciole.desktop";
      "text/plain" = "nvim-kitty.desktop";
      "x-scheme-handler/http" = "zen-twilight.desktop";
      "x-scheme-handler/https" = "zen-twilight.desktop";
      "x-scheme-handler/about" = "zen-twilight.desktop";
      "x-scheme-handler/unknown" = "zen-twilight.desktop";
      "application/pdf" = "onlyoffice-desktopeditors.desktop";
    };
  };

  # Custom app menu listings wrapper definitions (.desktop generator)
  xdg.desktopEntries = {
    # Custom desktop entry launcher to force Neovim to load up natively inside a Kitty instance
    nvim-kitty = {
      name = "Neovim";
      exec = "kitty nvim %F";
      terminal = false;
      mimeType = [ "text/plain" ];
    };

    # Web app instance shorthand target grouping for YouTube Music running inside Helium
    ytmusic = {
      name = "Youtube Music";
      exec = "helium --app=https://music.youtube.com/";
      terminal = false;
      icon = "youtube-music";
    };
  };

  # Explicitly standardizes location setups for personal folders to guarantee apps 
  # don't create unorganized directories randomly inside the primary home directory.
  xdg.userDirs = {
    enable = true;
    setSessionVariables = false;
    createDirectories = true;
    desktop     = "${config.home.homeDirectory}/Desktop";
    documents   = "${config.home.homeDirectory}/Documents";
    download    = "${config.home.homeDirectory}/Downloads";
    music       = "${config.home.homeDirectory}/Music";
    pictures    = "${config.home.homeDirectory}/Pictures";
    videos      = "${config.home.homeDirectory}/Videos";
    templates   = "${config.home.homeDirectory}/Templates";
    publicShare = "${config.home.homeDirectory}/Public";
  };
}
