#!/usr/bin/env bash
# Write the state file the rollout-hud pane draws (.claude/skills/rollout-hud).
# Display only. Safe to call from parallel jobs. Test: hud.test.sh
#   hud.sh init <title> <host>...
#   hud.sh step <id> <wait|run|done|fail|skip|you>
#   hud.sh host <host> <build|deploy|reboot|sweep|cleanup> <status>
#   hud.sh say [text]          text shown as "your turn"; empty clears it
#   hud.sh finish
set -euo pipefail
dir="$HOME/.cache/fleet-rollout"
file="$dir/hud.json"
mkdir -p "$dir"
exec 9>"$dir/hud.lock"
flock 9
now=$(date +%s)
cmd=${1:?command}
shift

# set(cell; status): stamp the start on "run", the duration on an end state.
lib='def mark($s): if $s == "run" then . + {status:$s, since:$now} | del(.took)
  elif ($s == "done" or $s == "fail") and .since and .status == "run" then . + {status:$s, took:($now - .since)}
  else . + {status:$s} end;'

edit() {
  local prog=$1
  shift
  jq --argjson now "$now" "$@" "$lib $prog | .updated = \$now" "$file" >"$file.tmp"
  mv "$file.tmp" "$file"
}

case $cmd in
init)
  title=${1:?title}
  shift
  jq -n --arg title "$title" --argjson now "$now" '{title:$title, started:$now, updated:$now, ended:null, say:"",
    steps:[{id:"flake-check",label:"flake check",status:"wait"},{id:"deep-eval",label:"deep eval",status:"wait"}],
    hosts:[$ARGS.positional[] | {name:., cells:(reduce ("build","deploy","reboot","sweep","cleanup") as $p ({}; .[$p] = {status:"wait"}))}]}' \
    --args "$@" >"$file.tmp"
  mv "$file.tmp" "$file"
  ;;
step) edit '(.steps[] | select(.id == $id)) |= mark($s)' --arg id "${1:?id}" --arg s "${2:?status}" ;;
host) edit '(.hosts[] | select(.name == $h) | .cells[$p]) |= mark($s)' --arg h "${1:?host}" --arg p "${2:?phase}" --arg s "${3:?status}" ;;
say) edit '.say = $t' --arg t "${1-}" ;;
finish) edit '.ended = $now | .say = ""' ;;
*)
  echo "unknown command: $cmd" >&2
  exit 2
  ;;
esac
