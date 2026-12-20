{ config, lib, ... }:

{
  # SSH server hardening shared by every host (commonModules):
  # key-only login, no root, and reachable over Tailscale only. The default
  # services.openssh.openFirewall = true would open port 22 on every
  # interface, i.e. to whatever Wi-Fi a laptop happens to be on, so it is
  # turned off here and tailscale0 gets the port instead (below). mkDefault so
  # a host can opt back in: the Pis do (modules/pi-sd-image.nix), because they
  # are headless and a Tailscale outage would otherwise need a card swap.
  # Per-host extras stay in host files — e.g. desktop-networking.nix pins
  # AllowUsers.
  services.openssh = {
    enable = true;
    openFirewall = lib.mkDefault false;
    settings = {
      PasswordAuthentication = false;
      PermitRootLogin = "no";
      PrintMotd = false;
    };
  };

  networking.firewall.interfaces.tailscale0.allowedTCPPorts = config.services.openssh.ports;
}
