#!/usr/bin/env bash
# deploy-state.sh — read-only check of what each NixOS host is really running,
# compared with a git ref (default origin/main). Answers "is it live?" / "is the
# deploy still owed?" from the hosts themselves, never from notes.
#
# Usage: deploy-state.sh [--ref <git-ref> | --pr <n>] [--exact] [--no-fetch] [host ...]
#   host ...     host names or aliases from .claude/hosts.json (default: every flake host)
#   --ref REF    compare against REF (branch, tag or sha) instead of origin/main
#   --pr N       compare against the head of GitHub PR N (fetches refs/pull/N/head)
#   --exact      also evaluate REF's toplevel for each host and compare store paths with
#                the running system (slow: one full evaluation per host)
#   --no-fetch   skip git fetch (offline)
#
# Per host: the commit the running system was built from (nixos-version
# --configuration-revision, i.e. system.configurationRevision), the newest
# generation and when it was made, and whether a newer generation is staged.
# Unprivileged probes only, no sudo. Exit 0 (report), 2 on a usage error.

set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"
# shellcheck source=/dev/null
source "$REPO/.claude/lib/hosts.sh"
# shellcheck source=deploy-state-lib.sh
source "$REPO/.claude/skills/deploy-state/scripts/deploy-state-lib.sh"

REF=origin/main
LABEL=""
PR=""
EXACT=0
FETCH=1
ARGS=()
while [ $# -gt 0 ]; do
  case "$1" in
    --ref|--pr)
      [ $# -ge 2 ] || { echo "$1 needs a value" >&2; exit 2; }
      if [ "$1" = "--pr" ]; then PR="$2"; else REF="$2"; fi
      shift 2 ;;
    --exact) EXACT=1; shift ;;
    --no-fetch) FETCH=0; shift ;;
    -h|--help) sed -n '2,19p' "$0"; exit 0 ;;
    -*) echo "unknown option: $1" >&2; exit 2 ;;
    *) ARGS+=("$1"); shift ;;
  esac
done

cd "$REPO" || exit 2

if [ -n "$PR" ]; then
  case "$PR" in ""|*[!0-9]*) echo "--pr needs a PR number" >&2; exit 2 ;; esac
  [ "$FETCH" = 1 ] || { echo "--pr needs the fetch (drop --no-fetch)" >&2; exit 2; }
  git fetch -q origin "refs/pull/$PR/head" 2>/dev/null || { echo "cannot fetch PR $PR" >&2; exit 2; }
  REF=FETCH_HEAD
  LABEL="PR #$PR"
elif [ "$FETCH" = 1 ]; then
  git fetch -q origin 2>/dev/null || echo "warn: git fetch failed, using the last fetched state" >&2
fi

REF_SHA="$(git rev-parse --verify -q "$REF^{commit}")" || { echo "cannot resolve ref: $REF" >&2; exit 2; }
[ -n "$LABEL" ] || LABEL="$REF"
REF_SHORT="$(git rev-parse --short=7 "$REF_SHA")"
SELF="$(hostname)"

if [ "${#ARGS[@]}" -gt 0 ]; then
  HOSTS=()
  for a in "${ARGS[@]}"; do
    c="$(hosts_canonical "$a")"
    [ -n "$c" ] || { echo "unknown host: $a" >&2; exit 2; }
    HOSTS+=("$c")
  done
else
  mapfile -t HOSTS < <(hosts_flake_names)
fi

# Unprivileged probe, run on each host; prints key=value lines.
probe() {
  cat <<'REMOTE'
link=$(readlink /nix/var/nix/profiles/system 2>/dev/null)
echo "rev=$(nixos-version --configuration-revision 2>/dev/null)"
echo "cur=$(readlink -f /run/current-system 2>/dev/null)"
echo "new=$(readlink -f /nix/var/nix/profiles/system 2>/dev/null)"
echo "gen=$(echo "$link" | sed 's/system-//;s/-link//')"
[ -n "$link" ] && echo "when=$(stat -c %y "/nix/var/nix/profiles/$link" 2>/dev/null | cut -d. -f1)"
REMOTE
}

get() { printf '%s\n' "$OUT" | sed -n "s/^$1=//p" | head -1; }

contained_in() { git branch -r --contains "$1" --format='%(refname:short)' 2>/dev/null | grep -v -x -e origin -e origin/HEAD | head -3 | paste -sd, -; }

