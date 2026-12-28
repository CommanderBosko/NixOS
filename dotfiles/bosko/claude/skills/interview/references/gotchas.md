# Interview — Gotchas

Background for the rules in SKILL.md's Gotchas section. Load this only when you need the case behind a rule; the rules themselves stay inline in SKILL.md.

## AskUserQuestion timeout (observed 2026-07-02, and in one earlier session)

- **What went wrong:** AskUserQuestion times out after 60s if the user is away.
- **Rule it produced (inline in SKILL.md):** a timeout is NOT an answer. Restate the same wave as plain numbered text with a recommended default per question, and mark the interview as paused, not advanced.

## Well-scoped-fix exception (observed 2026-07-07)

- **What happened:** the skill was invoked for a Qt platform-plugin bug fix where the root cause was already found via git history. Running Steps 3–8 in full would have meant writing a Project Brief and spawning a second-AI review subagent for what was really a 30-minute fix.
- **Rule it produced (inline in SKILL.md, and in Rules):** a single concrete fix with a clear, already-implied success criterion qualifies for the 1–3 blocking-questions shortcut; the full ceremony is for genuinely fuzzy, multi-part, or open-ended-scope requests.

## Open items as fragments (observed 2026-12-06)

- **What happened:** during a project scoping, open items were listed as "Q1" and "Q2" with fragments after them. They did not read as questions and had to be rewritten.
- **Rule it produced (inline in SKILL.md):** write every open item as a full question in plain words, with its choices.

## Pending question stalled a script for 2 hours (observed 2026-12-17, Legions)

- **What went wrong:** an AskUserQuestion call made from inside a REPL script did not time out after 60s. It sat until the script was stopped at its 2h limit ("waiting to run, perhaps for your permission"), and the interview only resumed when the user answered in plain text.
- **Rule it produced (inline in SKILL.md):** send AskUserQuestion as its own script, never after other work in the same script, so a stall cannot take that work with it. If the user has said they are away, write the questions as plain text instead.
