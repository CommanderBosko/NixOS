#!/usr/bin/env bash
# Read or change ONE key of Claude Code's mutable user settings file.
#
#   mirror-setting.sh get KEY
#   mirror-setting.sh set KEY JSON_VALUE     # strings keep their quotes: '"latest"'
#   mirror-setting.sh del KEY
#
# KEY is a dotted path (env.FOO) or a JSON array of strings (for keys with a dot).
# File: $CLAUDE_SETTINGS_FILE, default ~/.claude/settings.json.
# set/del print old=, new= and backup= lines, or "unchanged".
# Exit: 0 done or unchanged; 1 failed, file untouched; 2 usage.
set -euo pipefail

usage() {
  echo "usage: mirror-setting.sh get KEY | set KEY JSON_VALUE | del KEY" >&2
  exit 2
}
die() {
  echo "mirror-setting: $*" >&2
  exit 1
}

op="${1:-}"
case "$op" in
  get | del) [ "$#" -eq 2 ] || usage ;;
  set) [ "$#" -eq 3 ] || usage ;;
  *) usage ;;
esac
key="$2"
file="${CLAUDE_SETTINGS_FILE:-$HOME/.claude/settings.json}"

if [[ "$key" == \[* ]]; then
  path="$key"
else
  path="$(jq -cn --arg k "$key" '$k | split(".")')"
fi
jq -en --argjson p "$path" \
  '$p | type == "array" and length > 0 and all(type == "string" and . != "")' \
  >/dev/null 2>&1 || die "bad key: $key"

[ -f "$file" ] || die "no such file: $file"
jq -es 'length == 1 and (.[0] | type == "object")' "$file" >/dev/null 2>&1 ||
  die "not a JSON object: $file"

# Prints the value at $path as compact JSON, or (absent).
show() {
  jq -r --argjson p "$path" \
    'if (getpath($p[:-1]) | type == "object" and has($p[-1]))
     then getpath($p) | tojson else "(absent)" end' "$1" 2>/dev/null ||
    die "a parent of $key is not an object"
}

old="$(show "$file")"
if [ "$op" = get ]; then
  printf '%s\n' "$old"
  exit 0
fi

if [ "$op" = set ]; then
  value="$3"
  jq -n --argjson v "$value" empty >/dev/null 2>&1 ||
    die "value is not JSON (quote strings, e.g. '\"latest\"'): $value"
  filter='setpath($p; $v)'
else
  value=null
  filter='delpaths([$p])'
  [ "$old" != "(absent)" ] || {
    echo "unchanged: $key is absent"
    exit 0
  }
fi

tmp="$(mktemp "$file.tmp-XXXXXX")"
trap 'rm -f "$tmp"' EXIT
cp -p -- "$file" "$tmp" # keeps the file mode
jq --argjson p "$path" --argjson v "$value" "$filter" "$file" >"$tmp" ||
  die "jq failed; $file untouched"
jq -e 'type == "object"' "$tmp" >/dev/null || die "result is not a JSON object; $file untouched"

if jq -en --slurpfile a "$file" --slurpfile b "$tmp" '$a == $b' >/dev/null; then
  echo "unchanged: $key is already $old"
  exit 0
fi

new="$(show "$tmp")"
backup="$(mktemp "$file.bak-$(date +%Y%m%d-%H%M%S)-XXXXXX")"
cp -p -- "$file" "$backup"
mv -- "$tmp" "$file"
printf 'old=%s\nnew=%s\nbackup=%s\n' "$old" "$new" "$backup"
