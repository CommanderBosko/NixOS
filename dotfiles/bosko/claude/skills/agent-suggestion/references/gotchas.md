# Agent Suggestion — Gotchas

Load this when Step 1's reported cutoff looks suspiciously old, or a raw tool call in this skill's flow misbehaves.

- **Grepping the parent transcript for spawns miscounts (2026-12-25).** One session had 10 subagents on disk but only 7 `Agent` tool_use blocks, because some were spawned from inside `REPL` scripts; grep hits also over-counted in other sessions. The `subagents/*.meta.json` files are the reliable list (Step 2).
- **`find-last-skill-invocation.sh` used to miss slash-command invocations — fixed 2026-08-10.**
  It once only grepped for assistant-initiated `Skill` tool_use entries, so a user-typed
  `/agent-suggestion` (which Claude Code injects as user-turn content, not a tool_use) never
  registered as an invocation. `skill-suggestion` and `skill-audit` hit the identical blind spot
  with their own equivalent Step 1. Commit `910c986` ("fix(skills): detect slash-command
  invocations, not just Skill tool_use", 2026-08-10) added a `slash_re`-style match for
  `<command-name>/<skill-name></command-name>` turns alongside the existing `Skill` tool_use
  check, so both now count — the shared lib script this skill calls is reliable again. If the
  reported cutoff ever looks suspiciously old given known recent activity, a sanity check is
  still cheap: `git log --oneline | grep -i 'agent-suggestion\|custom agent' | head -1` (or any
  other agent-suggestion-specific commit marker).
- **An invocation attempt that *errors out* (e.g. "Unknown skill" before a rebuild lands) still
  gets logged as a real `Skill` tool_use and counts toward `find-last-skill-invocation.sh`'s
  cutoff.** Hit for real 2026-08-18: a pre-rebuild smoke-test attempt failed outright, did zero
  scanning, yet the very next real run picked its timestamp up as "the previous invocation,"
  narrowing the window to just the current session (which had no `Agent`-tool spawns of its
  own) — nearly causing a false "nothing to scan" verdict on this skill's actual first
  productive run. If the reported cutoff lands inside the *current* session and no completed
  pass (proposal made, or explicit "nothing qualifies" verdict) is visible at that timestamp,
  treat it as a failed/incomplete attempt and widen to the full history for that run instead.
- **Two ad hoc tool misfires during log-mining (observed 2026-09-04/05):** a hand-typed
  `tail -+201` on a misfire-scan pipe failed with `tail: invalid option -- '+'` — GNU tail wants
  `tail -n +201`, not `tail -+201`. Separately, a `ScheduleWakeup` call used as a fallback
  heartbeat while waiting on several `Agent`-tool sub-agent spawns failed with `` `prompt` is
  required when `stop` is not true`` — `ScheduleWakeup` always needs `prompt` (and
  `delaySeconds`/`reason`) even when it's just a heartbeat, and per `research`'s own Gotchas,
  work spawned via the `Agent` tool doesn't need polling at all: the harness delivers a
  completion notification automatically, so just let the turn end after spawning.
- **A brand-new agent can't be smoke-tested via `subagent_type: "<name>"` in the same session
  it was built** (confirmed 2026-09-16, building `skill-builder`): `Agent` rejected it outright
  with `Agent type '<name>' not found` — repo-managed agents only reach the harness's known
  roster after `nh os boot` **and a reboot**, unlike a repo-managed *skill*, which the `Skill`
  tool can still resolve from its repo path pre-rebuild when invoked from within the repo.
  There is no equivalent same-session fallback for agents. To satisfy `improve-system`'s
  post-build smoke-test step anyway, spawn a `general-purpose` agent instead and paste the new
  agent file's full body (frontmatter tool list + system prompt) into its prompt verbatim as
  literal instructions to follow, plus a concrete test scenario — this exercises the
  instructions for real, just under a different dispatch name. Report the result as an
  "approximate pre-rebuild test," not a real `subagent_type` dispatch, so it's not mistaken for
  proof the live wiring works.
