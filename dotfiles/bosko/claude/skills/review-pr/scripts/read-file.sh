#!/usr/bin/env bash
# read-file.sh - read a file (or list paths) as it is at the PR's head commit, through the GitHub API.
# It never reads the working tree: the checkout may be a different branch or commit entirely.
#
# Usage: read-file.sh <workdir> <path> [START [COUNT]]
#        read-file.sh <workdir> --tree [PREFIX]       (up to 200 file paths starting with PREFIX)
# Output: FILE_STATUS: ok | not-found-at-head | binary | directory | too-large | unreadable, then
# "| " lines (cleaned and credential-redacted, like read-diff.sh) and WINDOW/NEXT_START/END_OF_FILE.
# FILE_STATUS other than ok means the file was NOT read.
set -uo pipefail
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=lib.sh
. "$HERE/lib.sh"

WD=${1:-}
rp_workdir_ok "$WD" || { echo "ERROR: first argument must be the WORKDIR printed by fetch-pr.sh"; exit 2; }
REPO=$(rp_state_get "$WD" REPO)
SHA=$(rp_state_get "$WD" HEAD_SHA)
FORK=$(rp_state_get "$WD" FORK)
TARGET=${2:-}
[ -n "$TARGET" ] || { echo "ERROR: give a path, or --tree [PREFIX]"; exit 2; }
# Scratch files are private to this call, so scripts running at once on one work directory cannot mix their output.
ERR=$(mktemp "$WD/err.XXXXXX") || { echo "ERROR: cannot create a scratch file in the work directory"; exit 3; }
OUTF=$(mktemp "$WD/window.XXXXXX"); META=$(mktemp "$WD/meta.XXXXXX"); CTMP=""; TTMP=""; MTMP=""
trap 'rm -f "$ERR" "$OUTF" "$META" "$CTMP" "$TTMP" "$MTMP"' EXIT
mkdir -p "$WD/headfiles"

if [ "$TARGET" = "--tree" ]; then
  PREFIX=${3:-}
  if [ ! -f "$WD/tree.json" ]; then
    TTMP=$(mktemp "$WD/tree.XXXXXX")
    gh api "repos/$REPO/git/trees/$SHA?recursive=1" >"$TTMP" 2>"$ERR" || {
      echo "FILE_STATUS: unreadable"
      echo "ERROR: could not list the files at the PR head: $(rp_clean <"$ERR" | head -c 200 | tr '\n' ' ')"
      exit 3
    }
    mv "$TTMP" "$WD/tree.json"
  fi
  echo "TREE_TRUNCATED: $(jq -r 'if .truncated then "yes (the repository is too big for one listing; absence proves nothing)" else "no" end' "$WD/tree.json")"
  MTMP=$(mktemp "$WD/match.XXXXXX")
  jq -r --arg p "$PREFIX" '.tree[] | select(.type == "blob") | .path | select(startswith($p))' "$WD/tree.json" >"$MTMP"
  NMATCH=$(grep -c '' "$MTMP" || true)
  echo "TREE_MATCHES: $NMATCH"
  if [ "$NMATCH" -gt 200 ]; then
    echo "TREE_SHOWN: 200 of $NMATCH (the list is capped; a path that is not shown proves nothing: use a narrower prefix)"
  else
    echo "TREE_SHOWN: $NMATCH of $NMATCH"
  fi
  head -n 200 "$MTMP" | rp_name_lines
  exit 0
fi

PATH_IN=$TARGET
if [ "${#PATH_IN}" -gt 300 ] || [[ "$PATH_IN" == /* ]] || [[ "$PATH_IN" == */ ]] || [[ "/$PATH_IN/" == *"/../"* ]] || [[ "/$PATH_IN/" == *"/./"* ]] \
  || [ -n "$(printf '%s' "$PATH_IN" | LC_ALL=C tr -d '[:print:]')" ]; then
  echo "FILE_STATUS: unreadable"
  echo "ERROR: that is not a plain repository-relative path"
  exit 2
fi
ENC=$(jq -rn --arg p "$PATH_IN" '$p | split("/") | map(@uri) | join("/")')
CACHE="$WD/headfiles/$(printf '%s' "$PATH_IN" | sha1sum | cut -c1-16)"

