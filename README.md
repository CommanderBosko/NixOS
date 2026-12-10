# NixOS Configuration

Bosko's single-flake NixOS configuration for three hosts. Shared system modules live under `modules/`; Home Manager configs live under `dotfiles/` (`common/` shared by both users, `bosko/` user-specific); host-specific files (hardware config, environment, networking) live under `hosts/<hostname>/`.

## Current Status

Active development; `system.stateVersion` `25.11`. Five hosts — `gaming`, `laptop` and `natalie-laptop` (desktops, all on niri, tracking `nixos-unstable`) plus two Raspberry Pi 4 hosts built from the flake's own aarch64 SD image, `famdash` (the FamDash dashboard) and `pi-hole` (the household DNS appliance), both moved from Raspberry Pi OS to NixOS on 2026-11-27 — with CI deep-evaluating every host on each push. `main` is ruleset-protected (changes land only through PRs with green CI). gaming runs gen 555 on zen 7.3.6-zen1: GE-Proton for Steam, the herdr agent multiplexer, read-only Prometheus monitoring, Proton VPN with a group-based Vesktop bypass, Pinchflat-NGX, Wake-on-LAN, and Waydroid (Play Store registration and game tests pending). Hermes Agent runs on gaming only, on OpenRouter's rolling `~deepseek/deepseek-flash-latest` alias (ZDR-only routing) with Mnemosyne memory; its shell and file tools run in a rootless podman sandbox, with mail through a host broker whose limits (a never-delete list, move-to-Trash instead of delete, data-broker letters from one fixed address with a daily cap, two new folders a day) the broker enforces, and the Jellyfin, Immich, Pinchflat and Pi-hole APIs through one wrapper (the 88.5 competency score was measured on the older pinned `deepseek-v4-flash` snapshot and older instructions, so it is stale; the local Qwen3.5-9B stack was removed 2026-11-20). It stays read-only on the monitoring stack and manages Tailscale through its MCP server (the four credential-minting tools are excluded). It also reaches the family dashboard through the FamDash MCP server (21 tools, proven against the live Pi on 2026-12-07, every write audit-logged) and can write under its `/workspace`. natalie-laptop is on gen 125 and alone is pinned to zen 7.2.10 because its Intel AX201 Wi-Fi firmware crashes on newer kernels (cause unknown). laptop is on gen 226. The 2026-12-03 flake bump (nixpkgs `c555305`) is rolled out to laptop, natalie-laptop, famdash (gen 7) and gaming; the 2026-12-10 bump (nixpkgs `f13cc22`) and bootvine (a live boot and shutdown job tree) so far only run on gaming, and pi-hole is excluded from rollouts (household DNS) and stays on gen 5 (group-scoped block lists, the boot gravity race fix). `dix` is on every host. The nixpkgs pin was lifted on 2026-11-14.

