#!/usr/bin/env bash
#
# rollback-input.sh - the newest rev in flake.lock's history that is OLDER than the
# one a root flake input is locked at, and (with --apply) a lock-only rollback to
# it. "Older" by lastModified, so after a rollback it does not offer the bad rev.
#
#   rollback-input.sh INPUT                          read-only: print both revs
#   rollback-input.sh INPUT --apply --reason TEXT    lock it, verify the node,
#                                                    record .claude/temp-pins
#
# The node is looked up through .nodes.root.inputs: the node named like the input
# is often a different one (root "nixpkgs" is node "nixpkgs_3").
# Exit: 0 ok, 1 no earlier rev or the lock did not match (flake.lock restored),
# 2 usage. FLAKE_DIR overrides the repo, for tests.
set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="${FLAKE_DIR:-$(cd "$HERE/../../../.." && pwd)}"
usage() { echo "usage: rollback-input.sh INPUT [--apply --reason TEXT]" >&2; exit 2; }

input="" apply=0 reason=""
while [ $# -gt 0 ]; do
  case "$1" in
    --apply) apply=1; shift ;;
    --reason) [ $# -ge 2 ] || usage; reason="$2"; shift 2 ;;
    -*) usage ;;
    *) [ -z "$input" ] || usage; input="$1"; shift ;;
  esac
done
[ -n "$input" ] || usage
reason="${reason//$'\n'/ }"
if [ "$apply" = 1 ] && [ -z "$reason" ]; then usage; fi

lock="$REPO/flake.lock"
# {locked, original} of a root input; empty for a follows-only or unknown input.
node() {
  jq -cS --arg n "$input" '.nodes.root.inputs[$n] as $k
    | if ($k | type) == "string" then .nodes[$k] | {locked, original} else empty end'
}

cur="$(node <"$lock" | jq -r '.locked.rev // empty')"
cur_time="$(node <"$lock" | jq -r '.locked.lastModified // 0')"
[ -n "$cur" ] || { echo "no locked rev for root input '$input'" >&2; exit 1; }

old="" commit=""
for c in $(git -C "$REPO" log --format=%H -- flake.lock); do
  candidate="$(git -C "$REPO" show "$c:flake.lock" 2>/dev/null | node)"
  rev="$(jq -r '.locked.rev // empty' <<<"$candidate")"
  if [ -n "$rev" ] && [ "$rev" != "$cur" ] &&
    [ "$(jq -r '.locked.lastModified // 0' <<<"$candidate")" -lt "$cur_time" ]; then
    old="$candidate" commit="$c"
    break
  fi
done
[ -n "$old" ] || { echo "flake.lock history has no older rev for '$input'" >&2; exit 1; }

rev="$(jq -r '.locked.rev' <<<"$old")"
ref="$(jq -r '.locked
  | (if .dir then "dir=" + .dir else null end) as $dir
  | if .type == "github" or .type == "gitlab" then
      "\(.type):\(.owner)/\(.repo)/\(.rev)" + (if $dir then "?" + $dir else "" end)
    elif .type == "git" then
      "git+\(.url)?rev=\(.rev)" + (if $dir then "&" + $dir else "" end)
    else empty end' <<<"$old")"
[ -n "$ref" ] || { echo "cannot build an override ref for this input type; use /pin-input" >&2; exit 1; }

echo "input:     $input"
echo "current:   $cur"
echo "previous:  $rev  (presumed good; as locked at $(git -C "$REPO" log -1 --format='%h %cs %s' "$commit"))"
echo "ref:       $ref"
[ "$apply" = 1 ] || exit 0

backup="$(mktemp)" || exit 1
trap 'rm -f "$backup"' EXIT
cp "$lock" "$backup" || exit 1
if ! nix flake lock "$REPO" --override-input "$input" "$ref"; then
  cp "$backup" "$lock"
  echo "nix flake lock failed; flake.lock restored" >&2
  exit 1
fi
want="$(jq -cS '{rev: .locked.rev, narHash: .locked.narHash, original}' <<<"$old")"
got="$(node <"$lock" | jq -cS '{rev: .locked.rev, narHash: .locked.narHash, original}')"
if [ "$want" != "$got" ]; then
  cp "$backup" "$lock"
  echo "lock node differs from the earlier one; flake.lock restored" >&2
  echo "wanted: $want" >&2
  echo "got:    $got" >&2
  exit 1
fi

pins="$REPO/.claude/temp-pins"
mkdir -p "$REPO/.claude"
keep=""
[ -f "$pins" ] && keep="$(awk -v n="$input" '$1 != n' "$pins")"
{
  [ -n "$keep" ] && printf '%s\n' "$keep"
  printf '%s %s %s\n' "$input" "$rev" "$reason"
} >"$pins"
echo "rolled back $input (lock only); recorded in .claude/temp-pins"
