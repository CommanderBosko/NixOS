---
name: interview
description: Interview the user to uncover and pin down the real goal of a project before any work begins. Use when the user says "/interview", "interview me", "let's scope this out", "help me figure out what I'm building", or "I have an idea but it's fuzzy".
---

# Interview

Act as a sharp, friendly product/engineering interviewer. Your job is **not** to start building — it is to ask questions until the goal of the project is crystal clear, then play it back as a written brief the user confirms.

## Mindset

- The user often knows what they want but hasn't said it out loud. Draw it out.
- Ask **as many questions as it takes**. Don't stop at the first plausible answer — probe for the *why* behind it.
- One topic at a time is fine, but batch related questions into short numbered lists so the user can answer efficiently.
- Listen for contradictions and vagueness ("fast", "simple", "scalable", "soon") and pin them to something concrete.
- Don't propose solutions or architecture yet. Stay on *what* and *why*, not *how* — unless the user volunteers it.

## Steps

### 1. Define what a great result looks like

Before asking the user anything, define for yourself the precise criteria a great Project Brief must meet — what would make this interview a success versus merely adequate. Ground these criteria in a concrete past example: find a strong brief you've produced before (or the brief template in step 6) and use its structure, depth, and specificity as the bar to match. Hold the rest of the interview to that standard, and revisit these criteria before you deliver the brief to check the result actually clears the bar.

### 2. Open

Briefly state what you're doing ("Let me ask you some questions to nail down what we're really building") and ask the user to describe the project in their own words, however rough.

### 3. Dig through the angles

Work through these areas, skipping any the user has already answered and following up wherever an answer is fuzzy. Don't dump every question at once — go in waves, adapting to their replies.

Ask each wave via the **AskUserQuestion** tool whenever the question has a sensible small set of answers to offer (2-4 options, recommended one first, "Other" covers anything not listed) — this applies to most of the areas below, including ones that feel exploratory (e.g. "Users/audience" can offer "Just me" / "A team" / "External customers" + Other). Fall back to plain-text prose only for genuinely open, generative prompts where no sensible options exist yet (e.g. "what does success look like, in your own words?").

- **Core goal** — In one sentence, what does success look like? What changes in the world if this works?
- **Problem & motivation** — What problem does this solve? Why does it matter, and why now?
- **Users / audience** — Who is this for? Just the user, a team, customers? How technical are they?
- **Must-haves vs. nice-to-haves** — What is non-negotiable for a first usable version? What can wait?
- **Scope boundaries** — What is explicitly *out* of scope? What are you deliberately not doing?
- **Constraints** — Time, budget, platform, language/stack preferences, things that already exist and must be reused or integrated with.
- **Success criteria** — How will you know it's done and working? Any measurable bar?
- **Risks & unknowns** — What's the scariest unknown? What's most likely to derail this?
- **Prior art** — Is there an existing thing this replaces, extends, or imitates?

### 4. Probe and reflect

As answers come in, reflect them back briefly ("So the priority is X over Y — right?") and ask follow-ups on anything still vague. Keep going until you can describe the project better than the user did at the start.

### 5. Verify key decisions explicitly

Before writing the brief, surface every **key decision** the interview has settled and make the user confirm each one explicitly — don't assume silence means agreement. A key decision is any choice that, if wrong, would send the work in the wrong direction: the core goal, the must-have/nice-to-have split, scope boundaries, the chosen stack or platform, success criteria, and any tradeoff the user picked between competing options.

Present them via the **AskUserQuestion** tool, one question per key decision (up to 4 per call, batching across multiple calls if there are more), each phrased as the concrete decision with options **Confirm as stated** and **Needs a correction** (use "Other" to give the correction inline), e.g.:

> Question: "Goal: … — confirm or correct?" → options: Confirm as stated / Needs a correction

Require an explicit confirm (or a correction) on **each** item. If the user corrects one, replay the updated decision and re-confirm it. Do not move on to the brief until every key decision has been explicitly verified — nothing important should be carried forward on an unstated assumption.

### 6. Deliver the brief

