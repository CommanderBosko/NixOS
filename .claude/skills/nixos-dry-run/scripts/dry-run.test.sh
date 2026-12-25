#!/usr/bin/env bash
# Tests for dry-run.sh with a stub nh on PATH (nothing is evaluated).
# Run: bash .claude/skills/nixos-dry-run/scripts/dry-run.test.sh
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT

cat > "$TMP/nh" <<'STUB'
#!/usr/bin/env bash
echo "$FAKE_DIFF"
exit "${FAKE_STATUS:-0}"
STUB
chmod +x "$TMP/nh"

pass=0 fail=0
ok() { if [ "$2" = "$3" ]; then pass=$((pass + 1)); else fail=$((fail + 1)); echo "FAIL: $1 -- got '$2', wanted '$3'"; fi; }
run() { PATH="$TMP:$PATH" FAKE_DIFF="$1" bash "$HERE/dry-run.sh"; }
# Everything from the apply heading on; the stub diff is above it.
advice() { run "$1" | sed -n '/^==> How to apply/,$p'; }
rec() { grep '^RECOMMENDATION:' <<<"$1"; }
count() { grep -c -- "$2" <<<"$1"; }

out="$(advice 'ripgrep 14.0 -> 14.1')"
ok "plain change recommends boot" "$(rec "$out")" "RECOMMENDATION: boot"
ok "plain change offers switch as optional" "$(count "$out" "nh os switch .* is also safe")" "1"
ok "boot is mentioned before switch" \
  "$(grep -oE 'nh os (boot|switch)' <<<"$out" | head -1)" "nh os boot"

for diff in 'linux-7.3.9 -> linux-7.4' 'niri 25.1 -> 25.2'; do
  out="$(advice "$diff")"
  ok "$diff: recommends boot" "$(rec "$out")" "RECOMMENDATION: boot"
  ok "$diff: does not offer switch" "$(count "$out" "nh os switch")" "0"
done

out="$(FAKE_STATUS=3 run 'error: boom')"
ok "failed dry-run keeps its exit code" "$?" "3"
ok "failed dry-run gives no recommendation" "$(count "$out" "^RECOMMENDATION:")" "0"

echo "dry-run.test.sh: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
