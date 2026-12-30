# Claude Desktop (Anthropic's Linux beta) from the pinned `claude-desktop`
# flake input, including the local Cowork VM.
{ inputs, ... }:

{
  imports = [ inputs.claude-desktop.nixosModules.default ];

  programs.claude-desktop = {
    enable = true;
    # Loads kvm/vhost_vsock and links OVMF and virtiofsd at the FHS paths the
    # app hardcodes. No `cowork.users`: modules/users.nix already puts both
    # users in the kvm group.
    cowork.enable = true;
  };
}
