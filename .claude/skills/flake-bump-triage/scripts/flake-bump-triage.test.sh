#!/usr/bin/env bash
# Tests for the flake-bump-triage scripts, with stubbed nix/nix-store/gh and
# fixture repos. Run: bash .claude/skills/flake-bump-triage/scripts/flake-bump-triage.test.sh
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
pass=0 fail=0
ok() { if [ "$2" = "$3" ]; then pass=$((pass + 1)); else fail=$((fail + 1)); echo "FAIL: $1 -- got '$2', wanted '$3'"; fi; }
has() { case "$2" in *"$3"*) pass=$((pass + 1)) ;; *) fail=$((fail + 1)); echo "FAIL: $1 -- '$3' not in: $2" ;; esac; }
hasnt() { case "$2" in *"$3"*) fail=$((fail + 1)); echo "FAIL: $1 -- '$3' should be absent" ;; *) pass=$((pass + 1)) ;; esac; }

H=00000000000000000000000000000000
mkdir -p "$TMP/bin" "$TMP/repo/.claude"
export TMP H
export PATH="$TMP/bin:$PATH"

cat >"$TMP/build.log" <<EOF
error: Cannot build '/nix/store/$H-gnustep-base-1.29.0.drv'.
       Reason: builder failed with exit code 1.
       Output paths:
         /nix/store/$H-gnustep-base-1.29.0
       Last 25 log lines:
       > configure: error: no constant string class
error: Cannot build '/nix/store/$H-unar-1.10.8.drv'.
       Reason: 1 dependency failed.
error: hash mismatch in fixed-output derivation '/nix/store/$H-source.drv':
         specified: sha256-aaa
            got:    sha256-bbb
error: Cannot build '/nix/store/$H-system-path.drv'.
       Reason: 3 dependencies failed.
EOF

cat >"$TMP/bin/nix" <<'EOF'
#!/usr/bin/env bash
case "$1" in
  eval)
    h="${3#*nixosConfigurations.}"; h="${h%%.*}"
    [ "$h" = "${EVAL_BROKEN:-}" ] && { echo "error: eval" >&2; exit 1; }
    printf '/nix/store/%s-nixos-system-%s.drv' "$H" "$h" ;;
  log) printf "adding 'icons/state-error.svg'\nchecking things\n\nconfigure: error: no constant string class\n" ;;
  why-depends)
    case "$3" in *"-nixos-system-${NOT_IN:-none}.drv") echo "'$3' does not depend on '$4'"; exit 0 ;; esac
    printf '%s\n└───/nix/store/%s-system-path.drv\n    └───%s\n' "$3" "$H" "$4" ;;
  flake)
    cp "$TMP/after.lock" "$3/flake.lock" ;;
esac
EOF
cat >"$TMP/bin/nix-store" <<'EOF'
#!/usr/bin/env bash
printf '/nix/store/%s-unar-1.10.8.drv\n' "$H"
EOF
cat >"$TMP/bin/gh" <<'EOF'
#!/usr/bin/env bash
case "$1 $2" in
  "pr view") printf 'MERGED\tstaging\tabc123\tfix gnustep\n' ;;
  api*) echo "${COMPARE:-diverged}" ;;
  search*) echo "#1 open 2026-01-01 hit for $3" ;;
esac
EOF
chmod +x "$TMP/bin/"*

# --- failure-report.sh
cat >"$TMP/hosts.json" <<'EOF'
{"hosts":{"alpha":{"desktop":true,"flakeHost":true},"beta":{"desktop":true,"flakeHost":true},"gamma":{"desktop":true,"flakeHost":true},"pi":{"desktop":false,"flakeHost":true}}}
EOF
export HOSTS_JSON="$TMP/hosts.json" FLAKE_DIR="$TMP/repo"
F="$HERE/failure-report.sh"

out="$(NOT_IN=gamma bash "$F" "$TMP/build.log")"; ok "report: exit" "$?" 0
has "report names the package and only the hosts that need it" "$out" "=== gnustep-base-1.29.0  (hosts: alpha,beta)"
has "hash mismatch is a root failure" "$out" "=== source  (hosts:"
ok "dependency failures are noise" "$(grep -c '^=== ' <<<"$out")" 2
has "report shows the error line" "$out" "configure: error: no constant string class"
hasnt "file-name noise is dropped" "$out" "state-error.svg"
has "report shows referrers" "$out" "unar-1.10.8.drv"
has "report shows the chain" "$out" "system-path.drv"
has "identical chain collapsed" "$out" "why beta needs it: same chain as alpha"
hasnt "non-desktop is left out" "$out" "why pi"

