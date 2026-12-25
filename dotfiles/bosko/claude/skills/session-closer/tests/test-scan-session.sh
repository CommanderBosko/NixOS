#!/usr/bin/env bash
# Regression test for scripts/scan-session.sh and extract-transcript.py: repo root and transcript
# dir give the same output, harness noise is filtered with a count, real text is kept, cuts are
# marked, and git-changes reports the gh auth preflight. Synthetic transcripts under a throwaway
# HOME, a stub gh, no network.
set -uo pipefail

SKILL_DIR="$(cd "$(dirname "$0")/.." && pwd)"
SCAN="$SKILL_DIR/scripts/scan-session.sh"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

pass=0
fail=0
ok() { pass=$((pass + 1)); echo "ok: $1"; }
bad() { fail=$((fail + 1)); echo "FAIL: $1"; }
has() { if grep -qF -- "$2" <<<"$OUT"; then ok "$1"; else bad "$1 (missing: $2)"; fi; }
hasnt() { if grep -qF -- "$2" <<<"$OUT"; then bad "$1 (present: $2)"; else ok "$1"; fi; }
count() { if [ "$(grep -cF -- "$2" <<<"$OUT")" -eq "$3" ]; then ok "$1"; else bad "$1 (want $3 of: $2)"; fi; }

export HOME="$WORK/home"
REPO="$WORK/repo"
mkdir -p "$REPO"
TDIR="$HOME/.claude/projects/$(sed 's#/#-#g' <<<"$REPO")"
mkdir -p "$TDIR"

python3 - "$TDIR/s1.jsonl" <<'PY'
import json, sys

def user(content, **extra):
    return dict(type="user", message={"content": content}, **extra)

def said(text, **extra):
    return dict(type="assistant", message={"content": [{"type": "text", "text": text}]}, **extra)

def use(i, name, inp):
    return dict(type="assistant", message={"content": [{"type": "tool_use", "id": i, "name": name, "input": inp}]})

def result(i, content, **extra):
    return user([{"type": "tool_result", "tool_use_id": i, "content": content}], **extra)

def queued(prompt, kind, **extra):
    return dict(type="attachment", attachment=dict(type="queued_command", prompt=prompt, origin={"kind": kind}, **extra))

event = ('<event kind="repl-eval" eval="7"><result>{\n answers: {\n  \'Land it?\': \'Yes land\'\n },\n'
         ' annotations: {}\n}</result></event>')
rows = [
    user("please fix the widget", origin={"kind": "human"}),
    user([{"type": "text", "text": "Base directory for this skill: /x/skills/dry-run\n\nSKILLBODY"}], isMeta=True),
    user("<system-reminder>\nMETAREMINDER\n</system-reminder>", isMeta=True),
    user("<system-reminder>\nINLINEREMINDER\n</system-reminder>\nalso check the gadget"),
    user("<task-notification>\nTASKNOISE\n</task-notification>", origin={"kind": "task-notification"}),
    user("This session is being continued from a previous conversation. COMPACTNOISE", isCompactSummary=True),
    user("<command-message>land-prs</command-message>\n<command-name>/land-prs</command-name>\n<command-args>67</command-args>"),
    user("<local-command-stdout>STDOUTNOISE</local-command-stdout>"),
    user("<bash-input>git status</bash-input>"),
    queued("typed while you were working", "human"),
    user("typed while you were working", origin={"kind": "human"}),
    queued('<agent-message from="a1">SUBAGENTNOISE</agent-message>', "peer", isMeta=True),
    use("q1", "AskUserQuestion", {}),
    result("q1", "Your questions have been answered", toolUseResult={"questions": [], "answers": {"Merge it?": "Yes merge"}, "annotations": {}}),
    use("r1", "REPL", {"code": "await tools.AskUserQuestion({questions: []})"}),
    result("r1", "(dispatched #7)"),
    dict(type="attachment", attachment={"type": "poll_events", "envelopes": [event]}),
    result("p1", event),
    use("r2", "REPL", {"code": "await file('x').text()"}),
    result("r2", "answers: {'fake': 'FILECONTENT'}, annotations: {}"),
    said("I chose the small fix because it is safer."),
    said("LONGSTART " + "y" * 6000 + " LONGEND"),
    said("API Error: APINOISE", isApiErrorMessage=True),
]
with open(sys.argv[1], "w") as handle:
    handle.write("".join(json.dumps(r) + "\n" for r in rows))
    handle.write("not json\n")
