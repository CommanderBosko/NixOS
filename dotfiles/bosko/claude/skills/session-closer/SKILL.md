---
name: session-closer
description: Close out a work session — summarize everything done, update project docs, push to GitHub, and land the close PR when main is protected. Use when the user says "close the session", "close out the session", "end of day", "I'm done for the day", "wrap up the session", or "end the session".
---

# Session Closer

Close out a work session so the **next** session — you or the user — starts with accurate
context. The win here is *curation*, not exhaustive logging. Git already records what
changed and when; this skill captures what git can't: **why** a change was made, **what's
live vs. pending vs. broken**, and **what's blocked**. It also keeps the state files
honest so they don't quietly drift out of date.

Bias your effort accordingly: `project-state.md` is the file that actually gets re-read to
prime context, so it gets the care. `README.md` is a short public summary and rarely changes. `session-summary.md` is a
human-facing narrative log — keep its entries short, and rotate old ones out. For things
*you* (Claude) need to recall next session, prefer the **memory system** over the prose
log (see Memory below).

Work in the current project's repository. Run all git commands against that repo.

---

## STEP 1 — Scan for changes

Run the git-scan subcommand (absolute path from the "Base directory for this skill" line
shown when the skill launched — see `~/.claude/skills/lib/script-paths.md`):

```bash
~/.claude/skills/session-closer/scripts/scan-session.sh git-changes <repo-root>
```

It resolves the baseline (the last `chore(session):` commit, falling back to
`--since='midnight'` if none exists) and prints, labeled: commits since baseline, the diff
against `origin/main` (unpushed changes), `git status`, and `git log --stat` since baseline.
This gives you the *what*; STEP 2 reads the session transcript for the *why*.
- Its first section is a **gh auth preflight**. On `GH AUTH FAILED`, tell the user **now**, before
  the long work: the close cannot open (or land) a PR until they run `gh auth login -h github.com`.
  Carry on with the docs meanwhile, and re-run `gh auth status` before STEP 6.
- If the range spans more than the current conversation's work (e.g. several prior
  sessions were never closed), say so plainly and **only narrate what you actually did
  this session** — don't invent rationale for commits you weren't part of. Refresh the
  state files to current reality regardless.
- If there are uncommitted changes, stage with `git add -A` and create a meaningful
  commit summarizing the session before proceeding.

---

## STEP 2 — Identify what git won't tell you

### Read the session transcript first (ground truth)

Don't reconstruct the session from your live context window — it gets summarized and
truncated as a conversation grows, so decisions, rationale, and surprises from early in
the session may have scrolled out. The **JSONL transcript on disk is the complete,
unsummarized record** of this session, so read it for the most accurate close. The script below
already filters it: don't write your own parser for the raw files.

