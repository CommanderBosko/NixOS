#!/usr/bin/env python3
"""Print the real user and assistant text of session transcripts, for session-closer.

Usage: extract-transcript.py FILE.jsonl [FILE.jsonl ...]

Harness noise (skill bodies, system reminders, task notifications, command
output, ...) is left out and counted on a "filtered:" line per transcript.
Long items are cut and, past the total budget, middle items are omitted, each
with a marker. FULL=1 turns the cutting off; TRANSCRIPT_MAX_CHARS sets the
budget (default 100000).
"""
import html
import json
import os
import re
import sys

# (user cap, assistant cap), loosest first: the first level that fits the budget wins.
LEVELS = [(4000, 2500), (2000, 1200), (1200, 600), (600, 300), (300, 200)]
PEER_CAP = 300

REMINDER = re.compile(r"^<system-reminder>.*?</system-reminder>[ \t]*\n?", re.M | re.S)
# Code Mode prints an AskUserQuestion result inside a REPL event, as JSON or as a JS object.
ANSWERS = re.compile(r"""["']?answers["']?\s*:\s*\{(.*?)\}\s*,\s*["']?annotations""", re.S)
EVENT = re.compile(r"<event\b([^>]*)>(.*?)</event>", re.S)


class Transcript:
    def __init__(self, path):
        self.path = path
        self.user = []
        self.assistant = []
        self.filtered = {}  # label -> [count, chars]
        self.skills = []
        self.queued = set()
        self.ask_evals = set()  # REPL eval ids whose code called AskUserQuestion
        self.ask_ids = set()  # REPL tool_use ids, likewise
        self.questions = []  # questions already printed from a structured result
        self.event_answers = {}  # printed item -> the raw answers text it came from

    def drop(self, label, text=""):
        entry = self.filtered.setdefault(label, [0, 0])
        entry[0] += 1
        entry[1] += len(text)

    def answer(self, text):
        item = "[answered] " + text
        if item not in self.user:
            self.user.append(item)
        return item

    def event_answer(self, body):
        body = " ".join(html.unescape(body).split())
        self.event_answers[self.answer(body)] = body.replace("\\", "")

    def finish(self):
        """Drop the raw copy of an answer that was also recorded in structured form."""
        covered = {item for item, raw in self.event_answers.items() if any(q in raw for q in self.questions)}
        self.user = [item for item in self.user if item not in covered]

    def peer(self, text, origin):
        if "<agent-message" in text or "[Subagent hand-back]" in text:
            self.drop("subagent reports", text)
            return
        body = str(origin.get("body") or text).strip()
        short = " ".join(body[:PEER_CAP].split())
        if len(body) > PEER_CAP:
            short += " [... %d chars cut]" % (len(body) - PEER_CAP)
        item = "[message from another session %s] %s" % (origin.get("name") or "", short)
        if item not in self.user:
            self.user.append(item)

    def user_text(self, text, entry, origin):
        text = text.strip()
        if not text:
            return
        kind = origin.get("kind")
        if entry.get("isCompactSummary") or text.startswith("This session is being continued from"):
            return self.drop("compaction summaries", text)
        if kind == "task-notification" or text.startswith("<task-notification>"):
            return self.drop("task notifications", text)
        if kind == "peer" or text.startswith("Another Claude session sent"):
            return self.peer(text, origin)
        if text.startswith("Base directory for this skill:"):
            name = os.path.basename(text.split("\n", 1)[0].split(":", 1)[1].strip().rstrip("/"))
            if name and name not in self.skills:
                self.skills.append(name)
            return self.drop("skill bodies", text)
        if entry.get("isMeta"):
            label = "system reminders" if text.startswith("<system-reminder>") else "harness notes"
            return self.drop(label, text)
        if kind == "auto-continuation":
            return self.drop("auto-continuations", text)

        for match in REMINDER.finditer(text):
            self.drop("system reminders", match.group(0))
        text = REMINDER.sub("", text).strip()
        if not text:
            return
        if text.startswith(("<local-command-", "<bash-stdout>", "<bash-stderr>")):
            return self.drop("command output", text)
        if text.startswith(("<command-name>", "<command-message>")):
            name = re.search(r"<command-name>(.*?)</command-name>", text, re.S)
            args = re.search(r"<command-args>(.*?)</command-args>", text, re.S)
            text = " ".join(m.group(1).strip() for m in (name, args) if m and m.group(1).strip()) or text
        elif text.startswith("<bash-input>"):
            text = "! " + text[len("<bash-input>"):].split("</bash-input>")[0].strip()
        self.user.append(text)

    def repl_events(self, text):
        for match in EVENT.finditer(text):
            eval_id = re.search(r'\beval="(\d+)"', match.group(1))
            if eval_id and eval_id.group(1) in self.ask_evals:
                for found in ANSWERS.finditer(match.group(2)):
                    self.event_answer(found.group(1))

    def tool_result(self, block, entry):
        result = entry.get("toolUseResult")
        if isinstance(result, dict) and isinstance(result.get("answers"), dict):
            notes = result.get("annotations") or {}
            for question, reply in result["answers"].items():
                note = (notes.get(question) or {}).get("notes")
                self.questions.append(" ".join(question.split()))
                self.answer("%s => %s%s" % (question, reply, " (note: %s)" % note if note else ""))
            return
        content = block.get("content")
        if not isinstance(content, str):
            content = "\n".join(b.get("text", "") for b in content or [] if isinstance(b, dict))
        if block.get("tool_use_id") in self.ask_ids:
            dispatched = re.match(r"\(dispatched #(\d+)\)", content)
            if dispatched:
                self.ask_evals.add(dispatched.group(1))
            else:
                for found in ANSWERS.finditer(content):
                    self.event_answer(found.group(1))
        self.repl_events(content)

    def entry(self, entry):
        kind = entry.get("type")
        if kind == "attachment":
            att = entry.get("attachment") or {}
            if att.get("type") == "poll_events":
                for envelope in att.get("envelopes") or []:
                    self.repl_events(str(envelope))
            elif att.get("type") == "queued_command" and isinstance(att.get("prompt"), str):
                # typed (or delivered) while the model was working: no "user" record
                origin = att.get("origin") or {}
                flags = {"isMeta": att.get("isMeta") and origin.get("kind") != "peer"}
                if origin.get("kind") in (None, "human"):
                    self.queued.add(att["prompt"].strip())
                self.user_text(att["prompt"], flags, origin)
            return
        if kind not in ("user", "assistant"):
            return
        content = (entry.get("message") or {}).get("content")
        if entry.get("isSidechain"):
            return self.drop("sidechain records")
        if kind == "assistant":
            if isinstance(content, str):
                content = [{"type": "text", "text": content}]
            for block in content or []:
                if block.get("type") == "tool_use":
                    code = str((block.get("input") or {}).get("code", ""))
                    if block.get("name") == "REPL" and re.search(r"AskUserQuestion\s*\(", code):
                        self.ask_ids.add(block.get("id"))
                elif block.get("type") == "text":
                    text = block.get("text", "").strip()
                    if entry.get("isApiErrorMessage"):
                        self.drop("API errors", text)
                    elif text and text not in ("(no content)", "No response requested."):
                        self.assistant.append(text)
            return
        origin = entry.get("origin") if isinstance(entry.get("origin"), dict) else {}
        if isinstance(content, str):
            content = [{"type": "text", "text": content}]
        for block in content or []:
            if block.get("type") == "text":
                text = block.get("text", "")
                if text.strip() in self.queued:
                    self.queued.discard(text.strip())  # one echo per queued prompt
                else:
                    self.user_text(text, entry, origin)
            elif block.get("type") == "tool_result":
                self.tool_result(block, entry)


