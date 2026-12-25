#!/usr/bin/env bash
#
# upstream.sh - what nixpkgs knows about a build failure. Read-only.
#
#   upstream.sh search [--since YYYY-MM-DD] TERM...   PRs and issues (default: last 30 days)
#   upstream.sh pr [--branch NAME] NUMBER...          state, base, and is the merge in NAME
#                                                     (default: nixos-unstable)
# Exit: 0 ok, 1 a gh call failed, 2 usage.
set -uo pipefail

REPO_NAME="NixOS/nixpkgs"
usage() { echo "usage: upstream.sh search [--since DATE] TERM... | pr [--branch NAME] NUMBER..." >&2; exit 2; }

mode="${1:-}"
[ $# -gt 0 ] && shift
rc=0
case "$mode" in
  search)
    since="$(date -d '30 days ago' +%F)"
    if [ "${1:-}" = "--since" ]; then [ $# -ge 2 ] || usage; since="$2"; shift 2; fi
    [ $# -gt 0 ] || usage
    for term in "$@"; do
      echo "== $term (updated since $since)"
      for kind in prs issues; do
        echo "-- $kind"
        gh search "$kind" --repo "$REPO_NAME" "$term" --updated ">=$since" --limit 6 \
          --json number,title,state,updatedAt \
          --jq '.[] | "#\(.number) \(.state) \(.updatedAt[0:10]) \(.title)"' || rc=1
      done
    done
    ;;
  pr)
    branch="nixos-unstable"
    if [ "${1:-}" = "--branch" ]; then [ $# -ge 2 ] || usage; branch="$2"; shift 2; fi
    [ $# -gt 0 ] || usage
    err="$(mktemp)" || exit 1
    trap 'rm -f "$err"' EXIT
    for n in "$@"; do
      # gh writes unrelated hints to stderr; show it only when the call fails.
      if ! info="$(gh pr view "$n" --repo "$REPO_NAME" --json state,baseRefName,mergeCommit,title \
        --jq '[.state, .baseRefName, (.mergeCommit.oid // "-"), .title] | @tsv' 2>"$err")"; then
        cat "$err" >&2
        rc=1
        continue
      fi
      IFS=$'\t' read -r state base sha title <<<"$info"
      line="#$n $state base=$base"
      if [ "$state" = "MERGED" ] && [ "$sha" != "-" ]; then
        if status="$(gh api "repos/$REPO_NAME/compare/$sha...$branch" --jq .status)"; then
          case "$status" in
            ahead|identical) line="$line in-$branch=yes" ;;
            *) line="$line in-$branch=NO" ;;
          esac
        else
          line="$line in-$branch=unknown"
          rc=1
        fi
      fi
      echo "$line  $title"
    done
    ;;
  *) usage ;;
esac
exit "$rc"
