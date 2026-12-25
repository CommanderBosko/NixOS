---
name: flake-update-verify
description: Update flake inputs, prove the result still evaluates and every desktop host builds, then commit and push the flake.lock bump WITHOUT applying it — restoring the previous lock if the update breaks eval or the build. Self-orchestrating loop. Use when the user says "/flake-update-verify", "run flake-update-verify", "update and verify the flake", or "bump inputs and check".
---

# Flake Update Verify — Loop

> ## ⚙️ Loop Training Mode: **OFF**
> Flip this toggle by changing the line above to `ON`. It changes how steps 1-5 run —
> **step 6's commit gate below is mandatory in both modes, never skippable.**
>
> **When OFF (default):**
> - Run steps 1-5 **autonomously**, no pauses.
> - Still run **every done-rule check** and still respect the **retry cap**.
> - Use for unattended/`/loop`-scheduled runs — the only interactive moment on the success
>   path is the step 6 commit gate (a dirty tree at step 2 also stops to ask).
>
> **When ON:**
> - Pause at **every step 1-5** and wait for my explicit approval before continuing.
> - **Skip** any step that already passes its done-rule (don't redo finished work).
> - Only **re-run steps that fail** their done-rule.
>
> **Mandatory commit gate (both modes):** before step 6 runs, always stop and show me a
> summary — per-input old→new revs, the eval and build verdicts, what step 6/7 are about to do — and
> wait for explicit approval. This is not skippable by a pre-approved/"do the whole thing"
> invocation; only applies on the success path (nothing to gate on "Nothing to do" or
> "Reverted", since there's nothing to commit).
>
> **Retry cap:** 3 attempts per failing step, then stop and report.

## Arguments

None — this skill takes no user-supplied arguments.

## Goal

Bump all flake inputs in `/home/bosko/NixOS`, prove the updated `flake.lock` still
evaluates cleanly **and really builds on every desktop host**, and **commit the lock bump**
with a readable change summary — but **never** activate it (no `switch`/`boot`). If the
update breaks evaluation or the build, restore the previous `flake.lock`.

## Overall done-rule

At end of run `flake.lock` is either a new lock that **evaluates and builds** or the previous
one, and exactly one of:
- **Updated:** inputs changed, `flake-check` and `deep-eval-check` pass, every desktop host
  **builds**, and the `flake.lock` bump is committed **and pushed** to the remote (no
  `switch`/`boot` performed); **or**
- **Nothing to do:** `nix flake update` produced no `flake.lock` change; **or**
- **Reverted:** the update broke eval or the build and `flake.lock` was restored to its
  previous state — with the offending input (and failing package) named in the report.

Applying the update is explicitly **out of scope** — that's `/fleet-rollout`.

## Steps

For each step: read its done-rule FIRST. In Training Mode ON, if the done-rule already
passes, skip the step and tell me. Otherwise run it; if it fails, retry up to the cap,
then stop and report which step blocked. Regardless of mode, step 6 always waits for
explicit approval first — see the commit gate above.

1. **Load carry-forward memory** — read the most recent `memory-*.md` in
   `.claude/loops/flake-update-verify/` and apply its "Remember next run" notes (e.g. an
   input known to break, a pin to respect).
   - Done-rule: latest memory file read (or confirmed none exists).

2. **Pre-flight: clean working tree** — so the only change after the update is
   `flake.lock`. Run `git -C /home/bosko/NixOS status --porcelain`.
   - Done-rule: output empty. If dirty, stop and use the **AskUserQuestion** tool with
     options **Commit first** (hand off to `git-commit`, then re-check), **Stash first**
     (`git -C /home/bosko/NixOS stash push -u -m "flake-update-verify-<ts>"`, then re-check),
     and **Abort** — don't ask in free prose, and do NOT update on top of unrelated changes.
     The stash stack is shared across worktrees and sessions, so never bare `git stash` /
     `stash pop`: right after pushing, capture the entry's SHA from
     `git -C /home/bosko/NixOS stash list --format='%H %gs'` (match the tag); once the Verification plan
     passes, restore with `git -C /home/bosko/NixOS stash apply <sha>`, then drop that entry
     (re-find its current `stash@{n}` by tag first).

3. **Snapshot the current lock** — capture the pre-update lock for a clean restore path:
   note it is recoverable via `git -C /home/bosko/NixOS checkout -- flake.lock` (the tree
   is clean per step 2, so git is the source of truth).
   - Done-rule: `flake.lock` is tracked and committed (so checkout can restore it).

4. **Update inputs** — invoke the `update` skill (`nix flake update`) and capture its
   readable summary of what changed in `flake.lock`.
   - Done-rule: `nix flake update` exits 0. If `git status --porcelain flake.lock` is
     empty afterward, there were **no updates** → record "Nothing to do" and jump to the
     report (overall done-rule satisfied).

5. **Verify the updated lock evaluates and builds** — invoke the `flake-check` skill
   (`nix flake check`) to evaluate ALL host configs against the new inputs, then invoke
   the `deep-eval-check` skill to deep-evaluate every host's actual build graph (a
   shallow `flake-check` pass alone is not sufficient — see Gotchas). Once both pass, **build**
   every desktop host's toplevel (eval cannot see a package that fails to compile):
   ```bash
   bash /home/bosko/NixOS/.claude/lib/build-desktops.sh
   ```
   Run it as a **background command** (Bash `run_in_background: true`): a cold build runs far
   past the 10-minute tool timeout. Wait for the completion notification, then read its output;
   don't poll, and don't start step 6 while it runs.
   - Done-rule: `flake-check` completes with no evaluation errors AND `deep-eval-check`
     reports PASS for every host AND `build-desktops.sh` exits 0 with its final `BUILD PASS`
     line. A timeout, a killed task or a missing final line is **not** a pass.
   - **On failure:** restore the lock with `git -C /home/bosko/NixOS checkout -- flake.lock`,
     identify which input bump broke it (the failing derivations in the build log; bisect or
     inspect the diff), record "Reverted", and stop. Do NOT commit. Retry (before restoring)
     only for a transient failure such as a download error, never for a compile or hash error. (If I want to keep most updates, `pin-input` can hold back
     just the offender — mention it, don't run it.)

6. **Gate, then commit the lock bump (success path only)** — on clean `flake-check` +
   deep-eval + build, first stop and confirm via **AskUserQuestion**: show the per-input old→new
   summary and the eval and build verdicts, and ask whether to proceed with commit+push. This gate
   runs every time on the success path, in both Training Mode ON and OFF, regardless of
   whether the invocation otherwise pre-approved the whole flow. On approval, commit ONLY
   `flake.lock` via the `git-commit` skill with a conventional message like
   `chore(flake): bump inputs <YYYY-MM-DD>` summarizing the changed inputs in the body.
   - Done-rule: I approved via AskUserQuestion, then `git log -1 --name-only` shows a new
     commit touching `flake.lock` and the working tree is clean again. **No `switch`/`boot`
     was run.**

7. **Push the commit (success path only)** — after a successful commit, push the bump to
   the remote via the `git-push` skill so the lock change lands on GitHub. Only runs on the
   **committed** path; skip entirely on "Nothing to do" and "Reverted" (nothing new to
   push).
   - Done-rule: `git -C /home/bosko/NixOS status -sb` shows the local branch is **not
     ahead** of its upstream (the commit from step 6 is on the remote). Still **no
     `switch`/`boot`.**

## Verification plan

Before declaring the run done, prove the overall done-rule holds:
- `nix flake check` (the `flake-check` skill) passes against the final tree state.
- `deep-eval-check` reports PASS for every host against the final tree state (the shallow
  `flake-check` alone doesn't prove the hosts evaluate).
- On the **committed** path: `build-desktops.sh` printed `BUILD PASS` for the exact
  `flake.lock` that was committed (if the lock changed after the build, build again).
- `git -C /home/bosko/NixOS status --porcelain` is empty (either committed or restored —
  never left dirty).
- On the **committed** path: `git -C /home/bosko/NixOS status -sb` shows the branch is not
  ahead of upstream (the bump reached the remote).
- Confirm no activation happened: no `nh os switch` / `nixos-rebuild switch` was invoked.
If any check fails, the run is NOT done — record it in the Memory file and stop.

## End-of-run: write two files (ALWAYS)

Resolve `<today>` as the current date (YYYY-MM-DD). Write BOTH files into
`.claude/loops/flake-update-verify/`:

1. **Output** → `.claude/loops/flake-update-verify/output-<today>.md`
   The change report: which inputs moved (old rev → new rev), the eval and build verdicts, and the
   final state (committed / nothing-to-do / reverted-with-offender). Fill
   `assets/output-template.md`.

2. **Memory** → `.claude/loops/flake-update-verify/memory-<today>.md`. Fill
   `assets/memory-template.md` — its "Remember next run" notes are what step 1 reads next
   run.

## Report

Tell me: the mode, the result (committed+pushed / nothing-to-do / reverted), the per-input
old→new summary, the eval and build verdicts, whether the bump was pushed to the remote, where the two
files were written, and — if reverted — which input broke eval or the build (and the failing packages) and that `/fleet-rollout` is
the way to apply once it's healthy.

## Gotchas

- A green eval is not a green build: never drop the build from step 5 to save time, even for a small bump.
- The build covers desktop hosts only; the Pi hosts are checked by eval alone here.
- If step 5 fails, check `references/gotchas.md` before concluding the update itself is bad — some failures are insecure-package gates, not real breaks.
