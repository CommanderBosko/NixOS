{ config, pkgs, ... }:

# Pinchflat — self-hosted YouTube archiver (yt-dlp-backed), feeding the
# existing Jellyfin library on this host.
#
# Storage: writes into /mnt/media/YouTube on the shared media SSD (see
#          jellyfin-server.nix), sharing the same "media" group so Jellyfin's
#          scanner can read what Pinchflat downloads.
# Access:  LAN (enp4s0) only — no Tailscale or other interface is opened.
# Package: pinchflat-ngx (TheBadFella/Pinchflat-NGX), a maintained fork that
#          keeps upstream's SQLite DB and env vars. Replaces nixpkgs' `pinchflat`,
#          which upstream abandoned and nixpkgs marked insecure (2026-10-16).
#          The fork migrates the DB schema on first start and has no downgrade,
#          so back up /var/lib/pinchflat/db before switching to it.
# Setup:   channels/media profiles/output templates aren't declarative in the
#          nixpkgs module — configure those once through the web UI at
#          http://gaming:8945 after the first rebuild (use the built-in
#          "Media Center" profile preset, enable "Download NFO data" and
#          "Download Series Images", and add channels rather than playlists).
{
  services.pinchflat = {
    enable = true;
    package = pkgs.pinchflat-ngx;
    mediaDir = "/mnt/media/YouTube";
    group = "media"; # joins Jellyfin's shared group instead of a standalone "pinchflat" group
    port = 8945;
    openFirewall = false; # scoped explicitly below
    secretsFile = config.sops.secrets."pinchflat-env".path;
  };

  sops.secrets."pinchflat-env".sopsFile = ../../secrets/hosts/gaming.yaml;

  systemd.tmpfiles.rules = [
    # Matches the setgid/shared-group layout jellyfin-server.nix uses for
    # /mnt/media/{Movies,Shows,downloads}.
    "d /mnt/media/YouTube 2775 bosko media -"
    # Pinchflat never prunes its tmp dir: yt-dlp metadata dumps (up to ~12 MB
    # of JSON each) and thumbnails piled up to 3.3 GB by 2026-12-02. `e` leaves
    # mode/owner alone ("-") and ages out anything untouched for 14 days.
    "e /var/lib/pinchflat/tmp - - - 14d -"
  ];

  networking.firewall.interfaces = {
    enp4s0.allowedTCPPorts = [ 8945 ];
  };
}
