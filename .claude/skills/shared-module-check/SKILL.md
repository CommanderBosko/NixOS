---
name: shared-module-check
description: Use this skill when the user asks "did this break other hosts", "check shared module impact", "does this break the laptop too", "cross-host check", or "verify this commonModules change". Forces a full all-hosts deep-eval sweep after editing a file shared across hosts, since a local dry-run silently verifies nothing about the other hosts.
---

# Shared Module Check

Catch cross-host breakage from editing a file shared across multiple NixOS hosts — a local `dry-run`/`flake-check` only exercises the host you're actually on and silently verifies nothing about the others. (Bucket: Verification)

## Why this exists

Make the cross-host sweep the default next step after any shared-file edit, not an optional afterthought — see `references/incidents.md` for the regressions that motivated it.

## Arguments

Parse from the user's request:

- **File/target** (optional) — a specific changed file to check directly, e.g. "does editing `modules/security.nix` break other hosts?". If given, use it directly in Step 2 and skip inferring from git. If omitted, resolve changed files from `git diff` per Step 1.

## Steps

### 1. Resolve which files changed

Run `git -C /home/bosko/NixOS diff --name-only` (uncommitted changes) — also check `git -C /home/bosko/NixOS diff --name-only HEAD~1` or a wider range if the user is asking about an already-committed change. If the user names a specific file directly, use that instead of inferring from git.

### 2. Check whether any changed file is shared

For each changed file, run:

```bash
bash /home/bosko/NixOS/.claude/lib/classify-shared-file.sh <file>
```

It reads `flake.nix` live and prints `SHARED: <reason>` or `LOCAL` — never hardcode a copy of the module lists yourself. A file counts as shared not just when it's listed inside the `commonModules`/`desktopModules` array bodies, but also when it's wired directly into 2+ hosts' own per-host module lists without going through either named array (e.g. `modules/desktop-environments/niri.nix`, pulled in via the `gamingModules` helper for `gaming`, `laptopModules` for `laptop`, and directly by `natalie-laptop`'s host block — none of which list it in `desktopModules`). A plain membership check against just the two named arrays misses exactly this case. It also counts `flake.lock`, anything under `dotfiles/` (Home Manager reaches every desktop host), and a `modules/` file imported by a shared module (one level, e.g. `modules/dms-shell.nix` via `niri.nix`); comment lines in `flake.nix` are ignored.

- **If nothing shared changed** (every result is `LOCAL`) — say so plainly and stop. No sweep needed; a local `nixos-dry-run` or `de-smoke-check` (for a DE module the classifier reports `LOCAL` because no host currently imports it at all) is the right tool instead.
- **If any changed file classifies as `SHARED`** — proceed to Step 3.

### 3. Run the sweep across every flake host

```bash
bash /home/bosko/NixOS/.claude/skills/deep-eval-check/scripts/deep-eval-check.sh
```

This deep-evaluates the full build graph of every host in `.flakeHosts` — not just a shallow "is it a derivation" check. Run it with the Bash tool's `timeout` set to 600000: the 120000 ms default is too short for every host (`deep-eval-check` itself says to allow 300000).

### 4. Report per-host PASS/FAIL

Same convention as `deep-eval-check`: PASS with the `.drv` path, or FAIL with the full error output verbatim (don't summarize away the exact broken line).

### 5. On any FAIL, check for a channel/arch availability gap first

All hosts track the same `nixpkgs-unstable`, but not the same architecture — read each host's `arch` field from `.claude/hosts.json` live rather than assuming a fixed split; host/arch membership has changed before (see `references/incidents.md`). A failure on one host that the others pass is therefore either a host-specific module or option problem, or an availability gap: a package that exists on x86_64 but is unsupported on aarch64 (it can surface as an unsupported-platform error, not only `undefined variable`). A channel gap is also possible if some host is on a different channel again (the original case, from when a stable-channel `aarch64-linux` host was in the fleet, is in `references/incidents.md`). Either way the package or option that is missing on one platform or channel breaks that host specifically, and nowhere else.

If the error is `undefined variable '<pkg>'` (or similarly, a missing attribute) on a single host that sits on a different channel or architecture from the passing hosts — this is almost certainly the availability gap, not a real bug. The fix: gate the reference on the package's actual existence rather than hardcoding it:

```nix
pkgs.lib.optional (pkgs ? <attrName>) pkgs.<attrName>
```

This self-heals once the package lands on the older channel — no manual re-edit needed. The former `rtk` guard in `modules/claude-code.nix` was the precedent (removed 2026-11-03 with the stable-channel host; history: `references/incidents.md`). If a hook or config elsewhere *uses* the gated package (e.g. a script that shells out to it), gate that reference too, the same way — an ungated caller will fail at runtime even if the package reference itself is fixed.

If the failure isn't an availability gap (a real syntax error, a genuinely broken option, an assertion failure), diagnose it normally — don't force the availability-gap explanation onto an unrelated bug.

### 6. Don't clear the change until every host passes

Re-run Step 3 after any fix. Only report the change as safe to commit/dry-run/rebuild once every host in `.flakeHosts` PASSes.

## Report

Tell the user:
- Which file(s) triggered the check (or that none did, and the sweep was skipped)
- The per-host PASS/FAIL table
- If a fix was suggested or applied, one line pointing at the `pkgs ? <attrName>` guard pattern and which files it touched

## Scripts

- `.claude/lib/classify-shared-file.sh <file>` — read-only classifier (Step 2). Reads `flake.nix` live and prints `SHARED: <reason>` or `LOCAL`; shared by `ship-nix-change` too so the classification logic only lives in one place.

## Key facts

- Read-only through Step 4 — evaluation only, never builds or activates. Step 5's fix (if needed) is the only step that edits files.
- This is the shared-file counterpart to `de-smoke-check` (unwired DE modules) and the mandatory pre-`fleet-rollout` gate that `deep-eval-check` already documents — this skill just adds the trigger discipline of *always* reaching for the all-hosts sweep specifically when a shared file changed, instead of leaving that judgment call to memory.
- Working directory: `/home/bosko/NixOS`.

## Gotchas

- Why Step 2 routes through `classify-shared-file.sh` instead of a plain array-membership check: see `references/incidents.md`.
