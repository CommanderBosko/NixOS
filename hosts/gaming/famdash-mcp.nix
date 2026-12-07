{ config, hostsData, inputs, lib, pkgs, ... }:

# The FamDash MCP server for Hermes (mcp/ in the private FamDash repo; design in
# that repo's docs/mcp-server-brief.md). Gaming only, like Hermes: the server runs
# as a stdio child of Hermes, on the host as bosko, outside the podman sandbox
# (hermes-sandbox.nix), and talks to the FamDash API on the famdash Pi.
#
# Registered twice from one package, as `famdash` and `famdash-dev`, each with its
# own FAMDASH_BASE_URL and FAMDASH_AUDIT_LOG.
#
# `famdash` (live) talks to the FamDash API on the famdash Pi at its Tailscale
# address (the LAN address drifts with DHCP; the tailnet is the only boundary,
# FamDash has no login of its own). It sat on a dead loopback address until the
# end-to-end check on dev data (D2) had passed, so that check could not reach the
# Pi even by mistake.
#
# `famdash-dev` was the throwaway dev server of mcp/test (loopback, fixed dev
# port 3199 from mcp/HANDOFF.md) that D2 ran against. It is retired with
# enabled = false rather than by deleting the block: Hermes deep-merges
# config.yaml, so a removed entry would survive on this host, still enabled,
# and Hermes would keep launching a server against a dead port. The registration
# stays so a later dev run needs one line (enabled = true) and a rebuild. Its
# audit log, the record of the D2 run, stays in the state directory.
#
# The audit logs sit in their own directory under ~/.local/state, outside every
# sandbox mount and every directory Hermes can write, so what Hermes did through
# the MCP cannot be edited by Hermes. The assertion below holds that line when a
# mount or write root is added later.
#
# This is the first use of the `famdash` input outside the famdash host: gaming
# now fetches the private repo at eval time (CI loads the deploy key in both
# jobs). A running Hermes keeps its MCP tool list from startup, so restart it
# (gateway included) after a rebuild.
let
  home = config.users.users.bosko.home;
  stateDir = "${home}/.local/state/famdash-mcp";

  # mcp/ copied into the store on its own, so the package's derivation changes
  # only when mcp/ does, not on every FamDash commit that bumps the input.
  src = builtins.path {
    name = "famdash-mcp-src";
    path = "${inputs.famdash}/mcp";
  };
  famdashMcp = pkgs.callPackage ./famdash-mcp-package.nix { inherit src; };

  registrations = {
    famdash = {
      # Port 3000 is hardcoded in the FamDash server.js and open on the Pi's
      # tailscale0 (hosts/famdash/configuration.nix).
      baseUrl = "http://${hostsData.hosts.famdash.tailscaleIp}:3000";
      auditLog = "${stateDir}/live-audit.jsonl";
      enabled = true;
    };
    famdash-dev = {
      baseUrl = "http://127.0.0.1:3199";
      auditLog = "${stateDir}/dev-audit.jsonl";
      enabled = false;
    };
  };

  hermes = config.home-manager.users.bosko.services.hermes-agent;
  # Everything Hermes can write: the sandbox's host-side mount sources and the
  # roots its write_file/patch tools accept (modules/hermes-agent.nix).
  hermesWritable =
    map (v: builtins.head (lib.splitString ":" v)) hermes.settings.terminal.docker_volumes
    ++ map (lib.replaceStrings [ "~" ] [ home ]) (
      lib.splitString ":" hermes.environment.HERMES_WRITE_SAFE_ROOT
    );
  overlaps = a: b: a == b || lib.hasPrefix "${a}/" b || lib.hasPrefix "${b}/" a;
in
{
  assertions = [
    {
      assertion = lib.all (w: !(overlaps stateDir w)) hermesWritable;
      message = "famdash-mcp: the audit-log directory ${stateDir} overlaps a sandbox mount or a Hermes write root (${lib.concatStringsSep ", " hermesWritable}); Hermes could then edit its own audit trail.";
    }
  ];

  systemd.tmpfiles.rules = [ "d ${stateDir} 0700 bosko users -" ];

  home-manager.users.bosko.services.hermes-agent = {
    mcpServers = lib.mapAttrs (_: r: {
      inherit (r) enabled;
      command = lib.getExe famdashMcp;
      env = {
        FAMDASH_BASE_URL = r.baseUrl;
        FAMDASH_AUDIT_LOG = r.auditLog;
      };
    }) registrations;
    # trust is not an mcpServers option; it merges into the same entries. "full"
    # (Hermes's default) runs the tools without an approval prompt; the other
    # valid value is "untrusted" (a prompt per call). The brief and handoff say
    # "trusted", which is not a value Hermes knows: it logs a warning and treats
    # an unrecognized value as "untrusted" (tools/mcp/registration.py).
    settings.mcp_servers = lib.mapAttrs (_: _: { trust = "full"; }) registrations;
  };
}
