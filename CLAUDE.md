# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## /init Also Runs claude-rules

Whenever `/init` is run in this repo, invoke the `claude-rules` skill immediately after `/init` finishes generating or updating `CLAUDE.md` — don't treat `/init` as done until that check has run. This ensures the seven standing rules below are present (and restored if `/init`'s own pass ever stripped or reworded them) every time `/init` touches this file.

## Skill Awareness

If you notice you've performed the same multi-step task twice in a session — or a task's complexity and repeat potential clearly outweigh the setup cost of building a skill for it — proactively offer to create one. Say something like: "I've done this a few times now — want me to create a skill so you can invoke it with a single phrase?" If the user agrees, invoke the `new-skill` skill to build it interactively. Prefer project-local scope for NixOS-specific workflows, global scope for general-purpose utilities.

## Scope First (Interview)

Use the `/interview` skill to pin down the real goal with me before starting work whose scope or target is genuinely unclear — don't build against a guessed-at understanding of the request when guessing wrong would mean redoing the work. Skip it when the ask is already concrete (a single, already-diagnosed fix, a narrowly-scoped request) — a few blocking clarifying questions are enough there. When you do run it, surface the unknowns, confirm scope and constraints, and only proceed once the target is clear. Do this in tandem with the Verification Plan below: the interview establishes *what* we're building and how we'll know it's done, and the verification plan establishes *how we'll prove* it works. Lay out both together, up front, before touching the config. All interview questions and decision confirmations go through the **AskUserQuestion** tool (see Ask via AskUserQuestion below), not plain-text prose.

## Verification Plan

Before you do any work, state up front how you'll verify it — the checks you'll run and how you'll confirm each part actually works before calling it done. (`/verify` is a user-only slash command: never call it via the Skill tool, state the plan in prose.) A one-line plan is enough for a small, single-file change. For changes to this repo that usually means a `nh os boot /home/bosko/NixOS --dry` (or `flake-check`) to prove the config still evaluates, plus whatever host-specific check applies (service status, journal logs, a rebuild on the affected host). Lay out the plan with the work, not after it.

## Parallelize with Sub-Agents

**This rule is your standing authorization to spawn sub-agents — you do not need to ask first.** Once scope and the verification plan are set, before starting any task with more than one independent part, stop and run a parallelization check. This is a required step, not an aspiration: ask "Can I split this into pieces that don't depend on each other's output?" If yes, spawn one sub-agent per piece in a single message and let them run concurrently.

Each spawned sub-agent must stay strictly inside the piece it was assigned — the exact file list or task boundary given in its prompt — and must not wander into a sibling agent's piece or the synthesis step reserved for you. A sub-agent that does more than its assigned slice (e.g. re-reading files assigned to another agent, or drawing conclusions across the whole task instead of just its piece) has gone out of scope, not "being extra helpful" — treat that as a bug to correct, the same way you would a wrong file edit.

Trigger parallelization whenever you hit any of these:
- About to research, search, or read across 2+ areas of the tree that don't depend on each other.
- About to scaffold or draft 2+ files/modules whose *contents* don't reference each other (e.g. separate DE modules, changes across multiple hosts).
- You catch yourself planning "do A, then B, then C" where B doesn't need A's result.

Reserve serial work for genuine dependencies — e.g. a new module and the `flake.nix` line that imports it, or a module plus the `environment.nix` that configures it, are coupled, so keep them together. When the pieces are independent, default to fanning out breadth-first; state in your plan which pieces run in parallel and why.

## Use Existing Skills First

Before doing a task by hand, check whether an existing skill already covers it and invoke it instead of improvising — this repo ships many task-specific skills under `.claude/skills/` (project-local) and `dotfiles/bosko/claude/skills/` (global); check those directories rather than assuming from memory, since the roster changes over time. Prefer them over ad-hoc steps so the agreed, repeatable workflow is followed. If you find yourself doing the same multi-step task a second time and no skill exists, offer to create one (see Skill Awareness above).

## Ask via AskUserQuestion

When you need a decision, choice, or clarification from the user — not just information you can look up yourself — use the **AskUserQuestion** tool rather than asking in plain text. Phrase it as 2-4 concrete options (with a recommended one first); when the answer could be open-ended, the tool's built-in "Other" choice covers free text. This keeps answers structured, makes trade-offs explicit, and avoids an answer getting buried in prose. Reserve plain-text questions for genuinely open, generative prompts where no sensible options exist yet (e.g. "describe the project in your own words"). Before calling the tool on a non-obvious choice, write each option's trade-off and your recommendation in a few lines of text so the options explain themselves, and don't build follow-up prompts or placeholders from an option the user didn't pick.

## Read Everything Before Editing

Before changing anything, list every file you'll need and read them in one pass. Then make all edits, then run the validation tests.

## Stay Inside the Project

