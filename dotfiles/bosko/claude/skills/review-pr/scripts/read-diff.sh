#!/usr/bin/env bash
# read-diff.sh - print one window of the saved diff, so the whole diff is read in pieces that fit the
# Bash tool's output limit, and record which lines were shown (assess.sh turns that into the
# "files fully read" count and the list of unread files).
#
# Usage: read-diff.sh <workdir> [START [COUNT]]
#   START defaults to the first line not shown yet, so calling it repeatedly walks the whole diff.
#   COUNT defaults to 400 lines; a window also stops at about 24000 characters.
# Every diff line is shown as "| text" with control and invisible characters removed, credentials
# redacted and lines over 500 characters wrapped onto "| [cont]" rows (broken after a space where one is near the
# end of the row, so words stay whole; join the rows directly, with nothing added). Only a line over 10000 characters
# is cut, and a cut line counts as not fully read.
# Column-0 lines (WINDOW:, NEXT_START:, END_OF_DIFF) are the script's own.
set -uo pipefail
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=lib.sh
. "$HERE/lib.sh"

WD=${1:-}
rp_workdir_ok "$WD" || { echo "ERROR: first argument must be the WORKDIR printed by fetch-pr.sh"; exit 2; }
: >>"$WD/read.log"
: >>"$WD/cut.log"
TOTAL=$(rp_state_get "$WD" DIFF_LINES)
read -r _ FIRST < <(rp_diff_progress "$WD")
START=${2:-}
COUNT=${3:-$RP_DEFAULT_COUNT}
[ -n "$START" ] || START=$FIRST
[[ "$START" =~ ^[0-9]+$ ]] && [[ "$COUNT" =~ ^[0-9]+$ ]] || { echo "ERROR: START and COUNT must be whole numbers"; exit 2; }
[ "$COUNT" -le 2000 ] || COUNT=2000

if [ "$TOTAL" -eq 0 ]; then
  echo "WINDOW: the diff is empty (0 lines)"
  echo "END_OF_DIFF"
  exit 0
fi
if [ "$START" -eq 0 ] || [ "$START" -gt "$TOTAL" ]; then
  echo "WINDOW: nothing left to read (the diff has $TOTAL lines)"
  read -r got _ < <(rp_diff_progress "$WD")
  echo "DIFF_PROGRESS: $got of $TOTAL lines read"
  echo "END_OF_DIFF"
  exit 0
fi

# Scratch files are private to this call, so two scripts running at once on one work directory cannot mix their output.
OUTF=$(mktemp "$WD/window.XXXXXX"); META=$(mktemp "$WD/meta.XXXXXX")
[ -f "$OUTF" ] && [ -f "$META" ] || { echo "ERROR: cannot create a scratch file in the work directory"; exit 3; }
trap 'rm -f "$OUTF" "$META"' EXIT
rp_clean <"$WD/diff.patch" | LC_ALL=C awk -v mode=window -v isdiff=1 -v start="$START" -v count="$COUNT" \
  -v maxchars="$RP_MAXCHARS" -v maxline="$RP_MAXLINE" -v hardmax="$RP_HARDMAX" "$RP_AWK" >"$OUTF" 2>"$META"
read -r _ LAST CUTS <"$META"
[[ "$LAST" =~ ^[0-9]+$ ]] && [ "$LAST" -ge "$START" ] || { echo "ERROR: could not read lines from $START"; exit 3; }
printf 'diff\t%d\t%d\n' "$START" "$LAST" >>"$WD/read.log"
tail -n +2 "$META" | while IFS= read -r n; do [ -n "$n" ] && printf 'cut\t%s\n' "$n"; done >>"$WD/cut.log"
HIDDEN=$(sed -n "${START},${LAST}p" "$WD/diff.patch" | rp_hidden_lines)

echo "WINDOW: $START-$LAST of $TOTAL lines"
cat "$OUTF"
[ "$HIDDEN" -eq 0 ] || echo "HIDDEN_CHARS_REMOVED: $HIDDEN line(s) in this window had control or invisible characters (removed from the text above; mention it, it can hide code)"
[ "$CUTS" -eq 0 ] || echo "LONG_LINES_CUT: $CUTS line(s) in this window were cut at $RP_HARDMAX characters (the file counts as not fully read)"
read -r got first < <(rp_diff_progress "$WD")
echo "DIFF_PROGRESS: $got of $TOTAL lines read"
if [ "$first" -eq 0 ]; then echo "END_OF_DIFF"; else echo "NEXT_START: $first"; fi
