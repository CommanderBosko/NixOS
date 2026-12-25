#!/usr/bin/env bash
# Tests for collect.sh in a throwaway fake repo with stubbed gh, git and sweep
# scripts: no network, no SSH, no real git. Run: bash <this file>
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
FR="$TMP/repo"
mkdir -p "$TMP/bin" "$TMP/mem" "$FR/.claude/skills/whats-outstanding/scripts" \
  "$FR/.claude/skills/deploy-state/scripts" "$FR/.claude/skills/fleet-status/scripts"
cp "$HERE/collect.sh" "$FR/.claude/skills/whats-outstanding/scripts/"
C="$FR/.claude/skills/whats-outstanding/scripts/collect.sh"
echo 'echo "stub-deploy $*"' >"$FR/.claude/skills/deploy-state/scripts/deploy-state.sh"
echo 'echo "stub-fleet $*"' >"$FR/.claude/skills/fleet-status/scripts/fleet-status.sh"

cat >"$FR/flake.lock" <<'JSON'
{"nodes":{
  "root":{},
  "a":{"original":{"type":"github","owner":"O","repo":"dep"}},
  "b":{"original":{"type":"git","url":"ssh://git@github.com/o/priv.git"}},
  "c":{"original":{"type":"github","owner":"x","repo":"other"}}
}}
JSON
cat >"$FR/project-state.md" <<'MD'
## Next Steps

**Session 2 next steps:**
1. newest-item

**Session 1 next steps:**
1. older-item

## Other
MD
echo "note-new" >"$TMP/mem/project_leave_off_20260202.md"
echo "note-old" >"$TMP/mem/project_leave_off_20260101.md"
touch "$TMP/mem/project_leave_off_20260101.md"   # newer mtime, older date

cat >"$TMP/bin/git" <<'SH'
#!/usr/bin/env bash
case "$3" in
  remote) echo "git@github.com:o/r.git" ;;
  log) echo "  abc1234 2026-02-03 commit-since-note" ;;
  fetch) touch "$GIT_STUB_MARK"; [ -z "${GIT_FETCH_FAIL:-}" ] ;;
esac
SH
cat >"$TMP/bin/gh" <<'SH'
#!/usr/bin/env bash
[ -z "${GH_FAIL:-}" ] || { echo "HTTP 401: Bad credentials" >&2; exit 1; }
case "$1 $2" in
  "search prs") echo '[{"url":"https://github.com/o/r/pull/1","number":1,"title":"pr-title","repository":{"nameWithOwner":"o/r"},"updatedAt":"2026-02-01T00:00:00Z"}]' ;;
  "pr view") echo '{"isDraft":false,"headRefName":"br","mergeable":"MERGEABLE","reviewDecision":"","statusCheckRollup":[{"status":"COMPLETED","conclusion":"FAILURE"},{"status":"IN_PROGRESS","conclusion":""},{"state":"SUCCESS"}]}' ;;
  "api repos/"*) echo main ;;
  "api --paginate") [ -n "${GH_EMPTY:-}" ] || echo "  2026-02-01  o/r  [CheckSuite] stub-notice  (ci_activity)" ;;
  "run list") echo '[{"workflowName":"wf","status":"completed","conclusion":"failure","createdAt":"2026-01-01T00:00:00Z","headSha":"1111111aaa","displayTitle":"old"},{"workflowName":"wf","status":"completed","conclusion":"success","createdAt":"2026-02-01T00:00:00Z","headSha":"2222222bbb","displayTitle":"new"}]' ;;
esac
SH
chmod +x "$TMP/bin/git" "$TMP/bin/gh"
export PATH="$TMP/bin:$PATH" WO_MEMORY_DIR="$TMP/mem" GIT_STUB_MARK="$TMP/fetched"

pass=0 fail=0
has() { if grep -qF -- "$2" <<<"$out"; then pass=$((pass + 1)); else fail=$((fail + 1)); echo "FAIL: $1 -- missing '$2'"; fi; }
hasnt() { if grep -qF -- "$2" <<<"$out"; then fail=$((fail + 1)); echo "FAIL: $1 -- unexpected '$2'"; else pass=$((pass + 1)); fi; }
eq() { if [ "$2" = "$3" ]; then pass=$((pass + 1)); else fail=$((fail + 1)); echo "FAIL: $1 -- got '$2', wanted '$3'"; fi; }

out="$(bash "$C" --no-fetch 2>&1)"; rc=$?
eq "all sources ok exits 0" "$rc" 0
hasnt "nothing marked failed" "!! FAILED"
has "deploy-state runs without its own fetch" "stub-deploy --no-fetch"
has "fleet-status runs without its own fetch" "stub-fleet --no-fetch"
eq "--no-fetch skips the fetch" "$([ -e "$GIT_STUB_MARK" ] && echo yes || echo no)" no
has "PR check rollup" "checks: 1 ok, 1 failed, 1 pending"
has "CI covers this repo" "o/r (main) wf: success"
has "CI covers a github flake input" "O/dep (main)"
has "CI covers a git-url flake input" "o/priv (main)"
hasnt "CI skips other owners" "x/other"
hasnt "CI keeps only the newest run" "wf: failure"
has "notifications counted" "1 unread"
has "newest note by date" "note-new"
hasnt "older note skipped" "note-old"
has "newest Next Steps block" "newest-item"
hasnt "older block skipped" "older-item"
has "commits since note" "commit-since-note"

out="$(GH_EMPTY=1 bash "$C" 2>&1)"; rc=$?
has "empty inbox says so" "0 unread"
eq "default run fetches once" "$([ -e "$GIT_STUB_MARK" ] && echo yes || echo no)" yes
eq "default run exits 0" "$rc" 0

out="$(GIT_FETCH_FAIL=1 bash "$C" 2>&1)"; rc=$?
eq "failed fetch exits 1" "$rc" 1
has "failed fetch is flagged" "origin/main may be stale"

out="$(GH_FAIL=1 bash "$C" 2>&1)"; rc=$?
eq "gh failure exits 1" "$rc" 1
has "gh failure is marked" "!! FAILED"
has "gh error is shown" "Bad credentials"
hasnt "a failed inbox is not reported empty" "0 unread"
has "other sources still report" "newest-item"

out="$(WO_MEMORY_DIR="$TMP/absent" bash "$C" 2>&1)"; rc=$?
eq "missing memory dir exits 1" "$rc" 1

bash "$C" --bogus >/dev/null 2>&1; eq "unknown argument exits 2" "$?" 2

echo "collect.test.sh: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
