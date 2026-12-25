#!/usr/bin/env bash
#
# prestage.sh — pre-build other hosts' system toplevels on gaming and copy the
# closures to them. It never activates anything: 'stage' builds and copies,
# 'report' only reads over ssh and PRINTS the hand-off command.
#
# Usage:
#   prestage.sh plan   [HOST...] [--rev REF]
#   prestage.sh stage  HOST --rev REF [--mode boot|switch] [--dry-run]
#   prestage.sh report HOST STORE_PATH [--mode boot|switch]
#
#   plan    Check the tree is clean and HEAD is REF (default HEAD), then print
#           COMMIT and ORIGIN-MAIN, and per host 'HOST <name> <ssh> <reachable|
#           unreachable>' or 'SKIP <name>: <why>'. Default hosts: every desktop
#           flake host except the builder.
#   stage   Re-check the tree, nix build the host's toplevel pinned to REF,
#           nix copy it to the host, then run 'report'. One host per call, so
#           each is its own background task; TERM/INT/HUP stops the running
#           nix child. --dry-run only runs 'nix build --dry-run'.
#   report  Read-only over ssh: diff-closures against the running system, then
#           ONE hand-off command (none if already running or already staged).
#
# Env: PRESTAGE_REPO (flake to build; default: this repo), PRESTAGE_BUILDER
#      (default gaming), HOSTS_JSON (see .claude/lib/hosts.sh), NIX_SSHOPTS.
#
# Exit: 0 ok | 1 refused or failed | 2 usage error | 130 stopped.

set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../../../lib/hosts.sh
source "$HERE/../../../lib/hosts.sh"

REPO="${PRESTAGE_REPO:-$(cd "$HERE/../../../.." && pwd)}"
BUILDER="${PRESTAGE_BUILDER:-gaming}"
SSH_OPTS=(-o BatchMode=yes -o ConnectTimeout=10)
STORE_RE='^/nix/store/[a-z0-9]{32}-nixos-system-[A-Za-z0-9._+-]+$'

die() { echo "ERROR: $*" >&2; exit 1; }
usage_err() {
  echo "ERROR: $*" >&2
  echo "Try: prestage.sh --help" >&2
  exit 2
}

# ---- arguments ---------------------------------------------------------------
SUB="" REV="" MODE="boot" DRY=0
ARGS=()
while [ $# -gt 0 ]; do
  case "$1" in
    -h | --help)
      awk 'NR > 1 && /^#/ { sub(/^# ?/, ""); print; next } NR > 1 { exit }' "${BASH_SOURCE[0]}"
      exit 0 ;;
    --rev) [ $# -ge 2 ] || usage_err "--rev needs a value"; REV="$2"; shift 2 ;;
    --mode) [ $# -ge 2 ] || usage_err "--mode needs a value"; MODE="$2"; shift 2 ;;
    --dry-run) DRY=1; shift ;;
    -*) usage_err "unknown option: $1" ;;
    *)
      if [ -z "$SUB" ]; then SUB="$1"; else ARGS+=("$1"); fi
      shift ;;
  esac
done
case "$MODE" in boot | switch) ;; *) usage_err "--mode must be boot or switch, got '$MODE'" ;; esac
case "$REV" in -*) usage_err "bad --rev: $REV" ;; esac

# ---- shared checks -----------------------------------------------------------
require_builder() {
  [ "$(uname -n)" = "$BUILDER" ] || die "this is $(uname -n), not $BUILDER: prestaging builds on $BUILDER, run it there"
}

require_commit() { # <ref> — sets SHA; HEAD must be that commit and the tree clean
  local head dirty
  SHA="$(git -C "$REPO" rev-parse --verify -q "$1^{commit}")" || die "no such commit: $1"
  head="$(git -C "$REPO" rev-parse --verify -q "HEAD^{commit}")" || die "cannot read HEAD in $REPO"
  [ "$SHA" = "$head" ] || die "HEAD is ${head:0:12}, not the intended commit ${SHA:0:12} ($1): check it out first"
  dirty="$(git -C "$REPO" status --porcelain)" || die "git status failed in $REPO"
  if [ -n "$dirty" ]; then
    printf '%s\n' "$dirty" | head -n 5 | sed 's/^/     /' >&2
    die "working tree is not clean (first 5 paths above): commit or set them aside first"
  fi
}

