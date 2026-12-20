{ lib, hostsData, ... }:

let
  # The only machines that mount the share (modules/shared-folder-client.nix),
  # by their Tailscale addresses.
  clients = map (h: hostsData.hosts.${h}.tailscaleIp) [ "laptop" "natalie-laptop" ];
in
{
  # Real data directory for the "shared" Samba share below. setgid (leading
  # "2" in the mode) makes new files/dirs created directly on gaming inherit
  # the "shared" group; Samba's own "force group"/"create mask"/"directory
  # mask" settings do the same for files written over the network from
  # laptop/natalie-laptop.
  systemd.tmpfiles.rules = [
    "d /srv/shared 2770 root shared -"
  ];

  networking.firewall.interfaces.tailscale0.allowedTCPPorts = [ 445 ];

  services.samba = {
    enable = true;
    # Not on every interface: the share is guest-writable as bosko (see below),
    # so it must not be reachable from the LAN. The clients mount over the
    # tailnet (they resolve "gaming" to its Tailscale IP), so port 445 is
    # opened on tailscale0 only, and smbd additionally refuses every source
    # but the two clients. Tailscale addresses can't be spoofed from another
    # node, so the allow-list is a real gate. Deliberately not "bind interfaces
    # only": smbd could start before tailscale0 exists and never listen on it.
    openFirewall = false;
    settings = {
      global = {
        "hosts allow" = "127.0.0.1 ${lib.concatStringsSep " " clients}";
        "hosts deny" = "ALL";
        workgroup = "WORKGROUP";
        "server string" = "gaming";
        "netbios name" = "gaming";
        security = "user";
        "guest account" = "nobody";
        "map to guest" = "bad user";
      };
      shared = {
        path = "/srv/shared";
        browseable = "yes";
        "read only" = "no";
        "guest ok" = "yes";
        # Clients mount anonymously (sec=none), and that session only gets
        # group perms, not "other". Files moved into /srv/shared on gaming
        # keep their original group (setgid only applies to newly created
        # files), so a moved-in bosko:users 644 file was unreadable from
        # natalie-laptop. Running every SMB op as bosko (who owns anything
        # dropped in here) means group/mode no longer gate network access.
        # Uploads from clients land as bosko:shared instead of nobody:shared.
        "force user" = "bosko";
        "force group" = "shared";
        "create mask" = "0660";
        "directory mask" = "0770";
      };
    };
  };
}
