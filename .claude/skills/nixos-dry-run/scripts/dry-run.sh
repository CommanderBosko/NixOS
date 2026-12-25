#!/usr/bin/env bash
# dry-run.sh — Preview NixOS changes without applying them.
# Safe: read-only. Does not modify system state.
set -uo pipefail

SKILL_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
FLAKE_PATH="$(cd "$SKILL_DIR/../../.." && pwd)"

echo "==> NixOS dry-run preview (no changes will be applied)"
echo "    Flake: ${FLAKE_PATH}"
echo ""

OUTPUT=$(nh os boot "${FLAKE_PATH}" --dry 2>&1)
STATUS=$?
echo "$OUTPUT"

if [ "$STATUS" -ne 0 ]; then
  echo ""
  echo "==> Dry-run failed (exit $STATUS) — see error output above."
  exit "$STATUS"
fi

# This repo's normal flow is `nh os boot` + reboot (CLAUDE.md), so that is always
# the recommendation. Keyword heuristics over the diff only decide whether a live
# `nh os switch` is also worth offering as a safe alternative. Order matters:
# reboot-mandatory changes win over session-risk changes.
REBOOT_PATTERN='linux-[0-9]|linux-firmware|initrd|systemd-boot|boot\.loader|kernel-modules|/boot/'

# Session-risk keywords: static infra (display manager, GPU driver, graphics
# stack) plus every desktop-environment module name, derived live from
# modules/desktop-environments/ so a newly-added DE is covered automatically
# instead of silently falling through to a wrong "switch is safe" note.
# This previously only covered 3 of 12 DE modules by hand (found by the
# 2026-08-09 skill-audit sweep).
STATIC_RISK_KEYWORDS='sddm|nvidia|greetd|xorg-server|mesa-|wayland-protocols|gnome-shell'
DE_MODULE_NAMES=$(ls "${FLAKE_PATH}"/modules/desktop-environments/*.nix 2>/dev/null | xargs -n1 basename -s .nix | paste -sd'|')
SESSION_RISK_PATTERN="${STATIC_RISK_KEYWORDS}${DE_MODULE_NAMES:+|${DE_MODULE_NAMES}}"

echo ""
echo "==> How to apply"
echo "RECOMMENDATION: boot"
echo "Run 'nh os boot ${FLAKE_PATH}' and reboot when convenient (this repo's normal flow)."

if echo "$OUTPUT" | grep -qiE "$REBOOT_PATTERN"; then
  echo "Reason: kernel, initrd, firmware, or bootloader changes detected. These only take"
  echo "effect after a reboot, so they cannot be fully applied live."
elif echo "$OUTPUT" | grep -qiE "$SESSION_RISK_PATTERN"; then
  echo "Reason: display manager, graphics driver, or desktop environment/compositor changes"
  echo "detected. Applying these live risks crashing or logging out the current session."
else
  echo "Optional: no kernel, bootloader, firmware, display-manager, graphics-driver, or"
  echo "compositor changes detected, so 'nh os switch ${FLAKE_PATH}' is also safe if you"
  echo "want the change live now, without a reboot."
fi
