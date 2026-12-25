#!/usr/bin/env bash
# Tests for fleet-status.sh's main= column: a throwaway git repo, a fixture hosts.json
# and an ssh shim. No real host, network or nix store is touched.
# Run: bash .claude/skills/fleet-status/scripts/fleet-status.test.sh
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/../../../.." && pwd)"
command -v jq >/dev/null 2>&1 || { echo "fleet-status.test.sh: jq not installed, skipped"; exit 0; }
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
# The fixture repo must never pick up the real one or the user's git config.
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null
export GIT_AUTHOR_NAME=test GIT_AUTHOR_EMAIL=test GIT_COMMITTER_NAME=test GIT_COMMITTER_EMAIL=test
FIX="$TMP/repo"; SHIMS="$TMP/shims"; FX="$TMP/fx"
mkdir -p "$FIX/.claude/lib" "$FIX/.claude/skills/deploy-state/scripts" "$FIX/.claude/skills/fleet-status/scripts" "$SHIMS" "$FX"
cp "$ROOT/.claude/lib/hosts.sh" "$FIX/.claude/lib/"
cp "$ROOT"/.claude/skills/deploy-state/scripts/deploy-state{,-lib}.sh "$FIX/.claude/skills/deploy-state/scripts/"
cp "$ROOT/.claude/skills/fleet-status/scripts/fleet-status.sh" "$FIX/.claude/skills/fleet-status/scripts/"
cat >"$FIX/.claude/hosts.json" <<'JSON'
{ "flakeHosts": ["alpha", "beta"], "hosts": {
    "alpha": { "ssh": "u@alpha", "flakeHost": true }, "beta": { "ssh": "u@beta", "flakeHost": true } } }
JSON

# History: A -- P (PR head) -- M (merge of P) -- N (beta + README only) = origin/main.
# Q has N's tree on a side branch (a squash-merged PR head), D differs, X is on top of N.
g() { git -C "$FIX" "$@"; }
put() { mkdir -p "$(dirname "$FIX/$1")"; echo "$2" >"$FIX/$1"; g add -- "$1"; }
g init -q -b main
put flake.nix one; put hosts/alpha/a.nix one; put hosts/beta/b.nix one; g commit -qm A; A="$(g rev-parse HEAD)"
g checkout -q -b pr; put modules/m.nix two; g commit -qm P; P="$(g rev-parse HEAD)"
g checkout -q main; g merge -q --no-ff -m M pr; M="$(g rev-parse HEAD)"
put hosts/beta/b.nix three; put README.md three; g commit -qm N; N="$(g rev-parse HEAD)"
g update-ref refs/remotes/origin/main "$N"
Q="$(g commit-tree "$N^{tree}" -p "$A" -m Q)"
g checkout -q -b side "$A"; put flake.nix other; g commit -qm D; D="$(g rev-parse HEAD)"
g checkout -q -b more "$N"; put modules/x.nix four; g commit -qm X; X="$(g rev-parse HEAD)"
g checkout -q main

cat >"$SHIMS/ssh" <<'SHIM'
#!/usr/bin/env bash
while [ "${1:-}" = "-o" ]; do shift 2; done
host="${1#*@}"
cat >"$FX/$host.probe"
[ -e "$FX/$host" ] || exit 255
cat "$FX/$host"
SHIM
printf '#!/usr/bin/env bash\necho selfhost\n' >"$SHIMS/hostname"
chmod +x "$SHIMS"/*
export PATH="$SHIMS:$PATH" FX

pass=0 fail=0
has()   { case "$2" in *"$3"*) pass=$((pass + 1)) ;; *) fail=$((fail + 1)); echo "FAIL: $1 -- lacks '$3' in: $2" ;; esac; }
lacks() { case "$2" in *"$3"*) fail=$((fail + 1)); echo "FAIL: $1 -- unexpectedly has '$3' in: $2" ;; *) pass=$((pass + 1)) ;; esac; }
eq()    { if [ "$2" = "$3" ]; then pass=$((pass + 1)); else fail=$((fail + 1)); echo "FAIL: $1 -- got '$2', wanted '$3'"; fi; }

FS="$FIX/.claude/skills/fleet-status/scripts/fleet-status.sh"
BASE='gen=7|ver=26.11|failed=none|up=1d 0h 0m|staged=no|reboot=YES'
# run <alpha rev> <beta rev>
run() {
  printf '%s|rev=%s\n' "$BASE" "$1" >"$FX/alpha"
  printf '%s|rev=%s\n' "$BASE" "$2" >"$FX/beta"
  OUT="$(bash "$FS" --no-fetch 2>&1)"; RC=$?
  ALPHA="$(printf '%s\n' "$OUT" | grep ' alpha ')"; BETA="$(printf '%s\n' "$OUT" | grep ' beta ')"
}

run "$N" "$Q"
eq "exit code" "$RC" 0
has "current host, reboot column kept, raw rev dropped" "$ALPHA" "|staged=no|reboot=YES|main=current"
lacks "rev is not printed" "$ALPHA" "rev="
has "same-tree commit is current" "$BETA" "main=current(same-tree-commit)"
has "header names origin/main" "$OUT" "main = origin/main $(g rev-parse --short=7 "$N" | cut -c1-7)"
has "probe asks for the revision" "$(cat "$FX/alpha.probe")" "nixos-version --configuration-revision"
run "$M" "$M"
has "only another host's files are missing" "$ALPHA" "main=current(1-behind,no-change-for-host)"
has "that host needs a rebuild" "$BETA" "main=REBUILD(1-behind)"
run "$A" "$N-dirty"
has "shared module missing" "$ALPHA" "main=REBUILD(3-behind)"
has "dirty suffix" "$BETA" "main=current+dirty"
run "$X" "$D"
has "ahead" "$ALPHA" "main=ahead"
has "diverged" "$BETA" "main=diverged"
run "" 0123456789012345678901234567890123456789
has "no revision" "$ALPHA" "main=unknown(no-revision)"
has "unknown commit" "$BETA" "main=unknown(commit-not-in-clone)"
rm -f "$FX/beta"
OUT="$(bash "$FS" --no-fetch 2>&1)"
has "unreachable host still reported" "$OUT" "beta             UNREACHABLE"
OUT="$(bash "$FS" 2>&1)"; RC=$?
eq "failed fetch is not fatal" "$RC" 0
has "failed fetch warns" "$OUT" "warn: git fetch failed"
g update-ref -d refs/remotes/origin/main
run "$N" "$N"
has "no origin/main" "$ALPHA" "main=unknown(no-origin/main)"
OUT="$(bash "$FS" --bogus 2>&1)"; eq "unknown option" "$?" 2

echo "fleet-status.test.sh: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
