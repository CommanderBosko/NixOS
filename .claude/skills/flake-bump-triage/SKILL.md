---
name: flake-bump-triage
description: Diagnose a flake input bump that evaluates but fails to build on this repo, and get the tree building again. Use when the user says "the flake bump broke the build", "why does the update not build", "triage this bump", or "roll back nixpkgs" (the flake lock, not a booted generation - that is /rollback).
---

# Flake Bump Triage

Find what a flake input bump broke, who needs it and whether upstream knows, then fix it on a branch with a PR. (Bucket: Orchestration)

Bad bumps come from `flake-update-verify` and `bump-input`. A bump that fails to **evaluate** is not this skill's case.

## Arguments

- **input** (optional): the flake input to blame, e.g. `nixpkgs`. Default: work it out from what moved in the last bump.

Run every command from the repo root, `/home/bosko/NixOS`.

## Steps

1. **Find the bump.** `git log --oneline -5 -- flake.lock`, then `.claude/lib/flake-lock-diff.sh <bump>^` to see which inputs moved.

2. **Build every desktop** with the shared build gate (hosts from `.claude/hosts.json`, `--keep-going`):
   ```bash
   bash .claude/lib/build-desktops.sh
   ```
   Run it as a background command and wait: a cold build runs far past the 10-minute tool timeout. Its first line names the full log. On `BUILD PASS`, say the tree builds, ask which command and host failed for the user, and stop.

3. **Read the failures** from that log:
   ```bash
   bash .claude/skills/flake-bump-triage/scripts/failure-report.sh <log>
   ```
   For each derivation that failed itself (not "dependency failed") it prints the hosts that need it, the log's error lines and tail, direct referrers, and the `nix why-depends` chain. From the chain, name the **configured** package or option that pulls it in (`git grep -n <name> -- '*.nix'`). If the excerpt does not show a cause, read `nix log <drv>` itself. Exit 1 with an evaluation error in the log tail: not this skill's case.

4. **Search upstream.**
   ```bash
   bash .claude/skills/flake-bump-triage/scripts/upstream.sh search <pname> [<pname|error string>...]
   bash .claude/skills/flake-bump-triage/scripts/upstream.sh pr <number>...
   ```
   `pr` says whether a merged fix has reached `nixos-unstable`: one merged into `staging` has not. "No report found" is a finding, not proof there is none.

5. **Report, then ask.** First print a table in text: failed package, cause, what pulls it in, hosts, upstream status. Then offer via **AskUserQuestion**, recommended first:
   - **Lock-only rollback** of the input to the last good rev: several failures, or no fix in the channel yet. Run `bash .claude/skills/flake-bump-triage/scripts/rollback-input.sh <input>` (read-only) first and name the rev in the option. "Previous" is only presumed good: step 7 proves it.
   - **Narrow override** of the one package: e.g. a single broken test or check phase, or a known patch.
   - **Drop the package**: it is optional and the user can live without it for now.

   If a fix is already in the channel, say so: moving the input forward (`bump-input`) may beat all three.

6. **Apply on a branch.** Bump already on `main`: `git fetch && git switch -c fix/<slug> --no-track origin/main`. Bump still on an open PR: fix it on that branch.
   - Rollback: `bash .claude/skills/flake-bump-triage/scripts/rollback-input.sh <input> --apply --reason "<what failed>"`. It checks the lock node matches the old one and records the pin in `.claude/temp-pins`. The next `nix flake update` lifts it.
   - Override: smallest change that works (`overrideAttrs`, `doCheck = false`, or a dedicated input as in `/pin-input`), with a comment giving the reason and removal condition.
   - Drop: remove it from every host or module that lists it.

7. **Verify by building**: rerun step 2 until `BUILD PASS`. Evaluation is not enough, and PR CI only evaluates. New failures can appear here (`--keep-going` never reaches what sits above a failed derivation): go back to step 3. A lock rollback also moves `famdash` and `pi-hole`; say so, and leave their builds to `deploy-pi-host`.

8. **Record the pin** (rollback or override only) under `## CURRENT` in the pinned-packages registry, `memory/project_pinned_packages.md` under the directory printed by `~/.claude/skills/lib/find-transcript-dir.sh /home/bosko/NixOS`: date, mechanism, rev, what failed, upstream links, removal condition. Update its line in `MEMORY.md`.

9. **Land.** Commit only the files you changed (`flake.lock` with `.claude/temp-pins`), push, and `gh pr create` with the failure table and the desktops that built. Do not merge: that is the user's call (`/land-prs`).

Report: what failed and why, the fix chosen, which hosts built, the PR link, and how the pin gets lifted.

## Scripts

- `.claude/lib/build-desktops.sh` (shared): build every desktop toplevel. Steps 2 and 7.
- `scripts/failure-report.sh BUILD_LOG`: root failures, log excerpts, referrers and why-depends chains. Step 3.
- `scripts/upstream.sh search|pr`: nixpkgs PR/issue search, and whether a PR's merge is in the channel. Step 4.
- `scripts/rollback-input.sh INPUT [--apply --reason TEXT]`: print, or lock, the newest older rev in the lock history. Steps 5 and 6.
- `scripts/flake-bump-triage.test.sh`: tests for the three scripts here, with stubbed `nix` and `gh`.
