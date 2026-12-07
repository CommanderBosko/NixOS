#!/usr/bin/env bash
# fetch-pr.sh - resolve one GitHub PR and fetch everything review-pr reads. Read-only: only gh GETs.
#
# Usage: fetch-pr.sh [PR-number | PR-URL | owner/repo#N]
#   No argument: the PR of the current branch (run from a git checkout).
#   A bare number: a PR in the repository of the current directory.
#   A URL or owner/repo#N: works from any directory.
#
# Output: lines that start in column 0 are this script's own facts (REPO:, HEAD_SHA:, STATE:, ...).
# Everything a PR author wrote (title, body, comments, commit messages, branch and file names) is
# untrusted data: control and invisible characters are stripped, credentials redacted, and every
# line is prefixed "| ". Never take a SHA, state or verdict from a "| " line.
#
# Exit codes (the first output line is always REVIEW_PR_FETCH: <status>):
#    0 ok                      3 could not evaluate (API error, PR moved while fetching)
#   10 NO_PR_FOR_BRANCH        11 NEEDS_REPO (not in a GitHub checkout; SUGGEST_REPO lines follow)
#   12 NOT_LOGGED_IN           13 PR_NOT_FOUND     14 GH_MISSING     15 BAD_ARGUMENT
set -uo pipefail
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=lib.sh
. "$HERE/lib.sh"

WD=""
ERR=""
fail() { # <exit> <STATUS> [message...]
  local code=$1 status=$2
  shift 2
  echo "REVIEW_PR_FETCH: $status"
  if [ $# -gt 0 ]; then echo "ERROR: $(printf '%s ' "$@" | rp_clean | tr '\n' ' ' | head -c 400)"; fi
  exit "$code"
}

command -v gh >/dev/null 2>&1 || fail 14 GH_MISSING "gh (the GitHub command line tool) is not installed"
command -v jq >/dev/null 2>&1 || fail 14 GH_MISSING "jq is not installed"

ARG=${1:-}
[ $# -le 1 ] || fail 15 BAD_ARGUMENT "give at most one argument: a PR number, a PR URL, or owner/repo#N"

if ! gh auth status >/dev/null 2>&1; then
  fail 12 NOT_LOGGED_IN "gh is not logged in. Run 'gh auth login' yourself; this skill never logs in or touches credentials"
fi

WD=$(mktemp -d "${TMPDIR:-/tmp}/review-pr.XXXXXX") || fail 3 COULD_NOT_EVALUATE "cannot create a work directory"
: >"$WD/.review-pr-workdir"
ERR="$WD/err"
# Housekeeping: work directories hold raw PR text and diffs, so this skill's own, a day old or more, are removed.
# Only a real directory that carries this skill's marker file is ever touched.
touch -d '24 hours ago' "$WD/.age-ref" 2>/dev/null || true
for old in "$(dirname "$WD")"/review-pr.??????; do
  [ "$old" != "$WD" ] && [ -d "$old" ] && [ ! -L "$old" ] && [ -f "$old/.review-pr-workdir" ] && [ "$old/.review-pr-workdir" -ot "$WD/.age-ref" ] && rm -rf -- "$old"
done

gh_failure() { # <what>: classify the stderr of a failed gh call, then exit
  local msg
  msg=$(rp_clean <"$ERR" | head -c 300 | tr '\n' ' ')
  case "$msg" in
    *"gh auth login"* | *"HTTP 401"* | *"Bad credentials"*) fail 12 NOT_LOGGED_IN "gh is not logged in ($msg). Run 'gh auth login' yourself" ;;
    *"Could not resolve to a PullRequest"* | *"no pull requests found"* | *"Could not resolve to a Repository"* | *"HTTP 404"* | *"Not Found"*)
      fail 13 PR_NOT_FOUND "no such PR, or this GitHub account cannot see it ($msg)" ;;
    *) fail 3 COULD_NOT_EVALUATE "$1 failed: $msg" ;;
  esac
}

