#!/usr/bin/env bash
# Tests for the merge core of add-tailnet-clients.sh: fixtures only, no sops, no network.
# Run: bash hosts/pi-hole/add-tailnet-clients.test.sh
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SH="$HERE/add-tailnet-clients.sh"
command -v jq >/dev/null 2>&1 || { echo "add-tailnet-clients.test.sh: jq not installed, skipped"; exit 0; }
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
pass=0; fail=0
check() { if eval "$2"; then pass=$((pass + 1)); echo "ok   $1"; else fail=$((fail + 1)); echo "FAIL $1"; fi; }

cat >"$TMP/cur.json" <<'JSON'
[{"name":"Old One","mac":"aa:bb:cc:dd:ee:01","group":"Obsolete"},
 {"name":"Already There","mac":"100.1.1.9","group":"iot"}]
JSON
cat >"$TMP/groups.json" <<'JSON'
{"groups":[{"id":0,"name":"Default"},{"id":1,"name":"computers"},{"id":2,"name":"iot"},{"id":3,"name":"tvs"}]}
JSON
cat >"$TMP/live.json" <<'JSON'
{"clients":[
 {"client":"100.1.1.1","comment":"Secret Laptop","groups":[0,1]},
 {"client":"100.1.1.2","comment":"Secret TV","groups":[3,0]},
 {"client":"100.1.1.9","comment":"Already There","groups":[0,2]},
 {"client":"100.1.1.4","comment":"","groups":[0,1]},
 {"client":"100.1.1.5","comment":"Default Only","groups":[0]},
 {"client":"100.1.1.6","comment":"Two Groups","groups":[0,1,2]},
 {"client":"AA:BB:CC:DD:EE:01","comment":"Old One Again","groups":[0,3]}
]}
JSON
out="$("$SH" merge "$TMP/cur.json" "$TMP/live.json" "$TMP/groups.json" "$TMP/new.json")"; rc=$?
check "merge: exits 0" '[ $rc = 0 ]'
check "merge: prints counts only, no names" '[ "$out" = "kept 2 existing clients, added 2, 4 in total" ] && ! grep -q "Secret" <<<"$out"'
check "merge: existing entries kept first and unchanged" 'jq -e ".[0:2] == $(jq -c . "$TMP/cur.json")" "$TMP/new.json" >/dev/null'
check "merge: a Default+class client is added with its class name" 'jq -e "any(.[]; .mac == \"100.1.1.1\" and .name == \"Secret Laptop\" and .group == \"computers\")" "$TMP/new.json" >/dev/null'
check "merge: group order in the API does not matter" 'jq -e "any(.[]; .mac == \"100.1.1.2\" and .group == \"tvs\")" "$TMP/new.json" >/dev/null'
check "merge: a client already in the list is not added again" '[ "$(jq "[.[] | select(.mac == \"100.1.1.9\")] | length" "$TMP/new.json")" = 1 ]'
check "merge: identifiers match case-insensitively" '! jq -e "any(.[]; .name == \"Old One Again\")" "$TMP/new.json" >/dev/null'
check "merge: unnamed, Default-only and two-group clients are skipped" '! jq -e "any(.[]; .mac == \"100.1.1.4\" or .mac == \"100.1.1.5\" or .mac == \"100.1.1.6\")" "$TMP/new.json" >/dev/null'
check "merge: output file is mode 600" '[ "$(stat -c %a "$TMP/new.json")" = 600 ]'
echo '{"not":"an array"}' >"$TMP/bad.json"
check "merge: a non-array current list is refused" '"$SH" merge "$TMP/bad.json" "$TMP/live.json" "$TMP/groups.json" "$TMP/x.json" >/dev/null 2>&1; [ $? = 1 ]'
check "merge: wrong argument count is refused" '"$SH" merge a b >/dev/null 2>&1; [ $? = 1 ]'

echo "$pass passed, $fail failed"
[ "$fail" = 0 ]
