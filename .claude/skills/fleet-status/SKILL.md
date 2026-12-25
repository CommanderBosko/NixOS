---
name: fleet-status
description: Triggers when the user says "fleet status", "host status", "check all hosts", "are all hosts healthy", "status of every machine", "health check", or "sweep the hosts". Runs a read-only health sweep across every flakeHost in .claude/hosts.json and reports generation, failed units, staged generations, reboot-pending, and whether each host is up to date with origin/main or needs a rebuild.
model: haiku
version: 0.3.0
---

# Fleet Status

A one-shot, read-only health sweep of every flakeHost in `.claude/hosts.json`
(`.flakeHosts`, including hosts with a `fleetExclude` such as pi-hole: the sweep is read-only). Answers "is everything healthy right now?" in a single call. Safe — all per-host probes are unprivileged; no `sudo` is used.

## Arguments

None from the user. (The script accepts `--no-fetch` for offline use.)

## Instructions

1. Run `.claude/skills/fleet-status/scripts/fleet-status.sh` (repo-root-relative — a bare `scripts/...` path 404s from the actual Bash-tool cwd). For each host it SSHes (using the `~/.ssh/config`
   aliases; the current machine is probed locally) and collects:
   - **gen** — current system generation number (`/nix/var/nix/profiles/system`)
   - **ver** — `nixos-version`
   - **failed** — comma-list of failed systemd units (`systemctl --failed --plain`), or `none`
   - **up** — uptime (`d h m`, computed from `/proc/uptime`)
   - **staged** — `YES` if the latest built generation isn't the running one (a rebuild was
     staged, e.g. via `nh os boot`, but not yet activated/rebooted), else `no`
   - **reboot** — `YES` if `/run/booted-system`'s kernel or initrd differs from
     `/run/current-system`'s (a switch changed them; only a reboot activates them), else `no`
   - **main** — the commit the running system was built from against `origin/main` (fetched
     first; same rules as `deploy-state`):
     `current` (also `current(same-tree-commit)`: another commit with identical files, and
     `current(N-behind,no-change-for-host)`: only docs or other hosts' files differ),
     `REBUILD(N-behind)`, `ahead`, `diverged`, or `unknown(...)`. A `+dirty` suffix means the
     build included uncommitted edits.

2. Present a clean table, then a short interpretation. Example:

   ```
   Host             Gen   Failed   Staged   Reboot   Main               Uptime
   gaming           834   none     no       no       current            2d 4h 1m
   laptop           512   none     YES      no       REBUILD(3-behind)  0d 6h 12m
   natalie-laptop   389   none     no       YES      current            1d 2h 0m
   ```

3. **Flag anything that needs attention**, in priority order:
   - **Failed units** → suggest the `journal` skill for that unit/host.
   - **staged YES** → a newer generation is built but not running; note that a reboot (or
     `nh os switch` for non-boot changes) will activate it.
   - **reboot YES** → the host is running a kernel/initrd it didn't boot with; a reboot is
     needed for those to take effect.
   - **main REBUILD** → the host lacks commits that can change it (a file-level estimate). With
     **staged YES** the newer generation may already hold them, so a reboot may be enough.
     **diverged** → it runs something that is not on main. Use `deploy-state` for the commit and
     file list, or `--exact` for `unknown(no-revision)`.
   - **UNREACHABLE host** → powered off or off-network; just report it, don't treat it as a
     failure of the sweep.

4. If a host is unreachable, the others still report — never let one timeout abort the rest.

## Notes

- Read-only and side-effect-free; safe to run anytime.
- Host reachability depends on the LAN (`local: true` hosts in `.claude/hosts.json`).
  Desktops are often powered off — `UNREACHABLE` is normal, not an error.
- The host list and SSH targets come from `.claude/hosts.json` (`.flakeHosts`, `.hosts.<name>.ssh`).
  If a host is added or dropped, update it there — not in the script, which consumes
  `hosts.json` as the source of truth.

## Scripts

- `.claude/skills/fleet-status/scripts/fleet-status.sh [--no-fetch]` — step 1. Sources
  `deploy-state/scripts/deploy-state-lib.sh` for the `main=` column.
- `.claude/skills/fleet-status/scripts/fleet-status.test.sh` — no args; hermetic (temp git
  repo, ssh shim). Run it after editing the script or the library; no step calls it.
