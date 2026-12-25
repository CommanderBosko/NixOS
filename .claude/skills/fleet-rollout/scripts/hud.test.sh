#!/usr/bin/env bash
# Tests for hud.sh against a throwaway HOME (never the real state file).
# Run: bash .claude/skills/fleet-rollout/scripts/hud.test.sh
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
export HOME="$TMP"
hud() { bash "$HERE/hud.sh" "$@"; }
get() { jq -r "$1" "$TMP/.cache/fleet-rollout/hud.json"; }
pass=0 fail=0
ok() { if [ "$2" = "$3" ]; then pass=$((pass + 1)); else fail=$((fail + 1)); echo "FAIL: $1 -- got '$2', wanted '$3'"; fi; }

hud init "t" a b
ok "hosts in order" "$(get '[.hosts[].name] | join(" ")')" "a b"
ok "every phase waits" "$(get '[.hosts[].cells[].status] | unique | join(" ")')" "wait"
ok "not ended" "$(get .ended)" "null"

hud step flake-check run
ok "running step has a start" "$(get '.steps[0].since > 0')" "true"
hud step flake-check done
ok "finished step has a duration" "$(get '.steps[0].took >= 0')" "true"
hud host a build you
hud host a build done
ok "no duration without a run" "$(get '.hosts[0].cells.build | has("took")')" "false"
hud host b cleanup skip
ok "only the named cell changes" "$(get '[.hosts[].cells.cleanup.status] | join(" ")')" "wait skip"

hud say 'your turn: "quoted" $text'
ok "say is stored literally" "$(get .say)" 'your turn: "quoted" $text'
hud say
ok "say clears" "$(get .say)" ""

for p in build deploy reboot sweep; do hud host a "$p" done & hud host b "$p" done & done
wait
ok "parallel writes all land" "$(get '[.hosts[].cells[] | select(.status == "done")] | length')" "8"

hud finish
ok "finish ends the run" "$(get '.ended > 0')" "true"
hud nonsense 2>/dev/null
ok "unknown command fails" "$?" "2"

echo "hud.test.sh: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
