#!/usr/bin/env bash
# Tests for proposals.sh against a temp inbox and a fixture hosts.json: nothing outside the temp
# dir is read or written.
# Run: bash .claude/skills/hermes-inbox/scripts/proposals.test.sh
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SH="$HERE/proposals.sh"
command -v jq >/dev/null 2>&1 || { echo "proposals.test.sh: jq not installed, skipped"; exit 0; }
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
export HERMES_PROPOSALS_DIR="$TMP/proposals" HOSTS_JSON="$TMP/hosts.json"
echo '{"flakeHosts":["gaming","pi-hole"]}' >"$HOSTS_JSON"
P="$HERMES_PROPOSALS_DIR/pending"; DONE="$HERMES_PROPOSALS_DIR/done"
pass=0; fail=0
check() { if eval "$2"; then pass=$((pass + 1)); echo "ok   $1"; else fail=$((fail + 1)); echo "FAIL $1"; fi; }
good() { printf -- '---\ntitle: %s\nhost: %s\nkind: %s\n---\n## Why\nbody\n' "$2" "$3" "$4" >"$P/$1"; }

check "usage: no args exits 2" '"$SH" >/dev/null 2>&1; [ $? = 2 ]'
check "list: no inbox yet is empty, not an error" 'out=$("$SH" list) && [ "$out" = "pending: 0 (0 bad)" ]'

mkdir -p "$P"
good 2026-12-03-a.md "Port Pi-hole groups" pi-hole nix-change
good b.md "bad host" nowhere nix-change
good c.md "bad kind" gaming script
printf -- '---\nhost: gaming\nkind: docs\n---\n' >"$P/notitle.md"
ln -s /etc/passwd "$P/link.md"
head -c 70000 /dev/zero | tr '\0' a >"$P/big.md"
echo x >"$P/not md.txt"
out=$("$SH" list)
check "list: good proposal is OK with host, kind and title" 'grep -q "^OK	2026-12-03-a.md	pi-hole	nix-change	Port Pi-hole groups$" <<<"$out"'
check "list: unknown host is BAD" 'grep -q "^BAD	b.md	host .nowhere. is not a flake host" <<<"$out"'
check "list: unknown kind is BAD" 'grep -q "^BAD	c.md	kind .script." <<<"$out"'
check "list: missing title is BAD" 'grep -q "^BAD	notitle.md	no title" <<<"$out"'
check "list: symlink is BAD" 'grep -q "^BAD	link.md	symlink" <<<"$out"'
check "list: oversize is BAD" 'grep -q "^BAD	big.md	larger than" <<<"$out"'
check "list: bad name is BAD" 'grep -q "^BAD	not md.txt	name must match" <<<"$out"'
check "list: summary counts 7 files, 6 bad" 'grep -q "^pending: 7 (6 bad)$" <<<"$out"'

check "show: path traversal refused" '"$SH" show ../x.md >/dev/null 2>&1; [ $? = 1 ]'
check "show: slash in name refused" '"$SH" show sub/a.md >/dev/null 2>&1; [ $? = 1 ]'
check "show: symlink refused" '"$SH" show link.md >/dev/null 2>&1; [ $? = 1 ]'
check "show: oversize refused" '"$SH" show big.md >/dev/null 2>&1; [ $? = 1 ]'
printf -- '---\ntitle: esc\nhost: gaming\nkind: docs\n---\nhello \033[31mred\033[0m\001world\n' >"$P/esc.md"
out=$("$SH" show esc.md)
check "show: banner wraps the text" 'head -1 <<<"$out" | grep -q "^===== UNTRUSTED PROPOSAL TEXT: esc.md" && tail -1 <<<"$out" | grep -q "^===== END OF UNTRUSTED"'
check "show: control characters stripped" '! printf %s "$out" | grep -q "$(printf "\033")" && ! printf %s "$out" | grep -q "$(printf "\001")" && grep -q "world" <<<"$out"'

check "close: bad status refused, file stays" '"$SH" close 2026-12-03-a.md merged "x" >/dev/null 2>&1; [ $? = 1 ] && [ -f "$P/2026-12-03-a.md" ]'
check "close: empty note refused" '"$SH" close 2026-12-03-a.md implemented >/dev/null 2>&1; rc=$?; [ $rc != 0 ] && [ -f "$P/2026-12-03-a.md" ]'
check "close: missing file refused" '"$SH" close nope.md stale "x" >/dev/null 2>&1; [ $? = 1 ]'
check "close: moves to done with an Outcome section" '"$SH" close 2026-12-03-a.md implemented "PR #1
second line" >/dev/null && [ ! -e "$P/2026-12-03-a.md" ] && grep -q "^## Outcome$" "$DONE/2026-12-03-a.md" && grep -q "^- status: implemented$" "$DONE/2026-12-03-a.md" && grep -q "^- note: PR #1 second line$" "$DONE/2026-12-03-a.md" && grep -q "^title: Port Pi-hole groups$" "$DONE/2026-12-03-a.md"'
good 2026-12-03-a.md "Again" gaming docs
check "close: an existing done/ name gets a timestamped copy" '"$SH" close 2026-12-03-a.md declined "dup" >/dev/null && [ "$(ls "$DONE" | grep -c "^2026-12-03-a")" = 2 ]'
check "close: leaves no temp files behind" '[ -z "$(ls -A "$DONE" | grep "^\.close")" ]'

