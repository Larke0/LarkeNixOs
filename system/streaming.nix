# Game streaming: Moonlight (client) on both machines, Sunshine (host) on kohaku.
# Connect from suika with Moonlight to "kohaku" (or 100.98.240.121) over Tailscale.
# First time: open https://localhost:47990 on kohaku to set a login and pair.
{ config, lib, pkgs, ... }:

let
  isHost = config.networking.hostName == "kohaku";
in
{
  environment.systemPackages = [ pkgs.moonlight-qt ];

  services.sunshine = lib.mkIf isHost {
    enable = true;
    autoStart = true;   # starts with the graphical session
    capSysAdmin = true; # needed to capture the screen on Wayland (KMS)
    openFirewall = false;
  };

  # Like SSH: only reachable through Tailscale, not from the local network.
  # Base port 47989; these are the offsets Sunshine uses.
  networking.firewall.interfaces.tailscale0 = lib.mkIf isHost {
    allowedTCPPorts = [ 47984 47989 47990 48010 ];
    allowedUDPPorts = [ 47998 47999 48000 48002 48010 ];
  };
}
