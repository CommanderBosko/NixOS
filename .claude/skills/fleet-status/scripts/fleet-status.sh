#!/usr/bin/env bash
# fleet-status.sh — read-only health sweep across all NixOS hosts.
# For each host: current generation, NixOS version, failed units, uptime,
# whether a generation is staged (profile vs current system differ), whether a
# reboot is pending (booted vs current system kernel/initrd differ), and whether
# the running commit is up to date with origin/main or needs a rebuild (main=).
# Safe: read-only (the one write is git fetch). No sudo anywhere.
#
# Usage: fleet-status.sh [--no-fetch]
#   --no-fetch   compare with the last fetched origin/main (offline)
#
# Host list and SSH targets are read from the single source of truth at
# .claude/hosts.json — do not re-hardcode them here.
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"
source "$REPO/.claude/lib/hosts.sh"
# The commit-vs-ref rules are deploy-state's, shared so the two skills agree.
# shellcheck source=../../deploy-state/scripts/deploy-state-lib.sh
source "$REPO/.claude/skills/deploy-state/scripts/deploy-state-lib.sh"

FETCH=1
case "${1:-}" in
  "") ;;
  --no-fetch) FETCH=0 ;;
  -h|--help) sed -n '2,11p' "$0"; exit 0 ;;
  *) echo "usage: fleet-status.sh [--no-fetch]" >&2; exit 2 ;;
esac
cd "$REPO" || exit 2
if [ "$FETCH" = 1 ]; then
  GIT_TERMINAL_PROMPT=0 timeout 20 git fetch -q origin 2>/dev/null || echo "warn: git fetch failed, using the last fetched origin/main" >&2
fi
REF_SHA="$(git rev-parse --verify -q 'origin/main^{commit}')" || REF_SHA=""

mapfile -t HOSTS < <(hosts_flake_names)
declare -A SSH_TARGET
while IFS=$'\t' read -r name ssh; do
  SSH_TARGET[$name]="$ssh"
done < <(hosts_flake_ssh_pairs)
SELF="$(hostname)"

# Unprivileged probe run on each host; emits one pipe-delimited line.
# "staged=YES" means the latest built generation isn't the running one — a rebuild was
# staged (e.g. via `nh os boot`) but not yet activated/rebooted.
# "reboot=YES" means the running system was switched to a different kernel or initrd than
# the one it booted with — only a reboot activates it.
probe() {
  cat <<'REMOTE'
gen=$(readlink /nix/var/nix/profiles/system 2>/dev/null | sed 's/.*system-//;s/-link//')
ver=$(nixos-version 2>/dev/null)
failed=$(systemctl --failed --no-legend --plain 2>/dev/null | awk '{print $1}' | paste -sd, -)
secs=$(cut -d. -f1 /proc/uptime 2>/dev/null); secs=${secs:-0}
up="$((secs/86400))d $(((secs%86400)/3600))h $(((secs%3600)/60))m"
if [ "$(readlink -f /run/current-system 2>/dev/null)" = "$(readlink -f /nix/var/nix/profiles/system 2>/dev/null)" ]; then
  staged=no
else
  staged=YES
fi
reboot=no
for f in kernel initrd; do
  [ "$(readlink -f /run/booted-system/$f 2>/dev/null)" = "$(readlink -f /run/current-system/$f 2>/dev/null)" ] || reboot=YES
done
rev=$(nixos-version --configuration-revision 2>/dev/null)
echo "gen=${gen:-?}|ver=${ver:-?}|failed=${failed:-none}|up=${up}|staged=${staged}|reboot=${reboot}|rev=${rev}"
REMOTE
}

# The main= column: <running rev> <host>. REBUILD only when the missing commits touch
# a file that can change that host.
main_column() {
  local rev="$1" host="$2" base dirty="" n docs others mine
  [ -n "$REF_SHA" ] || { echo "unknown(no-origin/main)"; return; }
  base="${rev%-dirty}"
  [ "$base" = "$rev" ] || dirty="+dirty"
  case "$(ds_classify "$rev" "$REF_SHA")" in
    LIVE) echo "current$dirty" ;;
    SAME-TREE) echo "current(same-tree-commit)$dirty" ;;
    BEHIND)
      n="$(git rev-list --count "$base..$REF_SHA")"
      read -r docs others mine < <(ds_host_files "$base" "$REF_SHA" "$host")
      if [ "$mine" = 0 ]; then echo "current($n-behind,no-change-for-host)$dirty"
      else echo "REBUILD($n-behind)$dirty"; fi ;;
    AHEAD) echo "ahead$dirty" ;;
    DIVERGED) echo "diverged$dirty" ;;
    NO-REVISION) echo "unknown(no-revision)" ;;
    *) echo "unknown(commit-not-in-clone)$dirty" ;;
  esac
}

echo "==> NixOS fleet status — $(date '+%Y-%m-%d %H:%M:%S') (main = origin/main ${REF_SHA:0:7})"
for h in "${HOSTS[@]}"; do
  if [ "$h" = "$SELF" ]; then
    out=$(bash -c "$(probe)" 2>/dev/null)
  else
    out=$(ssh -o BatchMode=yes -o ConnectTimeout=8 -o StrictHostKeyChecking=accept-new \
          "${SSH_TARGET[$h]}" "bash -s" <<<"$(probe)" 2>/dev/null)
  fi
  if [ -z "${out:-}" ]; then
    printf '  %-16s UNREACHABLE\n' "$h"
  else
    rev="${out##*|rev=}"
    [ "$rev" != "$out" ] || rev=""
    printf '  %-16s %s|main=%s\n' "$h" "${out%|rev=*}" "$(main_column "$rev" "$h")"
  fi
done
