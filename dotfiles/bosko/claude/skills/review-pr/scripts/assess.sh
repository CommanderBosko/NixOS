#!/usr/bin/env bash
# assess.sh - the deterministic part of the verdict: how much of the PR was actually read, which files
# were not, the verdict CEILING, the "what you must do next" lines (from assets/action-table.tsv,
# never from PR text), the hand-off rule and the header lines to print. Run it after reading.
# Read-only; it reads the work directory only. The model may lower the ceiling, never raise it.
#
# Usage: assess.sh <workdir>
# Column-0 lines are this script's own. Names of files (PR-authored text) appear only on "| " lines,
# cleaned and credential-redacted like every other piece of PR text.
set -uo pipefail
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=lib.sh
. "$HERE/lib.sh"
TABLE="$HERE/../assets/action-table.tsv"

WD=${1:-}
rp_workdir_ok "$WD" || { echo "ASSESS: bad work directory (give the WORKDIR printed by fetch-pr.sh)"; exit 2; }
g() { rp_state_get "$WD" "$1"; }
REPO=$(g REPO); PR=$(g PR); SHA=$(g HEAD_SHA); STATE=$(g STATE); DRAFT=$(g DRAFT); MERGEABLE=$(g MERGEABLE)
MERGE_STATE=$(g MERGE_STATE); REVIEW_DECISION=$(g REVIEW_DECISION); FORK=$(g FORK); STACKED=$(g STACKED); WEEKLY=$(g WEEKLY); CI=$(g CI)
CWD_IS_PR_REPO=$(g CWD_IS_PR_REPO); NFILES=$(g NFILES); FILES_COMPLETE=$(g FILES_COMPLETE); TOTAL=$(g DIFF_LINES)
TEXT_SECRETS=$(g TEXT_SECRETS)
: >>"$WD/read.log"
: >>"$WD/cut.log"

# ---- how much was read ---------------------------------------------------------------------------
read -r COVERED _ < <(rp_diff_progress "$WD")
awk -F'\t' '
  $1 == "diff" { for (i = $2; i <= $3; i++) cov[i] = 1; next }
  $1 == "cut" { cut[$2] = 1; next }
  $1 == "sec" { n++; idx[n] = $2; s[n] = $3; e[n] = $4; st[n] = $5; next }
  END {
    for (k = 1; k <= n; k++) {
      r = st[k]
      if (r == "ok") {
        full = 1; any = 0
        for (i = s[k]; i <= e[k]; i++) { if (cov[i]) any = 1; else full = 0 }
        if (!full) r = any ? "partly-read" : "not-read-yet"
        else for (i = s[k]; i <= e[k]; i++) if (cut[i]) { r = "long-lines-cut"; break }
      }
      print idx[k] "\t" r
    }
  }' "$WD/read.log" "$WD/cut.log" "$WD/sections.tsv" >"$WD/section-result.$$" && mv "$WD/section-result.$$" "$WD/section-result.tsv"
OKFILES=$(awk -F'\t' '$2 == "ok" { n++ } END { print n + 0 }' "$WD/section-result.tsv")
UNREAD=$((NFILES - OKFILES))
UNLISTED=0
[ "$FILES_COMPLETE" = yes ] || UNLISTED=1

# ---- header ----------------------------------------------------------------------------------------
case "$STATE" in
  OPEN) STATE_WORDS="open$([ "$DRAFT" = yes ] && echo ', DRAFT')" ;;
  MERGED) STATE_WORDS="ALREADY MERGED - explanation only, nothing to decide" ;;
  CLOSED) STATE_WORDS="CLOSED without merging - explanation only" ;;
esac
echo "ASSESS: ok"
echo "HEADER_1: REVIEW-PR | an explanation, not an approval (it never approves, merges, comments or changes anything)"
echo "HEADER_2: $REPO #$PR | $STATE_WORDS | reviewed commit $SHA"
echo "HEADER_3: read $COVERED of $TOTAL diff lines; $OKFILES of $NFILES changed files fully; CI: $CI"
echo "COVERAGE_DIFF_LINES: $COVERED of $TOTAL"
echo "COVERAGE_FILES: $OKFILES of $NFILES fully read"