if [ ! -f "$CACHE" ]; then
  CTMP=$(mktemp "$CACHE.XXXXXX")
  if ! gh api -H 'Accept: application/vnd.github.raw+json' "repos/$REPO/contents/$ENC?ref=$SHA" >"$CTMP" 2>"$ERR"; then
    msg=$(rp_clean <"$ERR" | head -c 200 | tr '\n' ' ')
    rm -f "$CTMP"
    case "$msg" in
      *"HTTP 404"* | *"Not Found"*)
        if [ "$FORK" = yes ]; then
          echo "FILE_STATUS: unreadable"
          echo "NOTE: a 404 on a fork PR may only mean the API cannot see the fork's commit; do not conclude the file is missing"
        else
          echo "FILE_STATUS: not-found-at-head"
        fi
        exit 0 ;;
      *"too large"* | *"too_large"*) echo "FILE_STATUS: too-large"; exit 0 ;;
      *) echo "FILE_STATUS: unreadable"; echo "ERROR: $msg"; exit 3 ;;
    esac
  fi
  mv "$CTMP" "$CACHE"
fi

if [ "$(head -c 8000 "$CACHE" | tr -d '\000' | wc -c)" != "$(head -c 8000 "$CACHE" | wc -c)" ]; then
  echo "FILE_STATUS: binary"
  exit 0
fi
if [ "$(head -c 1 "$CACHE")" = "[" ] && jq -e 'type == "array" and length > 0 and all(.[]; type == "object" and has("type") and has("sha") and has("path"))' "$CACHE" >/dev/null 2>&1; then
  echo "FILE_STATUS: directory"
  echo "NOTE: that path is a directory; use --tree with it as the prefix"
  exit 0
fi

TOTAL=$(grep -a -c '' "$CACHE" || true)
START=${3:-1}
COUNT=${4:-$RP_DEFAULT_COUNT}
[[ "$START" =~ ^[0-9]+$ ]] && [[ "$COUNT" =~ ^[0-9]+$ ]] && [ "$START" -ge 1 ] || { echo "ERROR: START and COUNT must be whole numbers, START at least 1"; exit 2; }
[ "$COUNT" -le 2000 ] || COUNT=2000
if [ "$TOTAL" -eq 0 ]; then echo "FILE_STATUS: ok"; echo "FILE_LINES: 0 (an empty file)"; echo "END_OF_FILE"; exit 0; fi
if [ "$START" -gt "$TOTAL" ]; then echo "FILE_STATUS: ok"; echo "FILE_LINES: $TOTAL"; echo "WINDOW: nothing at line $START"; echo "END_OF_FILE"; exit 0; fi

rp_clean <"$CACHE" | LC_ALL=C awk -v mode=window -v isdiff=0 -v start="$START" -v count="$COUNT" \
  -v maxchars="$RP_MAXCHARS" -v maxline="$RP_MAXLINE" -v hardmax="$RP_HARDMAX" "$RP_AWK" >"$OUTF" 2>"$META"
read -r _ LAST CUTS <"$META"
echo "FILE_STATUS: ok"
echo "FILE_LINES: $TOTAL"
echo "WINDOW: $START-$LAST of $TOTAL lines"
cat "$OUTF"
KINDS=$(rp_clean <"$CACHE" | LC_ALL=C awk -v mode=scan -v isdiff=0 "$RP_AWK" | cut -f2 | sort -u | tr '\n' ' ')
[ -z "$KINDS" ] || echo "SECRET_SUSPECT_IN_FILE: $KINDS(redacted above; never repeat the value)"
HIDDEN=$(sed -n "${START},${LAST}p" "$CACHE" | rp_hidden_lines)
[ "$HIDDEN" -eq 0 ] || echo "HIDDEN_CHARS_REMOVED: $HIDDEN line(s) in this window had control or invisible characters (removed above)"
[ "$CUTS" -eq 0 ] || echo "LONG_LINES_CUT: $CUTS line(s) cut at $RP_HARDMAX characters"
if [ "$LAST" -ge "$TOTAL" ]; then echo "END_OF_FILE"; else echo "NEXT_START: $((LAST + 1))"; fi