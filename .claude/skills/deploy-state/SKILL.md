---
name: deploy-state
description: Check what each host is actually running, meaning the git commit its current system was built from and whether a newer generation is staged, and compare it to origin/main, a branch or a PR. Read-only. Use when the user says "rebuild done", "is it live", "is gaming running main", "did the rebuild take", "what's deployed on laptop", or "is the deploy still owed".
---

# Deploy State

Report what each NixOS host is really running against a git ref, so nobody calls a deploy "owed" or "done" from stale notes or from "the user said rebuild done". (Bucket: Verification)

## Arguments

Parse from the user's request; all optional.

- **host names** — one or more of `.claude/hosts.json`'s flake hosts (aliases accepted). Default: every flake host.
- **`--ref <ref>`** — compare against a branch, tag or sha instead of `origin/main`.
- **`--pr <n>`** — compare against the head of GitHub PR n.
- **`--exact`** — also evaluate the ref's toplevel per host and compare store paths. Slow (one evaluation per host, about 10 s for gaming, longer for the Pis); use it when a host reports NO-REVISION or when a commit match is not enough proof.
- **`--no-fetch`** — offline; skips `git fetch`.

## Steps

1. Run `/home/bosko/NixOS/.claude/skills/deploy-state/scripts/deploy-state.sh [options] [host ...]` (absolute path; a bare `scripts/...` 404s). It fetches, probes each host without sudo (the local box directly, others over SSH), and prints one line per host plus detail for hosts that are behind.
2. Read each host's status:
   - **LIVE**: running commit = the ref. Say so, with the generation number and its timestamp. A line saying **same-tree commit** is also live: the host was built from another commit whose files are identical (a PR head that has since merged). Say it is a same-tree commit; no rebuild is owed, even though `--exact` shows a different store path (the toplevel embeds the commit hash).
   - **BEHIND**: the host lacks the listed commits. Check the "files changed" line: files that are docs/CI/project-local skills, or that belong to another host, cannot change this one. If the last count ("that can change <host>") is 0, the host is effectively current even though its toplevel differs (the commit is embedded in the toplevel, so any commit changes it). Otherwise those listed files are **owed** to that host.
   - **AHEAD / DIVERGED**: the host runs something that is not main (a PR branch, say). Name the branch the script found.
   - **staged: YES**: a newer generation is built but not running; it needs a reboot (`nh os boot` only stages). Not live yet.
   - **NO-REVISION**: a generation from before `system.configurationRevision` was set (2026-12-10) or built without it. Re-run with `--exact`.
   - **UNKNOWN-COMMIT**: the running commit is not in this clone; `git fetch` or it was built from another checkout.
   - **UNREACHABLE**: off or off-network (normal for laptops). Report it as unknown, never as owed or live.
3. Report one verdict per host in plain words (live, owed with what, staged, unknown) and name the evidence. If the user said "rebuild done" and the host is not LIVE, check why before anything else: the PR may not be merged yet (`gh pr view <n> --json state,mergedAt`), or the rebuild ran from a different checkout.

## Notes

- Read-only and unprivileged; safe anytime. This is not a health check (use `fleet-status`), not a unit check (use `verify-service`), and not the Pi deploy gate (`deploy-pi-host` runs its own `verify`).
- A `<sha>-dirty` revision means the build included uncommitted edits, so the commit alone does not pin what is running; use `--exact` or treat it as unknown.
- Memory notes and project-state lines saying "owed" go stale the moment another conversation deploys. Run this before repeating one.

## Scripts

- `.claude/skills/deploy-state/scripts/deploy-state.sh [--ref R | --pr N] [--exact] [--no-fetch] [host ...]` — step 1. Exit 0 with the report, 2 on a usage error or an unresolvable ref/host.
- `.claude/skills/deploy-state/scripts/deploy-state-lib.sh` — the commit-vs-ref classification, sourced by `deploy-state.sh` and by `fleet-status`; no step runs it directly.
- `.claude/skills/deploy-state/scripts/deploy-state.test.sh` — no args; hermetic (temp git repo, ssh shim). Run it after editing either script; no step calls it.
