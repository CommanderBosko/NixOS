#!/usr/bin/env bash
# Usage: health-scan.sh [--network]
# Read-only health scan of the CURRENT host. Prints labelled sections; never exits non-zero
# for a finding (interpretation is the caller's job). Uses `sudo -n` only for smartctl.
# --network prints only the Network section.
set -uo pipefail

section() { printf '\n=== %s ===\n' "$1"; }
have() { command -v "$1" >/dev/null 2>&1; }

# Overridable only so tests/ can point them at stubs.
NOVPN_RUN="${NOVPN_RUN:-/run/wrappers/bin/novpn-run}"
SYS_NET="${SYS_NET:-/sys/class/net}"
RESOLV_CONF="${RESOLV_CONF:-/etc/resolv.conf}"

unit_state() {
  if have systemctl; then
    echo "$1: $(systemctl show -p LoadState -p ActiveState -p SubState "$1" 2>&1 | tr '\n' ' ')"
  else
    echo "$1: systemctl not installed"
  fi
}

# external_ip [launcher] — public IPv4 as seen by curl, optionally started through a launcher.
# `curl -q` ignores ~/.curlrc, so no personal header or user agent gets attached.
external_ip() {
  local url out=""
  have curl || { echo "unavailable (curl not installed)"; return; }
  for url in https://ipinfo.io/ip https://ifconfig.me/ip; do
    out="$(timeout 8 "$@" curl -q -4 -sS --fail --connect-timeout 4 --max-time 6 "$url" 2>&1)"
    if [[ $out =~ ^([0-9]{1,3}\.){3}[0-9]{1,3}$ ]]; then echo "$out"; return; fi
  done
  out="${out%%$'\n'*}"
  echo "unavailable (${out:-timed out})"
}

network() {
  section "Network"

  echo "--- Tailscale ---"
  if have tailscale; then
    have systemctl && echo "tailscaled: $(systemctl is-active tailscaled 2>&1 || true)"
    # Only named fields are printed: full `tailscale status` output carries account emails.
    local json backend health
    json="$(timeout 8 tailscale status --json --peers=false 2>&1)"
    backend="$(printf '%s\n' "$json" | grep -o '"BackendState": *"[^"]*"' | cut -d'"' -f4)"
    if [ -n "$backend" ]; then
      echo "backend: $backend"
      health="$(timeout 8 tailscale status --peers=false 2>&1 | grep '^#')"
      if [ -n "$health" ]; then
        echo "$health"
      elif [ "$backend" = "Running" ]; then
        echo "health: no warnings reported"
      fi
    else
      json="${json%%$'\n'*}"
      echo "backend: unreadable (${json:-timed out})"
    fi
  else
    echo "tailscale not installed"
  fi

  echo "--- DNS ---"
  echo "resolvers: $(awk '/^nameserver/{printf "%s ", $2}' "$RESOLV_CONF" 2>/dev/null)"
  if have getent; then
    local name addr
    for name in nixos.org cache.nixos.org; do
      addr="$(timeout 8 getent ahostsv4 "$name" 2>/dev/null | awk 'NR==1{print $1}')"
      echo "$name -> ${addr:-FAILED}"
    done
  else
    echo "getent not installed"
  fi

  echo "--- External IP ---"
  local i tunnels="" direct bypass
  for i in "$SYS_NET"/proton* "$SYS_NET"/tun[0-9]* "$SYS_NET"/wg[0-9]*; do
    [ -e "$i" ] && tunnels+="${i##*/} "
  done
  tunnels="${tunnels% }"
  echo "VPN tunnel interface: ${tunnels:-none}"
  direct="$(external_ip)"
  echo "external IP: $direct"
  # The bypass tag is a SUPPLEMENTARY group added by novpn-run; `sg novpn` does not use it
  # and always shows the VPN IP.
  if [ -e "$NOVPN_RUN" ]; then
    unit_state vesktop-direct.service
    if [ -x "$NOVPN_RUN" ]; then
      bypass="$(external_ip "$NOVPN_RUN")"
      echo "bypass external IP: $bypass"
      case "$direct $bypass" in
        *unavailable*) ;;
        "$bypass $bypass") echo "bypass vs default: same" ;;
        *) echo "bypass vs default: different" ;;
      esac
    else
      echo "bypass external IP: skipped (this user may not run novpn-run)"
    fi
  else
    echo "VPN bypass: none on this host"
  fi

  echo "--- Firewall ---"
  unit_state firewall.service
}

if [ "${1:-}" = "--network" ]; then
  network
  exit 0
fi

section "Host"
echo "$(hostname) | $(nixos-version 2>/dev/null || echo 'not NixOS') | kernel $(uname -r)"
uptime -p 2>/dev/null || true

section "Failed units (system + user)"
systemctl --failed --no-legend || true
systemctl --user --failed --no-legend 2>/dev/null || true
echo "system state: $(systemctl is-system-running 2>&1 || true)"

section "Disk (/ and /boot)"
df -h / /boot 2>/dev/null || true

section "Memory, load, pressure"
free -h
cat /proc/loadavg
for f in cpu memory io; do
  printf 'PSI %s: ' "$f"
  head -1 "/proc/pressure/$f" 2>/dev/null || echo n/a
done

section "System generations"
ls -d /nix/var/nix/profiles/system-*-link 2>/dev/null | wc -l

section "smartd"
echo "smartd: $(systemctl is-active smartd 2>&1 || true)"

section "NVMe/SMART"
if have smartctl; then
  scan="$(sudo -n smartctl --scan 2>&1 || true)"
  echo "$scan"
  # --scan reports /dev/nvme0 (not nvme0n1); `-d <type>` is part of each line
  printf '%s\n' "$scan" | awk '/^\/dev\//{print $1}' | while read -r dev; do
    echo "--- $dev ---"
    sudo -n smartctl -H -A "$dev" 2>&1 \
      | grep -E -i 'overall-health|SMART Health Status|Critical Warning|Temperature:|Available Spare|Percentage Used|Data Units|Power Cycles|Power On Hours|Unsafe Shutdowns|Media and Data|Error Information|permission|password|not permitted|sudo' \
      || echo "(no SMART output — sudo -n likely denied; hand the user: ssh -t bosko@$(hostname) \"sudo smartctl -H -A $dev\" as a plain block, never as a ! command)"
  done
else
  echo "smartctl not installed"
fi

section "Battery"
bat="$(have upower && upower -e 2>/dev/null | grep -i bat | head -1 || true)"
if [ -n "$bat" ]; then
  upower -i "$bat" | grep -E -i 'state|energy-full:|energy-full-design|charge-cycles|percentage|capacity|energy-rate'
  for t in /sys/class/power_supply/BAT*/charge_control_end_threshold; do
    [ -r "$t" ] && echo "charge_control_end_threshold: $(cat "$t")"
  done
else
  echo "no battery (desktop) — skipped"
fi

section "Temperatures"
if have sensors; then sensors 2>/dev/null | grep -E -i 'package|composite|Tctl|Tdie|edge|junction|fan' || true; else echo "sensors not installed"; fi

network

section "Boot journal (noise-filtered, via boot-error-triage)"
# Prefer the sibling copy so both skills come from the same generation (the installed
# ~/.claude copy can lag the repo until a rebuild).
collector="$(dirname "$0")/../../boot-error-triage/scripts/collect-boot-diagnostics.sh"
[ -x "$collector" ] || collector="$HOME/.claude/skills/boot-error-triage/scripts/collect-boot-diagnostics.sh"
"$collector" 2>&1 | sed -n '/=== Journal: priority <= 3/,/=== CPU ===/p' | sed '/=== CPU ===/d'