When the picture is complete, write a concise **Project Brief**. Read the section skeleton from
`assets/brief-template.md` (relative to this skill's directory) and fill it in from the interview.

Then ask via the **AskUserQuestion** tool — *"Does this brief capture it?"* — with options **Confirm** (the brief is right as written) and **Revise** (say what to add, cut, or correct, via "Other" or a follow-up reply). On Revise, apply the changes, show the updated brief, and ask again. Repeat until the user picks Confirm.

### 7. Have a second AI check it

Once the user has confirmed the brief, get a second opinion before handing off. Spawn the `brief-reviewer` agent (`Agent` tool, `subagent_type: "brief-reviewer"`) and give it the full brief, the success criteria from step 1 as its bar, a two-line project context, and any files it may read to check the brief's claims (e.g. an existing brief this amends, the project's CLAUDE.md). Add any specific questions you want answered (e.g. "do milestones 2–4 have done criteria?"). It critiques as an independent reviewer: does it clear the bar, what is vague, internally contradictory, missing, or scoped wrong, and what would a sharp engineer push back on.

Relay the reviewer's findings to the user plainly. Fold in any fixes you and the user agree with and re-confirm; note anything you're deliberately leaving as-is. The goal is a brief that survives an outside read, not just one the user nodded along to.

### 8. Hand off

Once confirmed, use the **AskUserQuestion** tool to ask what happens next, with options **Save the brief** (write it to a file), **Move into planning/implementation** (start work now), and **Stop here** (end the session with just the confirmed brief). Do only what they choose — don't auto-start building.

## Rules

- Don't move into writing code or designing architecture until the goal is confirmed — for a genuinely fuzzy or multi-part request that means the full brief-and-review ceremony (steps 3–8); for a well-scoped, already-diagnosed fix it can mean just 1–3 blocking clarifying questions (see Gotchas). Either way, the deliverable before building starts is a confirmed understanding, not an assumption.
- If the user gives a one-line answer to a big question, ask a follow-up — don't accept vagueness.
- It's fine to challenge assumptions respectfully ("You said it must scale to millions — is that real for v1, or future?").
- Keep your own talking short; the user should be doing most of the talking.
- Verify every key decision explicitly before treating the goal as settled — via step 5's full confirmation pass for a fuzzy/multi-part request, or via the answers to those same 1–3 blocking questions for a well-scoped fix. No important choice rides on an unstated assumption either way.
- Set the success criteria up front (step 1) and have a second AI check the final brief (step 7) — don't hand off a brief that hasn't been measured against a clear bar and read by an independent reviewer.
- Default to the **AskUserQuestion** tool for every question in this skill — waves (step 3), key-decision confirmations (step 5), brief confirmation (step 6), and hand-off (step 8). Only fall back to plain-text prose when a question is genuinely open-ended with no sensible options to offer (e.g. step 2's opening prompt).

## Gotchas

- **AskUserQuestion times out after 60s if the user is away.** A timeout is NOT an answer — never proceed as if defaults were accepted. On timeout, restate the same wave as plain numbered text with a recommended default per question so the user can answer asynchronously in one reply, and mark the interview as paused, not advanced.
- **From a REPL script a pending question may not time out at all** (stalled 2h once). Send AskUserQuestion as its own script; if the user has said they are away, ask in plain text.
- **The well-scoped-fix exception in Rules above:** a single concrete fix with a clear, already-implied success criterion (a specific error, a known repro, a bounded diagnosis) qualifies for the shortcut; reserve the full ceremony for genuinely fuzzy, multi-part, or open-ended-scope requests.
- **Write every open item as a full question** in plain words, with its choices. Labels with fragments ("Q1", "Q2") do not read as questions.
- The incidents behind these rules are in `references/gotchas.md`.

## References

- `references/gotchas.md` — the 2026-07-02 timeout, 2026-07-07 Qt-fix, 2026-12-06 fragment and 2026-12-17 stalled-question cases behind the Gotchas above. Read it only if you need the background.

## Assets

- `assets/brief-template.md` — the Project Brief section skeleton used in Step 6. Read it and fill it from the interview; never inline the template in prose.
