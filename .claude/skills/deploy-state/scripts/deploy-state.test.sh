#!/usr/bin/env bash
# Tests for deploy-state.sh and deploy-state-lib.sh: a throwaway git repo, a fixture
# hosts.json and an ssh shim. No real host, network or nix store is touched.
# Run: bash .claude/skills/deploy-state/scripts/deploy-state.test.sh
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/../../../.." && pwd)"
command -v jq >/dev/null 2>&1 || { echo "deploy-state.test.sh: jq not installed, skipped"; exit 0; }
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

# run <rev>: deploy-state's report for host alpha running <rev>
run() {
  printf 'rev=%s\ncur=/nix/store/sys\nnew=/nix/store/sys\ngen=7\nwhen=2026-01-01 00:00:00\n' "$1" >"$FX/alpha"
  OUT="$(bash "$FIX/.claude/skills/deploy-state/scripts/deploy-state.sh" --no-fetch alpha 2>&1)"; RC=$?
}
s() { g rev-parse --short=7 "$1"; }

run "$N";        eq "exit code" "$RC" 0; has "same commit is LIVE" "$OUT" "LIVE  running $(s "$N") = origin/main"; lacks "no same-tree note" "$OUT" "same-tree"
run "$Q";        has "squash head is LIVE" "$OUT" "LIVE  running $(s "$Q"), a same-tree commit"; lacks "not DIVERGED" "$OUT" "DIVERGED"
run "$Q-dirty";  has "dirty same-tree keeps the warning" "$OUT" "DIRTY tree"; lacks "dirty same-tree is not LIVE" "$OUT" "LIVE  running"
g update-ref refs/remotes/origin/main "$M"
run "$P";        has "PR head of a merge commit is LIVE, not BEHIND" "$OUT" "a same-tree commit"; lacks "no BEHIND" "$OUT" "BEHIND"
g update-ref refs/remotes/origin/main "$N"
run "$A";        has "older commit is BEHIND" "$OUT" "BEHIND  running $(s "$A")"
has "file counts" "$OUT" "1 docs/CI/project-skill only, 1 under another host's hosts/ dir, 1 that can change alpha"
has "file list" "$OUT" "      modules/m.nix"
run "$M";        has "nothing for this host" "$OUT" "0 that can change alpha"
run "$X";        has "AHEAD" "$OUT" "AHEAD  running $(s "$X")"
run "$D";        has "DIVERGED" "$OUT" "DIVERGED  running $(s "$D")"
run "";          has "NO-REVISION" "$OUT" "NO-REVISION"
run 0123456789012345678901234567890123456789; has "UNKNOWN-COMMIT" "$OUT" "UNKNOWN-COMMIT"
rm -f "$FX/alpha"
OUT="$(bash "$FIX/.claude/skills/deploy-state/scripts/deploy-state.sh" --no-fetch alpha 2>&1)"
has "UNREACHABLE" "$OUT" "UNREACHABLE"

echo "deploy-state.test.sh: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
