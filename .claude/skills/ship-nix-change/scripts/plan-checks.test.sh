#!/usr/bin/env bash
# Tests for plan-checks.sh: a copy of it runs in a fixture repo with stub
# git/hostname, so the real tree and index are never read or changed.
# Run: bash .claude/skills/ship-nix-change/scripts/plan-checks.test.sh
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REAL="$(cd "$HERE/../../../.." && pwd)"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT

FIX="$TMP/repo"
mkdir -p "$TMP/bin" "$FIX/.claude/lib" "$FIX/.claude/skills/ship-nix-change/scripts" "$FIX/hosts/gaming"
cp "$HERE/plan-checks.sh" "$FIX/.claude/skills/ship-nix-change/scripts/"
cp "$REAL/.claude/lib/classify-shared-file.sh" "$FIX/.claude/lib/"
printf 'commonModules = [\n];\nmkSystem = x;\n' > "$FIX/flake.nix"
TEST_FILE="$FIX/hosts/gaming/hermes-mail-broker.test.py"
: > "$TEST_FILE"

cat > "$TMP/bin/git" <<'STUB'
#!/usr/bin/env bash
case "$*" in
  *--cached*) ;;
  *) printf '%s\n' $FAKE_CHANGED ;;
esac
STUB
cat > "$TMP/bin/hostname" <<'STUB'
#!/usr/bin/env bash
echo "$FAKE_HOST"
STUB
chmod +x "$TMP/bin/git" "$TMP/bin/hostname"

pass=0 fail=0
ok() { if [ "$2" = "$3" ]; then pass=$((pass + 1)); else fail=$((fail + 1)); echo "FAIL: $1 -- got '$2', wanted '$3'"; fi; }
plan() { # plan <host> <changed files, space separated>
  PATH="$TMP/bin:$PATH" FAKE_HOST="$1" FAKE_CHANGED="$2" \
    bash "$FIX/.claude/skills/ship-nix-change/scripts/plan-checks.sh"
}
# The required checks, joined with " | ".
checks() { plan "$@" | sed '1,/^== required checks/d' | paste -sd'|' | sed 's/|/ | /g'; }

BROKER="python3 hosts/gaming/hermes-mail-broker.test.py"
ok "broker change plans its test" "$(checks gaming hosts/gaming/hermes-mail-broker.py)" \
  "nixos-dry-run | $BROKER"
ok "test-only change plans the test" "$(checks gaming hosts/gaming/hermes-mail-broker.test.py)" \
  "nixos-dry-run | $BROKER"
ok "other gaming file plans nothing extra" "$(checks gaming hosts/gaming/immich.nix)" \
  "nixos-dry-run"
ok "mail client is not covered by the broker test" "$(checks gaming hosts/gaming/hermes-mail-client.py)" \
  "nixos-dry-run"
ok "from another host: test and deep eval" "$(checks laptop hosts/gaming/hermes-mail-broker.py)" \
  "nixos-dry-run | $BROKER | deep-eval-check gaming"
ok "test is listed beside the shared sweep" \
  "$(checks gaming 'dotfiles/x.nix hosts/gaming/hermes-mail-broker.py')" \
  "nixos-dry-run | $BROKER | shared-module-check"

plan gaming "" >/dev/null
ok "nothing changed exits 1" "$?" "1"

mv "$TEST_FILE" "$TMP/gone"
ok "deleted test is not planned" "$(checks gaming hosts/gaming/hermes-mail-broker.test.py)" \
  "nixos-dry-run"

echo "plan-checks.test.sh: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