PY

OUT="$("$SCAN" transcript "$REPO" 2>&1)"
rc=$?
if [ "$rc" -eq 0 ]; then ok "repo root: exit 0"; else bad "repo root: exit $rc: $OUT"; fi
from_root="$OUT"
OUT="$("$SCAN" transcript "$TDIR/" 2>&1)"
if [ "$OUT" = "$from_root" ]; then ok "transcript dir gives the same output as the repo root"; else bad "transcript dir output differs: $OUT"; fi
OUT="$(cd "$REPO" && "$SCAN" transcript . 2>&1)"
if [ "$OUT" = "$from_root" ]; then ok "relative path works"; else bad "relative path output differs: $OUT"; fi

OUT="$from_root"
for want in "please fix the widget" "also check the gadget" "> /land-prs 67" "> ! git status" \
  "[answered] Merge it? => Yes merge" "[answered] 'Land it?': 'Yes land'" \
  "I chose the small fix because it is safer." "LONGSTART" "LONGEND" "chars cut ..."; do
  has "kept: $want" "$want"
done
for noise in SKILLBODY METAREMINDER INLINEREMINDER TASKNOISE COMPACTNOISE STDOUTNOISE SUBAGENTNOISE FILECONTENT APINOISE; do
  hasnt "filtered: $noise" "$noise"
done
count "queued prompt printed once" "typed while you were working" 1
count "answer printed once across poll attachment and result" "Yes land" 1
has "filtered line names the skill" "dry-run)"
for label in "skill bodies 1" "system reminders 2" "task notifications 1" "compaction summaries 1" \
  "command output 1" "subagent reports 1" "API errors 1" "unreadable records 1"; do
  has "counted: $label" "$label"
done

OUT="$(FULL=1 "$SCAN" transcript "$REPO" 2>&1)"
hasnt "FULL=1 cuts nothing" "chars cut"
OUT="$(TRANSCRIPT_MAX_CHARS=60 "$SCAN" transcript "$REPO" 2>&1)"
has "over budget: omission is marked" "omitted here; rerun with FULL=1"

OUT="$("$SCAN" transcript "$WORK/nope" 2>&1)"
rc=$?
if [ "$rc" -ne 0 ]; then ok "missing directory: non-zero"; else bad "missing directory: exit 0"; fi
has "missing directory: says what to pass" "pass the repo root"

# --- gh preflight ---
mkdir -p "$WORK/bin"
cat >"$WORK/bin/gh" <<'GH'
#!/usr/bin/env bash
[ "${GH_BAD:-}" = 1 ] || exit 0
printf 'X The token in hosts.yml is invalid.\n  - Token: SECRETISH\n' >&2
exit 1
GH
chmod +x "$WORK/bin/gh"
export PATH="$WORK/bin:$PATH" GIT_CONFIG_GLOBAL=/dev/null
git init -q -b main "$REPO"
git -C "$REPO" -c user.name=t -c user.email=t@t commit -q --allow-empty -m "init"

OUT="$("$SCAN" git-changes "$REPO" 2>&1)"
has "no origin: preflight skipped" "skipped: no origin remote"
git -C "$REPO" remote add origin https://github.com/fake/repo.git
OUT="$("$SCAN" git-changes "$REPO" 2>&1)"
has "good token: ok" "ok: gh is authenticated"
hasnt "good token: no failure" "GH AUTH FAILED"
OUT="$(GH_BAD=1 "$SCAN" git-changes "$REPO" 2>&1)"
rc=$?
has "bad token: reported" "GH AUTH FAILED"
has "bad token: gh's reason shown" "is invalid"
hasnt "bad token: token line not echoed" "SECRETISH"
has "bad token: the scan still runs" "--- git status ---"

echo
echo "$pass passed, $fail failed"
[ "$fail" -eq 0 ]