resolve() { # <name> — sets H, TARGET and SKIP (empty when the host can be staged)
  local arch flake
  H="$(hosts_canonical "$1")"
  [ -n "$H" ] || die "unknown host '$1' (known: $(hosts_jq -r '.hosts | keys | join(", ")'))"
  TARGET="$(hosts_ssh "$H")"
  arch="$(hosts_jq -r --arg h "$H" '.hosts[$h].arch // ""')"
  flake="$(hosts_jq -r --arg h "$H" '.hosts[$h].flakeHost // false')"
  SKIP=""
  if [ "$H" = "$BUILDER" ]; then
    SKIP="the build machine itself, nothing to copy: use nh os boot"
  elif [[ "$arch" == aarch64-* ]]; then
    SKIP="aarch64 Pi: use the deploy-pi-host skill"
  elif [ "$flake" != true ]; then
    SKIP="not a flake host"
  elif ! [[ "$TARGET" =~ ^[A-Za-z0-9._-]+@[A-Za-z0-9._-]+$ ]]; then
    SKIP="no usable ssh target in hosts.json"
  fi
}

# ---- report (read-only) ------------------------------------------------------
report() { # <store path> — H and TARGET already resolved
  local path="$1" out rc current profile kernel diff
  out="$(ssh "${SSH_OPTS[@]}" "$TARGET" bash -s -- "$path" <<'REMOTE'
p=$1
[ -e "$p/nixos-version" ] || { echo MISSING; exit 0; }
echo "CURRENT $(readlink -f /run/current-system)"
echo "PROFILE $(readlink -f /nix/var/nix/profiles/system)"
if [ "$(readlink -f /run/booted-system/kernel /run/booted-system/initrd)" = "$(readlink -f "$p/kernel" "$p/initrd")" ]; then
  echo "KERNEL same"
else
  echo "KERNEL changed"
fi
echo DIFF
nix store diff-closures /run/current-system "$p"
REMOTE
  )"
  rc=$?
  [ "$rc" -eq 0 ] || die "could not read $H over ssh (exit $rc); re-run: prestage.sh report $H $path"
  [ "$out" != MISSING ] || die "$path is not on $H: run 'prestage.sh stage $H' first"
  current="$(sed -n 's/^CURRENT //p' <<<"$out" | head -n 1)"
  profile="$(sed -n 's/^PROFILE //p' <<<"$out" | head -n 1)"
  kernel="$(sed -n 's/^KERNEL //p' <<<"$out" | head -n 1)"
  # nix colours the size deltas even without a TTY; drop the escape codes.
  diff="$(sed '1,/^DIFF$/d' <<<"$out" | sed 's/\x1b\[[0-9;]*m//g')"

  if [ "$current" = "$path" ] && [ "$profile" = "$path" ]; then
    echo "STATE $H already-running: nothing to apply"
    return 0
  fi
  echo "DIFF $H (running system -> new):"
  printf '%s\n' "${diff:-(no package version or size changes)}"
  if [ "$profile" = "$path" ] && [ "$MODE" = boot ]; then
    echo "STATE $H already-staged: it is the boot default, only a reboot is left"
    return 0
  fi
  if [ "$kernel" = changed ]; then
    echo "NOTE $H: kernel or initrd differs from the booted one, so it needs a reboot$([ "$MODE" = switch ] && echo '; prefer boot mode')"
  fi
  echo "# HAND-OFF $H ($MODE): run on $BUILDER in your own terminal, no '!' prefix (sudo needs a TTY). From another machine, run it through ssh -t $(hosts_ssh "$BUILDER")."
  echo "nixos-rebuild $MODE --store-path $path --target-host $TARGET --elevate sudo --ask-elevate-password"
}

