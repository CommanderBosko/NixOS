{ pkgs, ... }:

{
  # Enable unfree packages
  nixpkgs.config.allowUnfree = true;

  # Custom packages not (yet) in nixpkgs live under pkgs/ (see pkgs/default.nix)
  # and are exposed via this overlay so any module can reach them as plain
  # pkgs.<name>, same as an upstream package.
  nixpkgs.overlays = [ (import ../pkgs) ];

  # `nh os boot --target-host` runs `dix` on the target to print the closure
  # diff of a remote deploy (needs dix >= 3.0); without it every deploy prints
  # "command not found: dix" and skips the diff. On every host so any host can
  # be a deploy target.
  environment.systemPackages = [ pkgs.dix ];

  # Nix settings
  nix.settings = {
    experimental-features = [
      "flakes"
      "nix-command"
    ];

    auto-optimise-store = true;
    download-buffer-size = 1024 * 1024 * 1024; # 1 GB
  };

  # Build logs in /nix/var/log/nix/drvs are only ever read back with `nix log`
  # after a failed or surprising build, so a month is plenty; older ones are
  # deleted daily by systemd-tmpfiles-clean (by mtime, so reading a log does not
  # keep it). Default (null) keeps them forever, which on gaming had grown to
  # ~44k tiny files, most of them over 30 days old.
  nix.buildLogRetention = "30d";
}
