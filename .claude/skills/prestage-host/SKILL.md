---
name: prestage-host
description: Pre-build other hosts' system toplevels on gaming, copy the closures over without activating them, and hand the user one apply command per host. Use when the user says "prestage the laptops", "build and copy to laptop", "pre-build for natalie-laptop", "get the laptops ready".
---

# Prestage Host

Build other hosts' systems on gaming, copy the closures to them, show what would change, and hand off the apply command. (Bucket: Orchestration)

**Never activate.** Do not run `nixos-rebuild`, `nh` or `switch-to-configuration` yourself. Not this skill: Raspberry Pis (`deploy-pi-host`), a rollout with reboots and health sweeps (`fleet-rollout`), checking what is live (`deploy-state`), gaming's own system (`nh os boot`).

## Arguments

- **hosts** (optional): names or aliases from `.claude/hosts.json`. "The laptops" means `laptop` and `natalie-laptop`. Default: every desktop flake host except gaming.
- **mode** (optional): `boot` by default; `switch` only if the user asks for it.
- **commit** (optional): the commit to ship. Default: `HEAD`.

In the commands below, `PS` means `/home/bosko/NixOS/.claude/skills/prestage-host/scripts/prestage.sh`.

## Steps

1. **Plan.** Run `git -C /home/bosko/NixOS fetch origin`, then `PS plan [host...] [--rev REF]`. It refuses a dirty tree, a `HEAD` other than REF, or a machine other than gaming: report that and stop. Do not commit, stash or switch branches to get past it without the user's go-ahead.
   - Relay every `SKIP` line.
   - `ORIGIN-MAIN ... differs` and the user named no commit: say what `COMMIT` is and ask with **AskUserQuestion** whether to ship it.
   - `unreachable` host: say so. Staging it still builds; only the copy fails.
2. **Stage.** For each `HOST` line, run `PS stage <host> --rev <COMMIT sha> [--mode switch]` as its own Bash call with `run_in_background: true`; start them together and keep each task id. Never detach with `nohup`, `setsid` or `&`, or the copy cannot be stopped. Wait for the completion notifications.
3. **If the user cancels,** `TaskStop` each task id you started (the script stops its `nix` child), then confirm with `pgrep -af 'nix (build|copy)'` and report any leftover rather than killing processes you did not start. A partial copy creates no generation; paths that arrived are ordinary garbage.
4. **Report** per host: built path, copied or not, and a short reading of the `DIFF` block (kernel, notable version changes, anything removed), plus any `STATE` or `NOTE` line. A failed build or copy: show the error tail and hand off nothing for that host.
5. **Hand off.** Show each host's printed command verbatim in its own code block, one command per host, with its mode. Never run it and never suggest the `!` prefix. In `boot` mode say it takes effect at the next reboot. After the user applies it, verify with `deploy-state`.

## Gotchas

- **The hand-off applies the exact built path** (`--store-path`), with no re-evaluation: a later commit is not included, so stage again to ship it.
- **The closure is not a GC root** on either machine. If the apply waits past a garbage collection, stage again.
- **To change the mode** or reprint a lost hand-off, run `PS report <host> <built path> [--mode switch]`; no rebuild needed.

## Scripts

- `.claude/skills/prestage-host/scripts/prestage.sh <plan|stage|report> ...`: step 1 (`plan`), step 2 (`stage`, also `--dry-run`), reprint (`report`, read-only). Exit 0 ok, 1 refused or failed, 2 usage, 130 stopped. Hosts come from `.claude/hosts.json`.
- `.claude/skills/prestage-host/scripts/prestage.test.sh`: no args, PATH shims only. Run it after editing `prestage.sh`.
