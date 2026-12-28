---
name: code-audit
description: Audit a whole repository (or a named area) for real bugs, each one reproduced, and fix the ones the user picks. Use when the user says "full code audit", "audit the codebase", "audit this repo", "hunt for bugs in the whole repo".
---

# Code Audit

Find the real bugs in a repository, reproduce each one, and fix only what the user picks. (Bucket: Orchestration)

For a single diff or PR, use `code-review` instead.

## Arguments

- **area** (optional): a path or area to limit the audit to, such as `src/server` or "the importer". Without it, offer the whole repo.

## Steps

### 1. Settle scope

Ask with AskUserQuestion, skipping whatever the request already answers:

- Coverage: the whole repo (Recommended) or a part. An **area** argument answers this.
- Outcome: report first and the user picks fixes (Recommended) / fix everything confirmed and open PRs / report only.
- Previously accepted known issues: flag only if worse (Recommended) / reopen all.

### 2. Read earlier audits

Read this project's audit memory notes and the known-issues sections of its `CLAUDE.md`, README and status docs. List what was fixed and what was accepted so neither is reported again. A fixed bug that came back is a finding.

### 3. Record a baseline

- Note the repo's `git status --short` and `git rev-parse --short HEAD`. A clone holds committed work only, so if the tree is dirty, ask whether that work is in scope.
- `git clone -q <repo> <scratchpad>/audit/base`, then copy installed dependencies (e.g. `node_modules`) into it. Never copy data or `.env` files.
- Read the test scripts before running them: some overwrite local data or kill whatever holds a port.
- In the clone, run the tests, the guards, the dependency audit (`npm audit` for Node, in each package) and the project's `secret-scan` skill if it has one. Record real counts and exit codes, and "not run" for anything missing. Never point a check at production or live data.

### 4. Split and hunt

Read enough code to cut it into disjoint slices (for example back end, UI, integrations, tests and CI, docs and dependencies). Spawn one `bug-hunter` agent per slice, all in one message. Give each:

- the base clone path and its own work directory
- its slice, plus any suspicions of yours to reproduce or refute
- its own port, keeping the app's default for yourself (check with `ss -ltn`)
- the fixed and accepted findings from step 2
- what must never be touched, who uses the project and what it trusts

If `bug-hunter` is not a registered agent type yet (no rebuild since it was added), spawn `general-purpose` and paste the body of `~/NixOS/dotfiles/bosko/claude/agents/bug-hunter.md` into each prompt.

### 5. Check the claims

Reproduce the most severe findings yourself in a separate clone of the base. Merge duplicates, drop what does not hold, and track which findings you reproduced and which rest on an agent's run. Confirm the repo's status and HEAD still match step 3.

### 6. Report and ask

Rank by severity. Give each finding its file:line, trigger, observed output, real impact, smallest fix and what shipping it needs. Put anything with a deadline first. Then give verdicts on reopened issues, what was refuted and what was not covered.

Unless step 1 already settled it, ask with AskUserQuestion what to fix, e.g. the top group (Recommended) / crashes and data loss only / everything / nothing yet. State in the question that fixing ends in pushed branches and open PRs. On "report only" or "nothing yet", skip to step 8.

### 7. Fix

1. Make one integration branch per planned PR, each in its own worktree with dependencies copied: `git -C <repo> worktree add -b <branch> <scratchpad>/wt/<name> <audited commit>`. Split into stacked PRs only where one depends on another.
2. If slices share a contract (an API, a data shape), decide it and commit it first.
3. Give each independent slice its own worktree from its integration branch tip, dependencies copied. Spawn one `slice-builder` per slice in one message with: the worktree path, docs to read, a disjoint file boundary (docs stay yours), the spec, verification commands, a port and what must never be touched.
4. Every fix needs a test shown to fail on the old code and pass on the new. Ask builders for both outputs.
5. Builders do not commit. Read each diff, commit it (`git-commit`), cherry-pick it onto its integration branch, then rerun the baseline and compare counts.
6. Run the `code-review` skill at `high` on the combined diff. Fix what it finds and rerun the checks: fixes that are each right can still break together.
7. Update the docs, then, from each integration worktree, push and open its PR with `git-push` (`--pr`, plus `--base <lower branch>` for a stacked one).
8. Check each PR with `gh pr checks <number>`, since a test that passes locally can still race on a slow runner. Remove the worktrees and temporary branches you made.

Never merge unless asked. When asked, use `land-prs`.

### 8. Save the audit note

Use `save-memory` to write one note: date and commit audited, baseline counts, findings and their status, PRs, verdicts on accepted issues, what was left out, and what is not deployed. Write it even if nothing was fixed.

Finish by telling the user what was fixed, the PR URLs, test counts before and after, and what is left open or undeployed.

## Gotchas

- Use absolute paths and `git -C` for anything that writes. A `cd` that did not carry over once ran a data-corruption test in the real project directory.
