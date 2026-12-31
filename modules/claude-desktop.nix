# Claude Desktop (Anthropic's Linux beta) from the pinned `claude-desktop`
# flake input, without the local Cowork VM.
{ inputs, system, ... }:

let
  # No VM: it went unused, and its trimmed QEMU compiles here. To bring it back,
  # drop this override and set `programs.claude-desktop.cowork.enable` (no
  # `cowork.users`: modules/users.nix already puts both users in the kvm group).
  claude-desktop = inputs.claude-desktop.packages.${system}.claude-desktop.override {
    withCowork = false;
  };
in
{
  imports = [ inputs.claude-desktop.nixosModules.default ];

  programs.claude-desktop = {
    enable = true;
    # Chromium picks its secret store from XDG_CURRENT_DESKTOP and does not
    # know niri, so without the flag the app saves no SSH passwords or env vars
    # and leaves extension secrets unencrypted. Wrapped here so the launcher and
    # claude:// links get it too.
    package = claude-desktop.overrideAttrs (old: {
      postFixup = old.postFixup + ''
        wrapProgram $out/bin/claude-desktop --add-flags --password-store=gnome-libsecret
      '';
    });
  };
}
