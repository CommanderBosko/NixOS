{ hostsData, pkgs, ... }:

# Hermes on gaming, the only host that runs it (the other desktops reach it through
# herdr): the sandbox and mail broker around its tools, and the FamDash MCP server.
# Hermes owns its skills; the repo deploys none, so nothing here rewrites them.
let
  # The one way Hermes calls the Jellyfin, Immich, Pinchflat and Pi-hole APIs.
  # Credentials come from Hermes's env (secrets/hermes.yaml: JELLYFIN_API_KEY,
  # IMMICH_API_KEY, PIHOLE_PASSWORD); the base URLs are fixed in the script so a
  # key can't be sent to a host the model picked. Pi-hole is on the tailnet; its
  # address comes from hosts.json like every other consumer of it.
  homelabApi = pkgs.writeShellApplication {
    name = "hermes-homelab-api";
    runtimeInputs = [ pkgs.curl pkgs.jq pkgs.coreutils ];
    text = ''
      PIHOLE_URL=http://${hostsData.hosts.pi-hole.tailscaleIp}
    '' + builtins.readFile ./hermes-homelab-api.sh;
  };
in
{
  # Hermes's tools run in a podman container (hermes-sandbox.nix); the wrapper is
  # baked into its image, and stays on the host PATH for use by hand.
  imports = [
    ./hermes-sandbox.nix
    ./hermes-sandbox-visibility.nix
    ./hermes-mail.nix
    ./famdash-mcp.nix
  ];
  hermesSandbox.packages = [ homelabApi ];

  environment.systemPackages = [ homelabApi ];
}
