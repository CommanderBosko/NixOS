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

mv "$P" "$TMP/real-pending"; ln -s "$TMP/real-pending" "$P"
check "dirs: a symlinked pending/ is refused" '"$SH" list >/dev/null 2>&1; [ $? = 1 ]'
rm "$P"; mv "$TMP/real-pending" "$P"
mv "$DONE" "$TMP/real-done"; ln -s "$TMP/real-done" "$DONE"
good z.md "z" gaming docs
check "dirs: a symlinked done/ is refused and the proposal stays" '"$SH" close z.md stale "x" >/dev/null 2>&1; [ $? = 1 ] && [ -f "$P/z.md" ]'
rm "$DONE"; mv "$TMP/real-done" "$DONE"
mv "$HERMES_PROPOSALS_DIR" "$TMP/real-root"; ln -s "$TMP/real-root" "$HERMES_PROPOSALS_DIR"
check "dirs: a symlinked inbox root is refused" '"$SH" list >/dev/null 2>&1; [ $? = 1 ]'

echo "$pass passed, $fail failed"
[ "$fail" = 0 ]