re_slug='[A-Za-z0-9._-]+'
re_url="^(https?://)?(www\.)?github\.com/($re_slug)/($re_slug)/pull/([0-9]+)([/?#].*)?$"
re_ref="^($re_slug)/($re_slug)#([0-9]+)$"
re_num='^#?([0-9]+)$'

# The repository of the current directory, if it is a GitHub checkout.
CWD_REPO=$(gh repo view --json nameWithOwner --jq .nameWithOwner 2>/dev/null || true)
[[ "$CWD_REPO" =~ ^$re_slug/$re_slug$ ]] || CWD_REPO=""

needs_repo() {
  echo "REVIEW_PR_FETCH: NEEDS_REPO"
  echo "ERROR: the current directory is not a GitHub checkout, so there is no repository to look in"
  local r
  gh repo list --limit 4 --json nameWithOwner --jq '.[].nameWithOwner' 2>/dev/null | while IFS= read -r r; do
    [[ "$r" =~ ^$re_slug/$re_slug$ ]] && echo "SUGGEST_REPO: $r"
  done
  exit 11
}

REPO="" N=""
if [ -z "$ARG" ]; then
  [ -n "$CWD_REPO" ] || needs_repo
  if url=$(gh pr view --json url --jq .url 2>"$ERR"); then
    [[ "$url" =~ $re_url ]] || fail 3 COULD_NOT_EVALUATE "gh returned a PR address I do not recognise"
    REPO="${BASH_REMATCH[3]}/${BASH_REMATCH[4]}"
    N=$((10#${BASH_REMATCH[5]}))
  elif grep -q 'no pull requests found' "$ERR"; then
    echo "REVIEW_PR_FETCH: NO_PR_FOR_BRANCH"
    echo "REPO: $CWD_REPO"
    if list=$(gh pr list --repo "$CWD_REPO" --state open --limit 20 --json number,title,isDraft 2>"$ERR"); then
      echo "OPEN_PRS: $(jq 'length' <<<"$list")"
      jq -r '.[] | "\(.number) \(if .isDraft then "draft" else "ready" end)\t\(.title | gsub("[\r\n]+"; " "))"' <<<"$list" | while IFS=$'\t' read -r head title; do
        echo "OPEN_PR: $head"
        printf '%s\n' "$title" | rp_clean | rp_redact_stream | rp_capline 120 | rp_prefix
      done
    else
      echo "OPEN_PRS: unknown"
      echo "ERROR: could not list the open PRs: $(rp_clean <"$ERR" | head -c 200 | tr '\n' ' ')"
    fi
    exit 10
  else
    gh_failure "gh pr view"
  fi
elif [[ "$ARG" =~ $re_url ]]; then
  REPO="${BASH_REMATCH[3]}/${BASH_REMATCH[4]}"
  N=$((10#${BASH_REMATCH[5]}))
elif [[ "$ARG" =~ $re_ref ]]; then
  REPO="${BASH_REMATCH[1]}/${BASH_REMATCH[2]}"
  N=$((10#${BASH_REMATCH[3]}))
elif [[ "$ARG" =~ $re_num ]]; then
  [ -n "$CWD_REPO" ] || needs_repo
  REPO=$CWD_REPO
  N=$((10#${BASH_REMATCH[1]}))
else
  fail 15 BAD_ARGUMENT "not a PR number, github.com PR URL, or owner/repo#N: $(printf '%s' "$ARG" | head -c 80)"
fi
[ "$N" -gt 0 ] 2>/dev/null || fail 15 BAD_ARGUMENT "a PR number starts at 1"

# ---- fetch -------------------------------------------------------------------------------------
VIEW_FIELDS=number,title,body,state,isDraft,mergeable,mergeStateStatus,reviewDecision,headRefOid,headRefName,baseRefName,isCrossRepository,changedFiles,additions,deletions,author,statusCheckRollup,comments,reviews,commits
gh pr view "$N" --repo "$REPO" --json "$VIEW_FIELDS" >"$WD/view.json" 2>"$ERR" || gh_failure "gh pr view"
jq -e 'type == "object" and (.headRefOid | test("^[0-9a-f]{40}$"))' "$WD/view.json" >/dev/null 2>&1 \
  || fail 3 COULD_NOT_EVALUATE "gh pr view returned data I would not trust (no 40-hex head commit)"

gh api "repos/$REPO/pulls/$N" >"$WD/pull.json" 2>"$ERR" || gh_failure "gh api pulls/$N"
HEAD_SHA=$(jq -r '.headRefOid' "$WD/view.json")
[ "$(jq -r '.head.sha // ""' "$WD/pull.json")" = "$HEAD_SHA" ] \
  || fail 3 COULD_NOT_EVALUATE "the PR head moved while I was reading it; run again"
DEFAULT_BRANCH=$(jq -r '.base.repo.default_branch // ""' "$WD/pull.json")

gh api --paginate --slurp "repos/$REPO/pulls/$N/files?per_page=100" >"$WD/files.raw" 2>"$ERR" || gh_failure "gh api pulls/$N/files"
if ! { jq -c 'add // []' "$WD/files.raw" >"$WD/files.json" 2>/dev/null \
  && jq -e 'type == "array" and all(.[]; (.filename | type) == "string")' "$WD/files.json" >/dev/null 2>&1; }; then
  fail 3 COULD_NOT_EVALUATE "the changed-file list from GitHub was not in the expected shape"
fi
NFILES=$(jq 'length' "$WD/files.json")
REPORTED=$(jq -r '.changedFiles' "$WD/view.json")
FILES_COMPLETE=no
[ "$NFILES" = "$REPORTED" ] && FILES_COMPLETE=yes

# The diff: gh pr diff is exact; it fails on very large PRs (about 20000 lines or 300 files), and then
# the per-file patches from the files list are stitched together instead.
jq -r '.[] | (.previous_filename // .filename) as $o | .filename as $n |
  (if (($o + $n) | test("^[ -~]*$")) and ((($o + $n) | test("[\"\\\\]")) | not)
   then "plain\tdiff --git a/\($o) b/\($n)" else "other\t-" end)' "$WD/files.json" >"$WD/expected.hdr"

section_diff() { # <diff file> -> sections.raw ; MISMATCH line last
  LC_ALL=C awk '
    FILENAME == ARGV[1] { kind[FNR] = $1; sub(/^[^\t]*\t/, ""); want[FNR] = $0; next }
    /^diff --git / {
      if (n) printf "%d\t%d\t%d\t%d\t%d\n", n, s, FNR - 1, h, b
      n++; s = FNR; h = 0; b = 0
      if (kind[n] == "plain" && $0 != want[n]) bad++
      next
    }
    n && /^@@ / { h = 1 }
    n && (/^Binary files / || /^GIT binary patch/) { b = 1 }
    END { if (n) printf "%d\t%d\t%d\t%d\t%d\n", n, s, FNR, h, b; printf "MISMATCH\t%d\t%d\n", bad + 0, n + 0 }
  ' "$WD/expected.hdr" "$1"
}

DIFF_SOURCE=""
if gh pr diff "$N" --repo "$REPO" >"$WD/diff.patch" 2>"$ERR"; then
  section_diff "$WD/diff.patch" >"$WD/sections.raw"
  read -r _ bad cnt < <(tail -n 1 "$WD/sections.raw")
  if [ "$bad" = 0 ] && [ "$cnt" = "$NFILES" ]; then DIFF_SOURCE=gh-pr-diff; fi
fi
if [ -z "$DIFF_SOURCE" ]; then
  jq -r '.[] | (.previous_filename // .filename) as $o | .filename as $n |
    "diff --git a/\($o | tojson | .[1:-1]) b/\($n | tojson | .[1:-1])",
    "--- a/\($o | tojson | .[1:-1])", "+++ b/\($n | tojson | .[1:-1])",
    (.patch // empty)' "$WD/files.json" >"$WD/diff.patch"
  section_diff "$WD/diff.patch" >"$WD/sections.raw"
  read -r _ bad cnt < <(tail -n 1 "$WD/sections.raw")
  { [ "$bad" = 0 ] && [ "$cnt" = "$NFILES" ]; } || fail 3 COULD_NOT_EVALUATE "could not match the diff to the changed-file list"
  DIFF_SOURCE=rest-patches
fi
DIFF_LINES=$(grep -a -c '' "$WD/diff.patch" || true)

# files.tsv: idx, git status, additions, deletions, changes, name (jq @tsv escapes tabs and newlines in a name)
jq -r 'to_entries[] | [(.key + 1), .value.status, .value.additions, .value.deletions,
  (.value.changes // (.value.additions + .value.deletions)),
  (if .value.previous_filename then (.value.previous_filename + " -> " + .value.filename) else .value.filename end)] | @tsv' \
  "$WD/files.json" | rp_strip >"$WD/files.tsv"

# sections.tsv: sec, idx, start, end, status (ok | binary | no-diff-available)
awk -F'\t' '
  FILENAME == ARGV[1] { changes[$1] = $5; next }
  $1 == "MISMATCH" { next }
  { st = "ok"
    if ($5 == 1) st = "binary"
    else if ($4 == 0 && changes[$1] > 0) st = "no-diff-available"
    printf "sec\t%d\t%d\t%d\t%s\n", $1, $2, $3, st }
' "$WD/files.tsv" "$WD/sections.raw" >"$WD/sections.tsv"

# secret scan of the diff (kinds and line numbers only, never a value)
rp_clean <"$WD/diff.patch" | LC_ALL=C awk -v mode=scan -v isdiff=1 "$RP_AWK" >"$WD/secrets.tsv"

# ---- CI, flags ---------------------------------------------------------------------------------
read -r CI_PASS CI_FAIL CI_PEND CI_SKIP < <(rp_ci_counts <"$WD/view.json")
CI=$(rp_ci_word "$CI_PASS" "$CI_FAIL" "$CI_PEND" "$CI_SKIP")

STATE=$(jq -r '.state' "$WD/view.json")
DRAFT=$(jq -r 'if .isDraft then "yes" else "no" end' "$WD/view.json")
MERGEABLE=$(jq -r '.mergeable' "$WD/view.json")
MERGE_STATE=$(jq -r '.mergeStateStatus' "$WD/view.json")
REVIEW_DECISION=$(jq -r '.reviewDecision // ""' "$WD/view.json")
[[ "$REVIEW_DECISION" =~ ^(APPROVED|CHANGES_REQUESTED|REVIEW_REQUIRED|)$ ]] || REVIEW_DECISION=UNKNOWN
FORK=$(jq -r 'if .isCrossRepository then "yes" else "no" end' "$WD/view.json")
BASE_REF=$(jq -r '.baseRefName' "$WD/view.json")
HEAD_REF=$(jq -r '.headRefName' "$WD/view.json")
[[ "$STATE" =~ ^(OPEN|CLOSED|MERGED)$ ]] || fail 3 COULD_NOT_EVALUATE "unexpected PR state from GitHub"
[[ "$MERGEABLE" =~ ^(MERGEABLE|CONFLICTING|UNKNOWN)$ ]] || MERGEABLE=UNKNOWN
[[ "$MERGE_STATE" =~ ^[A-Z_]+$ ]] || MERGE_STATE=UNKNOWN
STACKED=no
[ -n "$DEFAULT_BRANCH" ] && [ "$BASE_REF" != "$DEFAULT_BRANCH" ] && STACKED=yes
WEEKLY=no
[ "$REPO" = "CommanderBosko/NixOS" ] && [ "$FORK" = no ] && [[ "$HEAD_REF" == improve-system/weekly-* ]] && WEEKLY=yes
CWD_IS_PR_REPO=no
[ -n "$CWD_REPO" ] && [ "$(printf '%s' "$CWD_REPO" | tr '[:upper:]' '[:lower:]')" = "$(printf '%s' "$REPO" | tr '[:upper:]' '[:lower:]')" ] && CWD_IS_PR_REPO=yes

# text_block <label> <max chars> <kind-tag>: stdin is raw PR text; prints the cleaned, redacted, prefixed block
text_block() {
  local label=$1 max=$2 raw clean kinds hidden
  raw=$(cat | tr '\000' '\001')
  hidden=$(printf '%s\n' "$raw" | rp_hidden_lines)
  if [ "$hidden" -gt 0 ]; then echo "TEXT_HIDDEN_CHARS: $label $hidden line(s) had control or invisible characters (removed below)"; fi
  clean=$(printf '%s\n' "$raw" | rp_clean)
  kinds=$(printf '%s\n' "$clean" | LC_ALL=C awk -v mode=scan -v isdiff=0 "$RP_AWK" | cut -f2 | sort -u | tr '\n' ' ')
  if [ -n "$kinds" ]; then echo "TEXT_SECRET_SUSPECT: $label ($kinds)"; fi
  if [ -z "$(printf '%s' "$clean" | tr -d '[:space:]')" ]; then echo "| (none)"; return; fi
  printf '%s\n' "$clean" | rp_redact_stream | head -c "$max" | rp_capline 800 | rp_prefix
}

OUT="$WD/fetch.out"
{
  echo "REVIEW_PR_FETCH: ok"
  echo "WORKDIR: $WD"
  echo "REPO: $REPO"
  echo "PR: $N"
  echo "URL: https://github.com/$REPO/pull/$N"
  echo "STATE: $STATE"
  echo "DRAFT: $DRAFT"
  echo "MERGEABLE: $MERGEABLE"
  echo "MERGE_STATE: $MERGE_STATE"
  echo "REVIEW_DECISION: ${REVIEW_DECISION:-none}"
  echo "HEAD_SHA: $HEAD_SHA"
  if [[ "$BASE_REF" =~ ^[A-Za-z0-9._/-]+$ ]]; then echo "BASE_REF: $BASE_REF"; else echo "BASE_REF: (unusual name, see the | line below)"; fi
  echo "FORK: $FORK"
  echo "STACKED: $STACKED"
  echo "WEEKLY: $WEEKLY"
  echo "CWD_REPO: ${CWD_REPO:-none}"
  echo "CWD_IS_PR_REPO: $CWD_IS_PR_REPO"
  echo "CI: $CI (passed $CI_PASS, failed $CI_FAIL, pending $CI_PEND, skipped $CI_SKIP)"
  echo "FILES: $NFILES (GitHub reports $REPORTED) ADDITIONS: $(jq -r '.additions' "$WD/view.json") DELETIONS: $(jq -r '.deletions' "$WD/view.json")"
  echo "FILES_COMPLETE: $FILES_COMPLETE"
  echo "DIFF_SOURCE: $DIFF_SOURCE"
  echo "DIFF_LINES: $DIFF_LINES"
  echo "SECRET_SUSPECTS_IN_DIFF: $(grep -c '' "$WD/secrets.tsv" || true)"
  # FILE: <idx> <status> +<add> -<del> L<start>-L<end> <section status>, and the file name (data) on the
  # next "| " line. At most 150 files and about 6000 characters are listed; the rest are counted.
  head -n 150 "$WD/files.tsv" | cut -f6 | rp_name_lines >"$WD/names.out"
  awk -F'\t' '
    FILENAME == ARGV[1] { start[$2] = $3; end[$2] = $4; st[$2] = $5; next }
    FILENAME == ARGV[2] { nm[FNR] = $0; next }
    { total++ }
    FNR <= 150 {
      l1 = sprintf("FILE: %d %s +%d -%d L%d-L%d %s", $1, $2, $3, $4, start[$1], end[$1], st[$1])
      used += length(l1) + length(nm[FNR]) + 2
      if (used > 6000) next
      print l1; print nm[FNR]; listed++
    }
    END { if (total > listed) printf "FILES_NOT_LISTED: %d (the diff windows and assess.sh still account for every file)\n", total - listed }
  ' "$WD/sections.tsv" "$WD/names.out" "$WD/files.tsv"
  if [[ ! "$BASE_REF" =~ ^[A-Za-z0-9._/-]+$ ]]; then printf '%s\n' "$BASE_REF" | rp_name_lines; fi
  echo "TITLE:"
  jq -r '.title' "$WD/view.json" | text_block title 400
  echo "HEAD_BRANCH:"
  printf '%s\n' "$HEAD_REF" | text_block head-branch 200
  echo "AUTHOR:"
  jq -r '"\(.author.login // "unknown")\(if .author.is_bot then " (bot)" else "" end)"' "$WD/view.json" | text_block author 100
  body_chars=$(jq -r '.body // ""' "$WD/view.json" | wc -c)
  echo "BODY: $body_chars chars$([ "$body_chars" -gt 7000 ] && echo ", only the first 7000 are shown")"
  jq -r '.body // ""' "$WD/view.json" | text_block body 7000
  echo "COMMITS: $(jq '.commits | length' "$WD/view.json") (headlines of the first 30)"
  jq -r '.commits[0:30][] | "\(.oid[0:7]) \(.messageHeadline)"' "$WD/view.json" | text_block commits 4000
  echo "REVIEWS: $(jq '.reviews | length' "$WD/view.json") (the last 10)"
  jq -r '.reviews[-10:][] | "\(.author.login // "unknown") (\(.state)): \(.body | gsub("[\r\n]+"; " "))"' "$WD/view.json" | text_block reviews 5000
  echo "COMMENTS: $(jq '.comments | length' "$WD/view.json") (the last 10)"
  jq -r '.comments[-10:][] | "\(.author.login // "unknown"): \(.body | gsub("[\r\n]+"; " "))"' "$WD/view.json" | text_block comments 6000
  if gh api --paginate --slurp "repos/$REPO/pulls/$N/comments?per_page=100" >"$WD/inline.raw" 2>"$ERR" && jq -c 'add // []' "$WD/inline.raw" >"$WD/inline.json" 2>/dev/null; then
    echo "INLINE_COMMENTS: $(jq 'length' "$WD/inline.json") (the last 15)"
    jq -r '.[-15:][] | "\(.user.login // "unknown") on \(.path): \(.body | gsub("[\r\n]+"; " "))"' "$WD/inline.json" | text_block inline-comments 5000
  else
    echo "INLINE_COMMENTS: not read (the API call failed)"
  fi
  echo "CHECKS:"
  jq -r '(.statusCheckRollup // [])[] | "\(.name // .context // "unnamed") -> \(.conclusion // .state // .status)"' "$WD/view.json" | text_block checks 3000
  echo "FETCH_END: ok"
} >"$OUT"

TEXT_SECRETS=$(grep -c '^TEXT_SECRET_SUSPECT:' "$OUT" || true)

# Every call above must have seen the same head commit: a push in the middle would mix two versions.
[ "$(gh api "repos/$REPO/pulls/$N" --jq '.head.sha' 2>"$ERR")" = "$HEAD_SHA" ] \
  || fail 3 COULD_NOT_EVALUATE "the PR head moved while I was reading it; run again"

{
  echo "REPO=$REPO"
  echo "PR=$N"
  echo "HEAD_SHA=$HEAD_SHA"
  echo "STATE=$STATE"
  echo "DRAFT=$DRAFT"
  echo "MERGEABLE=$MERGEABLE"
  echo "MERGE_STATE=$MERGE_STATE"
  echo "REVIEW_DECISION=$REVIEW_DECISION"
  echo "FORK=$FORK"
  echo "STACKED=$STACKED"
  echo "WEEKLY=$WEEKLY"
  echo "BASE_REF=$BASE_REF"
  echo "CWD_REPO=${CWD_REPO:-none}"
  echo "CWD_IS_PR_REPO=$CWD_IS_PR_REPO"
  echo "CI=$CI"
  echo "CI_PASS=$CI_PASS"
  echo "CI_FAIL=$CI_FAIL"
  echo "CI_PEND=$CI_PEND"
  echo "CI_SKIP=$CI_SKIP"
  echo "NFILES=$NFILES"
  echo "FILES_COMPLETE=$FILES_COMPLETE"
  echo "DIFF_SOURCE=$DIFF_SOURCE"
  echo "DIFF_LINES=$DIFF_LINES"
  echo "TEXT_SECRETS=$TEXT_SECRETS"
} >"$WD/state.env"

cat "$OUT"
exit 0