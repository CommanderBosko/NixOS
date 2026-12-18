{ config, lib, pkgs, self, ... }:

# What Hermes's sandbox (hermes-sandbox.nix) can READ of the host, three read-only
# mounts and nothing it can write:
#
#   /etc/hermes/config.yaml  a copy of ~/.hermes/config.yaml with credential-looking
#                            values blanked (hermes-config-export.py). The real file
#                            sits beside .env and auth.json, so the directory is not
#                            mounted: only this copy is, refreshed when the file changes.
#   /repo-ro                 this flake's source as built into the running generation
#                            (a store path: tracked files only, no .git, no untracked
#                            files, and not necessarily the newest main).
#   /projects-ro             a filtered mirror of ~/projects, refreshed every 10 minutes.
#                            No .git, no node_modules, no .env* (the *.example kind
#                            stays), no keys, credentials*, secrets*, databases, and
#                            nothing over 2 MB. A name-based filter: a secret in a file
#                            with an innocent name still gets through, and a copy is not a
#                            live view.
#
# Why a copy and not a bind mount of ~/projects: whatever the sandbox reads goes to the
# model provider and into ~/.hermes/sessions, and Hermes reads untrusted mail and web
# pages on a host network, so a credential it can read is one prompt injection from
# leaving. The old rule stands: Hermes never modifies the repo, and its self-improvement
# must not depend on it. These mounts are for checking a proposal's claims before it is
# filed (hermes-sandbox-AGENTS.md says so).
#
# The mount sources are directories, not files: both copies are replaced by rename, and
# a single-file bind mount would keep pointing at the old inode. A running Hermes keeps
# its container: start a new session after a rebuild to see changed mounts.
let
  home = config.users.users.bosko.home;
  state = "${home}/.local/state";
  configDir = "${state}/hermes-config-ro";
  projectsDir = "${state}/hermes-projects-ro";

  exporter = pkgs.writers.writePython3Bin "hermes-config-export" {
    flakeIgnore = [ "E501" ];
  } (builtins.readFile ./hermes-config-export.py);

  # rsync takes the first matching rule, so the *.example files are let back in before
  # the .env* rule drops the rest.
  keep = [
    ".env.example"
    ".env.sample"
    ".env.template"
  ];
  skip = [
    ".git/"
    "node_modules/"
    ".venv/"
    "venv/"
    "__pycache__/"
    "target/"
    ".env"
    ".env.*"
    "*.pem"
    "*.key"
    "*.p12"
    "*.pfx"
    "*.kdbx"
    "id_rsa*"
    "id_ed25519*"
    "id_ecdsa*"
    "credentials*"
    "secrets*"
    "auth.json"
    ".netrc"
    "*.db"
    "*.sqlite"
    "*.sqlite3"
  ];
  mirror = pkgs.writeShellScript "hermes-projects-mirror" ''
    # --safe-links: a symlink pointing out of the tree is dropped, not followed.
    # --delete-excluded: a pattern added later also purges what an older run copied.
    exec ${pkgs.rsync}/bin/rsync -rlt --safe-links --delete --delete-excluded \
      --max-size=2m --chmod=D755,F644 \
      ${lib.escapeShellArgs (map (p: "--include=${p}") keep ++ map (p: "--exclude=${p}") skip)} \
      ${home}/projects/ ${projectsDir}/
  '';
in
{
  hermesSandbox.volumes = [
    "${configDir}:/etc/hermes:ro"
    "${self}:/repo-ro:ro"
    "${projectsDir}:/projects-ro:ro"
  ];

  # The mount sources have to exist before a container starts. Both sit under
  # ~/.local/state, apart from famdash-mcp's audit-log directory (its assertion checks
  # that no mount source overlaps it).
  systemd.tmpfiles.rules = [
    "d ${configDir} 0755 bosko users -"
    "d ${projectsDir} 0755 bosko users -"
  ];

  home-manager.users.bosko.systemd.user = {
    services.hermes-config-export = {
      Unit.Description = "Copy Hermes's config.yaml for the sandbox, credentials blanked";
      Service = {
        Type = "oneshot";
        ExecStart = "${exporter}/bin/hermes-config-export ${home}/.hermes/config.yaml ${configDir}/config.yaml";
        NoNewPrivileges = true;
        PrivateTmp = true;
      };
      Install.WantedBy = [ "default.target" ];
    };
    # Hermes rewrites config.yaml at activation and when settings change; the
    # activation merge lands after the login-time run above.
    paths.hermes-config-export = {
      Unit.Description = "Refresh the sandbox's copy of Hermes's config.yaml";
      Path = {
        PathChanged = "${home}/.hermes/config.yaml";
        PathModified = "${home}/.hermes/config.yaml";
      };
      Install.WantedBy = [ "default.target" ];
    };

    services.hermes-projects-mirror = {
      Unit.Description = "Mirror ~/projects for Hermes's sandbox, secrets filtered out";
      Service = {
        Type = "oneshot";
        ExecStart = "${mirror}";
        Nice = 19;
        IOSchedulingClass = "idle";
        NoNewPrivileges = true;
        PrivateTmp = true;
      };
    };
    timers.hermes-projects-mirror = {
      Unit.Description = "Refresh the sandbox's mirror of ~/projects";
      Timer = {
        OnBootSec = "2min";
        OnUnitActiveSec = "10min";
      };
      Install.WantedBy = [ "timers.target" ];
    };
  };
}
