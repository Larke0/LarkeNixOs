# "yt-transcript <url>" prints a YouTube video's transcript. Claude uses it to
# read videos (see dots/claude/CLAUDE.md)
{ pkgs, ... }:

{
  home.packages = [
    (pkgs.writeShellApplication {
      name = "yt-transcript";
      runtimeInputs = with pkgs; [ coreutils findutils gnugrep jq yt-dlp ];
      text = builtins.readFile ../scripts/yt-transcript.sh;
    })
  ];
}
