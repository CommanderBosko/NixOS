{ ... }:

{
  # A live tree of systemd jobs on the boot console, and again at shutdown,
  # like nix-output-monitor for builds. nixpkgs ships both the package and
  # the module (services.bootvine). The module starts it in the initrd, which
  # is always the systemd initrd now that the scripted one is gone from
  # nixpkgs. Keys beyond the defaults go in services.bootvine.settings; the
  # build runs `bootvine check` on them.
  services.bootvine.enable = true;
}
