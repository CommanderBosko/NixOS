#!/usr/bin/env bash
# collect.sh — gather every source of "still open" work, read-only, and print one
# labelled section per source. It reports and decides nothing: the skill checks
# each item and groups them. A source that fails is marked "!! FAILED" so it is
# never read as "nothing outstanding".
#
# Usage: collect.sh [--no-fetch]
#   --no-fetch   compare with the last fetched origin/main (offline)
# Env: WO_MEMORY_DIR (project memory dir override), WO_SOURCE_TIMEOUT (seconds per
#      host sweep, default 240), WO_GH_TIMEOUT (seconds per gh call, default 60).
# Exit 0 every source answered, 1 at least one FAILED, 2 usage error.
set -uo pipefail

FETCH=1
while [ $# -gt 0 ]; do
  case "$1" in
    --no-fetch) FETCH=0; shift ;;
    -h|--help) sed -n '2,12p' "$0"; exit 0 ;;
    *) echo "unknown argument: $1" >&2; exit 2 ;;
  esac
done

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"
SOURCE_TIMEOUT="${WO_SOURCE_TIMEOUT:-240}"
GH_TIMEOUT="${WO_GH_TIMEOUT:-60}"
SLUG="$(git -C "$REPO" remote get-url origin 2>/dev/null | sed -E 's#^.*github\.com[:/]##; s#\.git$##')"
OWNER="${SLUG%%/*}"

tmp="$(mktemp -d)" || exit 2
trap 'rm -rf "$tmp"' EXIT

g() { timeout "$GH_TIMEOUT" gh "$@" </dev/null; }

