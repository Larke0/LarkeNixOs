# Network, SSH and Tailscale
{ ... }:

{
  networking.networkmanager.enable = true;

  programs.kdeconnect.enable = true;

  # SSH only through Tailscale, not from the local network
  services.openssh = {
    enable = true;
    openFirewall = false;
    settings.PermitRootLogin = "no";
  };

  networking.firewall.interfaces.tailscale0.allowedTCPPorts = [ 22 ];

  services.tailscale.enable = true;
}
