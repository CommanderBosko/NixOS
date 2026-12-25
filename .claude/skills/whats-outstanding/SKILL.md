---
name: whats-outstanding
description: One read-only answer to everything still open - undeployed commits, unhealthy or staged hosts, open PRs, failing CI, GitHub notifications and noted to-dos, each checked against live state. Use when the user says "what's outstanding", "what's left to do", "what do I still owe", or "anything pending". For a docs-only catch-up use resume-session.
---

# What's Outstanding

Answer "what is still open?" from live state, not from notes. (Bucket: Orchestration)

## Steps

1. Run `/home/bosko/NixOS/.claude/skills/whats-outstanding/scripts/collect.sh` (absolute path; give the command a 600000 ms timeout, the host probes and `gh` calls take a while). Exit 1 means at least one section printed `!! FAILED`: carry on, and report that source as not checked. A very long output can be cut in the middle, so read every section before answering.

2. List the candidates: every noted item (leave-off note, newest Next Steps block) plus every live finding (hosts behind, staged, reboot pending or with failed units; open PRs; failing default-branch CI; unread notifications).

3. Check every noted item before listing it as owed. A note is a claim: another session may have finished the work without updating it. Use the sections first, then one read-only probe per remaining item:

   | Noted item | Check |
   |---|---|
   | deploy or rebuild owed | deploy-state section. BEHIND with 0 files "that can change" the host is not owed. NO-REVISION: run `.claude/skills/deploy-state/scripts/deploy-state.sh --exact <host>` |
   | PR or issue to land or follow up, any repo | `gh pr view` / `gh issue view --json state` |
   | branch pushed with no PR, or to delete | `git ls-remote --heads origin` |
   | broken `gh` login or token | the GitHub sections answering disproves it |
   | service, timer, file or disk on a host | unprivileged ssh read (`systemctl is-active`, `list-timers`, `df`) |
   | change to a script or module | read the code and the commits-since-note section |
   | CI failure in a note or notification | compare with a newer run on that branch; a later green run or a merged branch makes it stale |

   Never use sudo, and never change anything in order to check it. What cannot be checked from here (GUI or in-game behaviour, BIOS, a password, an unreachable host) is "not verified", never owed or done.

4. Report. Open with one line saying whether anything is urgent (failed units, red default-branch CI, an undeployed security fix). Then three groups, each item with its evidence (or "from notes, not verified") and the next step:
   - **Needs you**: hands, eyes, sudo, a password or a decision (deploys, reboots, merges, launch tests).
   - **Can be done now**: work you can start on a yes, with nothing else needed from the user.
   - **Waiting**: on an upstream release or review, a scheduled run, a date, or a host being powered on.

   Close with two short lines when they have content: **Not checked** (failed sources, unreachable hosts) and **Noted but already done** (so the note can be refreshed).

5. Stop there. Offer to do the "can be done now" items or to refresh the stale note; do not deploy, merge, mark notifications read or edit notes unasked.

## Notes

- Read-only; the one write is a `git fetch` of origin.
- Only "is it live?": use `deploy-state`. Only host health: `fleet-status`.

## Scripts

- `.claude/skills/whats-outstanding/scripts/collect.sh [--no-fetch]`: step 1. Fetches origin once, runs the deploy-state and fleet-status scripts, lists open PRs, default-branch CI and unread notifications through `gh`, and prints the newest leave-off memory note, the newest Next Steps block and the commits since the note. Exit 0 all sources answered, 1 some failed, 2 usage error. `--no-fetch` for offline runs.
- `.claude/skills/whats-outstanding/scripts/collect.test.sh`: stubbed tests for the script above.