src_prs() {
  local mine authored all url repo num updated title d detail rc=0
  mine="$(g search prs --owner "$OWNER" --state open --limit 50 --json url,number,title,repository,updatedAt)" || return 1
  authored="$(g search prs --author @me --state open --limit 50 --json url,number,title,repository,updatedAt)" || return 1
  all="$(printf '%s\n%s\n' "$mine" "$authored" | jq -s 'add | unique_by(.url) | sort_by(.updatedAt) | reverse')" || return 1
  jq -r '.[].repository.nameWithOwner' <<<"$all" >"$tmp/pr_repos"
  [ "$(jq length <<<"$all")" -gt 0 ] || { echo "  none"; return 0; }
  while IFS=$'\t' read -r url repo num updated title; do
    if d="$(g pr view "$url" --json isDraft,headRefName,mergeable,reviewDecision,statusCheckRollup)"; then
      detail="$(jq -r '
        [.statusCheckRollup[]? | (.conclusion // .state // "")] as $v
        | ($v | map(select(IN("FAILURE","ERROR","TIMED_OUT","CANCELLED","ACTION_REQUIRED","STARTUP_FAILURE"))) | length) as $bad
        | ($v | map(select(IN("SUCCESS","SKIPPED","NEUTRAL"))) | length) as $ok
        | "branch \(.headRefName)" + (if .isDraft then " | DRAFT" else "" end)
          + " | checks: " + (if ($v|length) == 0 then "none" else "\($ok) ok, \($bad) failed, \(($v|length) - $ok - $bad) pending" end)
          + " | mergeable: \(.mergeable) | review: " + (if (.reviewDecision // "") == "" then "none" else .reviewDecision end)
      ' <<<"$d")"
    else
      detail="detail unavailable"; rc=1
    fi
    printf '  %s#%s %s\n    %s | updated %s | %s\n' "$repo" "$num" "$title" "$detail" "${updated:0:10}" "$url"
  done < <(jq -r '.[] | [.url, .repository.nameWithOwner, .number, .updatedAt, .title] | @tsv' <<<"$all")
  return "$rc"
}

# Latest run per workflow on the default branch of: this repo, the owner's own
# repos pulled in as flake inputs, and the owner's repos that have an open PR.
src_ci() {
  local repos r branch runs rc=0
  repos="$({
    echo "$SLUG"
    jq -r --arg o "$OWNER" '
      .nodes[] | (.original // {})
      | if .type == "github" and ((.owner // "" | ascii_downcase) == ($o | ascii_downcase)) then "\(.owner)/\(.repo)"
        elif ((.url // "") | test("github\\.com[/:]" + $o + "/"; "i")) then (.url | capture("github\\.com[/:](?<s>[^/]+/[^/?#]+)").s | sub("\\.git$"; ""))
        else empty end' "$REPO/flake.lock"
    [ -f "$tmp/pr_repos" ] && grep -i "^$OWNER/" "$tmp/pr_repos"
  } | awk 'NF && !seen[tolower($0)]++')"
  for r in $repos; do
    if ! branch="$(g api "repos/$r" --jq .default_branch)" ||
       ! runs="$(g run list --repo "$r" --branch "$branch" --limit 30 --json workflowName,status,conclusion,createdAt,headSha,displayTitle)"; then
      echo "  $r: UNKNOWN (gh failed)"; rc=1; continue
    fi
    [ "$(jq length <<<"$runs")" -gt 0 ] || { echo "  $r ($branch): no runs"; continue; }
    jq -r --arg r "$r" --arg b "$branch" '
      group_by(.workflowName) | map(max_by(.createdAt)) | .[]
      | "  \($r) (\($b)) \(.workflowName): \(if .status == "completed" then .conclusion else .status end)  \(.headSha[0:7]) \(.createdAt[0:16])Z  \(.displayTitle)"' <<<"$runs"
  done
  return "$rc"
}

src_notifications() {
  local out n
  out="$(g api --paginate notifications --jq '.[] | "  \(.updated_at[0:10])  \(.repository.full_name)  [\(.subject.type)] \(.subject.title)  (\(.reason))"')" || return 1
  [ -n "$out" ] || { echo "  0 unread"; return 0; }
  n="$(wc -l <<<"$out")"
  echo "  $n unread"
  sort -r <<<"$out" | awk 'NR <= 40'
  [ "$n" -le 40 ] || echo "  ... and $((n - 40)) more"
}

# Newest leave-off note by the date in its name (mtime only if it has none):
# later edits to an old note must not make it "newest".
src_leave_off() {
  local dir="${WO_MEMORY_DIR:-}" t f key best="" bestkey=""
  if [ -z "$dir" ]; then
    t="$(bash "$REPO/dotfiles/bosko/claude/skills/lib/find-transcript-dir.sh" "$REPO")" || return 1
    dir="$t/memory"
  fi
  [ -d "$dir" ] || { echo "no memory dir at $dir" >&2; return 1; }
  for f in "$dir"/*leave*off*.md; do
    [ -f "$f" ] || continue
    key="$(basename "$f" | grep -oE '[0-9]{8}' | tail -1)"
    [ -n "$key" ] || key="$(date -r "$f" +%Y%m%d)"
    [[ "$key" > "$bestkey" ]] && { best="$f"; bestkey="$key"; }
  done
  [ -n "$best" ] || { echo "  no leave-off note"; return 0; }
  echo "$bestkey" >"$tmp/note_key"
  echo "  file: $best (dated $bestkey, $(( ($(date +%s) - $(date -d "$bestkey" +%s)) / 86400 )) days old)"
  cat "$best"
}

# Only the newest "**Session N ...**" block; older blocks are history.
src_next_steps() {
  local f="$REPO/project-state.md" block
  [ -f "$f" ] || { echo "  no project-state.md"; return 0; }
  block="$(awk '/^## /{insec = ($0 ~ /^## Next Steps/); next}
    insec && /^\*\*Session /{n++; if (n > 1) exit}
    insec && n == 1' "$f")"
  [ -n "$block" ] || block="$(awk '/^## /{insec = ($0 ~ /^## Next Steps/); next} insec && ++n <= 60' "$f")"
  [ -n "$block" ] && echo "$block" || echo "  no Next Steps section"
}

src_since_note() {
  local d out
  [ -f "$tmp/note_key" ] || { echo "  no leave-off note to count from"; return 0; }
  d="$(cat "$tmp/note_key")"
  out="$(git -C "$REPO" log -n 40 --format='  %h %cs %s' --since="${d:0:4}-${d:4:2}-${d:6:2} 00:00" origin/main)" || return 1
  echo "${out:-  none}"
}

run() { # run <name> <command...>
  local name="$1"; shift
  "$@" >"$tmp/$name.out" 2>"$tmp/$name.err"
  echo $? >"$tmp/$name.rc"
}

failed=0
section() { # section <name> <title>
  local rc
  rc="$(cat "$tmp/$1.rc" 2>/dev/null || echo 1)"
  printf '\n===== %s =====\n' "$2"
  cat "$tmp/$1.out" 2>/dev/null
  [ "$rc" = 0 ] && return
  failed=1
  [ "$rc" = 124 ] && rc="124, timed out"
  echo "!! FAILED (exit $rc): section incomplete. Report it as not checked, never as nothing outstanding."
  tail -5 "$tmp/$1.err" 2>/dev/null | sed 's/^/   /'
}

github() { run prs src_prs; run ci src_ci; }

# Fetch once here and tell both sweeps not to: two concurrent fetches in one
# repo can fail on ref locks and leave a sweep comparing against a stale main.
[ "$FETCH" = 0 ] || run fetch env GIT_TERMINAL_PROMPT=0 git -C "$REPO" fetch -q origin

run deploy timeout "$SOURCE_TIMEOUT" bash "$REPO/.claude/skills/deploy-state/scripts/deploy-state.sh" --no-fetch &
run fleet timeout "$SOURCE_TIMEOUT" bash "$REPO/.claude/skills/fleet-status/scripts/fleet-status.sh" --no-fetch &
github &
run notifications src_notifications &
wait
run leaveoff src_leave_off
run nextsteps src_next_steps
run sincenote src_since_note

[ "$(cat "$tmp/fetch.rc" 2>/dev/null || echo 0)" = 0 ] || section fetch "git fetch (origin/main may be stale below)"
section deploy "deploy-state"
section fleet "fleet-status"
section prs "open pull requests (own repos + authored upstream)"
section ci "latest CI on default branches"
section notifications "unread GitHub notifications"
section leaveoff "newest leave-off note (claims, verify before listing)"
section nextsteps "project-state.md newest Next Steps (claims, verify before listing)"
section sincenote "commits on origin/main since the leave-off note's date"
exit "$failed"