out="$(EVAL_BROKEN=alpha bash "$F" "$TMP/build.log")"
has "a host that does not evaluate is named" "$out" "alpha: does not evaluate"

echo "error: something else broke" >"$TMP/other.log"
out="$(bash "$F" "$TMP/other.log")"; ok "unrecognised failure: exit" "$?" 1
has "unrecognised failure shows the log" "$out" "something else broke"
bash "$F" "$TMP/missing.log" >/dev/null 2>&1; ok "report: usage" "$?" 2

# --- rollback-input.sh
lockfile() { # rev lastModified
  cat <<EOF
{"nodes":{"nixpkgs":{"locked":{"rev":"decoy"}},
 "nixpkgs_3":{"locked":{"type":"github","owner":"NixOS","repo":"nixpkgs","rev":"$1","narHash":"sha256-$1","lastModified":$2},
   "original":{"type":"github","owner":"nixos","repo":"nixpkgs","ref":"nixos-unstable"}},
 "root":{"inputs":{"nixpkgs":"nixpkgs_3"}}},"root":"root","version":7}
EOF
}
g() { git -C "$TMP/repo" -c user.name=t -c user.email=t@example.invalid -c commit.gpgsign=false "$@"; }
g init -q
lockfile good111 100 >"$TMP/repo/flake.lock"; g add flake.lock; g commit -qm "lock good"
lockfile bad222 200 >"$TMP/repo/flake.lock"
R="$HERE/rollback-input.sh"

out="$(bash "$R" nixpkgs)"; ok "uncommitted bump: exit" "$?" 0
has "uncommitted bump: previous rev" "$out" "previous:  good111"
g commit -qam "bump"
out="$(bash "$R" nixpkgs)"
has "committed bump: previous rev" "$out" "ref:       github:NixOS/nixpkgs/good111"
ok "print mode leaves the lock" "$(jq -r .nodes.nixpkgs_3.locked.rev "$TMP/repo/flake.lock")" bad222

bash "$R" nixpkgs --apply >/dev/null 2>&1; ok "apply needs a reason" "$?" 2
printf 'other aaa keep me\nnixpkgs old stale line\n' >"$TMP/repo/.claude/temp-pins"
lockfile good111 100 >"$TMP/after.lock"
bash "$R" nixpkgs --apply --reason "gnustep fails" >/dev/null; ok "apply: exit" "$?" 0
ok "apply: pins replaced for this input only" "$(cat "$TMP/repo/.claude/temp-pins")" "$(printf 'other aaa keep me\nnixpkgs good111 gnustep fails')"

g checkout -q -- flake.lock
lockfile wrong333 150 >"$TMP/after.lock"
bash "$R" nixpkgs --apply --reason x >/dev/null 2>&1; ok "mismatch: exit" "$?" 1
ok "mismatch: lock restored" "$(jq -r .nodes.nixpkgs_3.locked.rev "$TMP/repo/flake.lock")" bad222
bash "$R" nosuch >/dev/null 2>&1; ok "unknown input" "$?" 1
lockfile good111 100 >"$TMP/repo/flake.lock"; g commit -qam "rolled back"
out="$(bash "$R" nixpkgs 2>&1)"; ok "after a rollback: exit" "$?" 1
hasnt "after a rollback: the bad rev is not offered" "$out" "bad222"

# --- upstream.sh
U="$HERE/upstream.sh"
has "fix not in channel" "$(bash "$U" pr 7)" "#7 MERGED base=staging in-nixos-unstable=NO  fix gnustep"
has "fix in channel" "$(COMPARE=ahead bash "$U" pr 7)" "in-nixos-unstable=yes"
has "search hits PRs and issues" "$(bash "$U" search anki)" "-- issues"
bash "$U" >/dev/null 2>&1; ok "usage" "$?" 2

echo "flake-bump-triage.test.sh: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