# Commits and files between the running commit ($1) and the ref, when host $2 is behind.
behind_detail() {
  local n docs others mine f
  local -a info
  n="$(git rev-list --count "$1..$REF_SHA")"
  echo "    $n commit(s) on $LABEL that the running system lacks:"
  git log --oneline --no-decorate -8 "$1..$REF_SHA" | sed 's/^/      /'
  [ "$n" -le 8 ] || echo "      ... and $((n - 8)) more"
  mapfile -t info < <(ds_host_files "$1" "$REF_SHA" "$2")
  read -r docs others mine <<<"${info[0]}"
  echo "    files changed: $docs docs/CI/project-skill only, $others under another host's hosts/ dir, $mine that can change $2"
  for f in "${info[@]:1:15}"; do echo "      $f"; done
}

echo "==> deploy-state: $LABEL = $REF_SHORT ($(git log -1 --format=%cs "$REF_SHA"))  [$(date '+%Y-%m-%d %H:%M:%S')]"
for h in "${HOSTS[@]}"; do
  name="$(printf '%-15s' "$h")"
  if [ "$h" = "$SELF" ]; then
    OUT="$(bash -c "$(probe)" 2>/dev/null)"
  else
    OUT="$(ssh -o BatchMode=yes -o ConnectTimeout=8 -o StrictHostKeyChecking=accept-new \
          "$(hosts_ssh "$h")" "bash -s" <<<"$(probe)" 2>/dev/null)"
  fi
  if [ -z "$OUT" ]; then echo "  $name UNREACHABLE"; continue; fi

  rev="$(get rev)"; cur="$(get cur)"; new="$(get new)"; gen="$(get gen)"; when="$(get when)"
  base="$rev"; dirty=""
  case "$rev" in *-dirty) dirty=" (built from a DIRTY tree: uncommitted edits included)"; base="$(echo "$rev" | sed 's/-dirty$//')" ;; esac
  staged="no"
  [ -z "$new" ] || [ "$new" = "$cur" ] || staged="YES: newest generation $gen is built but not running (needs a reboot)"
  tail="gen $gen ($when), staged: $staged"

  state="$(ds_classify "$rev" "$REF_SHA")"
  case "$state" in
    NO-REVISION)
      echo "  $name NO-REVISION  this generation carries no commit (built before configurationRevision was set, or without it); use --exact. $tail" ;;
    UNKNOWN-COMMIT)
      echo "  $name UNKNOWN-COMMIT  running $rev is not in this clone (fetch, or built elsewhere). $tail" ;;
    LIVE)
      echo "  $name LIVE  running $REF_SHORT = $LABEL$dirty. $tail" ;;
    SAME-TREE)
      echo "  $name LIVE  running $(git rev-parse --short=7 "$base")$dirty, a same-tree commit: identical files to $LABEL ($REF_SHORT), different commit. $tail" ;;
    BEHIND)
      echo "  $name BEHIND  running $(git rev-parse --short=7 "$base")$dirty, $LABEL is $REF_SHORT. $tail"
      behind_detail "$base" "$h" ;;
    AHEAD)
      echo "  $name AHEAD  running $(git rev-parse --short=7 "$base")$dirty, which contains $LABEL ($REF_SHORT) plus $(git rev-list --count "$REF_SHA..$base") more; on: $(contained_in "$base"). $tail" ;;
    *)
      echo "  $name DIVERGED  running $(git rev-parse --short=7 "$base")$dirty is not an ancestor or descendant of $LABEL ($REF_SHORT); on: $(contained_in "$base"). $tail" ;;
  esac

  if [ "$EXACT" = 1 ] && [ -n "$cur" ]; then
    want="$(nix eval --raw "git+file://$REPO?rev=$REF_SHA#nixosConfigurations.$h.config.system.build.toplevel.outPath" 2>/dev/null)"
    if [ -z "$want" ]; then echo "    exact: evaluation of $LABEL failed"
    elif [ "$want" = "$cur" ]; then echo "    exact: the running system IS $LABEL's toplevel"
    elif [ "$state" = SAME-TREE ]; then echo "    exact: paths differ ($cur vs $want), expected for a same-tree commit: the toplevel embeds the commit hash"
    else echo "    exact: running $cur differs from $LABEL's $want"; fi
  fi
done
