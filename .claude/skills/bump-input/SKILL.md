---
name: bump-input
description: Triggers when user says "bump an input", "bump <input>", "update just nixpkgs", "update one input", "bump financeguru", "update a single flake input", or "move <input> to latest". Bumps a single named flake input to its latest upstream revision, shows the lock diff, and builds every desktop host before the bump may be committed — without touching the other inputs.
model: haiku
version: 0.3.0
---

# Bump Single Flake Input

Bump exactly **one** named flake input for `/home/bosko/NixOS` to its latest upstream revision and show what changed. This is the single-input counterpart to `/update` (all inputs) and the opposite of `/pin-input` (hold an input back). Do not commit or activate automatically — leave those to the user. A bump may only be committed after every desktop host has built with it (Step 5).

(Bucket: Data Enrichment — pulls the latest upstream revision of one input in.)

## Arguments

This skill is driven by a single input:

- **input name** — the root flake input to bump (e.g. `nixpkgs`, `financeguru`, `dms`). If supplied in the user's prompt, match it case-insensitively against the live input list (Step 1) and skip the question. If omitted, ask which input via the AskUserQuestion tool, offering up to four live input names as options (see Step 1 for the cap).

## Step 1 — Resolve which input

The root inputs live in `flake.nix`. List them live rather than trusting a hardcoded list, using
the shared helper's `--names` mode (also used by `/pin-input`):

```bash
/home/bosko/NixOS/.claude/lib/show-pin-state.sh --names
```

- If the user named an input (e.g. "bump financeguru"), match it case-insensitively against that list and use the exact node name.
- If they didn't name one, ask which to bump via the **AskUserQuestion tool**. The live list has about 12 names but the tool takes at most 4 options, so offer the 4 likeliest, recommended first (`nixpkgs` if it is in the list, then `home-manager`, `dms`, `sops-nix`, where present), and list every other live name in the question text so the user can type one via **Other**.
- If the named input isn't in the list, say so and show the available names — do not guess.

Note: inputs with `inputs.nixpkgs.follows = "nixpkgs"` (e.g. `home-manager`, `sops-nix`) track `nixpkgs`'s revision. Bumping `nixpkgs` moves what those inputs see; bumping a follower on its own only moves that follower's own sources. Mention this when the user bumps `nixpkgs`.

## Step 2 — Snapshot the baseline

```bash
git -C /home/bosko/NixOS diff flake.lock
git -C /home/bosko/NixOS log --oneline -1
cp /home/bosko/NixOS/flake.lock <scratchpad>/flake.lock.pre-bump
```

`<scratchpad>` is your session scratchpad directory; the copy is what Step 5 restores on a failed build. If `flake.lock` already has uncommitted changes, tell the user before proceeding — the post-bump diff will include those too.

## Step 3 — Bump the one input

```bash
nix flake update <name> --flake /home/bosko/NixOS
```

Always pass `--flake /home/bosko/NixOS`; never rely on cwd, since this skill may be invoked from anywhere. This resolves the input's original URL to its latest upstream rev and rewrites only that input's node in `flake.lock`.

If the command fails (network error, evaluation error), show the full output and stop — do not proceed to the diff.

## Step 4 — Show the diff

Run the shared lock-diff script and present its output:

```bash
/home/bosko/NixOS/.claude/lib/flake-lock-diff.sh
```

Because only the one input was bumped (assuming the lock was otherwise clean — see Step 2), the script prints a single aligned line for it:

```
  financeguru   a1b2c3d4 -> e5f6a7b8   (2026-06-23)
```

The line format is `<name>  <old8> -> <new8>  (<YYYY-MM-DD from new lastModified>)`.

If the script prints `flake.lock unchanged.`, tell the user:

> <name> was already at its latest revision — flake.lock was not modified.

Then stop: there is nothing to build.

## Step 5 — Build gate (required before any commit)

Eval checks cannot see a package that fails to compile, so build every desktop host's toplevel:

```bash
bash /home/bosko/NixOS/.claude/lib/build-desktops.sh
```

Run it as a **background command** (Bash `run_in_background: true`) — a cold build runs far past the 10-minute tool timeout — and wait for the completion notification before going on.

- **Exit 0 with a final `BUILD PASS` line:** go to Step 6.
- **Anything else** (`BUILD FAIL`, timeout, killed task, no final line): the bump must not be committed. Restore the lock with `cp <scratchpad>/flake.lock.pre-bump /home/bosko/NixOS/flake.lock`, report the failing packages and the log path, and stop.

## Step 6 — Remind of next steps

Only after `BUILD PASS`, close with:

> When you are ready:
> - Run `/nixos-dry-run` to preview what the bumped input would change on this host.
> - Run `/git-commit` to commit the updated `flake.lock`.

Do not run either automatically.

---

## Shared scripts

- The lock diff is rendered by `/home/bosko/NixOS/.claude/lib/flake-lock-diff.sh`, shared with `/update` and `/pin-input`. It diffs the committed `flake.lock` against the working tree (optional `$1` git ref overrides the OLD side) and prints aligned `name  old8 -> new8  (date)` lines, or `flake.lock unchanged.`. Do not hand-roll the rev/date parse — call the script.
- The input list is rendered by `/home/bosko/NixOS/.claude/lib/show-pin-state.sh --names`, shared with `/pin-input` (which also uses its default table mode). Do not hand-roll the `nix flake metadata` parse — call the script.

## Key constraints

- Bump exactly one input. To bump everything, that's `/update`; to hold one back, that's `/pin-input`.
- Always use `--flake /home/bosko/NixOS` — never rely on cwd.
- Never edit `flake.nix` — only `flake.lock` changes.
- Do not auto-commit or `git add`, and never activate (`nh os boot|switch`, `nixos-rebuild`) — suggest, don't invoke. The Step 5 build is the only build this skill runs.
- Never commit, or suggest committing, a bump that has not passed Step 5 — even if the request said "bump and commit".
- No `Co-Authored-By` trailer here — that belongs only in commit messages.
- When bumping `nixpkgs`, note the inputs with `inputs.nixpkgs.follows` in `flake.nix` (grep it; currently home-manager, sops-nix — verify) — they move with it.

## Gotchas

- **Eval passing proves little** (proven 2026-12-25): bump #258 passed CI, `flake check` and deep eval and built on no desktop; #259 rolled it back. Don't swap Step 5 for a dry-run or eval.
- **`nix flake lock --update-input <name>` no longer exists** (observed 2026-07-02): current nix rejects both `--update-input` (removed deprecated alias) and `--flake` on that subcommand. Step 3 above already uses the correct replacement (`nix flake update <name> --flake /home/bosko/NixOS`) — if this alias ever resurfaces in Step 3, that's the fix.
