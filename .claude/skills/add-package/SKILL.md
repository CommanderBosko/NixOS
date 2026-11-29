---
name: add-package
description: Triggers when user says "add a package", "install a package", "add X to my system", "add X to gaming/laptop/natalie-laptop", "add package", or "install X". Interactively adds a package to the correct location in the repo — either a host's system packages or a user's Home Manager packages — then reminds the user to dry-run and commit.
model: haiku
version: 0.2.0
---

# Add Package Workflow

Add a package to the correct location in this NixOS repo. Follow every step in order. Do not make any edits until Step 4.

## Arguments

Parse from the user's request:

- **`<package>`** (required) — the `pkgs.*` attribute name, e.g. `ripgrep`, `kdePackages.kcalc`. If the user gave a plain English name, confirm the nixpkgs attribute before proceeding.
- **`<host>`** (optional) — one or more of the `.flakeHosts` in `.claude/hosts.json`, or `all`. If omitted, ask in Step 1.
- **tier** (optional) — the destination tier: **System**, **User (bosko)**, or **Home Manager (shared)**. If omitted, ask in Step 1.

## Step 1 — Gather information

Ask the user the following questions. You may batch them into a single message. Do not proceed to Step 2 until you have answers to all three.

**Required:**

1. **Package name** — The `pkgs.*` attribute name (e.g. `ripgrep`, `kdePackages.kcalc`). If the user gave a plain English name, confirm the nixpkgs attribute before proceeding — you can reason from your knowledge of nixpkgs or ask the user to verify with `nix search nixpkgs <name>`.

2. **Which host(s)** — One or more of the `.flakeHosts` in `.claude/hosts.json`, or `all` (meaning every host). If the user said "my system" or gave no host, assume their current machine context if obvious; otherwise present this pick via the **AskUserQuestion tool** with `multiSelect: true` and one option per flake host (`.flakeHosts` in `hosts.json`, enumerated live) rather than free-form prose. Selecting every host means `all`. Check the live `.flakeHosts` count in `.claude/hosts.json` against the AskUserQuestion tool's four-option limit: with four or fewer hosts, give one option per host; if it exceeds four (as it currently does), offer the first four and name the rest in the question text so the user can type one via **Other**. If the user already named a host in their request, skip the question.