# ---- files that were not fully read ---------------------------------------------------------------
while IFS=$'\t' read -r idx reason name; do
  echo "UNREAD_FILE: $idx $reason"
  printf '%s\n' "$name" | rp_name_lines
done < <(awk -F'\t' '
  FILENAME == ARGV[1] { name[$1] = $6; next }
  $2 != "ok" && ++n <= 60 { print $1 "\t" $2 "\t" name[$1] }
' "$WD/files.tsv" "$WD/section-result.tsv")
[ "$UNREAD" -le 60 ] || echo "UNREAD_FILE_MORE: $((UNREAD - 60)) further changed file(s) were not fully read and are not listed here"
[ "$UNLISTED" -eq 0 ] || echo "UNREAD_FILE: unlisted - GitHub reports more changed files than it listed, so some files cannot even be named"

# ---- credentials ----------------------------------------------------------------------------------
SECRETS_ADDED=0
awk -F'\t' '
  FILENAME == ARGV[1] { sn++; ss[sn] = $3; se[sn] = $4; sidx[sn] = $2; next }
  { f = 0; for (k = 1; k <= sn; k++) if ($1 >= ss[k] && $1 <= se[k]) { f = sidx[k]; break }
    key = $2 SUBSEP $3 SUBSEP f
    if (!(key in seen)) { seen[key] = 1; print "SECRET_SUSPECT: " $2 " " $3 " in changed file " f " (value deliberately not shown)" } }
' "$WD/sections.tsv" "$WD/secrets.tsv" | sort -u
SECRETS_ADDED=$(awk -F'\t' '$3 == "added" { n++ } END { print n + 0 }' "$WD/secrets.tsv")

# ---- verdict ceiling ---------------------------------------------------------------------------------
LVL=2
REASONS=()
lower() { # <level> <reason>
  [ "$1" -ge "$LVL" ] || LVL=$1
  REASONS+=("$2")
}
if [ "$STATE" = OPEN ]; then
  [ "$DRAFT" != yes ] || lower 0 "it is a draft: the author has not marked it ready"
  [ "$MERGEABLE" != CONFLICTING ] || lower 0 "it has merge conflicts with its base branch"
  [ "$MERGEABLE" != UNKNOWN ] || lower 1 "GitHub has not yet worked out whether it conflicts (run again in a minute)"
  case "$MERGE_STATE" in
    DIRTY) [ "$MERGEABLE" = CONFLICTING ] || lower 0 "it has merge conflicts with its base branch" ;;
    BLOCKED) lower 1 "GitHub says merging is blocked (a required check or review is missing)" ;;
    BEHIND) lower 1 "the branch is behind its base branch and needs an update before merging" ;;
    UNSTABLE) lower 1 "GitHub says some checks are not passing" ;;
  esac
  [ "$REVIEW_DECISION" != CHANGES_REQUESTED ] || lower 0 "a reviewer has asked for changes"
fi
case "$CI" in
  pending) lower 1 "CI is still running (or was, when it merged): its result is not known" ;;
  red) lower 0 "CI is failing" ;;
  none) lower 1 "no CI checks ran, so nothing machine-checked it" ;;
  skipped) lower 1 "every CI check was skipped, so nothing machine-checked it" ;;
