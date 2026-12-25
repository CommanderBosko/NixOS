#!/usr/bin/env bash
# Tests for build-desktops.sh against a fixture hosts.json and a stub `nix` (no
# real evaluation or build). Run: bash .claude/lib/build-desktops.test.sh
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
cat >"$TMP/hosts.json" <<'JSON'
{
  "hosts": {
    "desk-a": { "flakeHost": true, "desktop": true },
    "desk-b": { "flakeHost": true, "desktop": true, "aliases": ["bee"] },
    "pi":     { "flakeHost": true, "desktop": false },
    "other":  { "flakeHost": false, "desktop": true }
  }
}
JSON
echo '{ "hosts": { "pi": { "flakeHost": true, "desktop": false } } }' >"$TMP/none.json"

mkdir "$TMP/bin"
cat >"$TMP/bin/nix" <<'STUB'
#!/usr/bin/env bash
echo "$*" >>"$STUB_CALLS"
case "$1" in
  build)
    [ "${STUB_RC:-0}" -eq 0 ] || echo "error: builder for '/nix/store/x-broken.drv' failed with exit code 1"
    exit "${STUB_RC:-0}"
    ;;
  eval) h="${3#*nixosConfigurations.}"; printf '/nix/store/x-%s' "${h%%.*}" ;;
  path-info) case " ${STUB_MISSING:-} " in *" ${2#/nix/store/x-} "*) exit 1 ;; esac ;;
esac
STUB
chmod +x "$TMP/bin/nix"

export PATH="$TMP/bin:$PATH" HOSTS_JSON="$TMP/hosts.json" STUB_CALLS="$TMP/calls" BUILD_DESKTOPS_LOG="$TMP/log"
pass=0 fail=0
ok() { if [ "$2" = "$3" ]; then pass=$((pass + 1)); else fail=$((fail + 1)); echo "FAIL: $1 -- got '$2', wanted '$3'"; fi; }
run() { : >"$STUB_CALLS"; out="$(bash "$HERE/build-desktops.sh" --flake /f "$@" 2>&1)"; rc=$?; }
has() { grep -qF -- "$1" <<<"$out" && echo yes || echo no; }
tl() { echo "/f#nixosConfigurations.$1.config.system.build.toplevel"; }

run --list
ok "list is the desktop flake hosts only" "$(tr '\n' ' ' <<<"$out")" "desk-a desk-b "
ok "list builds nothing" "$(wc -l <"$STUB_CALLS")" "0"

run
ok "success exits 0" "$rc" "0"
ok "one build, keep-going, no link, both desktops" "$(cat "$STUB_CALLS")" "build --keep-going --no-link $(tl desk-a) $(tl desk-b)"
ok "success verdict" "$(has 'BUILD PASS (2 of 2 hosts)')" "yes"

STUB_RC=1 STUB_MISSING=desk-b run
ok "failure exits 1" "$rc" "1"
ok "failing builder is shown" "$(has 'x-broken.drv')" "yes"
ok "built host passes" "$(has 'PASS  desk-a')" "yes"
ok "unbuilt host fails" "$(has 'FAIL  desk-b')" "yes"
ok "failure verdict" "$(has 'BUILD FAIL (1 of 2 hosts failed)')" "yes"
ok "no PASS verdict on failure" "$(has 'BUILD PASS')" "no"

STUB_RC=1 run
ok "a failed nix build never passes" "$rc" "1"

run bee
ok "alias builds only that host" "$(cat "$STUB_CALLS")" "build --keep-going --no-link $(tl desk-b)"

run nope
ok "unknown host exits 2" "$rc" "2"
ok "unknown host builds nothing" "$(wc -l <"$STUB_CALLS")" "0"

HOSTS_JSON="$TMP/none.json" run
ok "no desktop hosts exits 2, not a pass" "$rc" "2"

echo "build-desktops.test.sh: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
