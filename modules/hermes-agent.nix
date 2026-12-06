{ config, inputs, lib, pkgs, ... }:

# Hermes Agent on gaming (flake.nix imports it there only; the other desktops
# reach it through herdr). Main model: OpenRouter's
# rolling alias ~deepseek/deepseek-flash-latest, which always points at DeepSeek's
# newest Flash release (v4.1-flash-1017 as of 2026-12-03), so the model moves
# without a rebuild. It replaced the pinned deepseek/deepseek-v4-flash snapshot
# (2026-11-19: the full 31-item competency suite scored 88.5 on that one against
# 53.8 for the old local Qwen3.5-9B; the alias itself was never benchmarked, and
# Hermes's handling of the "~" id was unverified at the switch). The key reaches
# ~/.hermes/.env through environmentFiles from the sops secret "hermes-env"
# (KEY=VALUE lines in secrets/desktop.yaml), never the
# store. Hermes sends file contents and tool output to OpenRouter, so the
# guardrails below stay on.
#
# The local llama.cpp + Qwen3.5-9B stack was removed 2026-11-19 (it stayed
# declared but unused, and every gaming rebuild still carried the CUDA build and
# the 5 GB GGUF). It lives in git history (up to 7b5b696) and in
# docs/plans/hermes-agent-local-llm.md.
#
# Hermes runs as bosko via the upstream Home Manager module, with
# HERMES_HOME = ~/.hermes. The NixOS module's shared /var/lib/hermes (owned by
# a "hermes" system user, bosko in its group) no longer works: the CLI now
# refuses to attach to a gateway whose HERMES_HOME isn't owned by the calling
# uid ("unsafe_control_path"). CLI-only: no gateway.enable, since `hermes`
# spawns its own gateway on demand and exits it when idle.
#
# Gaming's additions (skills, the podman sandbox, the mail broker) are in
# hosts/gaming/hermes-agent.nix and merge into hermesHomeFiles.
let
  memoryCheck = pkgs.writers.writePython3Bin "hermes-memory-check" {
    flakeIgnore = [ "E501" ];
  } (builtins.readFile ./hermes-memory-check.py);
