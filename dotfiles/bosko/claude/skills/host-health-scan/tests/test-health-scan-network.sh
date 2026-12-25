#!/usr/bin/env bash
# test-health-scan-network.sh — tests for the Network section of scripts/health-scan.sh.
# Every probe is a stub on a private PATH: no network traffic, no real host state. Proves:
#   - bash -n on the script and this test
#   - Tailscale state/health, and that nothing else from `tailscale status` is printed
#   - bypass IP goes through novpn-run (same/different), or is skipped or absent
#   - curl is called with -q first; non-IP and failed replies read as unavailable
#   - a host with none of the tools still finishes with exit 0
set -uo pipefail

SKILL_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCAN="$SKILL_DIR/scripts/health-scan.sh"

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

pass=0
fail=0
ok()  { pass=$((pass + 1)); echo "PASS  $1"; }
bad() { fail=$((fail + 1)); echo "FAIL  $1"; if [ -n "${2:-}" ]; then echo "      $2"; fi; }
has()   { if grep -qF -- "$2" <<<"$OUT"; then ok "$1"; else bad "$1" "missing: '$2'"; fi; }
hasnt() { if grep -qF -- "$2" <<<"$OUT"; then bad "$1" "unexpected: '$2'"; else ok "$1"; fi; }

for f in "$SCAN" "${BASH_SOURCE[0]}"; do
  if bash -n "$f"; then ok "bash -n $(basename "$f")"; else bad "bash -n $(basename "$f")"; fi
done

BASH_BIN="$(command -v bash)"
BASE="$WORK/base"    # coreutils the section needs
STUBS="$WORK/stubs"  # fake probes
mkdir -p "$BASE" "$STUBS" "$WORK/net-up/proton0" "$WORK/net-up/tailscale0" "$WORK/net-down/tailscale0"
for t in timeout grep cut awk tr cat; do ln -s "$(command -v "$t")" "$BASE/$t"; done
echo "nameserver 192.0.2.53" > "$WORK/resolv.conf"

stub() { { echo "#!$BASH_BIN"; cat; } > "$STUBS/$1"; chmod +x "$STUBS/$1"; }
stub systemctl <<'EOF'
case "$1" in
  is-active) echo active ;;
  show) printf 'LoadState=loaded\nActiveState=active\nSubState=exited\n' ;;
esac
EOF
stub tailscale <<'EOF'
if [[ " $* " == *" --json "* ]]; then
  [ -n "${TS_DOWN:-}" ] && { echo "failed to connect to local tailscaled"; exit 1; }
  printf '{\n  "BackendState": "Running",\n  "User": { "LoginName": "ACCOUNT-SENTINEL" }\n}\n'
else
  echo "100.64.0.1  host  ACCOUNT-SENTINEL  linux  -"
  [ -n "${TS_WARN:-}" ] && printf '# Health check:\n#     - DERP unreachable\n'
fi
exit 0
EOF
stub getent <<'EOF'
[ -n "${DNS_FAIL:-}" ] && exit 2
echo "203.0.113.7 STREAM $2"
EOF
stub curl <<'EOF'
echo "$1" >> "$CURL_LOG"
[ -n "${CURL_HTML:-}" ] && { echo "<html>captive portal</html>"; exit 0; }
[ -n "${CURL_FAIL:-}" ] && { echo "curl: (6) Could not resolve host" >&2; exit 6; }
if [ -n "${VIA_BYPASS:-}" ]; then echo "${BYPASS_IP:-198.51.100.2}"; else echo "198.51.100.1"; fi
EOF
stub novpn-run <<'EOF'
VIA_BYPASS=1 exec "$@"
EOF

# run [VAR=value...] — Network section only, with the stubs, into $OUT / $RC
run() {
  : > "$WORK/curl.log"
  OUT="$(env PATH="$STUBS:$BASE" CURL_LOG="$WORK/curl.log" NOVPN_RUN="$STUBS/novpn-run" \
    SYS_NET="$WORK/net-up" RESOLV_CONF="$WORK/resolv.conf" "$@" "$BASH_BIN" "$SCAN" --network 2>&1)"
  RC=$?
}

run
has   "tailscale backend"        "backend: Running"
has   "healthy tailscale"        "health: no warnings reported"
hasnt "no account fields"        "ACCOUNT-SENTINEL"
has   "resolvers listed"         "resolvers: 192.0.2.53"
has   "dns resolves"             "nixos.org -> 203.0.113.7"
has   "tunnel detected"          "VPN tunnel interface: proton0"
hasnt "tailscale0 not a tunnel"  "interface: proton0 tailscale0"
has   "external ip"              "external IP: 198.51.100.1"
has   "bypass ip via launcher"   "bypass external IP: 198.51.100.2"
has   "bypass differs"           "bypass vs default: different"
has   "bypass unit"              "vesktop-direct.service: LoadState=loaded"
has   "firewall unit"            "firewall.service: LoadState=loaded ActiveState=active"
if [ "$(sort -u "$WORK/curl.log")" = "-q" ]; then ok "curl -q first"; else bad "curl -q first" "$(cat "$WORK/curl.log")"; fi

run BYPASS_IP=198.51.100.1 SYS_NET="$WORK/net-down" TS_WARN=1
has "same ip"            "bypass vs default: same"
has "no tunnel"          "VPN tunnel interface: none"
has "health warning"     "#     - DERP unreachable"

run CURL_FAIL=1 DNS_FAIL=1 TS_DOWN=1
has   "curl failure"       "external IP: unavailable (curl: (6) Could not resolve host)"
hasnt "no verdict w/o ips" "bypass vs default"
has   "dns failure"        "nixos.org -> FAILED"
has   "daemon down"        "backend: unreadable (failed to connect to local tailscaled)"
hasnt "no false health"    "health: no warnings"

run CURL_HTML=1
has "non-ip reply" "external IP: unavailable (<html>captive portal</html>)"

run NOVPN_RUN="$WORK/absent"
has   "no bypass host" "VPN bypass: none on this host"
hasnt "no bypass unit" "vesktop-direct.service"

: > "$WORK/noexec"
run NOVPN_RUN="$WORK/noexec"
if [ "$(id -u)" -ne 0 ]; then has "not allowed to bypass" "skipped (this user may not run novpn-run)"; fi

run PATH="$BASE"
has "no tailscale"  "tailscale not installed"
has "no getent"     "getent not installed"
has "no curl"       "external IP: unavailable (curl not installed)"
has "no systemctl"  "firewall.service: systemctl not installed"
if [ "$RC" -eq 0 ]; then ok "exit 0 without tools"; else bad "exit 0 without tools" "rc=$RC"; fi

echo
echo "$pass passed, $fail failed"
[ "$fail" -eq 0 ]
