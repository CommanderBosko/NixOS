#!/usr/bin/env bash
# Fixture tests for mirror-setting.sh. The live settings file is never touched.
# Run: bash mirror-setting.test.sh
set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SUT="$HERE/mirror-setting.sh"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
export HOME="$TMP" CLAUDE_SETTINGS_FILE="$TMP/settings.json"
F="$CLAUDE_SETTINGS_FILE"
pass=0 fail=0

ok() { pass=$((pass + 1)); }
bad() {
  fail=$((fail + 1))
  echo "FAIL: $*"
}
check() { # <description> <command...>
  local d="$1"
  shift
  if "$@" >/dev/null 2>&1; then ok; else bad "$d"; fi
}
fixture() {
  rm -f "$TMP"/settings.json*
  printf '%s\n' '{"env":{"A":"1"},"permissions":{"allow":["Read"]},"model":"x"}' >"$F"
  chmod 600 "$F"
}
run() { # <args...>; sets out and rc
  out="$(bash "$SUT" "$@" 2>&1)"
  rc=$?
}
is() { jq -e "$1" "$F" >/dev/null 2>&1; }
backups() { find "$TMP" -name 'settings.json.bak-*' | wc -l; }
untouched() { # <description> <want rc> <args...>
  local d="$1" want="$2" before
  shift 2
  before="$(cat "$F")"
  run "$@"
  check "$d: exit $want" [ "$rc" -eq "$want" ]
  check "$d: file unchanged" [ "$(cat "$F")" = "$before" ]
  check "$d: no backup" [ "$(backups)" -eq 0 ]
}

fixture
run set env.B '"2"'
check "set nested: exit 0" [ "$rc" -eq 0 ]
check "set nested: only that key changed" is \
  '. == {env:{A:"1",B:"2"},permissions:{allow:["Read"]},model:"x"}'
check "set nested: reports absent" grep -qxF 'old=(absent)' <<<"$out"
check "set nested: reports new" grep -qxF 'new="2"' <<<"$out"
check "set nested: mode kept" [ "$(stat -c %a "$F")" = 600 ]
bak="$(sed -n 's/^backup=//p' <<<"$out")"
check "set nested: backup holds the old file" jq -e '.env == {A:"1"}' "$bak"
check "set nested: no temp file left" [ -z "$(find "$TMP" -name '*.tmp-*')" ]

fixture
run set flag false
check "set false" is '.flag == false'
run get flag
check "get false" [ "$out" = false ]
run get env.A
check "get string" [ "$out" = '"1"' ]
run get nope.deeper
check "get absent" [ "$out" = '(absent)' ]

fixture
run del env.A
check "del: key gone, rest kept" is '. == {env:{},permissions:{allow:["Read"]},model:"x"}'
check "del: reports absent" grep -qxF 'new=(absent)' <<<"$out"

fixture
run set '["plugins","a.b"]' true
check "array path: dotted key name" is '.plugins["a.b"] == true'

fixture
untouched "same value" 0 set env.A '"1"'
untouched "delete absent" 0 del env.ZZZ
untouched "unquoted string" 1 set model latest
untouched "parent not an object" 1 set model.sub 1
untouched "empty path segment" 1 set env..A 1
untouched "usage" 2 set env.A

fixture
printf '{broken\n' >"$F"
untouched "invalid file" 1 set env.A '"2"'
: >"$F"
untouched "empty file" 1 set env.A '"2"'
rm -f "$F"
run get env.A
check "missing file: exit 1" [ "$rc" -eq 1 ]
check "missing file: not created" [ ! -e "$F" ]

echo "passed $pass, failed $fail"
[ "$fail" -eq 0 ]
