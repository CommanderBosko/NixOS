#!/usr/bin/env bash
# Tests for prestage.sh. Everything runs against PATH shims (nix, ssh, git,
# uname) and a fixture hosts.json: no real host, network or nix store is touched.
# nixos-rebuild, nh, sudo and switch-to-configuration are poison: any call fails.
# Run: bash .claude/skills/prestage-host/scripts/prestage.test.sh
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SH="$HERE/prestage.sh"
command -v jq >/dev/null 2>&1 || { echo "prestage.test.sh: jq not installed, skipped"; exit 0; }
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
SHIMS="$TMP/shims"; FX="$TMP/fx"; CALLS="$TMP/calls.log"; ALL="$TMP/all-calls.log"
mkdir -p "$SHIMS" "$FX"; : >"$CALLS"; : >"$ALL"

cat >"$TMP/hosts.json" <<'JSON'
{
  "flakeHosts": ["gaming", "lap", "nat", "mypi"],
  "hosts": {
    "gaming": { "ssh": "bosko@gaming", "flakeHost": true, "desktop": true, "arch": "x86_64-linux" },
    "lap":    { "ssh": "bosko@lap", "flakeHost": true, "desktop": true, "arch": "x86_64-linux" },
    "nat":    { "ssh": "bosko@nat", "flakeHost": true, "desktop": true, "arch": "x86_64-linux", "aliases": ["natty-box"] },
    "mypi":   { "ssh": "bosko@mypi", "flakeHost": true, "desktop": false, "arch": "aarch64-linux" }
  }
}
JSON

cat >"$SHIMS/nix" <<'SHIM'
#!/usr/bin/env bash
echo "nix $* [NIX_SSHOPTS=${NIX_SSHOPTS:-}]" >>"$CALLS"
case "$1" in
  build)
    [ -e "$FX/build_fail" ] && exit 1
    case " $* " in *" --dry-run "*) exit 0 ;; esac
    cat "$FX/built" ;;
  copy)
    [ -e "$FX/copy_fail" ] && exit 1
    if [ -e "$FX/copy_hang" ]; then echo $$ >"$FX/copy_pid"; exec sleep 30; fi ;;
  *) echo "UNEXPECTED nix $*" >>"$CALLS"; exit 97 ;;
esac
SHIM
cat >"$SHIMS/git" <<'SHIM'
#!/usr/bin/env bash
echo "git $*" >>"$CALLS"
shift 2 # -C <repo>
case "$*" in
  "rev-parse --verify -q HEAD^{commit}") cat "$FX/head" ;;
  "rev-parse --verify -q origin/main^{commit}") cat "$FX/main" ;;
  "rev-parse --verify -q nope^{commit}") exit 1 ;;
  "rev-parse --verify -q older^{commit}") echo 2222222222222222222222222222222222222222 ;;
  "rev-parse --verify -q "*) cat "$FX/head" ;;
  "status --porcelain") cat "$FX/status" ;;
  "log -1 --format=%s "*) echo "a commit" ;;
  *) echo "UNEXPECTED git $*" >>"$CALLS"; exit 97 ;;
esac
SHIM
cat >"$SHIMS/ssh" <<'SHIM'
#!/usr/bin/env bash
echo "ssh $*" >>"$CALLS"
while [ "${1:-}" = "-o" ]; do shift 2; done
target=$1; shift
[ -e "$FX/ssh_down_${target#*@}" ] && exit 255
case "$*" in
  true) exit 0 ;;
  "bash -s -- "*) cat >/dev/null; cat "$FX/remote" ;;
  *) echo "UNEXPECTED ssh $*" >>"$CALLS"; exit 97 ;;
esac
SHIM
cat >"$SHIMS/uname" <<'SHIM'
#!/usr/bin/env bash
echo "${FAKE_HOST:-gaming}"
SHIM
for p in nixos-rebuild nh sudo switch-to-configuration; do
  cat >"$SHIMS/$p" <<'SHIM'
