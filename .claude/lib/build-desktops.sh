#!/usr/bin/env bash
#
# build-desktops.sh — Really build the system toplevel of every desktop host.
#
# Eval-only checks (flake check, deep-eval.sh) can't see a package that fails to
# compile: bump #258 passed both and built on no desktop (rolled back by #259).
# Run this before any flake.lock bump is committed.
#
# The hosts are read from .claude/hosts.json (desktop && flakeHost). They go to
# ONE `nix build --keep-going --no-link`, so shared packages build once, one
# broken package doesn't hide the others, and no result symlink is left behind.
# Nothing is activated.
#
# A cold build runs far past a 10-minute tool timeout: run this as a background
# command. No final "BUILD PASS" line means the build did not pass.
#
# Usage:
#   build-desktops.sh [--flake DIR] [--list] [HOST...]
#
#   --flake DIR   flake to build (default: the repo containing this script)
#   --list        print the hosts that would be built and exit
#   HOST...       build only these hosts (key or alias in hosts.json)
#
# Env: BUILD_DESKTOPS_LOG  full nix output goes here (default: a new temp file)
#
# Exit: 0 all built | 1 build failed | 2 usage / hosts.json error.
#
# Used by the /flake-update-verify and /bump-input skills.

set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$HERE/hosts.sh"

FLAKE="$(cd "$HERE/../.." && pwd)"
LIST_ONLY=0
NAMES=()

while [ $# -gt 0 ]; do
  case "$1" in
    --flake) FLAKE="${2:?--flake needs a value}"; shift 2 ;;
    --list)  LIST_ONLY=1; shift ;;
    -h|--help)
      awk 'NR > 1 && /^#/ { sub(/^# ?/, ""); print; next } NR > 1 { exit }' "${BASH_SOURCE[0]}"
      exit 0
      ;;
    --*) echo "build-desktops.sh: unknown option: $1" >&2; exit 2 ;;
    *)
      host="$(hosts_canonical "$1")"
      [ -n "$host" ] || { echo "build-desktops.sh: unknown host: $1" >&2; exit 2; }
      NAMES+=("$host"); shift
      ;;
  esac
done

if [ "${#NAMES[@]}" -eq 0 ]; then
  if ! all="$(hosts_jq -r '.hosts | to_entries[] | select(.value.desktop and .value.flakeHost) | .key')" || [ -z "$all" ]; then
    echo "build-desktops.sh: no desktop hosts read from $HOSTS_JSON" >&2
    exit 2
  fi
  mapfile -t NAMES <<<"$all"
fi

if [ "$LIST_ONLY" -eq 1 ]; then
  printf '%s\n' "${NAMES[@]}"
  exit 0
fi

attr() { printf '%s#nixosConfigurations.%s.config.system.build.toplevel' "$FLAKE" "$1"; }

targets=()
for name in "${NAMES[@]}"; do targets+=("$(attr "$name")"); done

log="${BUILD_DESKTOPS_LOG:-$(mktemp -t build-desktops.XXXXXX)}"
echo "build-desktops: building ${NAMES[*]} (full log: $log)"

nix build --keep-going --no-link "${targets[@]}" >"$log" 2>&1
rc=$?

failed=0
if [ "$rc" -eq 0 ]; then
  printf 'PASS  %s\n' "${NAMES[@]}"
else
  echo "--- errors (nix build exit $rc) ---"
  grep -E 'error:|Cannot build|builder for .* failed' "$log" | awk '!seen[$0]++' | head -n 40
  echo "--- per host ---"
  # A host passed if its toplevel reached the store; eval only, nothing rebuilds.
  for name in "${NAMES[@]}"; do
    if out="$(nix eval --raw "$(attr "$name").outPath" 2>/dev/null)" && nix path-info "$out" >/dev/null 2>&1; then
      printf 'PASS  %s\n' "$name"
    else
      printf 'FAIL  %s\n' "$name"
      failed=$((failed + 1))
    fi
  done
fi

if [ "$rc" -eq 0 ]; then
  echo "build-desktops: BUILD PASS (${#NAMES[@]} of ${#NAMES[@]} hosts)"
  exit 0
fi
echo "build-desktops: BUILD FAIL ($failed of ${#NAMES[@]} hosts failed)"
exit 1