in
{
  # OpenRouter key for Hermes, as an env file like pinchflat-env. It lives in
  # secrets/desktop.yaml, so the laptop keys can still decrypt it even though only
  # gaming uses it. owner=bosko so the user-level Home Manager activation can read
  # it without root.
  sops.secrets."hermes-env" = {
    sopsFile = ../secrets/desktop.yaml;
    owner = "bosko";
  };

  # Home-network credentials Hermes may use (Jellyfin API key, Pi-hole, router,
  # NAS, ...): KEY=VALUE lines in their own file, secrets/hermes.yaml, so what
  # Hermes can see is one auditable list. Add one with `sops secrets/hermes.yaml`
  # and a rebuild; no Nix change. Hermes gets the values only as env vars in
  # ~/.hermes/.env: it has neither the sops CLI's admin key by design nor any
  # other secret. Anything it echoes goes to OpenRouter and into
  # ~/.hermes/sessions, so keep scopes narrow (read-only keys where the service
  # allows).
  sops.secrets."hermes-secrets-env" = {
    sopsFile = ../secrets/hermes.yaml;
    owner = "bosko";
  };

  home-manager.users.bosko = {
    imports = [ inputs.hermes-agent.homeManagerModules.default ];

    programs.hermes-agent.enable = true;

    # herdr reads Hermes's state off the screen, and its upstream manifest
    # predates this Hermes's working UI (panes stayed idle). This local copy
    # adds the missing working rules; see the file's header for why and when
    # to drop it.
    xdg.configFile."herdr/agent-detection/hermes.toml".source = ./herdr-hermes-detection.toml;

    services.hermes-agent = {
      enable = true;

      # The module deep-merges these settings into the live config.yaml, so a
      # key dropped from here would linger from the local-model era: the old
      # base_url and the dummy api_key "local" must be nulled out, or Hermes
      # would send OpenRouter the wrong key to the wrong URL. Context length is
      # auto-detected from OpenRouter.
      # (The local Qwen block, provider "custom" at 127.0.0.1:8080, went away with
      # the llama.cpp stack; it is in git history.)
      settings.model = {
        provider = "openrouter";
        default = "~deepseek/deepseek-flash-latest";
        base_url = null;
        api_key = null;
        api_mode = null;
        context_length = null;
      };
      # OpenRouter picks an upstream host per request (a 2026-12-03 probe landed on
      # River, DeepInfra, InferenceNet, Morph...), and its default allows hosts that
      # retain and train on prompts, including DeepSeek's own endpoint (stored in
      # China). "deny" limits routing to hosts that don't collect data; a request
      # with none left fails instead of leaking. Does NOT cover Hermes's auxiliary
      # calls (provider_routing is not propagated to them), so keep the account-level
      # privacy toggles on openrouter.ai set as well.
      settings.provider_routing.data_collection = "deny";
      # OPENROUTER_API_KEY=... (mode 600 in .env once activation merges it), then
      # the home-network credentials from secrets/hermes.yaml.
      environmentFiles = [
        config.sops.secrets."hermes-env".path
        config.sops.secrets."hermes-secrets-env".path
      ];

      # Same MCP servers as Claude Code (dotfiles/bosko/claude-hm/mcp.nix).
      mcpServers = {
        nixos.command = "${pkgs.mcp-nixos}/bin/mcp-nixos";
        tailscale = {
          command = "${pkgs.bash}/bin/bash";
          args = [
            "-c"
            "set -a; source ${config.sops.secrets."tailscale-mcp-env".path}; set +a; exec ${pkgs.tailscale-mcp}/bin/tailscale-mcp"
          ];
        };
      };
      # Full tailnet management for Hermes (user decision 2026-11-27): all 94
      # tools, writes included, and no approval prompt per call (that last part
      # never took effect, see trust below). It was
      # read-only + "untrusted" (the 39 readOnlyHint tools) while the model was
      # a local 64K-context one, where the extra schemas cost ~19K tokens; the
      # model is on OpenRouter now. The blast radius is the OAuth client behind
      # tailscale-mcp-env: devices, routes, dns, policy_file and auth_keys (no
      # oauth_keys). The tools that mint or reshape credentials stay off
      # (user decision 2026-11-27): create_key makes auth keys, OAuth clients
      # and federated identities in one tool, create_oauth_app makes OAuth
      # apps, update_key can widen an existing key's scopes, delete_key can
      # revoke the connector's own credentials. include = null rather than just
      # omitted: config.yaml is deep-merged, so a removed key would survive on a
      # host that already carries the old read-only filter. A running Hermes
      # keeps its MCP tool list from startup: restart it (gateway included) to
      # pick this up.
      #
      # trust: Hermes knows only "full" (the default: calls run with no prompt)
      # and "untrusted" (an approval prompt on every call, read-only ones
      # included). Any other value is logged as unrecognized and treated as
      # "untrusted". This entry said "trusted" until 2026-12-06, so every call
      # to the 90 tools prompted from PR #167 until then, against the "no
      # approval prompt per call" decision above, and Hermes logged a warning
      # at each start. Decided 2026-12-06: "full", as that decision intended.
      # The tools run with no prompt, ACL, DNS and device writes included, and
      # Hermes reads web pages, mail and media titles that an outsider can
      # write. The four credential tools stay excluded above; the tailnet
      # policy file is the other lever, so narrow the OAuth client's scopes
      # (tailscale-mcp-env) rather than adding prompts back if that is needed.
      # The tier hot-applies to a running gateway (about a minute after the
      # rebuild); "hermes gateway restart -y" makes it immediate.
      settings.mcp_servers.tailscale = {
        tools.include = null;
        tools.exclude = [
          "tailscale_create_key"
          "tailscale_create_oauth_app"
          "tailscale_update_key"
          "tailscale_delete_key"
        ];
        trust = "full";
      };

      # No Nous Portal hosted connectors (Notion, Slack, ...): none are used,
      # and the 9B model mistook their "connected: false" for broken MCP.
      settings.tools.connectors.enabled = false;
      # No anonymous Nous Portal identity either: Hermes minted one on its own
      # and routed web_search through Nous's gateway with it. Web search falls
      # back to the keyless public endpoints (Exa, Parallel, ...) instead.
      settings.nous.guest = false;

      # write_file/patch may only touch these dirs; anything else (the real
      # repo included) is hard-blocked, and no approval can unlock it. Shell
      # redirects via the terminal tool are NOT covered by this guard: on
      # gaming the terminal runs in the podman sandbox, and that container is
      # the boundary there (hosts/gaming/hermes-sandbox.nix).
      #
      # /workspace is the sandbox's name for ~/hermes-work. The file tools take
      # paths as the container sees them, but the guard judges each one on the
      # HOST, where ~/hermes-work is not what /workspace points at (it is a
      # symlink to a read-only store dir holding the sandbox's AGENTS.md). So
      # without this entry every write under /workspace is refused, and Hermes
      # falls back to shell redirects. The guard resolves the entry and the
      # target the same way, so the match holds, and the write itself lands in
      # the container's /workspace mount. Not redundant with ~/hermes-work,
      # which the container does not have: hermes-sandbox.nix asserts this
      # entry is present.
      environment.HERMES_WRITE_SAFE_ROOT = "~/hermes-work:~/projects/hermes-tests:/workspace";
      # No GitHub for Hermes: an empty gh config dir means gh finds no login, so it
      # can't use bosko's keyring token (repo, workflow, delete_repo,
      # admin:public_key). GH_TOKEN can't carry a scoped replacement: Hermes
      # strips it from every shell it spawns. It has never used GitHub (0 of its
      # first 2 sessions). Hermes's tools run in a podman container with no ~/.ssh at
      # all (hosts/gaming/hermes-sandbox.nix); the Hermes process itself, its MCP
      # servers and hooks run as bosko, so git over ssh there uses bosko's key.
      environment.GH_CONFIG_DIR = "${config.users.users.bosko.home}/.hermes/gh-empty";
      # Pin manual approval (a 9B "smart" judge would be worse) and refuse
      # these outright; denies hold even under --yolo. Pattern-based only:
      # execute_code scripts can bypass them. Pushes are NOT denied: main is
      # protected by a GitHub ruleset (PR + CI, no bypass). Hermes has no gh login
      # (GH_CONFIG_DIR above), so pushes would have to go over ssh. "sops *" is
      # denied: its credentials arrive as env vars (secrets/hermes.yaml), and the
      # CLI would need the admin key, which opens every secret in the repo.
      settings.approvals = {
        mode = "manual";
        deny = [
          "gh pr merge*"
          "nixos-rebuild*"
          "nh os *"
          "nix flake update*"
          "rm -r*"
          "sudo *"
          "sops *"
        ];
      };
      # Agent-created skills are written directly, with no review step. Set this
      # back to true to stage them in ~/.hermes/pending/skills for review
      # (/skills approve), the same gate-before-save as the memory checker.
      settings.skills.write_approval = false;

      # How long a clarify question blocks the agent before it gives up with "[user
      # did not respond]": the default is 90 s. 0 = wait forever, so a prompt left
      # while away from the keyboard is still there when the user gets back.
      # agent.clarify_timeout is the canonical key (tools/clarify_gateway.py); the
      # legacy top-level clarify.timeout would override it if ever set, so leave that
      # one alone. Gaming runs CLI sessions only (no gateway), and
      # `hermes chat -q` answers a clarify immediately, so those runs don't hang.
      settings.agent.clarify_timeout = 0;

      # Every memory save (the memory tool and Mnemosyne's writers; the
      # matcher is a full-match regex) goes to a Claude checker first (agent prompt in
      # .claude/agents/hermes-memory-checker.md). It keeps, fixes or rejects
      # the entry, and rejections tell Hermes why. Unprompted, Hermes saved task
      # narration and premature "results" as facts. Fails open. Approve it once
      # at the first interactive `hermes` run after a rebuild (first-use consent).
      settings.hooks.pre_tool_call = [
        {
          matcher = "memory|mnemosyne_(remember|update|shared_remember|remember_canonical|triple_add|batch|scratchpad_write|task_progress|import)";
          command = "${memoryCheck}/bin/hermes-memory-check ${pkgs.mcp-nixos}/bin/mcp-nixos";
          timeout = 120;
        }
      ];
      # Hermes also caps every pre_tool_call callback at
      # plugins.hook_callback_timeout (default 30 s), whatever the hook's own
      # timeout says. A `claude -p` check takes ~45 s, so the first memory
      # save timed out and Hermes then failed closed on EVERY tool call for 60 s
      # ("callback timed out or is still running"); the 9B model read that as a
      # system-wide outage. Keep this at or above the hook timeout above.
      settings.plugins.hook_callback_timeout = 120;

      # Same plugins as Claude Code (dotfiles/bosko/claude-hm/plugins.nix),
      # from flake inputs so `nix flake update` bumps them. Plugins are opt-in.
      # Each is wrapped in a named derivation: the module symlinks plugins as
      # nix-managed-<name>, and a bare input source is just "source".
      extraPlugins = [
        # Hermes manifest lives in .hermes-plugin/; extraPlugins wants it at
        # the root, a "flattened" layout the plugin's loader supports.
        (pkgs.runCommand "superpowers" { } ''
          mkdir $out
          cp -r ${inputs.superpowers}/{.hermes-plugin/.,skills} $out/
        '')
        (pkgs.runCommand "ponytail" { } "ln -s ${inputs.ponytail} $out")
      ];
      # herdr-agent-state is installed imperatively by `herdr integration
      # install hermes` (~/.hermes/plugins/herdr-agent-state); it only needs
      # enabling here. It reports the session id so herdr can resume the pane
      # after a restart; it does NOT drive the working/idle/blocked icons
      # (herdr detects those from the screen, see herdr-hermes-detection.toml).
      settings.plugins.enabled = [
        "superpowers"
        "ponytail"
        "mnemosyne"
        "herdr-agent-state"
      ];
      # Long-term memory backend. Data stays in ~/.hermes/mnemosyne/data,
      # outside the store, so rebuilds never touch it.
      settings.memory.provider = "mnemosyne";
      # Built from Hermes's own nixpkgs, not the system one: the plugin loads
      # native code (sqlite-vec's vec0.so, onnxruntime) into Hermes's Python,
      # and when the two nixpkgs drift apart the newer glibc symbols don't
      # resolve in the older process (GLIBC_2.43 not found, vector search off).
      hermesHomeFiles = lib.mapAttrs' (
        name: content: lib.nameValuePair "plugins/mnemosyne/${name}" content
      ) (import ./hermes-mnemosyne.nix {
        pkgs = inputs.hermes-agent.inputs.nixpkgs.legacyPackages.${pkgs.stdenv.hostPlatform.system};
        src = inputs.mnemosyne;
      }).files;
    };
  };
}