#!/usr/bin/env bash
echo "POISON $(basename "$0") $*" >>"$CALLS"
exit 99
SHIM
done
chmod +x "$SHIMS"/*
export PATH="$SHIMS:$PATH" CALLS FX
export HOSTS_JSON="$TMP/hosts.json" PRESTAGE_REPO="/repo"
unset NIX_SSHOPTS PRESTAGE_BUILDER

HEAD_SHA=1111111111111111111111111111111111111111
NEW="/nix/store/aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa-nixos-system-lap-27.05"
OLD="/nix/store/bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb-nixos-system-lap-27.05"
remote() { # <current> <profile> <same|changed>
  printf 'CURRENT %s\nPROFILE %s\nKERNEL %s\nDIFF\nfirefox: 1 -> 2, \033[31;1m+1 MiB\033[0m\n' "$1" "$2" "$3" >"$FX/remote"
}
reset_fx() {
  rm -f "$FX"/*
  echo "$HEAD_SHA" >"$FX/head"; echo "$HEAD_SHA" >"$FX/main"; : >"$FX/status"
  echo "$NEW" >"$FX/built"
  remote "$OLD" "$OLD" same
}
pass=0 fail=0
OUT="" ERR="" RC=0
invoke() {
  : >"$CALLS"
  OUT="$(bash "$SH" "$@" 2>"$TMP/err")"; RC=$?
  ERR="$(cat "$TMP/err")"
  cat "$CALLS" >>"$ALL"
}
eq()    { if [ "$2" = "$3" ]; then pass=$((pass + 1)); else fail=$((fail + 1)); echo "FAIL: $1 -- got '$2', wanted '$3'"; fi; }
has()   { case "$2" in *"$3"*) pass=$((pass + 1)) ;; *) fail=$((fail + 1)); echo "FAIL: $1 -- lacks '$3' in: $2" ;; esac; }
lacks() { case "$2" in *"$3"*) fail=$((fail + 1)); echo "FAIL: $1 -- unexpectedly has '$3' in: $2" ;; *) pass=$((pass + 1)) ;; esac; }

reset_fx
# --- usage ---------------------------------------------------------------------
invoke --help;                       eq "help rc" "$RC" 0; has "help text" "$OUT" "Usage:"
invoke;                              eq "no subcommand" "$RC" 2
invoke bogus;                        eq "unknown subcommand" "$RC" 2
invoke stage --rev HEAD;             eq "stage needs a host" "$RC" 2
invoke stage lap nat --rev HEAD;     eq "stage takes one host" "$RC" 2
invoke stage lap;                    eq "stage needs --rev" "$RC" 2
invoke stage lap --rev HEAD --mode test; eq "bad mode" "$RC" 2
invoke report lap /etc/passwd;       eq "report path must be a system path" "$RC" 2
invoke report lap "$NEW;reboot";     eq "report path with shell text" "$RC" 2

# --- plan ----------------------------------------------------------------------
invoke plan
eq "plan rc" "$RC" 0
has "commit line" "$OUT" "COMMIT $HEAD_SHA a commit"
has "main matches" "$OUT" "ORIGIN-MAIN $HEAD_SHA same"
has "default host lap" "$OUT" "HOST lap bosko@lap reachable"
has "default host nat" "$OUT" "HOST nat bosko@nat reachable"
lacks "builder not in default list" "$OUT" "gaming"
lacks "Pi not in default list" "$OUT" "mypi"

: >"$FX/ssh_down_lap"
invoke plan lap natty-box mypi gaming
eq "plan with skips rc" "$RC" 0
has "unreachable is reported" "$OUT" "HOST lap bosko@lap unreachable"
has "alias resolves" "$OUT" "HOST nat bosko@nat"
has "Pi points to deploy-pi-host" "$OUT" "SKIP mypi: aarch64 Pi: use the deploy-pi-host skill"
has "builder is skipped" "$OUT" "SKIP gaming:"
reset_fx
invoke plan mypi;                    eq "only a Pi: nothing to do" "$RC" 1
invoke plan nosuch;                  eq "unknown host" "$RC" 1; has "unknown host lists names" "$ERR" "known:"
invoke plan --rev older;             eq "HEAD is not the intended commit" "$RC" 1; has "mismatch message" "$ERR" "not the intended commit"
invoke plan --rev nope;              eq "no such commit" "$RC" 1
echo 3333333333333333333333333333333333333333 >"$FX/main"
invoke plan;                         has "main differs" "$OUT" "differs"
FAKE_HOST=lap invoke plan;           eq "not on the builder" "$RC" 1; has "builder message" "$ERR" "run it there"
echo "?? stray.nix" >"$FX/status"
invoke plan;                         eq "dirty tree refused by plan" "$RC" 1; has "dirty path listed" "$ERR" "stray.nix"
invoke stage lap --rev HEAD;         eq "dirty tree refused by stage" "$RC" 1
lacks "dirty tree never reaches nix" "$(cat "$CALLS")" "nix "
reset_fx

# --- stage ---------------------------------------------------------------------
invoke stage lap --rev "$HEAD_SHA"
eq "stage rc" "$RC" 0
has "build is pinned to the commit" "$(cat "$CALLS")" "nix build git+file:///repo?rev=$HEAD_SHA#nixosConfigurations.lap.config.system.build.toplevel --no-link --print-out-paths"
has "copy goes to the ssh target" "$(cat "$CALLS")" "nix copy --to ssh://bosko@lap $NEW"
has "copy ssh never prompts" "$(cat "$CALLS")" "NIX_SSHOPTS=-o BatchMode=yes"
has "BUILT line" "$OUT" "BUILT lap $NEW"
has "COPIED line" "$OUT" "COPIED lap $NEW"
has "diff shown, without colour codes" "$OUT" "firefox: 1 -> 2, +1 MiB"
has "boot hand-off by default" "$OUT" "nixos-rebuild boot --store-path $NEW --target-host bosko@lap --elevate sudo --ask-elevate-password"
eq "exactly one hand-off command" "$(grep -c '^nixos-rebuild ' <<<"$OUT")" 1
lacks "no bang sudo" "$OUT" "! sudo"

invoke stage lap --rev HEAD --mode switch
has "switch only when asked" "$OUT" "nixos-rebuild switch --store-path $NEW"
invoke stage lap --rev HEAD --dry-run
eq "dry-run rc" "$RC" 0; has "dry-run flag passed" "$(cat "$CALLS")" "--dry-run"
lacks "dry-run copies nothing" "$(cat "$CALLS")" "nix copy"
lacks "dry-run never contacts the host" "$(cat "$CALLS")" "ssh "
invoke stage mypi --rev HEAD;        eq "stage refuses a Pi" "$RC" 1
lacks "refused Pi never reaches nix" "$(cat "$CALLS")" "nix "
: >"$FX/build_fail"
invoke stage lap --rev HEAD;         eq "build failure" "$RC" 1
lacks "no copy after failed build" "$(cat "$CALLS")" "nix copy"
reset_fx
: >"$FX/copy_fail"
invoke stage lap --rev HEAD;         eq "copy failure" "$RC" 1; has "build kept message" "$ERR" "build is kept"
lacks "no hand-off after failed copy" "$OUT" "nixos-rebuild"
reset_fx

# --- report --------------------------------------------------------------------
remote "$NEW" "$NEW" same
invoke report lap "$NEW"
has "already running" "$OUT" "already-running"; lacks "no command when running" "$OUT" "nixos-rebuild"
remote "$OLD" "$NEW" same
invoke report lap "$NEW"
has "already staged" "$OUT" "already-staged"; lacks "no command when staged" "$OUT" "nixos-rebuild"
invoke report lap "$NEW" --mode switch
has "staged can still be switched" "$OUT" "nixos-rebuild switch"
remote "$OLD" "$OLD" changed
invoke report lap "$NEW" --mode switch
has "kernel change steers to boot" "$OUT" "prefer boot mode"
echo MISSING >"$FX/remote"
invoke report lap "$NEW";            eq "path not on host" "$RC" 1; has "missing message" "$ERR" "is not on lap"
: >"$FX/ssh_down_lap"
invoke report lap "$NEW";            eq "ssh failure" "$RC" 1
reset_fx

# --- stopping ------------------------------------------------------------------
: >"$FX/copy_hang"
: >"$CALLS"
bash "$SH" stage lap --rev HEAD >"$TMP/out" 2>"$TMP/err" &
pid=$!
for _ in $(seq 100); do [ -s "$FX/copy_pid" ] && break; sleep 0.1; done
child="$(cat "$FX/copy_pid" 2>/dev/null)"
kill -TERM "$pid" 2>/dev/null
wait "$pid"; rc=$?
eq "stopped rc" "$rc" 130
has "stopped message" "$(cat "$TMP/err")" "STOPPED"
eq "copy child started" "$([ -n "$child" ] && echo yes || echo no)" yes
eq "copy child is gone" "$(kill -0 "$child" 2>/dev/null && echo alive || echo gone)" gone
lacks "no hand-off after stop" "$(cat "$TMP/out")" "nixos-rebuild"
cat "$CALLS" >>"$ALL"

# --- nothing ever activated -----------------------------------------------------
lacks "no activation command was ever run" "$(cat "$ALL")" "POISON"
lacks "no unexpected calls" "$(cat "$ALL")" "UNEXPECTED"

echo "prestage.test.sh: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