Run the transcript subcommand (absolute path — same rule as Step 1's git-scan):

```bash
~/.claude/skills/session-closer/scripts/scan-session.sh transcript <repo-root>
```

The argument is the repo root (default: cwd); the project's `~/.claude/projects/<slug>` transcript
dir is accepted too. It locates the current project's transcript dir, then checks when session-closer itself
last ran here (via the shared `find-last-skill-invocation.sh` helper) and reads **every**
transcript touched since then — not just the live session's file — printing, per
transcript and labeled: every user request and AskUserQuestion answer (what was actually
asked and decided, in order) and your own narrative/decisions (assistant text). If
session-closer has never run for this project before, it falls back to just the
most-recently-modified `.jsonl` (the live session).

Harness noise (skill bodies, system reminders, task notifications, command output) is left
out and counted on each transcript's `--- filtered: ... ---` line. Long items are cut and,
past about 100k characters, middle items omitted, each with a marker; `FULL=1` prints
everything. If a marker hides something you need, rerun with `FULL=1` redirected to a
scratch file and `Read` the part you want.

Mine these for the decisions, dead-ends, and gotchas below — the transcript captures the
*why* behind each commit, which git never records. If the close spans more than one
session (several `.jsonl` files since session-closer's last run), the command above already
surfaced all of them — read through each, but only narrate work you can see was actually
done.

### Then capture what vanishes otherwise

Git already has the file list and commit messages. Spend your attention on the things
that vanish otherwise:
- **Decisions and their rationale** — what you chose and *why*, including roads not taken.
- **State transitions** — what is now live, what is staged but pending a rebuild/reboot,
  what is broken or deferred.
- **Blockers and surprises** — anything that bit you and would bite again.
- **New dependencies / architectural shifts.**

Be specific, not vague. State the concrete decision and the reason behind it — including
alternatives rejected, if relevant. A vague verb ("made improvements," "cleaned things
up," "fixed some bugs") without the decision underneath it fails this bar. Done looks
like: someone who wasn't in the session can tell exactly what changed and why from the
sentence alone.

---

## STEP 3 — Update `project-state.md`  (PRIMARY deliverable)

This is the highest-value artifact — it's what primes a cold start. Make it *accurate*
above all; actively fix anything that is now false (stale "pending" items, superseded
decisions, wrong status). Locate or create `project-state.md` at the repo root and update:
- **Current Project State** — what works, what's in progress, what's broken.
- **Current Goals** — short-term (next 1-3 sessions) and long-term.
- **Recent Decisions** — architectural/technical/product decisions made this session.
- **Known Issues / Tech Debt** — problems found but not yet resolved.
- **Next Steps** — clear, actionable items for next session.

**Rotation — keep the file readable.** Three sections gain one unit per session and nothing
ever removed them, which is how `project-state.md` reached ~0.5MB, and again ~235KB (Recent
Decisions alone was ~116KB). After updating the sections, rotate the old units out:

```bash
~/.claude/skills/session-closer/scripts/rotate-project-state.sh <repo-root>
```

Same shape as Step 4's rotation script. Each section is rotated into **its own archive**
(most-recent-first, created on first use), the newest units stay live, and a pointer line
goes under the section heading:

| Section | A unit is | Kept live | Archive |
|---|---|---|---|
| `## Current Project State` | a block: a line starting `**` up to the next one | 5 (`KEEP=<n>`) | `project-state-archive.md` |
| `## Recent Decisions` | a top-level `- ` bullet plus its continuation lines | 10 (`KEEP_DECISIONS=<n>`), about the last 5 sessions | `project-state-decisions-archive.md` |
| `## Next Steps` | a `**Session N next steps:**` block | 5 (`KEEP_NEXT_STEPS=<n>`) | `project-state-next-steps-archive.md` |

`## Current Goals` and `## Known Issues / Tech Debt` are never touched by the script: they
are curated in place, not appended to, so prune them by hand (resolved items out,
still-true items restated). `DRY_RUN=1` prints what would move (line range + bytes) without
changing anything. The script is lossless (it aborts before writing if the pieces don't add
up to the original bytes, and writes the archive before the live file) and idempotent (a
no-op at or under each keep count). Run it **after** editing the sections, and use the
absolute-path form (see Scripts below). If a fact in an about-to-be-archived unit is still
true and still matters, restate it in Goals / Known Issues / Decisions first — the archive
is for history, not for priming a cold start. Write each new Next Steps block
self-contained: restate carried-over items instead of "Everything from session N below still
stands", which dangles once block N rotates out. Stage whichever archive files rotated in
Step 6.

---

## STEP 4 — Update `session-summary.md`  (concise log + rotation)

A running, human-facing log at the repo root. **Prepend** the new entry — most recent
first, never overwrite history. Keep it **short**: skip the exhaustive file list (git
`--stat` has it); a one-line commit range is plenty. Focus on narrative and decisions.

Read the entry template from `assets/session-summary-template.md` (relative to this
skill's directory) and fill its `[...]` placeholders from this session's actual work, then
prepend the filled result to `session-summary.md`.

**Rotation — keep the active log lean.** After prepending, the active
`session-summary.md` should hold only the **~5 most recent** session entries; older entries
move into `session-summary-archive.md` (same format, most-recent-first). This is
deterministic — splitting on the `## Session:` delimiter, keeping 5, archiving the rest,
and inserting the pointer line — so it's handled by the script:

```bash
~/.claude/skills/session-closer/scripts/rotate-session-summary.sh <repo-root>
```

Pass the current project's repo root (default `.`); set `KEEP=<n>` to keep a different
count. It's idempotent (a no-op when there are ≤5 entries), creates
`session-summary-archive.md` on first rotation, prepends newly-archived entries ahead of
existing ones, and adds the
`_Older entries are in [session-summary-archive.md](session-summary-archive.md)._` pointer.
Run it **after** prepending the new entry. Stage the archive file in Step 6 if it rotated.

---

## STEP 5 — Check `README.md`

The README is a short public summary: what the project is, how it fits together, and a few
lines of status. It is not a changelog or a how-to. `Read` it fresh, then edit it **only if
this session changed something it states** (a host or major component added or removed, the
overall shape changed). Most closes change nothing: leave it alone and say "README unchanged"
in the report.

Never add to it:

- **A Recent Changes section or per-session entries.** `session-summary.md` holds the log.
- **Build, rebuild or setup commands.** They live in `CLAUDE.md`.
- **Live state: generation numbers, versions, addresses, open issues.** `project-state.md`
  holds them, and the README's Status section just points there.

Don't re-add a section the README doesn't have (Features, Getting Started, Roadmap) because
the old closer used to write one. If the project has no README yet, create one from
`assets/readme-template.md`.

**No sensitive or secret information — the README is public.** Don't carry a redaction
rubric here or scan the README in isolation: STEP 5B runs a full-session secret scan that
covers this file along with everything else this close touches.

---

## STEP 5B — Secret-scan everything committed since the last close

Before staging anything, run a public-safety pass over every file committed since the last close (same scope as STEP 1's baseline, not just the README). If `<repo-root>/.claude/skills/secret-scan/SKILL.md` exists, invoke `secret-scan` (no arguments; it covers the whole tree + history); if absent, ask via AskUserQuestion whether to create one or do a manual pass. Full branching and remediation rules: `~/.claude/skills/session-closer/references/secret-scan-step.md` — read it now. Note any finding or redaction in the session summary: the new entry already carries a `Secret-scan: [pending ...]` line from the template, so replace that line in place with the result (for example `Secret-scan: clean (tree + 1,989 commits, all 6 `secrets/*.yaml` encrypted).`). Do not add a second differently-worded line (it was patched in by hand with `sed` after the fact in most closes because the template had no slot for it).

---

## STEP 6 — Commit and push

No confirmation needed — draft and execute directly. (Invoking `/session-closer` is itself the
consent to push, per `git-push`'s Rules — this skill's own job description already says "push to
GitHub," unlike a bare "push" reaching `git-push` directly.)

1. Stage the docs: `git add project-state.md README.md session-summary.md`
   (plus `session-summary-archive.md` and/or any `project-state-*archive.md` if you rotated,
   plus any files touched in Step 1).
2. Commit with `git commit -F -` and a heredoc, never `-m` (it has no body to hold the trailer):
   ```bash
   git commit -F - <<'EOF'
   chore(session): end-of-day close [DATE] — [brief summary]

   Co-Authored-By: [model name] <noreply@anthropic.com>
   EOF
   ```
   End the commit message body with a `Co-Authored-By:` trailer using whatever model name the
   harness's own Bash-tool commit-message instructions specify (e.g. "Claude Sonnet 5") — don't
   hardcode a specific model name here, it will drift the next time the underlying model changes.
3. Push: run the git-push skill's `/home/bosko/.claude/skills/git-push/scripts/push.sh execute` (path pattern per `~/.claude/skills/lib/script-paths.md`; never `--force`, never `--no-verify`). It falls back to a PR branch when the default branch is protected; note the PR URL it prints for STEP 7.
4. Confirm the push succeeded and report the final commit hash.

**If the PR step fails** (`push.sh` exits `2`, `NO PR WAS OPENED`): the close commit is on
`origin/pr/…` only and **has not landed**. Say exactly that, with the branch name and gh's error.
If gh can be fixed now (the user runs `gh auth login -h github.com`), run `push.sh execute --pr` on
that `pr/` branch (the one case where this skill passes `--pr`) and go on to STEP 7. If not, stop
here: no retry loop; lead the report with NOT LANDED and give that command as the first next step.

---

## STEP 7 — Land the close PR

Runs last. It applies only when STEP 6 printed a `…/pull/N` URL (the PR fallback, or its successful retry). Otherwise skip it and say why in the report: the close pushed straight to the default branch, there was nothing to push, there is no remote, or the PR step failed (NOT LANDED).

1. Invoke the `land-prs` skill with that PR's number (`${url##*/}`), e.g. `land-prs 67`. Always pass the number: bare `land-prs` discovers every open PR in the repo and offers to merge all of them, not just this close.
2. Let `land-prs` run its own flow, including its AskUserQuestion merge confirmation and CI wait. STEP 6's "no confirmation needed" covers the push only, so don't pre-answer the merge gate.
3. If `land-prs` stops (red CI, conflict, the user picks Cancel or Stop), leave the PR open and report its URL and the reason. The close commit stays safe on the PR branch. Don't retry, force, or resolve conflicts.
4. When it lands, local `main` is fast-forwarded and the merged branch is cleaned up by `land-prs`. Report the merge-commit SHA it prints in the close report.

---

## Output to the user

Read the report template from `assets/close-report-template.md` (relative to this skill's
directory) and fill its `[...]` placeholders from this session's actual work, then print the
filled result to the user.

---

## Edge cases

- **No changes today** — document it as a planning/review session; still add a short
  "no code changes" entry to session-summary.md.
- **Merge conflicts** — flag clearly, do NOT force-push; tell the user to resolve first.
- **Missing git remote** — warn, complete all local file updates, skip the push.
- **Large diffs / multi-session range** — summarize by feature area, not line by line, and
  only claim work you actually did.
- **First-time run** — create the state files from scratch with sensible initial content.

---

## Memory

This skill runs in the main conversation, which has the project memory system. For durable
facts **you** need to recall next session — an architectural decision and its rationale, a
recurring gotcha, the project's evolving goals — write them to **memory**. Memory is
curated and auto-loaded into context at session start, so it serves your recall far better
than a long prose log does.

Keep the channels distinct: `session-summary.md` is the human-facing narrative; memory is
your working recall. Don't duplicate the same content into both, and don't save anything
`git log` already captures. Cross-check existing memory before writing next-session
reminders so you never re-list completed work as pending.

## Arguments

None required — `<repo-root>` defaults to the current project (cwd). Optional env knobs for `scan-session.sh transcript`: `FULL=1` (no cutting) and `TRANSCRIPT_MAX_CHARS=<n>` (size budget, default 100000). Optional env knobs for `rotate-project-state.sh`: `KEEP=<n>` (Current Project State blocks to keep, default 5), `KEEP_DECISIONS=<n>` (Recent Decisions entries, default 10), `KEEP_NEXT_STEPS=<n>` (Next Steps session blocks, default 5) and `DRY_RUN=1` (preview only).

## Gotchas

Hit an unexpected script path 404, a stale transcript cutoff, an oversized `project-state.md` read, or a broken `uptime` flag? Check `references/gotchas.md` for known failure modes before improvising a fix.

## Scripts

- `scripts/scan-session.sh git-changes <repo-root>` — STEP 1's gh auth preflight + baseline resolution + diff/status/stat scan.
- `scripts/scan-session.sh transcript <repo-root>` — STEP 2's transcript-location + filtered user/assistant text (via `scripts/extract-transcript.py`), scoped to every transcript since session-closer's own last run (falls back to just the latest on a first-ever run).
- `tests/test-scan-session.sh` — regression test for both, on synthetic transcripts and a stub `gh`. Run it after editing either script.
- `scripts/rotate-session-summary.sh <repo-root>` — STEP 4's rotation.
- `scripts/rotate-project-state.sh <repo-root>` — STEP 3's rotation of old `## Current Project State` blocks, `## Recent Decisions` entries and `## Next Steps` session blocks into one archive file per section (`KEEP`, `KEEP_DECISIONS`, `KEEP_NEXT_STEPS` to change the counts, `DRY_RUN=1` to preview). Goals and Known Issues are never rotated.
- `tests/test-rotate-project-state.sh` — regression test for that script, on temp copies only: byte-exact losslessness, Goals/Known Issues untouched, idempotence, multi-round ordering. Run it after editing the script (`REAL_STATE=<path>` also exercises a real pre-rotation file).

- **Script paths:** use the absolute path from this skill's Base directory line, never a bare `scripts/...` — see `~/.claude/skills/lib/script-paths.md`.

## Assets

- `assets/session-summary-template.md` — the `## Session: [DATE] — [Brief Session Title]` entry template used in STEP 4. Read it, fill its `[...]` placeholders from this session's actual work, and prepend the result to `session-summary.md`.
- `assets/readme-template.md` — the short-summary `README.md` skeleton, used in STEP 5 only when the project has no README yet.
- `assets/close-report-template.md` — the final "Output to the user" report shape, printed after STEP 7. Read it, fill its `[...]` placeholders from this session's actual work, and print the result.