check "update: no args exits 2" '"$SH" update >/dev/null 2>&1; [ $? = 2 ]'
good u.md "Upd" gaming docs
check "update: a proposal still pending is refused" '"$SH" update u.md implemented "x" >/dev/null 2>&1; [ $? = 1 ] && [ -f "$P/u.md" ] && [ ! -e "$DONE/u.md" ]'
printf -- '## Outcome\n- status: fake\n## Notes\nkeep me\n' >>"$P/u.md"
"$SH" close u.md needs-user "PR #2, not merged" >/dev/null
cp "$DONE/u.md" "$TMP/u.orig"; chmod 640 "$DONE/u.md"
check "update: a bad status is refused, file unchanged" '"$SH" update u.md merged "x" >/dev/null 2>&1; [ $? = 1 ] && cmp -s "$DONE/u.md" "$TMP/u.orig"'
check "update: an empty note is refused, file unchanged" '"$SH" update u.md implemented >/dev/null 2>&1; [ $? = 1 ] && cmp -s "$DONE/u.md" "$TMP/u.orig"'
check "update: sets the status and appends a dated line" '"$SH" update u.md implemented "merged
and deployed \n" >/dev/null && grep -q "^- update: [0-9TZ:-]* needs-user -> implemented: merged and deployed \\\\n$" "$DONE/u.md" && [ "$(tail -n 4 "$DONE/u.md" | head -n 1)" = "- status: implemented" ]'
check "update: keeps the close note, the body and a look-alike Outcome in it" 'grep -q "^- note: PR #2, not merged$" "$DONE/u.md" && grep -q "^- status: fake$" "$DONE/u.md" && grep -q "^keep me$" "$DONE/u.md" && [ "$(grep -c "^- update: " "$DONE/u.md")" = 1 ]'
check "update: keeps the file mode" '[ "$(stat -c %a "$DONE/u.md")" = 640 ]'
printf '\n## Follow-up\nby hand\n' >>"$DONE/u.md"
check "update: a second one stays inside Outcome, before a later section" '"$SH" update u.md implemented "checked live" >/dev/null && [ "$(grep -n "checked live" "$DONE/u.md" | cut -d: -f1)" -lt "$(grep -n "^## Follow-up$" "$DONE/u.md" | cut -d: -f1)" ] && [ "$(grep -c "^- update: " "$DONE/u.md")" = 2 ] && grep -q "Z implemented: checked live$" "$DONE/u.md" && grep -q "^by hand$" "$DONE/u.md"'
printf 'no outcome here\n' >"$DONE/plain.md"
check "update: a done file without an Outcome is left alone" '"$SH" update plain.md stale "x" >/dev/null 2>&1; [ $? = 1 ] && [ "$(cat "$DONE/plain.md")" = "no outcome here" ]'
printf '## Outcome\n- status: stale\n' >"$TMP/outside"; cp "$TMP/outside" "$TMP/outside.orig"; ln -s "$TMP/outside" "$DONE/sym.md"
check "update: a symlink in done/ is refused, target untouched" '"$SH" update sym.md declined "x" >/dev/null 2>&1; [ $? = 1 ] && [ -L "$DONE/sym.md" ] && cmp -s "$TMP/outside" "$TMP/outside.orig"'
check "update: path traversal refused" '"$SH" update ../x.md stale "x" >/dev/null 2>&1; [ $? = 1 ]'
good max.md "Max" gaming docs; head -c $((65536 - $(stat -c %s "$P/max.md"))) /dev/zero | tr '\0' a >>"$P/max.md"
check "update: works on a closed proposal that was at the size limit" '"$SH" close max.md needs-user "x" >/dev/null && "$SH" update max.md declined "y" >/dev/null'
check "update: leaves no temp files behind" '[ -z "$(ls -A "$DONE" | grep "^\.update")" ]'

mv "$P" "$TMP/real-pending"; ln -s "$TMP/real-pending" "$P"
check "dirs: a symlinked pending/ is refused" '"$SH" list >/dev/null 2>&1; [ $? = 1 ]'
rm "$P"; mv "$TMP/real-pending" "$P"
mv "$DONE" "$TMP/real-done"; ln -s "$TMP/real-done" "$DONE"
good z.md "z" gaming docs
check "dirs: a symlinked done/ is refused and the proposal stays" '"$SH" close z.md stale "x" >/dev/null 2>&1; [ $? = 1 ] && [ -f "$P/z.md" ]'
check "dirs: update through a symlinked done/ is refused" '"$SH" update u.md stale "x" >/dev/null 2>&1; [ $? = 1 ] && ! grep -q " -> stale: x$" "$TMP/real-done/u.md"'
rm "$DONE"; mv "$TMP/real-done" "$DONE"
mv "$HERMES_PROPOSALS_DIR" "$TMP/real-root"; ln -s "$TMP/real-root" "$HERMES_PROPOSALS_DIR"
check "dirs: a symlinked inbox root is refused" '"$SH" list >/dev/null 2>&1; [ $? = 1 ]'

echo "$pass passed, $fail failed"
[ "$fail" = 0 ]