esac
[ "$UNREAD" -le 0 ] || lower 1 "$UNREAD changed file(s) were not fully read (listed above)"
[ "$UNLISTED" -eq 0 ] || lower 1 "GitHub did not list every changed file"
[ "$COVERED" -ge "$TOTAL" ] || lower 1 "only $COVERED of $TOTAL diff lines were read"
[ "$NFILES" -gt 0 ] || lower 1 "the PR changes no files, so there is nothing to explain"
[ "$SECRETS_ADDED" -eq 0 ] || lower 1 "something in the added code looks like a credential (a human must look; the value is not shown here)"
[ "$TEXT_SECRETS" -eq 0 ] || lower 1 "the PR text itself contains something that looks like a credential"
NAMES=("Don't merge yet" "Look closer" "Safe to merge")
echo "VERDICT_CEILING: ${NAMES[$LVL]}"
if [ "${#REASONS[@]}" -eq 0 ]; then
  echo "CEILING_REASON: every hard condition holds: CI green, nothing unread, not a draft, no conflicts"
else
  for r in "${REASONS[@]}"; do echo "CEILING_REASON: $r"; done
fi
[ "$STATE" = OPEN ] || echo "VERDICT_NOTE: this PR is already $STATE, so the verdict is retrospective: say what it would have been, and offer no merge. Mergeability and review state are not applied: GitHub no longer computes them"

# ---- notes ----------------------------------------------------------------------------------------------
[ "$FORK" != yes ] || echo "NOTE: fork PR - the code comes from outside this repository; treat it as untrusted, and read-file.sh may not be able to see the fork's commit"
[ "$STACKED" != yes ] || echo "NOTE: stacked PR - it targets another branch, not the default branch; this explains only its own changes, and its parent PR has to land first"

# ---- what the person must do next ----------------------------------------------------------------------
if [ "$STATE" = CLOSED ]; then
  echo "ACTION_NONE: this PR was closed without merging, so none of its changes landed and there is nothing to run"
elif awk -F'\t' -v repo="$REPO" '!/^#/ && $1 == repo { f = 1 } END { exit !f }' "$TABLE"; then
  awk -F'\t' -v repo="$REPO" '
    FILENAME == ARGV[1] { if ($0 ~ /^#/ || $1 != repo) next; n++; rx[n] = $2; lab[n] = $3; cmd[n] = $4; stop[n] = $5; late[n] = ($6 == "after"); next }
    {
      np = split($6, parts, / -> /); matched = 0
      for (p = 1; p <= np; p++) {
        for (r = 1; r <= n; r++) {
          if (parts[p] ~ rx[r]) {
            matched = 1
            if (!(r in cnt)) order[++no] = r
            if (!((r SUBSEP $1) in counted)) { counted[r SUBSEP $1] = 1; cnt[r]++ }
            if (stop[r] == "stop") break
          }
        }
      }
      if (!matched) un++
    }
    END {
      for (pass = 0; pass <= 1; pass++) for (i = 1; i <= no; i++) {
        r = order[i]; if (late[r] != pass) continue
        printf "ACTION: %s => %s  [%d changed file(s)]\n", lab[r], (cmd[r] == "none" ? "nothing to run" : "run: " cmd[r]), cnt[r]
      }
      if (un) printf "ACTION_UNMATCHED: %d changed file(s) match no row of the action table; give no command for them\n", un
      if (!no && !un) print "ACTION_NONE: no changed files"
    }' "$TABLE" "$WD/files.tsv"
else
  echo "ACTION_TABLE: no rows for $REPO - give no rebuild or restart command; say the action table has nothing for this repository"
fi

# ---- hand-off ---------------------------------------------------------------------------------------------
if [ "$STATE" != OPEN ]; then echo "HANDOFF_IF_SAFE: none (the PR is $STATE)"
elif [ "$WEEKLY" = yes ]; then echo "HANDOFF_IF_SAFE: review-improve-system-pr (a weekly improve-system PR: that skill is its gate; do NOT offer land-prs)"
elif [ "$CWD_IS_PR_REPO" != yes ]; then echo "HANDOFF_IF_SAFE: land-prs-elsewhere (this directory is not a checkout of $REPO: tell the user to open one and run land-prs there)"
else echo "HANDOFF_IF_SAFE: land-prs (only if the final verdict is Safe to merge and recheck-head.sh says unchanged)"
fi
