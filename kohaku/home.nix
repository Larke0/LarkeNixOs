# Desktop-only Home Manager settings. Shared ones are in ../home.
{ ... }:

{
  caelestiaHost.statusIcons = [ { id = "battery"; enabled = false; } ];

  # Keep longer replays, on the hard drive
  gameRecorder = {
    replaySeconds = 600;
    replayStorage = "disk";
    replayDir = "/mnt/hdd/Replays";
    replayDiskIsSsd = false; # Or the overlay warns about wearing it out
  };
}
