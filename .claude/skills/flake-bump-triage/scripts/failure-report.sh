#!/usr/bin/env bash
#
# failure-report.sh BUILD_LOG - explain the failures in a log from
# .claude/lib/build-desktops.sh. For each derivation that failed itself (not
# because a dependency did): which desktops need it, log error lines and tail,
# direct referrers, and the chain from a host's toplevel down to it. Read-only.
# Exit: 0 report printed, 1 no failed derivation recognised in the log, 2 usage.
# FLAKE_DIR and HOSTS_JSON override the repo and host list, for tests.
set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="${FLAKE_DIR:-$(cd "$HERE/../../../.." && pwd)}"

buildlog="${1:-}"
[ -f "$buildlog" ] || { echo "usage: failure-report.sh BUILD_LOG" >&2; exit 2; }

short() { sed -E -e 's/\x1b\[[0-9;]*m//g' -e 's#/nix/store/[a-z0-9]{32}-##g'; }

failed="$(sed 's/\x1b\[[0-9;]*m//g' "$buildlog" | awk -v q="'" '
  index($0, "error: Cannot build " q) == 1 { split($0, a, q); pending = a[2]; next }
  pending != "" && /^ *Reason:/ { if ($0 !~ /dependenc(y|ies) failed/) print pending; pending = ""; next }
  index($0, "error: hash mismatch in fixed-output derivation " q) == 1 { split($0, a, q); print a[2] }
  index($0, "error: builder for " q) == 1 && /failed with/ { split($0, a, q); print a[2] }
' | sort -u)"
if [ -z "$failed" ]; then
  echo "no failed derivation recognised; end of the log:"
  tail -n 20 "$buildlog" | sed 's/^/  /'
  exit 1
fi

hosts="$(bash "$HERE/../../../lib/build-desktops.sh" --list)" || exit 2
declare -A top
for h in $hosts; do
  if drv="$(nix eval --raw "$REPO#nixosConfigurations.$h.config.system.build.toplevel.drvPath" </dev/null 2>/dev/null)"; then
    top[$h]="$drv"
  else
    echo "$h: does not evaluate, so it is missing from the chains below"
  fi
done

while read -r drv; do
  users=() chains="" prev="" prev_host=""
  for h in $hosts; do
    [ -n "${top[$h]:-}" ] || continue
    chain="$(nix why-depends --derivation "${top[$h]}" "$drv" </dev/null 2>&1 | short)"
    case "$chain" in *"does not depend on"*) continue ;; esac
    users+=("$h")
    # The first line is the host's own system drv, so compare without it.
    body="$(printf '%s\n' "$chain" | tail -n +2)"
    if [ -n "$prev_host" ] && [ "$body" = "$prev" ]; then
      chains+="--- why $h needs it: same chain as $prev_host"$'\n'
    else
      chains+="--- why $h needs it"$'\n'"$chain"$'\n'
      prev="$body" prev_host="$h"
    fi
  done

  name="$(printf '%s' "$drv" | short)"
  echo "=== ${name%.drv}  (hosts: $(IFS=,; echo "${users[*]}"))"
  echo "drv: $drv"
  # Drop colour and link escapes, and packaging lines that only name files called *error*.
  log="$(nix log "$drv" </dev/null 2>/dev/null |
    sed -e 's/\x1b\[[0-9;]*m//g' -e 's/\x1b\]8;;[^\x07]*\x07//g' |
    grep -vE '^[[:space:]]*$|DEBUG|^(adding|copying) ')"
  if [ -z "$log" ]; then
    echo "(no build log for this derivation)"
  else
    echo "--- error lines"
    printf '%s\n' "$log" | grep -iE -A2 'error|failed|assert|exception|traceback|no solution found|no package metadata|hash mismatch' | tail -n 15 | cut -c1-300
    echo "--- log tail"
    printf '%s\n' "$log" | tail -n 8 | cut -c1-300
  fi
  echo "--- direct referrers"
  nix-store -q --referrers "$drv" </dev/null 2>/dev/null | grep -vxF "$drv" | short | sort -u | head -n 10
  printf '%s\n' "$chains"
done <<<"$failed"