3. **System-level or user-level** — One of:
   - **System** — goes in `environment.systemPackages` in the host's `environment.nix`. Available to all users on that host.
   - **User (bosko)** — goes in `users.users.bosko.packages` in `modules/users.nix` (bosko's block has no `packages` attribute yet — Step 4 creates it). Personal package for bosko only, applies on all hosts, since `users.nix` is in `commonModules`.
   - **Home Manager (shared)** — goes in `home.packages` in `dotfiles/common/configs/home.nix` (that file currently has no `home.packages` block — add one). Managed by HM; applies to both `bosko` and `natty` on all desktop hosts.

   Note: a non-desktop host (`"desktop": false` in `.claude/hosts.json`) would not run Home Manager — only the **system** option applies to it.

   If the user did not already indicate the tier in their request, present this pick via the **AskUserQuestion tool** with these three options (**System**, **User (bosko)**, **Home Manager (shared)**) rather than free-form prose. If the chosen host is a non-desktop host, only **System** applies — skip the question and use System. If the user already specified the tier, skip the question.

## Step 2 — Determine the correct file and list

Based on the answers from Step 1, resolve the exact file path and the list to modify:

| Destination | File |
|---|---|
| System packages — any host | the host's `envFile` in `.claude/hosts.json` → `environment.systemPackages` (`hosts/<host>/environment.nix`) |
| User packages — bosko | `modules/users.nix` → `users.users.bosko.packages` (attribute not present yet — create it) |
| HM packages — shared | `dotfiles/common/configs/home.nix` → `home.packages` (block not present yet — create it) |

Resolve the system-package file by reading `.hosts.<host>.envFile` from `.claude/hosts.json` (the
source of truth) rather than assuming a path — that's what keeps this from drifting.

**bosko's `packages` attribute doesn't exist yet.** In `modules/users.nix` only natty's block has
one (`packages = [ ];`, after `openssh.authorizedKeys.keys`); bosko's block has none, and
`modules/home-manager.nix`'s bosko entry only imports HM config files, no package list. Create it
inside `users.users.bosko`, in the same position as natty's (after `openssh.authorizedKeys.keys`):
`packages = with pkgs; [ <package> ];` — `users.nix` already takes `pkgs` as an argument. Because
`users.nix` is in `commonModules`, this list is built on every flake host, so the package must also
exist for each host's `arch` (`.hosts.<host>.arch` in `.claude/hosts.json`); if it doesn't,
say so and suggest the System or HM tier instead.

**The HM path also needs `pkgs` in `home.nix`'s arguments.** `dotfiles/common/configs/home.nix` opens
with `{ config, ... }:` and never mentions `pkgs`, so a bare `home.packages = with pkgs; [ ... ];`
fails evaluation with `undefined variable 'pkgs'`. When creating the block, change the header to
`{ config, pkgs, ... }:` in the same edit (Home Manager passes `pkgs` to every module, so nothing else
needs wiring) and show that header change to the user in Step 3 alongside the new block.

If the user said "all hosts", the package must be added to each flake host's `envFile` individually. Consider whether a shared location would be more appropriate and mention it.

All paths above are relative to `/home/bosko/NixOS`.

## Step 3 — Show the current list and proposed addition

Read the target file(s). Show the user:

1. The current `with pkgs;` list (just the list, not the entire file).
2. The same list with the new package inserted in **alphabetical order**.

State clearly where the package will be inserted. Do not write anything yet.

If the `home.nix` file does not yet have a `home.packages` block, show the block that will be added, plus the `{ config, pkgs, ... }:` header change that gives it `pkgs` (see Step 2). Likewise, if bosko's block in `modules/users.nix` has no `packages` attribute, show the attribute that will be added.

Ask the user to confirm via the **AskUserQuestion tool**, with one option `Confirm` (make the edit) and one option `Cancel` (make no change), rather than free-form prose. Do not proceed to Step 4 until the user selects `Confirm`.

## Step 4 — Make the edit

After the user confirms, use the Edit tool to insert the package in the correct location. Follow these rules precisely:

- Packages within a `with pkgs;` list must be kept in **alphabetical order**. Insert the new entry in the correct sorted position.
- Packages with namespace prefixes sort on the full string (e.g. `kdePackages.kate` sorts as `k`; compare the full attribute path character-by-character).
- Use **2-space indentation** matching the surrounding code.
- Do not remove or reorder any existing packages.
- Do not add comments unless the existing list uses inline comments consistently.
- Do not change anything else in the file.

If adding to multiple hosts, edit each file in sequence, confirming each looks correct before moving to the next.

## Step 5 — Remind the user to test and commit

After all edits are made, output exactly this reminder (substituting the real host name(s) if known):

```
Changes written. Next steps:

1. Dry-run to check for evaluation errors:
   /nixos-dry-run

2. If the dry-run looks good, commit:
   /git-commit
```

Do not rebuild. Do not stage files. Leave both of those to the user's own workflow.

---

## Key constraints

- Never use `git add` — leave staging entirely to the `/git-commit` skill.
- Never run `nh os boot` or `nixos-rebuild` — leave that to the user.
- A non-desktop host (`"desktop": false`) would be headless; never suggest HM or user packages for it.
- Check each target host's architecture (`.hosts.<host>.arch` in `.claude/hosts.json`) — for a non-`x86_64-linux` host, only offer packages that are likely available for that architecture.
- `natty` has their own entry in `users.users.natty` in `modules/users.nix` (wheel access, personal `packages` list) alongside the HM shared list (`home.nix`) — both destinations are valid for `natty`.
- If the package name is ambiguous (e.g. `discord` vs `vesktop`), note the distinction briefly.
- If the package may require `nixpkgs.config.allowUnfree = true` (already enabled globally in this repo via `nix.nix`), no action is needed — just proceed.
