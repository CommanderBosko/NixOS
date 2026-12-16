---
name: claude-rules
description: Ensure the current project's CLAUDE.md contains the user's seven standing workflow rules — Scope First (Interview), Verification Plan, Parallelize with Sub-Agents, Use Existing Skills First, Ask via AskUserQuestion, Read Everything Before Editing, and Stay Inside the Project — adding any that are missing. Use when the user says "claude-rules", "check claude rules", "apply my rules", "add my rules to this project", or "make sure CLAUDE.md has my rules".
model: haiku
---

# Claude Rules

These seven sections are rules the user wants followed in **every** project. This skill checks the current project's `CLAUDE.md` and adds any that are missing, leaving existing ones untouched.

## The seven rules (canonical, project-agnostic text)

The exact, canonical Markdown for all seven rules lives verbatim in `assets/rules.md`, one `## <Rule Name>` section per rule. That file is also the roster: its `## ` headings are the rule names, and `scripts/check-rules.sh` reads them from there, so they aren't re-listed here.

When adding a missing section, **read `assets/rules.md`, find the section whose `## <Rule Name>` header matches the rule you're adding, and insert the exact Markdown block beneath it verbatim.** Do **not** rewrite or "improve" the wording — these are the agreed canonical versions. (If the user's NixOS repo has richer, project-specific variants of these sections, leave those as-is; they already satisfy the rule.)

## Steps

### 1. Locate the project's CLAUDE.md

Find `CLAUDE.md` at the root of the current project (the working directory the session was launched in). Do not touch `~/.claude/CLAUDE.md` or any other project's file — only the current project.

- **If no `CLAUDE.md` exists:** stop and tell the user there is no `CLAUDE.md` in this project. Use the **AskUserQuestion** tool to ask whether to create one containing all seven rules, with options **Create** (write a new `CLAUDE.md` with all seven canonical rules) and **Skip** (do nothing). Only create it if the user picks Create. Do not create it silently.

### 2. Check which rules are present

Run `/home/bosko/.claude/skills/claude-rules/scripts/check-rules.sh <path-to-CLAUDE.md>` — it reads the rule headings from `assets/rules.md`, looks for a CLAUDE.md heading starting with each one (case-insensitive; a trailing `(...)` like `(Interview)` is ignored), and prints `present: <rule>` or `missing: <rule>` per rule. A section counts as present even if its body wording differs from the canonical text above (e.g. a project-specific variant) — the script only matches the heading line.

The script only catches an exact (case-insensitive) heading match. If a rule comes back `missing` but you spot a heading nearby with different wording that might already cover it, that's a judgment call the script can't make: use the **AskUserQuestion** tool — present the ambiguous existing section (its heading and a short excerpt) alongside the rule it might satisfy, with options **Treat as covering it** (leave the section as-is, don't add the canonical block) and **Add the canonical section anyway** (append the canonical block too). Don't guess or duplicate silently.

### 3. Add the missing sections

For each rule that is **missing**, append its canonical Markdown block (read it from the matching `## <Rule Name>` section of `assets/rules.md`). Preserve a blank line between sections. Prefer to keep the seven rules grouped together near the top of the file, after any intro paragraph, in the order they appear in `assets/rules.md`. If some already exist mid-file, just append the missing ones near them rather than reordering the whole file.

If all seven are already present, report that and make no changes.

### 4. Report

Tell the user exactly which sections were already present and which were added, and the path to the file edited.

## Gotchas

- The **Stay Inside the Project** rule is paired with a PreToolUse hook (`modules/claude-outside-project-guard.sh`, wired in `modules/claude-code.nix`) that does the enforcing for file tools. The rule's "always fine" list (`/tmp`, `~/.claude`, read-only `/nix/store`) mirrors the hook's; change both together. Shell commands are not gated by the hook, only by the rule's wording.
- This skill edits the **current project's** `CLAUDE.md`, which is an ordinary tracked file — not a Claude skill. It does not require a NixOS rebuild to take effect (unlike this skill's own `SKILL.md`, which lives in the NixOS repo and only updates `~/.claude` after a rebuild).
- Never overwrite or reword an existing section. Only append missing ones.
- Don't commit the change unless the user asks — leave it staged for them to review.
- **Never call `Skill(verify)` — it will always fail.** See `references/gotchas.md` for the full incident (why the canonical Verification Plan wording mentions `/verify`, and how to satisfy the rule without invoking it).

## Assets

- `assets/rules.md` — the seven canonical rule blocks, one per `## <Rule Name>` section; those headings are also the roster `check-rules.sh` checks. Insert each missing block verbatim from here; never edit the wording.

## Scripts

- `scripts/check-rules.sh <path-to-CLAUDE.md>` — read-only heading-presence check for every rule heading in `assets/rules.md` (Step 2). Prints `present`/`missing` per rule; does not edit the file.