Work freely inside this project's directory (the git root, or the directory the session was launched from) and its children — read, edit, create and run commands there without asking. Treat everything outside it as off-limits until the user says yes: ask before reading, writing, moving or deleting anything elsewhere, including through a shell command, a script or a sub-agent, and if the answer is no, don't get the same result another way. Always fine without asking: `/tmp`, `~/.claude` (memory, skills, session history — but its `settings*.json` still needs a yes), and read-only access to `/nix/store`. Sub-agents get the same boundary, so name the project directory in each sub-agent's prompt.

## Editing Claude Skills

Editing a global Claude skill (`dotfiles/bosko/claude/skills/`)? See `new-skill`'s `references/write-global-hm-managed.md` for the symlink/rebuild mechanics — never edit `~/.claude/skills/` directly, it's a read-only store symlink.

## Common Commands

```bash
# Stage a rebuild for next boot (activate by rebooting)
nh os boot /home/bosko/NixOS

# Dry-run (see what would change without applying)
nh os boot /home/bosko/NixOS --dry

# Update all flake inputs
nix flake update

# Garbage collect old generations (keeps 3 builds)
nh clean all --keep 3
```

These are also available as shell aliases when running as bosko: `rebuild-boot`, `rebuild-switch`, `dry-run`, `update`, `cleanup`.

## Commit Style

Conventional commits: `type(scope): short description` — lowercase after the colon, no trailing period, under 72 characters, focused on what changed and why.

- **Types:** `feat`, `fix`, `refactor`, `chore`, `docs`, `style`, `test`, `perf`
- **Scopes:** the affected area of the repo — e.g. `gaming`, `laptop`, `security`, `skills`, `vpn`, `memory`, `flake`, `shell`, `users`. Use the most specific scope that fits; if several unrelated scopes are touched, pick the dominant one or drop the scope.
- Session closes use `chore(session): end-of-day close YYYY-MM-DD — <brief summary>`.

## Architecture Overview

Single-flake NixOS config for five hosts: the desktops `gaming`, `laptop` and `natalie-laptop`, plus the Raspberry Pi 4 hosts `famdash` and `pi-hole`. Shared system modules live under `modules/` (including `desktop-environments/`, the swappable DE modules); shared Home Manager configs under `dotfiles/` (`common/` shared by both users, `bosko/` for bosko-only HM config including the Claude skill sources); host-specific files under `hosts/<hostname>/` (`hardware-configuration.nix`, `environment.nix`, `networking.nix`, plus any host-only services). Run `ls modules/ dotfiles/ hosts/` for the current contents rather than trusting a stale tree here.

### Module Composition

`flake.nix`'s `mkSystem` helper (also exported as `lib.mkSystem`) builds each host from `{ name, system ? x86_64-linux, nixpkgs ? nixos-unstable, modules }`: it sets `networking.hostName` and injects the shared `specialArgs`, so each host entry in `flake.nix` holds only its unique module list. Module lists compose in layers:

- **`commonModules`** — what every host needs: base system config, security hardening, secrets (sops)
- **`desktopModules`** — `commonModules` plus what a desktop host needs: home-manager, flatpak, and the shared desktop apps and services; used by gaming, laptop, and natalie-laptop
- Each host then adds its own desktop environment, hardware config, `environment.nix`/`networking.nix` (host-specific extras only), any host-only modules, and its `system.stateVersion` — **frozen at install time, never bump it on upgrades.**

**`flake.nix` is the source of truth for the exact contents of both lists and for what each host adds — read it instead of copying module names into docs** (an enumerated copy of `desktopModules` here already drifted once, still listing a module that had been commented out). GPU-driver and other single-host modules are imported explicitly per host rather than via `desktopModules`, so one host (e.g. gaming when its AMD card is installed) can drop or swap one independently.

### Key Patterns

- `nix-ld` is enabled on every desktop host (via `modules/development.nix`) so the native Claude Code build runs; only gaming adds the extra game/GUI library list (`modules/gaming.nix`).
- **DE smoke checks**: `lib.deSmoke` in `flake.nix` exposes the laptop config with each DE module swapped in, so CI's weekly `de-smoke` job can deep-evaluate DE modules that no host currently imports — this is what keeps unused DE modules from rotting silently.
- Both `bosko` and `natty` import the same `dotfiles/common/configs/home.nix`; per-user package/state differences (auto-login, extra packages, stateVersion) live in `modules/users.nix` and `home-manager.nix`, not in the shared HM config.

### Security Module (`modules/security.nix`)

Part of `commonModules` (applies to all hosts): AppArmor, Linux audit daemon, PAM wheel-group enforcement, kexec/kernel-image protection, full ASLR. Current workarounds for nixpkgs/AppArmor bugs are documented as comments directly in that file — read them there rather than here, since this doc drifts out of sync with the actual fix faster than the source does.

### Adding a New Desktop Environment

Adding a new DE? See `new-module`'s `references/adding-a-de.md` — a plain dry-run won't verify a module no host imports yet; that's what `de-smoke-check` is for.