**The `vpn-server` host and its WireGuard full-tunnel VPN were retired 2026-11-03** (Oracle Cloud administratively disabled the instance on 2026-08-18 and it was never restored). The Tailscale mesh connects the fleet and the Proton VPN client masks egress — see the [VPN](#vpn) section.

The current picture — what is live vs. pending a rebuild, open issues, next steps — lives in [`project-state.md`](project-state.md); the per-session narrative is in [`session-summary.md`](session-summary.md) (older sessions in `session-summary-archive.md`). Recent Changes below covers only the last few sessions.

## Features

- Single flake managing three active hosts (`gaming`, `laptop`, `natalie-laptop`) with shared module composition; `server` host deferred pending physical hardware
- **CI on every push/PR** (`.github/workflows/check.yml`): `nix flake check` plus a deep evaluation of every `nixosConfigurations.<host>` system derivation via the shared `.claude/lib/deep-eval.sh` (also what the `/deep-eval-check` skill runs) — eval-only (no builds, no secrets needed); it keeps going past a failing host and prints a per-host verdict, catching cross-host eval breakage that a shallow flake check provably misses. A further step asserts `.claude/hosts.json`'s flake hosts equal `nixosConfigurations`, and a weekly `de-smoke` job deep-evaluates every desktop-environment module via `lib.deSmoke`
- Home Manager integrated as a NixOS module for both users (`bosko` and `natty`); both users receive the same `home.nix` config — includes Helix editor config and SSH configuration
- SSH config managed declaratively via `programs.ssh.settings` in `dotfiles/common/configs/ssh.nix`; all five SSH hosts (natalie-laptop, laptop, gaming, pi-hole, famdash) defined with explicit `Hostname` and `User` fields; `enableDefaultConfig = false` suppresses implicit-defaults warnings
- **Managed Claude Code policy** deployed via `modules/claude-code.nix`; generates `/etc/claude-code/managed-settings.json` at activation time via `environment.etc`; enforces deny rules for destructive commands, ask rules for sensitive operations, and a PreToolUse fork bomb guard (`jq` pinned to its Nix store path); part of `commonModules` so all hosts share the same policy; users cannot override managed rules in their personal `~/.claude/settings.json`; `home.activation.trimClaudeSettings` in `dotfiles/bosko/claude-hm/settings.nix` strips the now-redundant deny/ask/hooks keys from `~/.claude/settings.json` on every rebuild once the managed file exists (idempotent, bosko only); it also installs guarded hooks on 8 events and a status line for the boss Claude session, each of which runs `~/projects/boss/bin/` scripts only if they exist
- Hermes Agent on gaming only (`modules/hermes-agent.nix`, imported by gaming's module list; the other desktops reach it through herdr. Its tools run in a rootless podman sandbox, `hosts/gaming/hermes-sandbox.nix`, with mail through a broker that reads, moves to Trash, files data-broker mail into the user's own folders and sends only data-broker letters, `hosts/gaming/hermes-mail.nix`; its Proton-mail and monitoring skills live in `hosts/gaming/hermes-agent.nix`): the model is OpenRouter's rolling alias `~deepseek/deepseek-flash-latest` (v4.1-flash-1017 as of 2026-12-03; it follows new DeepSeek Flash releases without a rebuild, and was never benchmarked; the pinned `deepseek/deepseek-v4-flash` snapshot it replaced scored 88.5 on the full competency suite vs 53.8 for the old local model); `OPENROUTER_API_KEY` comes from the sops secret `hermes-env` in `secrets/desktop.yaml` (one shared key for all three desktops), so it never enters the store. The local llama.cpp stack (`services.llama-cpp`, the Qwen3.5-9B GGUF and the `llm-on` / `llm-off` / `llm-status` aliases) was removed 2026-11-19 and survives only in git history. Hermes Agent CLI via the upstream Home Manager module, running as bosko with state in `~/.hermes`. Hermes is gated: file writes only under `~/hermes-work`, the test sandbox and the podman sandbox's `/workspace` (`HERMES_WRITE_SAFE_ROOT`), manual approvals, `gh pr merge` denied, agent-created skills written without review (`skills.write_approval = false`). Its Mnemosyne memory provider is packaged from a flake input (`modules/hermes-mnemosyne.nix`), and a `pre_tool_call` hook (`modules/hermes-memory-check.py`) has Claude keep, fix or reject every memory write, built-in or Mnemosyne
- Homelab monitoring on gaming (`hosts/gaming/monitoring.nix`): Prometheus, Alertmanager (no receiver yet), blackbox and NVIDIA GPU exporters, all on loopback, probing pi-hole, famdash, the internet and Jellyfin; `modules/node-exporter.nix` (in `desktopModules`, tailscale0 only) feeds host metrics. Hermes reads it only through the read-only `hermes-monitor` wrapper.
- **Protected `main`:** a GitHub ruleset requires a PR and a passing `evaluate all hosts` check, with no bypass. The `git-push` skill's `push.sh` falls back to a `pr/*` branch plus `gh pr create` when a direct push is rejected; `land-prs` merges
- Jellyfin media server on gaming (`hosts/gaming/jellyfin-server.nix`): native `services.jellyfin` on a dedicated `/mnt/media` SSD with NVENC hardware transcoding (RTX 3070); firewall scoped to LAN + Tailscale, no other internet-facing ports; shared `media` group with setgid library dirs; `jellyfin-media-player` client shipped to all desktop hosts via `desktopModules`
- Pinchflat YouTube archiver on gaming (`hosts/gaming/pinchflat.nix`): native `services.pinchflat` running the maintained `pinchflat-ngx` fork (yt-dlp-backed), downloads into `/mnt/media/YouTube` sharing Jellyfin's `media` group (the output template, set in the web UI, uses `Season <upload year>` folders so Jellyfin gets `tvshow.nfo` and series art), a tmpfiles rule ages out its tmp dir after 14 days, firewall scoped to LAN only, `SECRET_KEY_BASE` via a dedicated sops secret
- FinanceGuru personal finance app installed on gaming and natalie-laptop via the `github:CommanderBosko/FinanceGuru` flake input
- Declarative Flatpak management via `nix-flatpak`
- Swappable desktop environment modules under `modules/desktop-environments/` (`lib.deSmoke` in `flake.nix` lists what is currently available), including a from-scratch Omarchy-style Hyprland module; all three desktop hosts currently run Niri (natalie-laptop briefly dual-booted Plasma 6 alongside it 2026-07-11 through 2026-07-18, then dropped)
- Declarative default-application (MIME type) associations via `xdg.mimeApps` in `dotfiles/common/configs/mimeapps.nix`: Thunar (file manager), xarchiver (archives), zathura (PDFs), imv (images), Kate (code/text), VLC (video/audio) — every mimetype verified against each app's real `.desktop` file, not guessed. Deliberately avoids KDE apps (Dolphin/Ark/Okular/Gwenview, used briefly then dropped 2026-07-17): their "open with" resolution depends on `kded6`, which niri never runs, making them unreliable outside a full Plasma session
- GPU modules correctly scoped: `amd.nix` gaming-only (not imported yet — `lib.moduleSmoke.amd` evaluates it in CI); `nvidia.nix` per-host explicit import (gaming, laptop, natalie-laptop) — ready for gaming AMD card swap by removing one line; also carries `GBM_BACKEND`/`__GLX_VENDOR_LIBRARY_NAME`/`LIBVA_DRIVER_NAME` session variables for Smithay-based compositors (Niri) that don't inherit KWin's automatic nvidia vendor-lib selection
- Self-hosted GitHub Actions runner on gaming (`hosts/gaming/github-runner.nix`) for blueprint-smith's Factorio `harness` CI job, whose headless server factorio.com won't serve to GitHub-hosted runners: jobs run as a throwaway `DynamicUser` with `/home` hidden behind a tmpfs except a read-only bind of the server directory, because the repo is public and fork PRs can edit the workflow; registration PAT in sops
- Gaming module with Steam (plus Proton-GE through `programs.steam.extraCompatPackages`, Steam only), GameMode, Gamescope, MangoHud, lutris, faugus-launcher, nix-ld, Steam hardware support, and Waydroid (Android in a container) using the `waydroid-nftables` package because linux-zen ships no legacy iptables — all gaming-specific config colocated in `gaming.nix`
- `claude-code` (plus `mcp-nixos`, `tailscale-mcp`, `rtk`) declared as user-level packages for `bosko` in `modules/claude-code.nix` (`gemini-cli` removed 2026-08-24, no longer used)
- Custom Claude Code subagents: sources in `dotfiles/bosko/claude/agents/*.md`, auto-discovered from that directory and symlinked into `~/.claude/agents/` via Home Manager (`dotfiles/bosko/claude-hm/files.nix`, no per-agent wiring — a new one just needs a `git add`), the same pattern as skills. Read-only fan-out units behind the `research`, `skill-audit`, `session-closer`, `skill-suggestion`, and `skill-upgrade` skills (`source-reviewer`, `skill-reviewer`, `transcript-scanner`); a `skill-builder` that builds pre-approved skill specs in parallel; a `slice-builder` that builds one bounded slice of a milestone alongside sibling builders (strict file boundaries, fixed report shape); a `brief-reviewer` that gives the `interview` skill's project brief a read-only second opinion; and `manager`, which decides a delegated task the way this user would instead of interviewing at each step (backed by `manager-profile.md`, mined from Claude Code session history) — it verifies via each target project's own method, lands work only via branch+PR (never self-merged), and keeps hard limits that always require confirmation: no data destruction/force-push, no touching secrets, no spending money, no direct privileged/live-system execution, no pushing straight to `main`, no mutating MCP calls. They were built from analysis of real historical `Agent`-tool usage rather than speculatively; the `agent-suggestion` skill re-runs that analysis on demand. `ls dotfiles/bosko/claude/agents/` for the current roster
- Claude Code skill library: project-local skills under `.claude/skills/` (the NixOS workflow — dry-run, per-host deep evaluation, flake update/bump/pin, fleet status and rollout, SSH, sops secrets, niri/DE configuration, package and flatpak additions, CI status, diagnostics) plus repo-managed global skills under `dotfiles/bosko/claude/skills/`, symlinked into `~/.claude/skills/`; `ls` those directories for the current roster. Host SSH targets / IPs / Tailscale addresses are centralized in `.claude/hosts.json` (single source of truth, read by every host-touching skill); deterministic work is factored into per-skill `scripts/` plus shared `.claude/lib/` scripts, large templates live in per-skill `assets/`, and skills whose work is mechanical are pinned to a cheaper model (`model: haiku` in frontmatter). The library is audited for quality on a recurring basis via `/skill-audit`
- herdr terminal agent multiplexer on every desktop (`modules/herdr.nix`, in `desktopModules`): the nixpkgs package only. It tracks workspaces, panes and per-pane agent state and exposes a socket CLI (`herdr pane|agent|workspace ...`). Its config (`~/.config/herdr/config.toml`) and the Claude/Hermes integrations are imperative, installed with `herdr integration install <agent>`; a Nix install updates through nixpkgs, never `herdr update`. Pane status icons are detected from the screen; the repo ships a local override of herdr's Hermes manifest for every desktop (`modules/herdr-hermes-detection.toml`) because the upstream one misses this Hermes build's working UI
- Proton VPN GUI client on every desktop (`modules/proton-vpn.nix`, in `desktopModules`; sign-in is manual per host) for egress-IP masking — it replaced the retired Oracle Cloud WireGuard hub (`vpn-server`, removed 2026-11-03)
- Tailscale mesh (`modules/tailscale.nix`, added 2026-08-18): mesh-only (no exit-node/subnet-routing), manual per-host auth, **live on all 5 devices** — gaming/laptop/natalie-laptop via the flake module, pi-hole/famdash via their flake host configs (the old Pi OS nodes' `tailscaled.state` was copied onto the new cards, so names and IPs are unchanged)
- Security hardening module (`security.nix`) active in `commonModules`: AppArmor MAC enforcement (`reloadIfChanged = false` works around a nixpkgs packaging bug in `apparmor-parser-5.0.0` that otherwise fails every activation needing an AppArmor reload — enforcement itself is unaffected), auditd (rules-loader service disabled due to nixpkgs/auditctl blank-line bug), kernel image protection, full ASLR, PAM wheel enforcement, SDDM PAM workaround, dbus-broker active on all hosts (explicit plain assignment overrides `nix-flatpak`'s bundled older nixpkgs)
- `~/.local/bin` in bosko's `home.sessionPath` (via `bosko-claude.nix`) so the native claude-code binary at `~/.local/bin/claude` is in PATH after rebuild
- **Declarative Canon TS9500 printer queue** (`modules/printing.nix`, part of `desktopModules`): `Canon_TS9500_series` declared via `hardware.printers.ensurePrinters` with a checked-in driverless PPD (`modules/printing/canon-ts9500.ppd`) and a `dnssd://` URI, set as the default; `cups-browsed` is disabled entirely rather than relied on for runtime discovery, closing a recurring "queue doesn't survive reboot" race for good
- Shared network folder for `bosko`/`natty` (`hosts/gaming/samba-shared.nix`, `modules/shared-folder-client.nix`): gaming serves `/srv/shared` via Samba (guest access, all network access runs as `bosko` so files moved in on gaming stay readable regardless of their group/mode, `openFirewall = true`); laptop and natalie-laptop CIFS-mount the same path, auto-mounting at boot (`nofail`, so a client boot never blocks on gaming being offline); both users' `~/Shared` symlinks to it on every host

## Getting Started

### Prerequisites

- NixOS installed on the target machine
- Flakes and `nix-command` enabled
- The `nh` helper tool (installed via the shell module)

### Installation

```bash
git clone https://github.com/CommanderBosko/NixOS /home/bosko/NixOS
cd /home/bosko/NixOS
```

### Rebuilding

```bash
# Stage a rebuild for next boot (also available as the `rebuild-boot` shell alias;
# `rebuild-switch` runs `nh os switch` instead, for changes that don't need a reboot)
nh os boot /home/bosko/NixOS

# Dry run — see what would change without applying
nh os boot /home/bosko/NixOS --dry

# Update all flake inputs
nix flake update

# Garbage collect old generations
sudo nix-collect-garbage -d
```

### Configuration

Each host has three files under `hosts/<hostname>/`:

- `hardware-configuration.nix` — generated by `nixos-generate-config`, hardware-specific
- `environment.nix` — packages, Flatpaks, display manager defaults
- `networking.nix` — hostname, DNS, firewall, SSH

Host-specific changes go in those files. Shared changes go in `modules/`.

## Project Structure

```
flake.nix                    # Single flake: inputs, commonModules/desktopModules, lib.mkSystem, the three hosts, lib.deSmoke
modules/                     # Shared system-level NixOS modules — which hosts import what is defined in flake.nix
└── desktop-environments/    # Swappable DE modules (lib.deSmoke evaluates each one)
dotfiles/
├── common/configs/          # Home Manager configs shared by bosko and natty (home.nix is the root)
└── bosko/                   # bosko-only HM config: bosko-claude.nix + claude-hm/ (Claude wiring) + claude/ (repo-owned global Claude skills and agents)
hosts/<hostname>/            # hardware-configuration.nix, environment.nix, networking.nix + any host-only modules
secrets/                     # sops-nix encrypted secrets (see Secrets); recipient map in .sops.yaml
.claude/                     # Project-local Claude Code setup: skills/, lib/ (shared scripts), hooks/, hosts.json
.github/workflows/           # CI: flake check + deep evaluation of every host
docs/plans/                  # Written plans for larger changes (e.g. hermes-agent-local-llm.md)
```

Module, skill, and agent rosters change often — read `flake.nix` or run `ls modules/ .claude/skills/ dotfiles/bosko/claude/skills/ dotfiles/bosko/claude/agents/` rather than trusting a copy here.

### Module Composition

`flake.nix` defines a `mkSystem` helper (exported as `lib.mkSystem`) and two shared module lists — **it is the source of truth for what each list contains and what each host adds; read it rather than trusting a copy here.** `mkSystem` takes `{ name, system ? "x86_64-linux", nixpkgs ? nixos-unstable, modules }`, sets `networking.hostName` from `name`, and injects the shared `specialArgs`, so each host entry holds only its unique module list:

- **`commonModules`** — what every host needs: bootloader, base system configuration (nix settings, users, shell, localisation, fonts), security hardening, and secrets (sops)
- **`desktopModules`** — `commonModules` plus what a desktop host needs: Home Manager, Flatpak, and the shared desktop apps and services

Each host then adds its own desktop environment, hardware modules, and host-only services (see its entry in `flake.nix` and `hosts/<host>/`).
`flake.nix` also exposes `lib.deSmoke` — the laptop config with each available DE module swapped in. CI's weekly `de-smoke` job deep-evaluates every one so unused DE modules can't rot silently across nixpkgs bumps.

### Users

| User | Groups | User-level packages |
|------|--------|---------------------|
| `bosko` | wheel, networkmanager, audio, video, input, kvm, libvirtd, lp, render | `claude-code` |
| `natty` | wheel, networkmanager, audio, video, input, kvm, libvirtd, lp, render | *(none)* |

Both users share the same Home Manager config (`home.nix`). `homeMode` is `"0700"` for both. Both users are wheel/sudo and Nix trusted users. `natty` has no user-level packages and no SSH keys. `mumble` is a system package on gaming only.

## Security

Security hardening is applied via `modules/security.nix`, which is part of `commonModules` and applies to all hosts.

Enabled hardening:

- **AppArmor** MAC enforcement (`security.apparmor.enable = true`, `killUnconfinedConfinables = false`) — processes without profiles are allowed, not killed (appropriate for desktop workloads)
- **auditd** — Linux audit daemon + `audit=1` kernel parameter; `audit-rules-nixos.service` is disabled via `lib.mkForce false` because `auditctl` 4.1.2-unstable rejects the blank line nixpkgs hard-codes in the generated `audit.rules`
- **D-Bus AppArmor mediation**
- **dbus-broker active** — `services.dbus.implementation = "broker"` (plain assignment, not `mkDefault`) in `security.nix` ensures dbus-broker is used on all hosts. The plain assignment is required because `nix-flatpak` bundles its own older nixpkgs that still defaults to `"dbus"` via `mkDefault`; a plain assignment beats any `mkDefault` regardless of source. All five hosts verified running `dbus-broker-launch` as of 2026-05-21.
- **PAM wheel-group enforcement** for sudo
- **Kernel image protection** — kexec disabled
- **Full ASLR** (`kernel.randomize_va_space = 2`)
- **SDDM PAM workaround** — gated behind `lib.mkIf config.services.displayManager.sddm.enable`; overrides the non-absolute module path that AppArmor's PAM integration rejects

SSH is hardened on gaming and laptop: `PasswordAuthentication = false`, `AllowUsers = [ "bosko" ]`, public key installed.

## Secrets

Secrets are managed with [sops-nix](https://github.com/Mic92/sops-nix) and committed to the repo **encrypted**, which is what makes this configuration safe to publish. Plaintext secrets never live in the repo or the Nix store.

| Secret | File | Encrypted to |
|--------|------|--------------|
| `bosko` / `natty` login password hashes | `secrets/common.yaml` | admin + all hosts |
| Tailscale OAuth client credentials for the tailscale-mcp Claude Code connector (`tailscale-mcp-env`; readable by `bosko` only) | `secrets/desktop.yaml` | admin + desktop hosts |
| Discord webhook URL for the `send-results` Claude Code skill (`discord-webhook-url`; readable by `bosko` only) | `secrets/desktop.yaml` | admin + desktop hosts |
| OpenRouter API key for Hermes (`hermes-env`; readable by `bosko` only; only gaming uses it) | `secrets/desktop.yaml` | admin + desktop hosts |
| Homelab credentials Hermes may use (`hermes-secrets-env`: Jellyfin, Immich, Pi-hole; only gaming uses it) | `secrets/hermes.yaml` | admin + desktop hosts |
| Pinchflat's `SECRET_KEY_BASE` (`pinchflat-env`) | `secrets/hosts/gaming.yaml` | admin + gaming only |
| Jellyfin API key for Claude-driven Jellyfin automation (`jellyfin-api-key`; not wired into any NixOS module — decrypted on demand) | `secrets/hosts/gaming.yaml` | admin + gaming only |

**How it works.** Each host derives its age identity from its existing SSH ed25519 host key (`/etc/ssh/ssh_host_ed25519_key`) — no extra key material is distributed. At activation, `sops-install-secrets` decrypts each secret to `/run/secrets/` (password hashes go to `/run/secrets-for-users/` via `neededForUsers = true`, so they exist before user accounts are created). The recipient map lives in `.sops.yaml`.

Wiring: the shared `secrets/common.yaml` secrets are declared in the sops module (part of `commonModules`); host-specific ones are declared next to the service that uses them. `grep -rn 'sops.secrets' modules hosts` shows the live wiring, and the file comments in `.sops.yaml` mirror the table above. Consumers read the decrypted path, e.g. `hashedPasswordFile = config.sops.secrets."<user>-hashedPassword".path` for users.

**Admin key.** Editing secrets requires the personal admin age key at `~/.config/sops/age/keys.txt`, kept out of the repo. Back it up — it is the recovery path if a host's SSH host key is ever lost.

**Git history.** The `main` branch was rewritten with `git filter-repo` on 2026-06-15 to purge the old plaintext password hashes. Run the `secret-scan` skill before publishing or pushing new branches/tags — it scans across **all** refs (not just `main`), which is what caught (and led to deleting) five stray old branches still leaking the pre-sops hashes on 2026-07-02.

```bash
# Edit a secret (decrypts in $EDITOR, re-encrypts on save)
sops secrets/common.yaml

# Add a new host as a recipient:
#   1. derive its age key:   ssh-to-age < ssh_host_ed25519_key.pub
#   2. add it to .sops.yaml (keys: + the relevant creation_rules)
#   3. re-encrypt:           sops updatekeys secrets/<file>.yaml
```

**Intentionally left in plaintext** (not secrets): all SSH *public* keys — these are public by nature and cannot be used on their own to gain access.

**Kept out of this published README** (operationally sensitive, not committed to the public docs): the LAN subnet and each host's LAN and Tailscale addresses. These are not cryptographic secrets, but the README — being world-readable — should not hand a reader a map of reachable machines. They still live where the config needs them (host modules, `.claude/hosts.json`); this section only governs the README.

## VPN

Two layers: a Tailscale mesh for device-to-device access, and the Proton VPN GUI client (`modules/proton-vpn.nix`, in `desktopModules`; sign-in is manual per host) for egress-IP masking.

The earlier WireGuard hub-and-spoke full-tunnel VPN — an Oracle Cloud free-tier ARM VM (`vpn-server`) with a shared `vpn.nix` client module, deployed 2026-05-18 — was **retired 2026-11-03**. Oracle Cloud administratively disabled the instance on 2026-08-18 (`409 IncorrectState` on every instance action, plus a cut to the tenancy's Always-Free ARM quota) and it was never restored. The host, its WireGuard client module and the per-host WireGuard keys are gone from the flake; git history keeps them.

### Tailscale

Added 2026-08-18 as a mesh-only fallback when the WireGuard hub went down; since the hub's retirement (2026-11-03) it is the fleet's only overlay network: `modules/tailscale.nix` (`services.tailscale.enable = true`), no exit-node or subnet-routing, manual `sudo tailscale up` auth per host (no sops `authKeyFile` — only a handful of ad-hoc hosts, not a scale where automated auth pays for itself). **Live on 9 devices** — gaming, laptop, and natalie-laptop via the flake module; pi-hole and famdash via their flake host configs; two Android phones and, as of 2026-08-19, a TCL Google TV and an Amazon Fire TV Stick (both added purely so their Jellyfin apps use a stable tailnet address instead of a drifting LAN one — device-side only, no flake involvement) — all confirmed via `tailscale status` and the admin website. **Does not mask egress IP** — it only connects the fleet's own devices to each other; egress masking comes from the Proton VPN client.

Desktop DNS (`modules/desktop-networking.nix`) now resolves through pi-hole's Tailscale IP (`100.92.242.60`) rather than its LAN IP, so ad-blocking/filtering survives being off the home LAN too — required flipping pi-hole's own `dns.listeningMode` from `LOCAL` to `ALL` on the appliance itself, since `LOCAL` silently drops queries from Tailscale's point-to-point-addressed interface. `1.1.1.1` stays as a fallback. Only gaming has switched onto this change so far; laptop and natalie-laptop still need their own `nh os switch`.

Pi-hole is also configured as a **global nameserver in the Tailscale admin console** (`100.92.242.60`, "Override local DNS" on, "Restrict to domain" off, "Use with exit node" on), layered on top of the flake-managed override above rather than replacing it — this is what actually gets pi-hole's filtering to non-flake tailnet members (pi-hole/famdash themselves, and any phone/tablet that joins) that have no NixOS config to carry a DNS override at all. Verified live on gaming (`host doubleclick.net` → `0.0.0.0` through the system resolver, matching a direct query to pi-hole); laptop/natalie-laptop not yet re-checked.

Jellyfin's firewall (`hosts/gaming/jellyfin-server.nix`) also opens 8096/tcp on `tailscale0` — `services.tailscale.enable` doesn't auto-open any ports on its own, so this needed adding explicitly now that Tailscale is the away-from-home path to Jellyfin. Jellyfin's own dashboard "LAN Networks" setting was also updated (`10.0.0.0/24,100.64.0.0/10`) so Tailscale clients get local-quality treatment rather than being throttled as remote.

## Recent Changes

_The last few sessions only — older history lives in `session-summary.md` / `session-summary-archive.md` and the commit history._

**2026-12-10 (session 169, latest)** — The `/hermes-inbox` proposals turned Hermes's mail broker from read-only into a bounded actor on gaming: a never-delete list matched on From or To, deletes that move to Trash, a `send` verb for data-broker letters from one fixed address (10 a day in the first week, ledger outside the container), and two new `Folders/` folders a day with filing of broker mail only (#213-#222). Hermes sent its first 10 letters on 12-10. The 12-10 flake bump (nixpkgs `f13cc22`, #220) and bootvine (#217) landed; gaming is on gen 555 and equals `main`, the other hosts have not had them yet.

**2026-12-07 (session 168)** — The FamDash MCP server (21 chore, meal, shopping, note and recipe tools) is live for Hermes on gaming and was proven against the real Pi: a dev-server run, a live read-only run (which caught a per-user bucket-case bug in FamDash, fixed in its #12) and one audited add-and-delete. Hermes can now write under `/workspace` (#204), its Tailscale tools run with trust `full` (#203), `dix` is on every host (#198), and the 2026-12-03 flake bump is rolled out (laptop gen 226, natalie-laptop 125, famdash 7, gaming 549; natalie-laptop's pinned kernel needed the current VirtualBox recipe, #199). A global read-only `/review-pr` skill explains a PR in plain English (#206).

**2026-12-03 (session 167)** — `dix` (nh's remote closure diff needs it on the target host) was already on pi-hole but not famdash, so #196 added it there; it landed as `328674f` and famdash was deployed as gen 6 with `deploy-pi-host` (verified: running toplevel equals the built one, no failed units, `dix 3.0.0` on the PATH). A follow-up check showed pi-hole already running `main`'s toplevel as gen 5, with the group-scoped lists, the boot gravity race fix and the clients retry live.

## Roadmap

- Verify the laptops after the 2026-11-09 rollout (node exporters, Canon printing, tailscale MCP, pi-hole DNS, VirtualBox on natalie-laptop, Proton sign-in), then retire the hand-maintained `~/.ssh/config` on each host if it is still there
- Interface-scope Avahi mDNS: replace `openFirewall = true` in `printing.nix` with per-interface rules restricting UDP 5353 to the LAN interface
- AMD card swap on gaming: remove `nvidia.nix` from gaming's module list when card is physically replaced
- Re-add `server` host via `/new-host` skill when physical hardware is available
## License

Personal configuration — no formal license.
