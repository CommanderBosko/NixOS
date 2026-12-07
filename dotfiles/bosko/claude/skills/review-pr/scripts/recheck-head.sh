#!/usr/bin/env bash
# recheck-head.sh - before offering a merge, confirm the PR is still what was reviewed: still open, the
# same head commit, the same base branch, still not a draft, no new conflicts, and the same CI result.
# Read-only.
# Usage: recheck-head.sh <workdir>
# Exit 0 unchanged and open | 3 could not check | 4 something changed, or the PR is no longer open
set -uo pipefail
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=lib.sh
. "$HERE/lib.sh"
WD=${1:-}
rp_workdir_ok "$WD" || { echo "ERROR: give the WORKDIR printed by fetch-pr.sh"; exit 2; }
REPO=$(rp_state_get "$WD" REPO)
PR=$(rp_state_get "$WD" PR)
SHA=$(rp_state_get "$WD" HEAD_SHA)
BASE=$(rp_state_get "$WD" BASE_REF)
DRAFT=$(rp_state_get "$WD" DRAFT)
CI=$(rp_state_get "$WD" CI)
unreadable() { echo "HEAD_RECHECK: NOT EVALUATED - $1"; exit 3; }

now=$(gh api "repos/$REPO/pulls/$PR" --jq '[.head.sha, .state, (.merged | tostring), (.draft | tostring), .base.ref, (.mergeable | tostring)] | join(" ")' 2>"$WD/err") \
  || unreadable "$(rp_clean <"$WD/err" | head -c 200 | tr '\n' ' ')"
read -r cur st merged draft base mergeable <<<"$now"
[[ "$cur" =~ ^[0-9a-f]{40}$ ]] || unreadable "unexpected answer"
if [ "$cur" != "$SHA" ]; then
  echo "HEAD_RECHECK: MOVED - reviewed $SHA, the PR head is now $cur; the review no longer applies, run it again"
  exit 4
fi
if [ "$st" != open ] || [ "$merged" = true ]; then
  echo "HEAD_RECHECK: NOT OPEN - the PR is now $st (merged: $merged)"
  exit 4
fi
if [ "$base" != "$BASE" ]; then
  echo "HEAD_RECHECK: BASE CHANGED - the PR now targets a different branch; the review no longer applies, run it again"
  exit 4
fi
if [ "$draft" = true ] && [ "$DRAFT" != yes ]; then
  echo "HEAD_RECHECK: DRAFT - the PR has been turned back into a draft"
  exit 4
fi
if [ "$mergeable" = false ]; then
  echo "HEAD_RECHECK: CONFLICTS - the PR now conflicts with its base branch"
  exit 4
fi
# CI may have changed without a push (a re-run, a late check): it must still be what the verdict rested on.
view=$(gh pr view "$PR" --repo "$REPO" --json statusCheckRollup 2>"$WD/err") || unreadable "$(rp_clean <"$WD/err" | head -c 200 | tr '\n' ' ')"
read -r p f q k < <(rp_ci_counts <<<"$view")
[ -n "${k:-}" ] || unreadable "could not read the CI state"
nowci=$(rp_ci_word "${p:-0}" "${f:-0}" "${q:-0}" "${k:-0}")
if [ "$nowci" != "$CI" ]; then
  echo "HEAD_RECHECK: CI CHANGED - it was $CI when reviewed and is $nowci now; the review no longer applies, run it again"
  exit 4
fi
echo "HEAD_RECHECK: unchanged - the PR is still open at the reviewed commit $SHA, same base, not a draft, no new conflicts, CI still $CI"
exit 0
