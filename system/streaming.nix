# Game streaming: Moonlight (client) on both machines, Sunshine (host) on kohaku.
# Connect from suika with Moonlight to "kohaku" (or 100.98.240.121) over Tailscale.
# First time: open https://localhost:47990 on kohaku to set a login and pair.
# To turn kohaku on from afar, run "wake-kohaku" (kaseki sends the Wake-on-LAN packet).
{ config, lib, pkgs, ... }:

let
  isHost = config.networking.hostName == "kohaku";

  # kaseki is always on and on the same network as kohaku, so it sends the
  # packet: a computer that is off can't be reached through Tailscale.
  wake-kohaku = pkgs.writeShellScriptBin "wake-kohaku" ''
    set -u
    mac=a8a1597ca75f # kohaku's ethernet, enp5s0
    echo "Asking kaseki to wake kohaku..."
    ${pkgs.openssh}/bin/ssh larke@kaseki "python3 -c \"
    import socket, time
    packet = bytes.fromhex('ff' * 6 + '$mac' * 16)
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.setsockopt(socket.SOL_SOCKET, socket.SO_BROADCAST, 1)
    for _ in range(3):
        s.sendto(packet, ('255.255.255.255', 9))
        time.sleep(0.5)
    \"" || { echo "Couldn't reach kaseki"; exit 1; }

    echo "Packet sent, waiting for kohaku to come up (up to 3 minutes)..."
    for _ in $(seq 90); do
      if ${pkgs.coreutils}/bin/timeout 2 ${pkgs.bash}/bin/bash -c '</dev/tcp/kohaku/22' 2>/dev/null; then
        echo "kohaku is up."
        exit 0
      fi
      sleep 2
    done
    echo "kohaku didn't come up. Is Wake-on-LAN on in its BIOS, and is the ethernet cable in?"
    exit 1
  '';
in
{
  environment.systemPackages = [ pkgs.moonlight-qt ] ++ lib.optional (!isHost) wake-kohaku;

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

  # Wake-on-LAN for wired connections (64 = wake on magic packet). Set through
  # NetworkManager: a networking.interfaces wakeOnLan .link file would replace
  # systemd's default one for the card, and with it the enp5s0 name.
  # Also needs Wake-on-LAN turned on in the BIOS.
  networking.networkmanager.connectionConfig = lib.mkIf isHost {
    "ethernet.wake-on-lan" = 64;
  };
}