def load(path):
    transcript = Transcript(path)
    with open(path, errors="replace") as handle:
        for line in handle:
            try:
                transcript.entry(json.loads(line))
            except (ValueError, AttributeError, TypeError):
                if line.strip():
                    transcript.drop("unreadable records", line)
    transcript.finish()
    return transcript


def cut(text, cap):
    if cap is None or len(text) <= cap:
        return text
    head = cap * 3 // 4
    tail = cap - head
    return "%s\n[... %d chars cut ...]\n%s" % (text[:head], len(text) - cap, text[-tail:])


def omit_middle(items, budget):
    """Keep items from both ends within budget, marking what was left out."""
    head, tail, used, low, high = [], [], 0, 0, len(items) - 1
    from_end = True
    while low <= high:
        item = items[high] if from_end else items[low]
        if used + len(item) > budget and (head or tail):
            break
        used += len(item)
        if from_end:
            tail.insert(0, item)
            high -= 1
        else:
            head.append(item)
            low += 1
        from_end = not from_end
    if low > high:
        return head + tail
    skipped = items[low:high + 1]
    marker = "[... %d items (%d chars) omitted here; rerun with FULL=1 to print them ...]" % (
        len(skipped), sum(map(len, skipped)))
    return head + [marker] + tail


def render(transcripts, full, budget):
    levels = [(None, None)] if full else LEVELS
    for user_cap, assistant_cap in levels:
        sections = [([cut(i, user_cap) for i in t.user], [cut(i, assistant_cap) for i in t.assistant])
                    for t in transcripts]
        total = sum(len(i) for pair in sections for items in pair for i in items)
        if total <= budget:
            break
    for transcript, (user, assistant) in zip(transcripts, sections):
        if not full and total > budget:
            user = omit_middle(user, len("".join(user)) * budget // total)
            assistant = omit_middle(assistant, len("".join(assistant)) * budget // total)
        print("--- transcript: %s ---" % transcript.path)
        for title, items in (("user turns", user), ("assistant narrative", assistant)):
            print("--- %s ---" % title)
            for item in items:
                print("> %s\n" % item)
        if transcript.filtered:
            parts = []
            for label, (count, chars) in sorted(transcript.filtered.items()):
                detail = "%d chars" % chars
                if label == "skill bodies" and transcript.skills:
                    detail += ": " + ", ".join(transcript.skills)
                parts.append("%s %d (%s)" % (label, count, detail))
            print("--- filtered: %s ---" % "; ".join(parts))


def main():
    full = os.environ.get("FULL") == "1"
    try:
        budget = int(os.environ.get("TRANSCRIPT_MAX_CHARS") or 100000)
    except ValueError:
        sys.exit("TRANSCRIPT_MAX_CHARS must be a whole number")
    sys.stdout.reconfigure(errors="replace")
    render([load(path) for path in sys.argv[1:]], full, budget)


if __name__ == "__main__":
    main()
