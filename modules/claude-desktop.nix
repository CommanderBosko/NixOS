# Claude Desktop (Anthropic's Linux beta) from the pinned `claude-desktop`
# flake input, including the local Cowork VM.
{ inputs, system, ... }:

{
  imports = [ inputs.claude-desktop.nixosModules.default ];

  programs.claude-desktop = {
    enable = true;
    # Chromium picks its secret store from XDG_CURRENT_DESKTOP and does not
    # know niri, so without the flag the app saves no SSH passwords or env vars
    # and leaves extension secrets unencrypted. Wrapped here so the launcher and
    # claude:// links get it too.
    package = inputs.claude-desktop.packages.${system}.claude-desktop.overrideAttrs (old: {
      postFixup = old.postFixup + ''
        wrapProgram $out/bin/claude-desktop --add-flags --password-store=gnome-libsecret
      '';
    });
    # Loads kvm/vhost_vsock and links OVMF and virtiofsd at the FHS paths the
    # app hardcodes. No `cowork.users`: modules/users.nix already puts both
    # users in the kvm group.
    cowork.enable = true;
  };
}