# ---- stage -------------------------------------------------------------------
CHILD="" TMPF=""
stop() {
  if [ -n "$CHILD" ]; then
    kill -TERM "$CHILD" 2>/dev/null
    wait "$CHILD" 2>/dev/null
  fi
  echo "STOPPED: interrupted, nothing was activated" >&2
  exit 130
}
# Background + wait, so a signal sent to this script alone also stops nix.
run_stoppable() {
  local rc
  "$@" &
  CHILD=$!
  wait "$CHILD"
  rc=$?
  CHILD=""
  return "$rc"
}

stage() {
  local ref path
  local -a args
  ref="git+file://$REPO?rev=$SHA#nixosConfigurations.$H.config.system.build.toplevel"
  TMPF="$(mktemp)" || die "mktemp failed"
  trap 'rm -f "$TMPF"' EXIT
  trap stop INT TERM HUP

  args=(build "$ref" --no-link --print-out-paths)
  [ "$DRY" = 0 ] || args+=(--dry-run)
  echo "BUILDING $H at ${SHA:0:12}"
  run_stoppable nix "${args[@]}" >"$TMPF" || die "nix build failed for $H; nothing was copied"
  if [ "$DRY" = 1 ]; then
    cat "$TMPF"
    echo "DRY-RUN $H: nothing was built or copied"
    return 0
  fi
  path="$(tail -n 1 "$TMPF")"
  [[ "$path" =~ $STORE_RE ]] || die "nix build did not print a system path: '$path'"
  echo "BUILT $H $path"

  echo "COPYING $H ($TARGET)"
  run_stoppable env NIX_SSHOPTS="${SSH_OPTS[*]}${NIX_SSHOPTS:+ $NIX_SSHOPTS}" \
    nix copy --to "ssh://$TARGET" "$path" ||
    die "copy to $H failed; the build is kept on $BUILDER, re-run stage when the host is reachable"
  echo "COPIED $H $path"
  report "$path"
}

# ---- dispatch ----------------------------------------------------------------
case "$SUB" in
  plan)
    [ "$DRY" = 0 ] || usage_err "--dry-run only applies to stage"
    require_builder
    require_commit "${REV:-HEAD}"
    echo "COMMIT $SHA $(git -C "$REPO" log -1 --format=%s "$SHA")"
    if main="$(git -C "$REPO" rev-parse --verify -q "origin/main^{commit}")"; then
      echo "ORIGIN-MAIN $main $([ "$main" = "$SHA" ] && echo same || echo differs)"
    fi
    if [ "${#ARGS[@]}" -eq 0 ]; then
      mapfile -t ARGS < <(hosts_jq -r --arg b "$BUILDER" '.hosts | to_entries[] | select(.value.desktop and .value.flakeHost and .key != $b) | .key')
    fi
    n=0
    for name in "${ARGS[@]}"; do
      resolve "$name"
      if [ -n "$SKIP" ]; then
        echo "SKIP $H: $SKIP"
        continue
      fi
      reach=reachable
      ssh "${SSH_OPTS[@]}" "$TARGET" true </dev/null >/dev/null 2>&1 || reach=unreachable
      echo "HOST $H $TARGET $reach"
      n=$((n + 1))
    done
    [ "$n" -gt 0 ] || die "no host to prestage"
    ;;
  stage)
    [ "${#ARGS[@]}" -eq 1 ] || usage_err "stage takes exactly one host"
    [ -n "$REV" ] || usage_err "stage needs --rev (the COMMIT sha printed by plan)"
    require_builder
    resolve "${ARGS[0]}"
    [ -z "$SKIP" ] || die "$H: $SKIP"
    require_commit "$REV"
    stage
    ;;
  report)
    [ "${#ARGS[@]}" -eq 2 ] || usage_err "report takes a host and a store path"
    [ "$DRY" = 0 ] || usage_err "--dry-run only applies to stage"
    [[ "${ARGS[1]}" =~ $STORE_RE ]] || usage_err "not a system store path: ${ARGS[1]}"
    resolve "${ARGS[0]}"
    [ -z "$SKIP" ] || die "$H: $SKIP"
    report "${ARGS[1]}"
    ;;
  "") usage_err "missing subcommand (plan, stage or report)" ;;
  *) usage_err "unknown subcommand: $SUB (want plan, stage or report)" ;;
esac
