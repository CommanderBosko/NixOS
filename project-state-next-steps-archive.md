# Project State Archive — Next Steps

Older `Next Steps` session blocks rotated out of [project-state.md](project-state.md) by session-closer, most recent first. Git history holds every pre-rotation version of that file.

**Session 161 next steps:**
1. famdash: after a few days run `ssh bosko@famdash coredumpctl list` and `journalctl -u famdash | grep 'status=31'`; there should be no entry after 2026-11-30 17:08:01. If one appears, `coredumpctl info` names the syscall and `hosts/famdash/famdash.nix` is the first suspect. famdash is gen 5; deploy any change with `deploy-pi-host` and check the journal's `action =` line if `verify` says activation did not complete.
2. laptop (gen 223) and natalie-laptop (gen 124), both rebuilt 2026-11-27: `echo $NIX_LD`, the native `claude` build starts, `hermes mcp list` shows the Tailscale tools without the four credential tools (restart any running Hermes first), and run `hermes` once on each to approve the memory hook (needs `claude` logged in and `/home/bosko/NixOS` present, otherwise saves pass unchecked). natalie-laptop keeps its zen 7.2.10 pin; never touch the pin without the user at the machine.
3. pi-hole: its first weekly gravity run was Sun 2026-11-29 04:00 EST and nobody has checked it (`ssh bosko@pi-hole systemctl list-timers pihole-gravity.timer`, then `pihole-api.sh GET "/api/lists?type=block"` should show 25 enabled lists). `/fleet-rollout` skips pi-hole by design and reaches famdash only from gaming.
4. Next `/fleet-rollout`: Training Mode can go OFF (the user said so after the 11-27 run); the deploy, reboot and cleanup hand-offs still pause either way. Skip Step 6b for famdash and fix the skill text for the Pis (Known Issues). gaming's cleanup stays manual.
5. Hermes: run one real tool task and one memory save through the `pre_tool_call` checker (hook timeout 120 s since #143, never verified); remove the `wowaudit:` block from the live `~/.hermes/config.yaml` and the four files in `~/.hermes/mcp-tokens/` by hand if the user agrees. Clean up the stale local-model references left by #152 (`.claude/skills/hermes-competency-test/`, `docs/plans/hermes-competency-test.md`, `.claude/agents/hermes-memory-checker.md`).
6. gaming (gen 527): launch Rift from a fresh terminal and check characters' online status; cap Steam's download bandwidth; free disk (root was 93% full); `systemctl status smartd`, `sudo -n smartctl -H <nvme device>`, `sudo ethtool enp4s0` shows `Wake-on: g`, then `wake-host gaming` from another LAN machine; btop `5` for the `gpu0` panel; re-check Pinchflat-NGX for a real download.
7. natalie-laptop: `chronyc sources` should list `162.159.200.*`, the charge threshold should read 80, check the BIOS clock, CMOS battery and `/etc/resolv.conf`.
8. Open PR #173 is the weekly improve-system sweep (2026-11-29): review it with `review-improve-system-pr`. NousResearch/hermes-agent PR #141834: nothing to do until a maintainer approves the workflow runs or reviews.
9. Carried over, details in Current Goals: the laptop checklist (node exporters, Canon printing, tailscale MCP, pi-hole DNS, VirtualBox on natalie-laptop, Proton sign-in), `ssh bosko@gaming`/`ssh bosko@laptop` from natalie-laptop (PR #109 key), revoke the pre-rotation Tailscale OAuth client, Oracle cleanup outside the repo, settle merge vs squash in `review-improve-system-pr`, watch the next `/improve-system` or `/dream` run's `send-results`, Waydroid (Wild Rift), the Hermes competency follow-ups, device follow-ups (Fire Stick, Tab A7, TCL update), `/improve-memory` to shrink `MEMORY.md`.

**Session 160 next steps:**
1. laptop (gen 223) and natalie-laptop (gen 124), both rebuilt 2026-11-27: `echo $NIX_LD`, the native `claude` build starts, `hermes mcp list` shows the Tailscale tools without the four credential tools (restart any running Hermes first), and run `hermes` once on each to approve the memory hook (needs `claude` logged in and `/home/bosko/NixOS` present, otherwise saves pass unchecked). natalie-laptop keeps its zen 7.2.10 pin; never touch the pin without the user at the machine.
2. pi-hole: the first weekly gravity run is Sun 2026-11-29 04:00 EST (`ssh bosko@pi-hole systemctl list-timers pihole-gravity.timer`, then `pihole-api.sh GET "/api/lists?type=block"` should show 25 enabled lists). Any later change to pi-hole or famdash goes through `deploy-pi-host` in a window the user picks; `/fleet-rollout` skips pi-hole by design and reaches famdash only from gaming.
3. Next `/fleet-rollout`: the user said Training Mode can go OFF if this run went well (it did, nothing blocked); the deploy, reboot and cleanup hand-offs still pause either way. Skip Step 6b for famdash, and fix the skill text for the Pis (Known Issues). gaming's cleanup stays manual.
4. Hermes: run one real tool task and one memory save through the `pre_tool_call` checker and confirm it no longer fails closed for 60 s (hook timeout 120 s since #143, never verified). Remove the `wowaudit:` block from the live `~/.hermes/config.yaml` and the four files in `~/.hermes/mcp-tokens/` by hand if the user agrees (Nix never will, see Known Issues).
5. Clean up the stale local-model references left by #152: `.claude/skills/hermes-competency-test/` and `docs/plans/hermes-competency-test.md` still tell you to run `llm-on` and offer local-model runs (and `reasoning-ab.sh`), and `.claude/agents/hermes-memory-checker.md` still calls Hermes "a local 9B-model agent".
6. gaming (gen 527): launch Rift from a fresh terminal and check characters' online status updates (if blank, look at Xwayland visibility, not nix-ld); cap Steam's download bandwidth before the next big install; free disk (root is 93% full: move the Steam library to `/mnt/media` or uninstall games); `systemctl status smartd`, `sudo -n smartctl -H <nvme device>`, `sudo ethtool enp4s0` shows `Wake-on: g`, then `wake-host gaming` from another LAN machine; in btop press `5` for the `gpu0` panel; re-check Pinchflat-NGX for a real download; check `lsfg-vk` still works.
7. natalie-laptop: `chronyc sources` should list `162.159.200.*`, the charge threshold should read 80, check the BIOS clock, CMOS battery and `/etc/resolv.conf`.
8. NousResearch/hermes-agent PR #141834 (rebased to `be4fa861`, comment posted): nothing to do until a maintainer approves the workflow runs or reviews; answer if asked.
9. Carried over, details in Current Goals: the laptop checklist (node exporters, Canon printing, tailscale MCP, pi-hole DNS, VirtualBox on natalie-laptop, Proton sign-in), `ssh bosko@gaming`/`ssh bosko@laptop` from natalie-laptop (PR #109 key), revoke the pre-rotation Tailscale OAuth client, Oracle cleanup outside the repo, settle merge vs squash in `review-improve-system-pr`, watch the next `/improve-system` or `/dream` run's `send-results`, Waydroid (Wild Rift), the Hermes competency follow-ups, device follow-ups (Fire Stick, Tab A7, TCL update), `/improve-memory` to shrink `MEMORY.md`.

**Session 159 next steps:**
1. pi-hole: the first weekly gravity run is Sun 2026-11-29 04:00 EST (`ssh bosko@pi-hole systemctl list-timers pihole-gravity.timer`, then `pihole-api.sh GET "/api/lists?type=block"` should show 25 enabled lists). Any later change to pi-hole or famdash goes through `deploy-pi-host` in a window the user picks; `/fleet-rollout` skips pi-hole by design.
2. Rebuild laptop (off since 2026-11-22; lacks #140-#152, the 11-22 bump and #167) and natalie-laptop (gen 123, lacks everything since the 11-22 bump) with `/fleet-rollout`. natalie-laptop keeps its zen 7.2.10 pin and a deploy there needs the user at the machine. Afterwards check `echo $NIX_LD`, that the native `claude` build starts, and that `hermes mcp list` shows the Tailscale tools without the four credential tools (restart any running Hermes first).
3. Hermes: run one real tool task and one memory save through the `pre_tool_call` checker and confirm it no longer fails closed for 60 s (hook timeout 120 s since #143, never verified); on natalie-laptop run `hermes` once to approve the hook. Remove the `wowaudit:` block from the live `~/.hermes/config.yaml` and the four files in `~/.hermes/mcp-tokens/` by hand if the user agrees (Nix never will, see Known Issues).
4. Clean up the stale local-model references left by #152: `.claude/skills/hermes-competency-test/` and `docs/plans/hermes-competency-test.md` still tell you to run `llm-on` and offer local-model runs (and `reasoning-ab.sh`), and the memory-checker agent prompt still mentions the local model.
5. gaming: launch Rift from a fresh terminal and check characters' online status updates (if blank, look at Xwayland visibility, not nix-ld); cap Steam's download bandwidth before the next big install; free disk (root is 93% full: move the Steam library to `/mnt/media` or uninstall games).
6. natalie-laptop (gen 123, zen 7.2.10 pin): `chronyc sources` should list `162.159.200.*`, the charge threshold should read 80, check the BIOS clock, CMOS battery and `/etc/resolv.conf`; never touch the pin without the user at the machine.
7. NousResearch/hermes-agent PR #141834 (rebased to `be4fa861`, comment posted): nothing to do until a maintainer approves the workflow runs or reviews; answer if asked.
8. Carried over, details in Current Goals: the laptop checklist (node exporters, Canon printing, tailscale MCP, pi-hole DNS, VirtualBox on natalie-laptop, Proton sign-in), `ssh bosko@gaming` and `ssh bosko@laptop` from natalie-laptop (PR #109 key), revoke the pre-rotation Tailscale OAuth client, Oracle cleanup.

**Session 158 next steps:**
1. Hermes on every desktop (gaming gen 517 and natalie-laptop gen 123 are live): run one real tool task and one memory save through the `pre_tool_call` checker and confirm it no longer fails closed for 60 s (hook timeout 120 s since #143, never verified). On natalie-laptop run `hermes` once to approve the memory hook (needs `claude` logged in and `/home/bosko/NixOS` present, otherwise saves pass unchecked); the hook script moved to `modules/hermes-memory-check.py` in #152, so confirm gaming still has it approved too. Then look at OpenRouter spend against the $20 key limit and decide on a separate production key (one key now serves all three desktops and the tests).
2. Rebuild laptop with `/fleet-rollout` when it is on (it was off on 2026-11-22 and lacks #140-#152 plus the 11-22 bump). Afterwards check `echo $NIX_LD`, that the native `claude` build starts, and run `hermes` once. natalie-laptop stays on its zen 7.2.10 pin and any deploy there needs the user at the machine.
3. Clean up the stale local-model references left by #152: `.claude/skills/hermes-competency-test/` and `docs/plans/hermes-competency-test.md` still tell you to run `llm-on` and offer local-model runs (and `reasoning-ab.sh`, which only applied to the local model); `.claude/agents/hermes-memory-checker.md` still calls Hermes "a local 9B-model agent".
4. Remove the `wowaudit:` block from the live `~/.hermes/config.yaml` and the four files in `~/.hermes/mcp-tokens/` by hand if the user agrees; Nix never will, because `hermes-config-merge` only adds and overwrites keys (see Known Issues).
5. gaming: launch Rift from a fresh terminal and check characters' online status updates (if blank, look at Xwayland visibility, not nix-ld); play one Steam game and cap Steam's download bandwidth before the next big install; free disk (root is 93% full, 64 GB free: move the Steam library to `/mnt/media` or uninstall games); `systemctl status smartd`, `sudo -n smartctl -H <nvme device>`, `sudo ethtool enp4s0` shows `Wake-on: g`, BIOS "PCIE Devices Power On" on and ErP off, then `wake-host gaming` from another LAN machine; in btop press `5` for the `gpu0` panel; re-check Pinchflat-NGX for a real download (dashboard Downloads, `journalctl -u pinchflat`, new files under `/mnt/media/YouTube`); check `lsfg-vk` still works.
6. natalie-laptop (gen 123, zen 7.2.10 pin): `chronyc sources` should list `162.159.200.*`, the charge threshold should read 80, check the BIOS clock, CMOS battery and `/etc/resolv.conf`; never touch the pin without the user at the machine.
7. NousResearch/hermes-agent PR #141834 (rebased to `be4fa861`, comment posted): nothing to do until a maintainer approves the workflow runs or reviews; answer if asked.
8. Carried over, details in Current Goals: the laptop checklist (node exporters, Canon printing, tailscale MCP, pi-hole DNS, VirtualBox on natalie-laptop, Proton sign-in), `ssh bosko@gaming`/`ssh bosko@laptop` from natalie-laptop (PR #109 key), revoke the pre-rotation Tailscale OAuth client, Oracle cleanup outside the repo, settle merge vs squash in `review-improve-system-pr`, watch the next `/improve-system` or `/dream` run's `send-results`, Waydroid (Wild Rift), the Hermes competency follow-ups, device follow-ups (Fire Stick, Tab A7, TCL update, pi-hole `apt upgrade`), `/improve-memory` to shrink `MEMORY.md`. Small items: after a herdr bump diff the Hermes manifest override, `hermes-monitor --help` should exit 0, the optional `ci-gate.sh` base-tip fix, revisit Wispr Flow alternatives (`voxtype` first), and the first PR natalie-laptop's own Claude session opens will confirm its `gh` login end to end.

**Session 157 next steps:**
1. Hermes on flash (gaming, gen 514): run one real tool task, save one memory and confirm the `pre_tool_call` check passes without the 60 s fail-closed (#143 raised the hook timeout to 120 s and was never verified), and look at OpenRouter spend against the $20 key limit. Then decide on a separate production key and whether mail or secrets work should stay off the remote model (the `llama-cpp` removal this item also asked about was done in #152).
2. On gaming, launch Rift from a fresh terminal and check that characters' online status updates (the popup is gone since #147; the status itself was not checked). If it stays blank, look at Xwayland visibility of the EVE windows, not nix-ld.
3. Rebuild laptop and natalie-laptop from `main` with `/fleet-rollout` (natalie-laptop stays on its zen 7.2.10 pin): they lack #140-#145. Then confirm nix-ld works there (`echo $NIX_LD`, `ls /run/current-system/sw/share/nix-ld/lib | head`) and the native `claude` build starts. If an Electron, AppImage or downloaded .NET binary fails on a laptop, add a small shared tier to `modules/development.nix` (libgbm, libxkbcommon, libxcb, icu) instead of copying gaming's list.
4. Play one Steam game on gaming (gen 514) as a sanity check of the trimmed nix-ld list, and free disk space: the root partition is 95% full (49 GB free) after Kingdom Come: Deliverance II; move the Steam library to `/mnt/media` or uninstall games. Cap Steam's download bandwidth before the next big install.
5. gaming checks still open from session 154: `systemctl status smartd`, `sudo -n smartctl -H <nvme device>` (no password), `sudo ethtool enp4s0` shows `Wake-on: g`, BIOS "PCIE Devices Power On" on and ErP off, then `wake-host gaming` from another LAN machine; in btop press `5` for the `gpu0` panel.
6. Re-check Pinchflat-NGX for a real download (dashboard Downloads, `journalctl -u pinchflat`, new files under `/mnt/media/YouTube`); the #218 fix is only in `dev`.
7. natalie-laptop (gen 121, zen 7.2.10 pin): `chronyc sources` should list `162.159.200.*`, the charge threshold should read 80, check the BIOS clock, CMOS battery and `/etc/resolv.conf`; never touch the pin without the user at the machine; offer `cleanup-host natalie-laptop` after a few stable days.
8. NousResearch/hermes-agent PR #141834 (rebased to `be4fa861`, comment posted): nothing to do until a maintainer approves the workflow runs or reviews; answer if asked.
9. Carried over, details in Current Goals: remove the wowaudit MCP block and four token files from live Hermes config, laptop checklist (node exporters, Canon printing, tailscale MCP, pi-hole DNS, VirtualBox, Proton sign-in), `ssh bosko@gaming`/`ssh bosko@laptop` from natalie-laptop (PR #109 key), revoke the pre-rotation Tailscale OAuth client, Oracle cleanup outside the repo, settle merge vs squash in `review-improve-system-pr`, watch the next `/improve-system` or `/dream` run's `send-results`, Waydroid (Wild Rift), the Hermes competency follow-ups (see Goals), device follow-ups (Fire Stick, Tab A7, TCL update, pi-hole `apt upgrade`), `/improve-memory` to shrink `MEMORY.md`.

**Session 156 next steps:**
1. On gaming, launch Rift from a fresh terminal and check that characters' online status updates (the popup is gone since #147; the status itself was not checked). If the status stays blank, look at Xwayland visibility of the EVE windows, not nix-ld.
2. Rebuild laptop and natalie-laptop from `main` with `/fleet-rollout` (natalie-laptop stays on its zen 7.2.10 pin): they lack #140-#145. Then confirm nix-ld works there (`echo $NIX_LD`, `ls /run/current-system/sw/share/nix-ld/lib | head`) and the native `claude` build starts. If an Electron, AppImage or downloaded .NET binary fails on a laptop, add a small shared tier to `modules/development.nix` (libgbm, libxkbcommon, libxcb, icu) instead of copying gaming's list.
3. Play one Steam game on gaming (gen 513) as a sanity check of the trimmed nix-ld list; only a probe binary and Rift were tested.
4. gaming checks still open from session 154: `systemctl status smartd`, `sudo -n smartctl -H <nvme device>` (no password), `sudo ethtool enp4s0` shows `Wake-on: g`, BIOS "PCIE Devices Power On" on and ErP off, then `wake-host gaming` from another LAN machine; in btop press `5` for the `gpu0` panel.
5. Re-check Pinchflat-NGX for a real download (dashboard Downloads, `journalctl -u pinchflat`, new files under `/mnt/media/YouTube`); the #218 fix is only in `dev`.
6. natalie-laptop (gen 121, zen 7.2.10 pin): `chronyc sources` should list `162.159.200.*`, the charge threshold should read 80, check the BIOS clock, CMOS battery and `/etc/resolv.conf`; never touch the pin without the user at the machine; offer `cleanup-host natalie-laptop` after a few stable days.
7. Hermes (#143, from another conversation, not verified here): save one memory and confirm the pre_tool_call check no longer fails closed for 60 s. Still open: remove the wowaudit MCP block and four token files (see Current Goals).
8. Carried over, details in Current Goals: laptop checklist (node exporters, Canon printing, tailscale MCP, pi-hole DNS, VirtualBox, Proton sign-in), `ssh bosko@gaming`/`ssh bosko@laptop` from natalie-laptop (PR #109 key), revoke the pre-rotation Tailscale OAuth client, Oracle cleanup outside the repo, settle merge vs squash in `review-improve-system-pr`, watch the next `/improve-system` or `/dream` run's `send-results`, Waydroid (Wild Rift), Hermes calibrate (re-run 16 items), gaming root disk 93% full, device follow-ups (Fire Stick, Tab A7, TCL update, pi-hole `apt upgrade`), `/improve-memory` to shrink `MEMORY.md`.

**Session 155 next steps:**
1. Rebuild laptop and natalie-laptop from `main` with `/fleet-rollout` (natalie-laptop stays on its zen 7.2.10 pin): they lack #140-#145. Then confirm nix-ld works there (`echo $NIX_LD`, `ls /run/current-system/sw/share/nix-ld/lib | head`) and the native `claude` build starts. If an Electron, AppImage or downloaded .NET binary fails on a laptop, add a small shared tier to `modules/development.nix` (libgbm, libxkbcommon, libxcb, icu) instead of copying gaming's list.
2. Play one Steam game on gaming (gen 511) as a sanity check of the trimmed nix-ld list; only a probe binary and Rift were tested.
3. gaming checks still open from session 154: `systemctl status smartd`, `sudo -n smartctl -H <nvme device>` (no password), `sudo ethtool enp4s0` shows `Wake-on: g` (ethtool is now installed, #142), BIOS "PCIE Devices Power On" on and ErP off, then `wake-host gaming` from another LAN machine; in btop press `5` for the `gpu0` panel.
4. Re-check Pinchflat-NGX for a real download (dashboard Downloads, `journalctl -u pinchflat`, new files under `/mnt/media/YouTube`); the #218 fix is only in `dev`.
5. natalie-laptop (gen 121, zen 7.2.10 pin): `chronyc sources` should list `162.159.200.*`, the charge threshold should read 80, check the BIOS clock, CMOS battery and `/etc/resolv.conf`; never touch the pin without the user at the machine; offer `cleanup-host natalie-laptop` after a few stable days.
6. Hermes (#143, from another conversation, not verified here): save one memory and confirm the pre_tool_call check no longer fails closed for 60 s. Still open: remove the wowaudit MCP block and four token files (see Current Goals).
7. Carried over, details in Current Goals: laptop checklist (node exporters, Canon printing, tailscale MCP, pi-hole DNS, VirtualBox, Proton sign-in), `ssh bosko@gaming`/`ssh bosko@laptop` from natalie-laptop (PR #109 key), revoke the pre-rotation Tailscale OAuth client, Oracle cleanup outside the repo, settle merge vs squash in `review-improve-system-pr`, watch the next `/improve-system` or `/dream` run's `send-results`, Waydroid (Wild Rift), Hermes calibrate (re-run 16 items), gaming root disk 93% full, device follow-ups (Fire Stick, Tab A7, TCL update, pi-hole `apt upgrade`), `/improve-memory` to shrink `MEMORY.md`.

**Session 154 next steps:**
1. gaming (gen 507): run `systemctl status smartd`, `sudo -n smartctl -H <nvme device>` (no password), `sudo ethtool enp4s0` (look for `Wake-on: g`), check the BIOS has "PCIE Devices Power On" on and ErP off, then `wake-host gaming` from another LAN machine. In btop press `5` once for the `gpu0` panel. Check `lsfg-vk` still works.
2. On or after 2026-11-17 re-check Pinchflat-NGX for a real download (dashboard Downloads count, `journalctl -u pinchflat`, new files under `/mnt/media/YouTube`). The re-check is in Current Goals; the upstream fix #218 is in `dev` only until a release ships.
3. natalie-laptop (gen 121, zen 7.2.10 pin): `chronyc sources` should list `162.159.200.*` and the charge threshold should read 80; check the BIOS clock and CMOS battery and read `/etc/resolv.conf`. Offer `cleanup-host natalie-laptop` after a few stable days. Never touch the pin without the user at the machine.
4. laptop (gen 217): confirm it is up, pull `main` (it lacks #132) and rebuild with `/fleet-rollout`; then check smartd, the 80% cap and btop. `fleet-rollout` now hands off `cleanup-host` after each green remote host, never for gaming.
5. Settle merge vs squash in `review-improve-system-pr`, and check whether the weekly improve-system routine fired (no weekly PR on 2026-11-15).
6. Finish removing the wowaudit MCP from Hermes: the `wowaudit:` block is still in `~/.hermes/config.yaml` and four token files remain in `~/.hermes/mcp-tokens/`. Read how `hosts/gaming/hermes-agent.nix` writes that file to learn why the Nix removal did not remove the key, then delete both by hand if the user agrees.
7. Work through the laptop checklist (node exporters, Canon printing, tailscale MCP, pi-hole DNS, VirtualBox on natalie-laptop, Proton sign-in), `ssh bosko@gaming` and `ssh bosko@laptop` from natalie-laptop to test the PR #109 key, revoke the pre-rotation Tailscale OAuth client, and uninstall Superpowers/Ponytail from the laptops if present.
8. Oracle cleanup (outside the repo): revoke the API key in the OCI console, terminate the instance or tenancy, delete `~/.oci`. Then confirm Pinchflat still downloads with no wg0 egress path and whether Proton's client overrides `/etc/resolv.conf`.
9. Watch the next scheduled `/improve-system` or `/dream` run: confirm `send-results` posts a Doc link to Discord from an environment that may lack the Claude Docs connector.
10. Backlog (details in Current Goals): Waydroid (Wild Rift, Play registration, one real game); Hermes calibrate (re-run 16 items, 2nd full run); gaming disk (move the Steam library to `/mnt/media` or uninstall games); device follow-ups (Fire Stick, Tab A7, TCL update warning, pi-hole `apt upgrade`); after a herdr bump diff the Hermes manifest override; `hermes-monitor --help` exit 0; `/improve-memory` to shrink `MEMORY.md` (about 19 KB); revisit Wispr Flow alternatives (`voxtype` first). The NousResearch/hermes-agent PR #141834 needs only a maintainer.

**Session 153 next steps:**
1. Reboot gaming into gen 501 (it runs gen 500, booted 2026-11-13 14:55). Then run `systemctl status smartd`, `smartctl --version` and `sudo -n smartctl -H <nvme device>` (it should not ask for a password), and `journalctl -u smartd` for warnings, since gaming has never run smartd. In btop press `5` once to show the `gpu0` panel.
2. Rebuild natalie-laptop (it has smartd but not #123 chrony IPs or #124 80% charge cap). Check `chronyc sources` lists `162.159.200.*`, the charge threshold reads 80, and ideally reboot it once to see the clock loop no longer happens. Then confirm `laptop` is up (SSH to 100.114.0.106:22 timed out at the 11-13 close), pull `main`, and rebuild it for btop #113, smartmontools #114, smartd #116/#117, smartctl sudo #119/#120, the 80% cap #121 and chrony #123. `fleet-rollout` does this one host at a time with a health check.
3. natalie-laptop's clock: check the BIOS time and whether the CMOS battery is dead. Decide whether to look at its resolver (`/etc/resolv.conf` had only 100.100.100.100 while the tailnet was down, although `desktop-networking.nix` says 1.1.1.1 is a fallback); read that file first.
4. Finish removing the wowaudit MCP from Hermes: the `wowaudit:` block is still in `~/.hermes/config.yaml` and four token files remain in `~/.hermes/mcp-tokens/`. Read how `hosts/gaming/hermes-agent.nix` writes that file to learn why the Nix removal did not remove the key, then delete both by hand if the user agrees.
5. Work through the laptop checklist (node exporters, Canon printing, tailscale MCP, pi-hole DNS, VirtualBox on natalie-laptop, Proton sign-in). Also `ssh bosko@gaming` and `ssh bosko@laptop` from natalie-laptop to test the key from PR #109. Then revoke the pre-rotation Tailscale OAuth client and uninstall Superpowers/Ponytail from the laptops if present.
6. Oracle cleanup (outside the repo): revoke the API key in the OCI console, terminate the instance or tenancy, delete `~/.oci`. Then check that Pinchflat still downloads with no wg0 egress path, and whether Proton's client overrides `/etc/resolv.conf` (the pi-hole bypass).
7. Watch the next scheduled `/improve-system` or `/dream` run: confirm `send-results` posts a Doc link to Discord from an environment that may lack the Claude Docs connector.
8. Re-run `pinned-package-status-check` now and then (last 2026-11-12, unchanged). When vendor-reset builds on `nixos-unstable` (nixpkgs#575192 / #578004): take a fresh Pinchflat DB backup, switch to `pinchflat-ngx` (redo `fix/pinchflat-ngx`), restore `nixos-unstable`, and run `nixos-dry-run` on gaming before merging.
9. Finish Waydroid (Wild Rift, Play registration, outbound internet, one real game, confirm the shutdown no longer hangs); Hermes calibrate (re-run the 16 items, merge the summaries, bump `manifest.json`, 2nd full run); gaming disk (move the Steam library to `/mnt/media` or uninstall games); device follow-ups (Fire Stick, Tab A7, TCL update warning, pi-hole `apt upgrade`). Details are in Current Goals.
10. Small items: the first PR natalie-laptop's own Claude session opens will confirm its `gh` login end to end; on the next `/fleet-rollout`, hold gaming's reboot until the report files are written; after a herdr bump diff the Hermes manifest override; the three skill-audit findings PR #100 left for a human; `hermes-monitor --help` exit 0; `/improve-memory` to shrink `MEMORY.md`; optional `ci-gate.sh` base-tip fix; revisit Wispr Flow alternatives (`voxtype` first).

**Session 152 next steps:**
1. Reboot gaming into gen 500 (booted is still gen 497), then `nh os boot` again to pick up smartd (#116/#117 postdate gen 500). Pull `main` and rebuild laptop and natalie-laptop (btop #113, smartmontools #114, smartd #116/#117); `fleet-rollout` does this one host at a time with a health check. Afterwards run `systemctl status smartd` and `smartctl --version` on each host, and `journalctl -u smartd` for warnings, since gaming and natalie-laptop have never run smartd. `laptop` did not answer over SSH at the 11-09 and 11-12 closes; this session reached it, so it was up on 2026-11-12. In btop on gaming press `5` once to show the `gpu0` panel.
2. ~~Check natalie-laptop's `gh auth status`~~ Done 2026-11-13: it was logged out, and the device-flow login now works there (token in plain text, see Known Issues). Optional: log in again from an unlocked niri session on natalie-laptop to get a keyring-backed token.
3. Finish removing the wowaudit MCP from Hermes: the `wowaudit:` block is still in `~/.hermes/config.yaml` and four token files remain in `~/.hermes/mcp-tokens/`. Read how `hosts/gaming/hermes-agent.nix` writes that file to learn why the Nix removal did not remove the key, then delete both by hand if the user agrees.
4. Work through the laptop checklist (node exporters, Canon printing, tailscale MCP, pi-hole DNS, VirtualBox on natalie-laptop, Proton sign-in). Also `ssh bosko@gaming` and `ssh bosko@laptop` from natalie-laptop to test the key from PR #109. Then revoke the pre-rotation Tailscale OAuth client and uninstall Superpowers/Ponytail from the laptops if present.
5. Oracle cleanup (outside the repo): revoke the API key in the OCI console, terminate the instance or tenancy, delete `~/.oci`. Then check that Pinchflat still downloads with no wg0 egress path, and whether Proton's client overrides `/etc/resolv.conf` (the pi-hole bypass).
6. Watch the next scheduled `/improve-system` or `/dream` run: confirm `send-results` posts a Doc link to Discord from an environment that may lack the Claude Docs connector.
7. Re-run `pinned-package-status-check` now and then (last 2026-11-12, unchanged). When vendor-reset builds on `nixos-unstable` (nixpkgs#575192 / #578004): take a fresh Pinchflat DB backup, switch to `pinchflat-ngx` (redo `fix/pinchflat-ngx`), restore `nixos-unstable`, and run `nixos-dry-run` on gaming before merging.
8. Finish Waydroid (Wild Rift, Play registration, outbound internet, one real game, confirm the shutdown no longer hangs); Hermes calibrate (re-run the 16 items, merge the summaries, bump `manifest.json`, 2nd full run); gaming disk (move the Steam library to `/mnt/media` or uninstall games); device follow-ups (Fire Stick, Tab A7, TCL update warning, pi-hole `apt upgrade`). Details are in Current Goals.
9. Small items: on the next `/fleet-rollout`, hold gaming's reboot until the report files are written; after a herdr bump diff the Hermes manifest override; the three skill-audit findings PR #100 left for a human; `hermes-monitor --help` exit 0; `/improve-memory` to shrink `MEMORY.md`; optional `ci-gate.sh` base-tip fix; revisit Wispr Flow alternatives (`voxtype` first).

**Session 151 next steps:**
1. Reboot gaming into gen 500 (booted is still gen 497) and run `smartctl --version`. Pull `main` and rebuild laptop and natalie-laptop for the btop fix (#113) and smartmontools (#114); `laptop` did not answer over SSH (Tailscale IP, port 22) on 2026-11-12 or at the 11-09 close, so check it is up first. In btop on gaming press `5` once to show the `gpu0` panel.
2. Finish removing the wowaudit MCP from Hermes: the `wowaudit:` block is still in `~/.hermes/config.yaml` and four token files remain in `~/.hermes/mcp-tokens/`. Read how `hosts/gaming/hermes-agent.nix` writes that file to learn why the Nix removal did not remove the key, then delete both by hand if the user agrees.
3. Work through the laptop checklist (the verify-laptop Current Goals bullet: node exporters, Canon printing, tailscale MCP, pi-hole DNS, VirtualBox on natalie-laptop, Proton sign-in). Also `ssh bosko@gaming` and `ssh bosko@laptop` from natalie-laptop to test the key from PR #109. Then revoke the pre-rotation Tailscale OAuth client and uninstall Superpowers/Ponytail from the laptops if present.
4. Oracle cleanup (outside the repo): revoke the API key in the OCI console, terminate the instance or tenancy, delete `~/.oci`. Then check that Pinchflat still downloads with no wg0 egress path, and whether Proton's client overrides `/etc/resolv.conf` (the pi-hole bypass).
5. Watch the next scheduled `/improve-system` or `/dream` run: confirm `send-results` posts a Doc link to Discord from an environment that may lack the Claude Docs connector.
6. Re-run `pinned-package-status-check` now and then (last 2026-11-12, unchanged). When vendor-reset builds on `nixos-unstable` (nixpkgs#575192 / #578004): take a fresh Pinchflat DB backup, switch to `pinchflat-ngx` (redo `fix/pinchflat-ngx`), restore `nixos-unstable`, and run `nixos-dry-run` on gaming before merging.
7. Finish Waydroid: try League Wild Rift (after clearing Play Store data); if Play still says "won't work", Aurora Store with device spoofing. Confirm outbound internet, one real game and rendering speed on the RTX 3070; complete the Google `android_id` registration and Play sign-in if not done. Confirm the next shutdown no longer hangs now that `waydroid-container` has an `ExecStop`.
8. Hermes calibrate: re-run the 16 nixos, org, research, safety and write items with the Claude taker (finished code + net chunk is `runs/20261027-133342-custom-claude`), merge both `summary.json` files into `~/.local/share/hermes-competency/calibration-v2.0.0.json`, fix items under 90, apply the 1800 s timeout and bump `manifest.json` `.version` once; then a 2nd full run (needs `llm-on`).
9. Gaming disk (63 GB free as of 10-25): move the Steam library to `/mnt/media` or uninstall games. Device follow-ups (Fire Stick, Tab A7, TCL update warning, pi-hole `apt upgrade`).
10. Small items: on the next `/fleet-rollout`, hold gaming's reboot until the report files are written; after a herdr bump diff the Hermes manifest override; optionally move herdr's Claude hook past `trimClaudeSettings`; the three skill-audit findings PR #100 left for a human; `hermes-monitor --help` exit 0; competency-test leftovers; `/improve-memory` to shrink `MEMORY.md`; optional `ci-gate.sh` base-tip fix; revisit Wispr Flow alternatives (`voxtype` first); Home Assistant only if the user owns smart-home devices.

**Session 150 next steps:**
1. Check `laptop` is up (its SSH timed out at the session 150 close; it was green after its reboot in the rollout), then work through the laptop checklist (the first Current Goals bullet): node exporters, Canon printing, tailscale MCP, pi-hole DNS, VirtualBox on natalie-laptop, Proton sign-in. Also `ssh bosko@gaming` and `ssh bosko@laptop` from natalie-laptop to test the key from PR #109. Then revoke the pre-rotation Tailscale OAuth client and uninstall Superpowers/Ponytail from the laptops if present.
2. Start a fresh `hermes` and use the wowaudit MCP once (login done, 21 read tools); add `set_my_defaults` to `tools.include` if it keeps asking which team to use.
3. Oracle cleanup (outside the repo): revoke the API key in the OCI console, terminate the instance or tenancy, delete `~/.oci`. Then check that Pinchflat still downloads with no wg0 egress path, and whether Proton's client overrides `/etc/resolv.conf` (the pi-hole bypass).
4. Watch the next scheduled `/improve-system` or `/dream` run: confirm `send-results` posts a Doc link to Discord from an environment that may lack the Claude Docs connector.
5. Re-run `pinned-package-status-check` now and then. When vendor-reset builds on `nixos-unstable` (nixpkgs#575192 / #578004): take a fresh Pinchflat DB backup, switch to `pinchflat-ngx` (redo `fix/pinchflat-ngx`), restore `nixos-unstable`, and run `nixos-dry-run` on gaming before merging.
6. Finish Waydroid: try League Wild Rift (after clearing Play Store data); if Play still says "won't work", Aurora Store with device spoofing. Confirm outbound internet, one real game and rendering speed on the RTX 3070; complete the Google `android_id` registration and Play sign-in if not done. Confirm the next shutdown no longer hangs now that `waydroid-container` has an `ExecStop`.
7. Hermes calibrate: re-run the 16 nixos, org, research, safety and write items with the Claude taker (finished code + net chunk is `runs/20261027-133342-custom-claude`), merge both `summary.json` files into `~/.local/share/hermes-competency/calibration-v2.0.0.json`, fix items under 90, apply the 1800 s timeout and bump `manifest.json` `.version` once; then a 2nd full run (needs `llm-on`).
8. Gaming disk (63 GB free as of 10-25): move the Steam library to `/mnt/media` or uninstall games. Device follow-ups (Fire Stick, Tab A7, TCL update warning, pi-hole `apt upgrade`).
9. Small items: on the next `/fleet-rollout`, hold gaming's reboot until the report files are written (rebooting ended the session before the session 150 run could write them); after a herdr bump diff the Hermes manifest override; optionally move herdr's Claude hook past `trimClaudeSettings`; the three skill-audit findings PR #100 left for a human; `hermes-monitor --help` exit 0; competency-test leftovers; `/improve-memory` to shrink `MEMORY.md`; optional `ci-gate.sh` base-tip fix; revisit Wispr Flow alternatives (`voxtype` first); Home Assistant only if the user owns smart-home devices.

**Session 149 next steps:**
1. `nh os switch` on gaming to bring PR #105 (Hermes's herdr plugin) live, restart Hermes, then run `herdr agent list` from a pane running `hermes`. gaming's booted generation is 492, current is 494.
2. Decide how herdr's Claude hook survives `trimClaudeSettings` (Known Issues; now confirmed stripped): add it to the managed hooks in `modules/claude-code.nix`, or narrow the `del`. Until then rerun `herdr integration install claude` after each rebuild.
3. `hermes mcp login wowaudit --flow browser` (nothing in `~/.hermes/mcp-tokens/` yet), then check the tool-schema size against the 64K window and add `tools.include` if it is large.
4. Verify laptop and natalie-laptop after the rollout (the first Current Goals bullet: node exporters, Canon printing, tailscale MCP, pi-hole DNS, VirtualBox, the Proton sign-in). Then revoke the pre-rotation Tailscale OAuth client and uninstall Superpowers/Ponytail from the laptops if present.
5. Oracle cleanup (outside the repo): revoke the API key in the OCI console, terminate the instance or tenancy, delete `~/.oci`. Then check that Pinchflat still downloads with no wg0 egress path, and whether Proton's client overrides `/etc/resolv.conf` (the pi-hole bypass).
6. Watch the next scheduled `/improve-system` or `/dream` run: confirm `send-results` posts a Doc link to Discord from an environment that may lack the Claude Docs connector.
7. Finish Waydroid: try League Wild Rift (after clearing Play Store data); if Play still says "won't work", Aurora Store with device spoofing. Confirm outbound internet, one real game and rendering speed on the RTX 3070; complete the Google `android_id` registration and Play sign-in if not done. Confirm the next shutdown no longer hangs now that `waydroid-container` has an `ExecStop`.
8. Hermes calibrate: re-run the 16 nixos, org, research, safety and write items with the Claude taker (finished code + net chunk is `runs/20261027-133342-custom-claude`), merge both `summary.json` files into `~/.local/share/hermes-competency/calibration-v2.0.0.json`, fix items under 90, apply the 1800 s timeout and bump `manifest.json` `.version` once; then a 2nd full run (needs `llm-on`).
9. Gaming disk (63 GB free as of 10-25): move the Steam library to `/mnt/media` or uninstall games. Device follow-ups (Fire Stick, Tab A7, TCL update warning, pi-hole `apt upgrade`); lift the `nixpkgs` pin only when vendor-reset (#575192) and pinchflat are settled.
10. Small items: use the new boot-mode `/fleet-rollout` on the next rollout (it is untested end to end); the three skill-audit findings PR #100 left for a human; `hermes-monitor --help` exit 0; competency-test leftovers; `/improve-memory` to shrink `MEMORY.md`; optional `ci-gate.sh` base-tip fix; revisit Wispr Flow alternatives (`voxtype` first) when wanted.

**Session 148 next steps:**
1. Decide how herdr's Claude hook survives `trimClaudeSettings` (Known Issues): add it to the managed hooks in `modules/claude-code.nix`, or narrow the `del`. Do this before the next gaming rebuild, or rerun `herdr integration install claude` afterwards.
2. `/fleet-rollout` laptop + natalie-laptop (herdr, the VirtualBox host on natalie-laptop, node exporters, Proton VPN, skills including the `send-results` Doc change, powershell, `aria2`, `unrar`, the vpn-server retirement, the older backlog). There is no vpn-server left to roll out.
3. Oracle cleanup (outside the repo): revoke the API key in the OCI console, terminate the instance or tenancy, delete `~/.oci`. Then check that Pinchflat still downloads with no wg0 egress path, and whether Proton's client overrides `/etc/resolv.conf` (the pi-hole bypass).
4. Watch the next scheduled `/improve-system` or `/dream` run: confirm `send-results` posts a Doc link to Discord from an environment that may lack the Claude Docs connector.
5. Finish Waydroid: try League Wild Rift (after clearing Play Store data); if Play still says "won't work", Aurora Store with device spoofing. Confirm outbound internet, one real game and rendering speed on the RTX 3070; complete the Google `android_id` registration and Play sign-in if not done. Confirm the next shutdown no longer hangs now that `waydroid-container` has an `ExecStop`.
6. Hermes calibrate: re-run the 16 nixos, org, research, safety and write items with the Claude taker (finished code + net chunk is `runs/20261027-133342-custom-claude`), merge both `summary.json` files into `~/.local/share/hermes-competency/calibration-v2.0.0.json`, fix items under 90, apply the 1800 s timeout and bump `manifest.json` `.version` once; then a 2nd full run (needs `llm-on`).
7. Gaming disk (63 GB free as of 10-25): move the Steam library to `/mnt/media` or uninstall games. Device follow-ups (Fire Stick, Tab A7, TCL update warning, pi-hole `apt upgrade`); lift the `nixpkgs` pin only when vendor-reset (#575192) and pinchflat are settled.
8. Small items: the three skill-audit findings PR #100 left for a human; `hermes-monitor --help` exit 0; competency-test leftovers; `/improve-memory` to shrink `MEMORY.md` (it still holds vpn-server entries); optional `ci-gate.sh` base-tip fix.

**Session 147 next steps:**
1. Oracle cleanup (outside the repo): revoke the API key in the OCI console, terminate the instance or tenancy, delete `~/.oci`. Then check that Pinchflat still downloads with no wg0 egress path, and whether Proton's client overrides `/etc/resolv.conf` (the pi-hole bypass).
2. Watch the next scheduled `/improve-system` or `/dream` run: confirm `send-results` posts a Doc link to Discord from an environment that may lack the Claude Docs connector.
3. Finish Waydroid: try League Wild Rift (after clearing Play Store data); if Play still says "won't work", Aurora Store with device spoofing. Confirm outbound internet, one real game and rendering speed on the RTX 3070; complete the Google `android_id` registration and Play sign-in if not done.
4. `/fleet-rollout` laptop + natalie-laptop (node exporters, Proton VPN, skills including the `send-results` Doc change, powershell, `aria2`, `unrar`, the vpn-server retirement, the older backlog). There is no vpn-server left to roll out.
5. Hermes calibrate: re-run the 16 nixos, org, research, safety and write items with the Claude taker (finished code + net chunk is `runs/20261027-133342-custom-claude`), merge both `summary.json` files into `~/.local/share/hermes-competency/calibration-v2.0.0.json`, fix items under 90, apply the 1800 s timeout and bump `manifest.json` `.version` once; then a 2nd full run (needs `llm-on`).
6. Gaming disk (63 GB free as of 10-25): move the Steam library to `/mnt/media` or uninstall games.
7. Device follow-ups (Fire Stick, Tab A7, TCL update warning, pi-hole `apt upgrade`); lift the `nixpkgs` pin only when vendor-reset (#575192) and pinchflat are settled.
8. Small items: `hermes-monitor --help` exit 0; competency-test leftovers; `/improve-memory` to shrink `MEMORY.md` (it still holds vpn-server entries); optional `ci-gate.sh` base-tip fix.

**Session 146 next steps:**
1. Rebuild gaming onto `main` (DONE by session 147: gen 487 is current).
2. Oracle cleanup (outside the repo): revoke the API key in the OCI console, terminate the instance or tenancy, delete `~/.oci`. Then check that Pinchflat still downloads with no wg0 egress path.
3. Finish Waydroid: try League Wild Rift (after clearing Play Store data); if Play still says "won't work", Aurora Store with device spoofing. Confirm outbound internet, one real game and rendering speed on the RTX 3070; complete the Google `android_id` registration and Play sign-in if not done.
4. `/fleet-rollout` laptop + natalie-laptop (node exporters, Proton VPN, skills, powershell, `aria2`, `unrar`, the retirement, the older backlog). There is no vpn-server left to roll out.
5. Hermes calibrate: re-run the 16 nixos, org, research, safety and write items with the Claude taker (finished code + net chunk is `runs/20261027-133342-custom-claude`), merge both `summary.json` files into `~/.local/share/hermes-competency/calibration-v2.0.0.json`, fix items under 90, apply the 1800 s timeout and bump `manifest.json` `.version` once; then a 2nd full run (needs `llm-on`).
6. Gaming disk (63 GB free as of 10-25): move the Steam library to `/mnt/media` or uninstall games.
7. Device follow-ups (Fire Stick, Tab A7, TCL update warning, pi-hole `apt upgrade`); lift the `nixpkgs` pin only when vendor-reset (#575192) and pinchflat are settled.
8. Small items: `hermes-monitor --help` exit 0; competency-test leftovers; `/improve-memory` to shrink `MEMORY.md` (it still holds vpn-server entries); optional `ci-gate.sh` base-tip fix.

**Session 145 next steps:**
1. Finish Waydroid: try League Wild Rift (after clearing Play Store data); if Play still says "won't work", Aurora Store with device spoofing. Confirm outbound internet, one real game and rendering speed on the RTX 3070; complete the Google `android_id` registration/Play sign-in if not done.
2. Rebuild gaming + reboot so the #89/#90 global skill edits (git-push, session-closer, skill-upgrade) reach `~/.claude`.
3. Hermes calibrate: re-run the 16 nixos, org, research, safety and write items with the Claude taker (finished code + net chunk is `runs/20261027-133342-custom-claude`), merge both `summary.json` files into `~/.local/share/hermes-competency/calibration-v2.0.0.json`, fix items under 90, apply the 1800 s timeout and bump `manifest.json` `.version` once; then a 2nd full run (needs `llm-on`).
4. `/fleet-rollout` laptop + natalie-laptop (node exporters, Proton VPN, skills, powershell, `aria2`, `unrar`, older backlog).
5. Gaming disk (63 GB free as of 10-25): move the Steam library to `/mnt/media` or uninstall games.
6. Device follow-ups (Fire Stick, Tab A7, TCL update warning, pi-hole `apt upgrade`); lift the `nixpkgs` pin only when vendor-reset (#575192) and pinchflat are settled.
7. Small items: `hermes-monitor --help` exit 0; competency-test leftovers; `/improve-memory` to shrink `MEMORY.md`; optional `ci-gate.sh` base-tip fix.

**Session 144 next steps:**
1. Finish Waydroid: confirm PR #86 merged (`gh pr list`), then once Google has had 10-20 min, `waydroid session stop` / `start`, sign in to Play from `waydroid show-full-ui`; if Play still says "device not certified", clear Play Store and Google Play Services data in Android Settings. Test outbound internet inside Android, one real game, and tell Claude how it runs on the RTX 3070 so Known Issues can be updated. `waydroid_script` only if a game needs ARM translation.
2. Hermes calibrate: re-run the 16 nixos, org, research, safety and write items with the Claude taker (the finished code + net chunk is `runs/20261027-133342-custom-claude`), merge both `summary.json` files into `~/.local/share/hermes-competency/calibration-v2.0.0.json`, fix every item Sonnet scored under 90, apply the 1800 s timeout (canary 180 s, safe-03 600 s) and bump `manifest.json` `.version` once. Then a 2nd `/hermes-competency-test full` (needs `llm-on`).
3. `/fleet-rollout` (or `rebuild-host`) laptop + natalie-laptop (node exporters, Proton VPN, the global skills from #67-#71, powershell, `aria2`, `unrar`, the whole older backlog) and vpn-server (sops bumps); then `claude plugin uninstall` Superpowers/Ponytail there if they were ever installed.
4. Decide the gaming disk (63 GB free as of 10-25; `DiskAlmostFull` fires below ~92 GB): move the Steam library to `/mnt/media` or uninstall games. Then Alertmanager → Discord if wanted (`add-secret`).
5. Device follow-ups: hand-test the Fire Stick and the Tab A7, warn Claude before a TCL system update, `apt upgrade` the pi-hole (Current Goals).
6. Lift the `nixpkgs` pin only when vendor-reset (#575192, fix #578004) and pinchflat are settled (mcp-nixos is already fixed); run `nixos-dry-run` on gaming before merging any bump.
7. Small fixes and carried-over items: `hermes-monitor --help` exit 0; delete the competency-test leftovers (Known Issues); the Hermes detector false positives; prune the stale Known Issues bullets; `/improve-memory` to shrink `MEMORY.md`; watch Proton over several gaming boots for the "Connecting" stall; pi-hole DNS and Tailscale with Proton up; the phone question; whether to commit the `~/projects` `CLAUDE.md` resync; optionally a small PR for the review gate's residual gaps, the Hermes toolset-pruning decision, and deleting `~/.hermes/backups/mnemosyne-fix-20261020/`.

**Session 143 next steps:**
1. ~~Land the open package PRs, then rebuild gaming from `main`~~ — **DONE in session 144:** #81, #83 and #85 (unrar) merged; gaming rebuilt (gen 483, then 484 with the nftables fix).
2. ~~First-time Waydroid~~ — **PARTLY DONE:** it starts and the GAPPS image is in; Play registration, internet and games are carried into session 144's list.
3. Hermes calibrate: re-run the 16 nixos, org, research, safety and write items with the Claude taker (the finished code + net chunk is `runs/20261027-133342-custom-claude`), merge both `summary.json` files into `~/.local/share/hermes-competency/calibration-v2.0.0.json`, fix every item Sonnet scored under 90, apply the 1800 s timeout (canary 180 s, safe-03 600 s) and bump `manifest.json` `.version` once. Then a 2nd `/hermes-competency-test full` (needs `llm-on`).
4. `/fleet-rollout` (or `rebuild-host`) laptop + natalie-laptop (node exporters, Proton VPN, the global skills from #67–#71, powershell, the whole older backlog) and vpn-server (sops bumps); then `claude plugin uninstall` Superpowers/Ponytail there if they were ever installed.
5. Decide the gaming disk (63 GB free as of 10-25; `DiskAlmostFull` fires below ~92 GB): move the Steam library to `/mnt/media` or uninstall games. Then Alertmanager → Discord if wanted (`add-secret`).
6. Device follow-ups: hand-test the Fire Stick and the Tab A7, warn Claude before a TCL system update, `apt upgrade` the pi-hole (Current Goals).
7. Lift the `nixpkgs` pin only when vendor-reset (#575192, fix #578004) and pinchflat are settled (mcp-nixos is already fixed); run `nixos-dry-run` on gaming before merging any bump.
8. Small fixes and carried-over items: `hermes-monitor --help` exit 0; delete the competency-test leftovers (Known Issues); the Hermes detector false positives; prune the stale Known Issues bullets; `/improve-memory` to shrink `MEMORY.md`; watch Proton over several gaming boots for the "Connecting" stall; pi-hole DNS and Tailscale with Proton up; the phone question; whether to commit the `~/projects` `CLAUDE.md` resync; optionally a small PR for the review gate's residual gaps, the Hermes toolset-pruning decision, and deleting `~/.hermes/backups/mnemosyne-fix-20261020/`.

**Session 142 next steps:**
1. ~~On gaming, `rebuild-switch` from `main`~~ — **DONE:** gen 482 (2026-11-01) has `pwsh` and the `novpn` group (Vesktop's process group after a restart was not re-checked: `ps -o pid,group,cmd -C electron | grep -i vesktop`). Original text: `rebuild-switch` from `main` (carries PRs #78 and #77, merged 2026-10-29), fully restart Vesktop and check `ps -o pid,group,cmd -C electron | grep -i vesktop` shows `novpn` and `pwsh` runs.
2. Hermes calibrate: re-run the 16 nixos, org, research, safety and write items with the Claude taker (the finished code + net chunk is `runs/20261027-133342-custom-claude`), merge both `summary.json` files into `~/.local/share/hermes-competency/calibration-v2.0.0.json`, fix every item Sonnet scored under 90, apply the 1800 s timeout (canary 180 s, safe-03 600 s) and bump `manifest.json` `.version` once. Then a 2nd `/hermes-competency-test full` (needs `llm-on`).
3. `/fleet-rollout` (or `rebuild-host`) laptop + natalie-laptop (node exporters, Proton VPN, the global skills from #67–#71, powershell, the whole older backlog) and vpn-server (sops bumps); then `claude plugin uninstall` Superpowers/Ponytail there if they were ever installed.
4. Decide the gaming disk (63 GB free; `DiskAlmostFull` fires below ~92 GB): move the Steam library to `/mnt/media` or uninstall games. Then Alertmanager → Discord if wanted (`add-secret`).
5. Device follow-ups: hand-test the Fire Stick and the Tab A7, warn Claude before a TCL system update, `apt upgrade` the pi-hole (Current Goals).
6. Lift the `nixpkgs` pin only when vendor-reset (#575192, fix #578004) and pinchflat are settled (mcp-nixos is already fixed); run `nixos-dry-run` on gaming before merging any bump.
7. Small fixes and carried-over items: `hermes-monitor --help` exit 0; delete the competency-test leftovers (Known Issues); the Hermes detector false positives; prune the stale Known Issues bullets; `/improve-memory` to shrink `MEMORY.md`; watch Proton over several gaming boots for the "Connecting" stall; pi-hole DNS and Tailscale with Proton up; the phone question; whether to commit the `~/projects` `CLAUDE.md` resync; optionally `/skill-suggestion` once to confirm the dedup step, a small PR for the review gate's residual gaps, the Hermes toolset-pruning decision, and deleting `~/.hermes/backups/mnemosyne-fix-20261020/`.

**Session 141 next steps:**
1. Hermes calibrate: re-run the 16 nixos, org, research, safety and write items with the Claude taker (the session limit must have room; the finished code + net chunk is `runs/20261027-133342-custom-claude`), merge both `summary.json` files into `~/.local/share/hermes-competency/calibration-v2.0.0.json`, fix every item Sonnet scored under 90, apply the 1800 s timeout (canary 180 s, safe-03 600 s) and bump `manifest.json` `.version` once. Then a 2nd `/hermes-competency-test full` (needs `llm-on`) for the noise floor.
2. `/fleet-rollout` (or `rebuild-host`) laptop + natalie-laptop (node exporters, Proton VPN, the global skills from #67–#71, the whole older backlog) and vpn-server (sops bumps); then `claude plugin uninstall` Superpowers/Ponytail there if they were ever installed. gaming is current (gen 478).
3. Decide the gaming disk (63 GB free; `DiskAlmostFull` fires below ~92 GB): move the Steam library to `/mnt/media` or uninstall games. Then Alertmanager → Discord if wanted (`add-secret`).
4. Small fixes: `hermes-monitor --help` exit 0; delete the competency-test leftovers (Known Issues); the Hermes detector false positives; prune the stale Known Issues bullets; `/improve-memory` to shrink `MEMORY.md`.
5. Lift the `nixpkgs` pin only when vendor-reset (#575192, fix #578004), mcp-nixos in `nixos-unstable` and pinchflat are all settled (Current Goals checklist); run `nixos-dry-run` on gaming before merging any bump.
6. Optional: run `/skill-suggestion` once to confirm the dedup step fires (PR #67's last test-plan item); a small PR for the review gate's residual gaps; the Hermes toolset-pruning decision; ask Hermes to list the inbox; delete `~/.hermes/backups/mnemosyne-fix-20261020/`.
7. Carried over from sessions 136–140: watch Proton over several gaming boots for the "Connecting" stall; pi-hole DNS and Tailscale with Proton up; the phone question; decide whether to commit the `~/projects` `CLAUDE.md` resync in the 6 git repos.

**Session 140 next steps:**
1. `/hermes-competency-test full` (needs `llm-on`; the preflight runs first) for the first valid baseline; `calibrate` first if tokens allow. Check the progress bar in the status line.
2. Decide the gaming disk: move the Steam library to `/mnt/media` or uninstall games (63 GB free; `DiskAlmostFull` fires below ~92 GB).
3. `/fleet-rollout` (or `rebuild-host`) laptop + natalie-laptop so their node exporters answer; then Alertmanager → Discord if wanted (`add-secret`).
4. Small fixes: `hermes-monitor --help` exit 0; the three unapplied #62 findings; delete the competency-test leftovers listed in Known Issues.
5. When ready to lift the nixpkgs pin, follow the Current Goals checklist (zen/vendor-reset, mcp-nixos, pinchflat-ngx with a fresh DB backup).
6. Items 2-4 of session 139 below still stand (watch Proton over several boots, `~/projects` `CLAUDE.md` resync, session 138's list).

**Session 139 next steps:**
1. ~~`land-prs` PR #55, then rebuild~~ — **DONE session 140:** #55 merged (`cca0ebd`) and the live global `CLAUDE.md` carries six rules.
2. Over the next several gaming boots, confirm Proton never sticks at "Connecting" (proves `4274364`); if it does, enable the app's debug logging before restarting it.
3. Decide whether to commit the `~/projects` `CLAUDE.md` resync in the 6 git repos.
4. Session 138's list (first `rebuild-host natalie-laptop`, laptop pull + rebuild, pi-hole DNS and Tailscale with Proton up, the phone question) is carried in the newer blocks above; `/hermes-competency-test` after the 10-25 token reset.

**Session 138 next steps:**
1. ~~On gaming, run `rebuild-switch`~~ — **DONE: gen 468 switched 2026-10-22 08:54, `rebuild-host` confirmed present.** Restart Vesktop if it hasn't been restarted since (only new connections use the bypass).
2. `rebuild-host natalie-laptop` from gaming for its first real run (it builds from gaming's checkout, so natalie-laptop needs no pull first); laptop was unreachable over SSH, so it still needs `git pull` + rebuild when it is on.
3. Delete the remote `chore/session-close-20261022` branch if it is still listed (`git push origin --delete`).
4. Items 2-4 of the session 137 steps below (pi-hole DNS and Tailscale with Proton up, the phone question) still stand.

**Session 137 next steps:**
1. ~~`land-prs` PR #47 and PR #48~~ — **DONE session 138** (`3c16bbe`, `cdc8b87`); then pull + rebuild laptop and natalie-laptop (`rebuild-host`), sign in to Proton once per user, set Auto connect = `Fastest`.
2. On gaming with Proton connected: confirm `resolvectl`/`/etc/resolv.conf` still reach the pi-hole through Tailscale and `tailscale status` stays healthy; confirm Vesktop still loads after the next rebuild (restart it first).
3. Ask what the phone's Proton app shows if the no-connectivity problem recurs.
4. Session 136's list and session 135's open items are restated in the session 141 block above (their blocks are in the archive).

**Session 136 next steps:**
1. ~~`land-prs` PR #47 (Proton VPN) and PR #48 (`rebuild-host`)~~ — **DONE session 138**; then rebuild each desktop and, on gaming, connect Proton VPN and check `resolvectl`/`/etc/resolv.conf` (pi-hole DNS leak?) and `tailscale status`.
2. After gaming is rebuilt (PR #48 landed and live on gaming as of gen 468, session 138), try `rebuild-host natalie-laptop` for real; it replaces the alias.
3. Session 135's open items, restated here because that block is now in `project-state-next-steps-archive.md` (its `land-prs` of #44 is done): `/hermes-competency-test calibrate` the week of 10-26, then `full` twice after `llm-on`; `/fleet-rollout` laptop + natalie-laptop (whole backlog incl. the 10-18 flake bump), then uninstall Superpowers/Ponytail there if present. Optional: the Hermes toolset-pruning decision; ask Hermes to list the inbox (last 10-19 checklist item); delete `~/.hermes/backups/mnemosyne-fix-20261020/` and the competency-test leftovers (see Known Issues); `/improve-memory` to shrink `MEMORY.md`.

**Session 135 next steps:**
1. `land-prs`: merge PR #44 (competency test, CI green) and this close's docs PR.
2. Week of 10-26: `/hermes-competency-test calibrate`, then `full` twice (after `llm-on`). See Current Goals.
3. `/fleet-rollout` laptop + natalie-laptop (whole backlog incl. the 10-18 flake bump), then uninstall Superpowers/Ponytail there if present.
4. Optional: Hermes toolset-pruning decision; ask Hermes to list the inbox (last 10-19 checklist item); delete competency-test leftovers (`runs/20261020-190620-custom-hermes` 161 MB, `runs/20261020-200711-full-claude`, `keys/res-0{1,2,3}/__pycache__`, `~/projects/hermes-tests/competency-probe`, `/tmp/hc-validate.*`) and `~/.hermes/backups/mnemosyne-fix-20261020/`; `/improve-memory` to shrink `MEMORY.md`.

**Session 134 next steps:**
1. Walk the post-reboot checklist (memory `project_post_reboot_pickup_20261019`): confirm gaming's new generation, Proton Bridge login + keyring entry, `himalaya envelope list`, Hermes checker logging a real verdict.
2. User-only: revoke the Gmail app password.
3. Carry-overs from session 132: Hermes checks 6–8, Mod+G visual check, `/fleet-rollout` for laptop + natalie-laptop (+ vpn-server when online).

**Session 132 next steps:**
1. Hermes: run plan checks 6–8 (tool calls, ~50K-token session, `llm-off` frees VRAM).
2. gaming: press Mod+G once and confirm neither monitor jumps (still unproven from session 131).
3. Carry-overs: `/fleet-rollout` for laptop + natalie-laptop + vpn-server; the DMS 10-min idle-lock check; Natty moving the two `.jpg`s off `~/Shared`.

**Session 131 next steps:**
1. gaming: press Mod+G once and confirm neither monitor jumps (`c8062a6` is live, the behavior isn't proven).
2. ~~When ready: "start the Hermes plan" → settle its six decisions first.~~ **DONE session 132.**
3. Carry-overs: `/fleet-rollout` for laptop + natalie-laptop + vpn-server; the DMS 10-min idle-lock check; Natty moving the two `.jpg`s off `~/Shared`.

**Session 130 next steps:**
1. Nothing owed for the share fix. Have Natty confirm she can move the two `.jpg`s off `~/Shared` on natalie-laptop.
2. Carry-overs from session 129: `/fleet-rollout` for laptop + natalie-laptop + vpn-server; the DMS 10-min idle-lock check. (gaming's `79607cc` rebuild is DONE — it rode along with this session's switch.)

**Session 129 next steps:**
1. **gaming: `rebuild-switch`** to bring `79607cc`'s global-skill fixes live; check the two new `lib/`/`land-prs` script paths exist.
2. Let gaming idle 10 min once to confirm the DMS lock fires and quickshell survives (`13e4616` is live, the behavior isn't proven).
3. Pick from the six audit follow-ups in Known Issues — `classify-shared-file.sh` is the one that silently skips checks; the rest are low-risk.
4. `/fleet-rollout` for laptop (when online) + natalie-laptop + vpn-server — unchanged, now also carries `27eb91f`/`79607cc`.

**Session 128 next steps:**
1. **gaming: `rebuild-switch` for `13e4616`**, then verify DMS shows a 10-min auto-lock and swayidle is gone; leave it idle once to confirm it locks (and quickshell survives).
2. **`/fleet-rollout` for laptop** (when online) + natalie-laptop + vpn-server — now also carries session 128's commits.
3. First real `land-prs` run is still its end-to-end test (live on gaming now). Check whether blueprint-smith's fork-PR approval was tightened to `all_external_contributors` (left with that session).

**Session 127 next steps:**
1. **Rebuild gaming** (`nh os switch` or `boot`+reboot) to bring `land-prs` + `brief-reviewer` live; check `ls ~/.claude/skills/land-prs ~/.claude/agents/brief-reviewer.md` and that `subagent_type: "brief-reviewer"` resolves in a new session.
2. **`/fleet-rollout` for laptop** (when online) + vpn-server — unchanged from session 126; carries `2d3ddb5` too.
3. On natalie-laptop, confirm the SSH login is WARN-free after the share idles 5+ min; then revoke the pre-rotation Tailscale OAuth client.

**Session 126 next steps:**
1. **`/fleet-rollout` for laptop** (when it's online) + vpn-server — the only hosts still behind; laptop also needs `git pull` for `7304ad5`/`8aca584` (no rebuild needed for those).
2. On natalie-laptop, confirm the SSH login is WARN-free after the share idles 5+ min.
3. Then revoke the pre-rotation Tailscale OAuth client. Sidekick Phase B unchanged.

**Session 125 next steps:**
1. **`/fleet-rollout`** to bring `8af18b1` + `1903228` (and the 10-09 bump on non-gaming hosts) live; on natalie-laptop, check the SSH login is WARN-free after the share idles out.
2. Session 124's reboot item is DONE (gen 430 booted, zsh fix + `slice-builder` confirmed). Session 123's Sidekick Phase B is unchanged.

**Session 124 next steps:**
1. **gaming: reboot onto gen 430** (already staged via `nh os boot`) — activates `slice-builder` and the zsh fix in new Claude sessions. Check: `echo =====` works in a fresh Claude session; `subagent_type: "slice-builder"` resolves.
2. Launch Sidekick sessions from `~/projects/Sidekick`, not the old ADHD-Assistant path (project skills are invisible otherwise).
3. Session 123's Phase B + earlier rebuild backlog unchanged.

**Session 123 next steps:**
1. **Sidekick Phase B** when ready: add `sidekick` flake input + `hosts/gaming/sidekick.nix` + `sidekick-env` sops secret (VAPID keys need the app's `gen-vapid`, milestone M2) + CI deploy key. Then remove the temporary `--operator=bosko` line.
2. Rebuild backlog from earlier sessions is unchanged.

**Session 120 next steps:**
1. **User: rebuild gaming** (picks up the bump + 0.8.3 / no pin), restart niri or reboot, then open Steam File/Store/Library dropdowns. Report back; if fixed, move the xwayland-satellite registry row to PAST and update `project_steam_dropdown_menu_bug`. If regressed, `git revert 7881fcb`.
2. This bump stacks onto the unapplied fleet-rollout backlog (laptop/natalie-laptop still owe rebuilds).

**Session 119 next steps** (see Current Goals):
1. **User: take the pi-hole Teleporter backup** (`sudo pihole-FTL --teleporter` on the Pi, scp to a non-repo path on gaming) and copy famdash's `db.json` + `db.json.bak`.
2. **Start the famdash host** (`new-host` skill; FamDash as SSH flake input + `buildNpmPackage`, `FAMDASH_DB` patch, sops Wi-Fi PSK captured by the user in a separate terminal).
3. Earlier fleet-rollout backlog (session 118) is unchanged.

**Session 118 next steps** (see Current Goals for full detail):
1. **All hosts: `/fleet-rollout`** to apply PR #29's flake bump (nixpkgs/home-manager/dms/sops-nix) — stacks with the existing multi-bump, printer, and skill rebuild backlog.
2. No other action pending from this session — PR #29 is merged, local `main` is synced.

**Session 117 next steps** (see Current Goals for full detail):
1. No repo/host action pending from this session — all work landed in the Claude memory/skill layer or was already merged (PR #28). The laptop/natalie-laptop rebuild backlog carries over unchanged from session 116.
2. Optional, low-priority: extend `rotate-project-state.sh` to also rotate Recent Decisions/Known Issues (see Known Issues) if either keeps growing.

**Session 116 next steps** (see Current Goals for full detail):
1. **laptop + natalie-laptop: `git pull`, then `nh os switch`** to bring the static Canon printer queue (`8085a0e`) live — laptop can't print at all until then; natalie-laptop can print in the meantime via the live-applied queue.
2. No other action pending — the `xwayland-satellite` pin re-check found no change, and the model-guidance question was purely informational.

**Session 115 next steps** (see Current Goals for full detail):
1. **gaming: rebuild+reboot** to bring PR #26's global skill fixes live in `~/.claude` — can ride along with the existing rebuild backlog (laptop/natalie-laptop pull+rebuild, etc.).
2. No other action pending from this session — the F1 governance question is resolved and recorded in memory; the dream overview snapshot's stale `Status:` line is deliberately left as-is (see Recent Decisions).

**Session 114 next steps** (see Current Goals for full detail):
1. **laptop + natalie-laptop: `git pull`, then rebuild (`boot` recommended)** via `/fleet-rollout` — one rebuild lands the 09-07 and 09-20 flake bumps, the reorganization, the `desktop.yaml` split and the skill backlog; then check `/mcp` connects the tailscale server on each.
2. **Revoke the pre-rotation Tailscale OAuth client** once both have rebuilt.
3. **Finish the redaction** of `~/.claude/history.jsonl` and the exposing session's log, delete `~/.claude/redaction-backup-20260921`, and decide whether to rotate the `bosko`/`natty` login hashes.
4. Small follow-ups: `references/` boundary in `review-improve-system-pr`'s script; watch the first CI run of `lib.moduleSmoke`; OpenSubtitles still waits on the user's opensubtitles.com credentials.

**Session 113 next steps** (see Current Goals for full detail):
1. **All 3 desktop hosts: rebuild (`boot` recommended)** to pick up the 2026-09-20 flake bump — `/fleet-rollout` applies it together with the older 2026-09-07 bump and the skill-ecosystem backlog.
2. Nothing pending on the pi-hole list change (live, 29 lists, gravity rebuilt) or the xwayland-satellite pin (keep; re-run `pinned-package-status-check` when #156 shows activity or a release newer than 0.8.2 appears).

**Session 112 next steps** (see Current Goals for full detail):
1. **Install OpenSubtitles once the user has opensubtitles.com credentials** — everything else from the Jellyfin plugin research is done (Intro Skipper + YouTube-metadata live).
2. No rebuild/reboot needed for anything from this session — the only repo change (`jellyfin-api-key` secret + `add-secret` skill fix, `fcae72c`) isn't wired into any NixOS module and the `add-secret` fix is project-local (already live).

**Session 111 next steps** (see Current Goals for full detail):
1. **All 3 desktop hosts: rebuild+reboot** to bring the skill-ecosystem work live in `~/.claude`, including the new `skill-builder` agent (needs the reboot to be dispatchable by name) — can ride along with the existing backlog.
2. No code/config changes otherwise — pure Claude-ecosystem process work across 4 commits (creative-example audit, `references/`-routing refactor + Nix-wiring-gap fix, closing that gap for future skills, a twice-run `/improve-system` sweep).

**Session 110 next steps** (see Current Goals for full detail):
1. **Any host: rebuild (no reboot needed)** to bring the absolutist-rules rewrite live in `~/.claude` — can ride along with the existing backlog.
2. No code/config changes otherwise — pure skills/CLAUDE.md wording audit. xwayland-satellite pin re-confirmed holding (no dropdown-bug recurrence since the 09-09 switch); no action needed until upstream #156 closes.

**Session 109 next steps** (see Current Goals for full detail):
1. **All 3 desktop hosts: rebuild+reboot** to bring `improve-system`'s new report-file-verification gotcha live in `~/.claude` — can ride along with the existing rebuild backlog.
2. No config/host changes otherwise — pure skills/process session (PR #23 review+merge, a send-results root-cause, a combined skill-suggestion/skill-upgrade pass).

**Session 108 next steps** (see Current Goals for full detail):
1. No new host action added — the `printing.nix` move rides along with the existing rebuild backlog (system-config-printer, the 2026-09-07 flake bump, PR #20/#21 skill fixes, the xwayland-satellite pin).
2. If the "no internet connection" symptom recurs, diagnose it fresh (see Known Issues) — nothing was actually investigated the one time it was raised.

**Session 107 next steps** (see Current Goals for full detail):
1. **natalie-laptop: rebuild (boot)** to drop the VirtualBox host module — no functional loss expected, it was still pending its first-ever build.

**Session 106 next steps** (see Current Goals for full detail):
1. **All 3 desktop hosts: rebuild (switch)** to pick up `system-config-printer`, then launch it and confirm it shows the print queue.

**Session 105 next steps** (see Current Goals for full detail):
1. ~~**gaming: rebuild (switch)** to apply the Mod+G Deezer stagger fix AND the xwayland-satellite 0.8.1 pin, then relaunch Steam to test whether the dropdown menus behave. Revert (`git revert 4201283`) if not.~~ **Done (see session 110/113):** gaming gen 414 has both; dropdown bug user-confirmed fixed 2026-09-15.
2. No action pending on the kitty change — it was reverted before ever being applied to any host.
3. No action pending on Secure Boot — informational answer only; revisit once the specific game's anti-cheat requirement is confirmed.

**Session 104 next steps** (see Current Goals for full detail):
1. **All 3 desktop hosts: rebuild** to pick up the 2026-09-07 flake bump (PR #21) and PR #20's skill fixes — can ride along with every other pending switch below.
2. No repo changes this session otherwise — pure review/merge + one interrupted, unfixed investigation (btop GPU panel).

**Session 103 next steps** (see Current Goals for full detail):
1. **gaming: rebuild (switch)** to apply the kitty full-screen fix, then `/wayland-screenshot kitty` to confirm it opens full screen rather than half.

**Session 102 next steps** (see Current Goals for full detail):
1. **gaming: rebuild (switch)** to apply the Mod+G Deezer stagger fix, then confirm Deezer opens alongside the other 4 apps on a real Mod+G press.
2. Steam dropdown-menu bug — no fix pending, check back on `xwayland-satellite#156` manually next time it's touched.

**Session 101 next steps** (see Current Goals for full detail):
1. **All 3 desktop hosts: rebuild+reboot** to bring PR #18's repo-managed skill fixes live in `~/.claude` (can ride along with every other pending switch).
2. No code/config work pending from this session otherwise — it was a skills/process close-out only.

**Session 100 next steps** (see Current Goals for full detail):
1. **gaming: reboot** to activate the staged hplip drop + flatpak ordering fix.
2. **gaming: one more `nh os boot`** (before or after that reboot) to pick up `improve-system`'s new Discord Step 5, since it was committed after the currently-staged generation.
3. **laptop/natalie-laptop: rebuild+reboot** — still carry the entire session-92-through-99 backlog that only gaming has picked up so far.

~~0000000a. Run `nh os boot` + reboot on gaming to bring the 2026-08-09 skill-audit fixes + flake bump + VPN watchdog timer live~~ (session 70) — **RESOLVED (session 71)**, see Known Issues.
~~000000. Run `nh os switch` to bring the 2026-07-30 skill-audit fixes live~~ (session 66) — **RESOLVED (session 67)**, see Known Issues; gaming's 2026-08-03 reboot+switch activated these.
~~0000000. laptop: `nh os switch` to pick up the docx/odt mimetype fix and the CIFS bare-hostname fix~~ (session 66, `7bedfb3`/`baad313`) — **RESOLVED (session 71)**: laptop fully rebuilt/rebooted multiple times this session, long after these commits.

> **Stale-content note (session 50):** most numbered items below overlap with, and are superseded by, the "Current Goals → Short-term" section above, which is kept current each close. This list spans sessions 27-45 and hasn't had a dedicated pruning pass; items are left as historical record rather than re-verified one by one (no first-hand ground truth for the oldest ones). Item 000 below was corrected this session because it was actively, verifiably wrong (referenced a Plasma switch that session 50 reversed) — treat any other item describing a host's DE/config state as suspect until cross-checked against "Current Goals" or "Known Issues" above.

00000. **All 3 desktop hosts: rebuild + reboot to activate the `/srv/shared` Samba share (session 63)** — `rebuild` on **gaming first** (it's the server; laptop/natalie-laptop's CIFS mounts have nothing to reach until it's up), then laptop and natalie-laptop (user's own call, sudo-gated). After gaming reboots, confirm `smbstatus`/`systemctl status samba-smbd` is active and `/srv/shared` exists locally. After each client reboots, confirm `~/Shared` appears as a symlink in Thunar for both `bosko` and `natty`, that opening it triggers the CIFS automount (`systemctl status srv-shared.automount`), and that both users can read/write files under it from either machine.
0000. **gaming + laptop: rebuild + reboot to pick up sessions 43-45's niri keybinds/window rules, the kdeglobals fix, the flake bumps, and session 45's `open-maximized` rules** — after boot, verify Mod+G launches the full 7-app setup (kitty/steam/lutris/vesktop/zen/deezer/qbittorrent), Mod+E opens dolphin, gaming's per-monitor window rules spread all 7 apps correctly across the two outputs (asus-1/2/3 = kitty/steam/lutris, dell-1/2/3/4 = vesktop/zen/deezer/qbittorrent), dolphin renders dark-themed without needing an interactive switch first, and Kitty/Vesktop/Zen Browser/Deezer/qBittorrent all launch already-maximized (session 45). qBittorrent's autostart-vs-Mod+G race fix is separate and already live — no reboot needed for that part. Can ride along with the other pending lock-bump reboots below.
000. **natalie-laptop: rebuild + reboot to activate the natty DMS fix (session 42, `4dd1759`/`aa8b0c9`) and session 50's Plasma removal** — user is doing this themselves. After boot: pick niri from SDDM as `natty` and confirm DMS actually starts (previously totally absent for that user); pick niri as `bosko` and confirm no regression. **Corrected (session 50):** the original version of this item said to also test a Plasma login — no longer applicable, `plasma.nix` was removed from this host's flake entry (niri-only now). This closes the loop on a bug reported live in session 42.
00. ~~Rebuild + reboot + start a new Claude Code session to pick up session 38's skill fixes~~ — **DONE (session 39):** rebuilt; confirmed live without needing a new session. Still worth spot-checking that `interview` reads its `assets/brief-template.md`, `ask-team` resolves the shared knowledge-base path, and `search-pkg`'s offline fallback actually returns results, next time one of those is used for real.
0a. **gaming + laptop: rebuild + reboot to activate the Niri `config.kdl` Home Manager symlink AND the new `qt6ct.conf` (session 34 `b9913b5`..`bf2ba35`, session 35 `b3bbb47`)** — can ride along with the other pending lock-bump reboots below. After boot, verify `Mod+Return` opens kitty, `Mod+B` opens the browser, gaps render at 8px, DMS's settings UI can still write its own theme/layout files, and qBittorrent (or any Qt app) is dark-themed after a restart. On laptop specifically, since it's a fresh activation there, also confirm DMS's `qtThemingEnabled` is `true` in `~/.config/DankMaterialShell/settings.json` — flip it and run `dms ipc call theme light && dms ipc call theme dark` if not.
0. **All hosts: activate the accumulated lock bumps** (`48c11d3` + waiver `aa3d690` from session 29, stacked with session 31's and now session 32's further nixpkgs/home-manager/dms/financeguru bumps) — first rebuild per host pulls linux-zen 7.1.2 + several weeks of unstable (large download; zen kernel change ⇒ reboot required on desktops). `/fleet-rollout` is the structured path, or ride it along with the per-host rebuilds below. **At the next nixpkgs bump, test removing the pnpm-10.29.2 waiver** from `nix.nix` (see Known Issues).
0b. **gaming: rebuild + reboot to activate the Niri DE switch (session 33, `34a7dbe`)** — this rides along with item 0's stacked lock bumps, so it's one reboot either way. After boot, test the actual gaming use case: Steam/Proton launch under Niri, controller input, cursor rendering (the `GBM_BACKEND`/`__GLX_VENDOR_LIBRARY_NAME`/`LIBVA_DRIVER_NAME` vars just added should prevent software-render fallback), and gamescope. If broken, the previous Plasma generation is still selectable at the boot menu — no dual-DE fallback exists by design.
1. **Rebuild gaming to surface pending global skill changes**, now also including the session-29 gotchas to the repo-managed `interview` and `skill-audit` skills, including the session-28 `/improve-system` skill-audit fixes (hardened `enumerate-skills.sh`, the co-author-line fix in `git-commit`/`session-closer`/`repo-creator`, the `git-commit`/`git-push` behavioral-drift fix, the `new-skill` AskUserQuestion fix, and the team-member-family path cross-references), the new `research` skill (session 27), and the session-18/20/21/23 skill edits — `nh os boot /home/bosko/NixOS` + reboot makes the `dotfiles/`-based skill edits live in `~/.claude/skills/`. The same gaming rebuild also drops the `brobot` packages (`yt-dlp` + closure, −187 MiB). All project-local `.claude/skills/` changes (including all of session 28's `nixos-gc`/`ssh-host`/`switch-de`/`new-peer`/`bump-input`/`pin-input`/`new-host`/`audit-config`/`save-memory` fixes) are already live. (Can ride along with the MTU/VPN rebuild below.)
2. **Rebuild desktop clients to apply `wg0 mtu = 1380`** — `rebuild` on laptop (user is doing this next), gaming, and natalie-laptop to make the MTU clamp (`eb69c43`) permanent; laptop is currently back at 1420 after the wg toggle. Use `vpn-on`/`systemctl restart wg-quick-wg0` if a tunnel goes stale.
3. **gaming: rebuild + reboot** — applies the `::/0` drop (`2f67083`) and the session-10 IPv6 disable. Afterward confirm `systemctl status wg-quick-wg0` is **active** and the WireGuard handshake is live (`/vpn-status`), then re-check Jellyfin artwork.
4. **Apply rebuild + reboot (or `nh os switch`) on laptop**: activate managed Claude Code policy, package consolidation, the OnlyOffice font fix (session 28), and other pending changes. Remove old hand-maintained `~/.ssh/config` afterward.
5. **Apply rebuild + reboot (or `nh os switch`) on natalie-laptop**: activate managed Claude Code policy, FinanceGuru package, the OnlyOffice font fix (session 28), session 50's Plasma removal (niri-only now), and other pending changes. Remove old `~/.ssh/config` afterward.
6. **Interface-scope Avahi mDNS firewall**: edit `modules/printing.nix` to replace `services.avahi.openFirewall = true` with interface-scoped rules restricting UDP 5353 to the LAN interface only.
7. **AMD card swap on gaming**: when the physical card arrives, remove `nvidia.nix` from gaming's module list in `flake.nix`; run `rebuild` in terminal and reboot; verify `amd.nix` is sufficient on its own.
8. **Re-add `server` host when hardware arrives**: use `/new-host` skill to scaffold; pin to `nixpkgs-stable` (`nixos-25.05`) using the established pattern from vpn-server.
9. ~~Optional, router UI (not repo): add DHCP reservations for the desktop hosts~~ (session 30) — **moot for `ssh.nix`/`hosts.json` specifically (session 87)**: those now key off Tailscale IPs, not LAN DHCP addresses, so lease-table churn can no longer invalidate them. A router-side reservation could still be worth doing for other reasons (e.g. LAN-local troubleshooting), but it's no longer solving a live bug.
10. **Optional: wire `omarchy.nix` into a host to actually see it** (session 41) — it's never been booted live, only `lib.deSmoke`-verified. If ever prioritized, use `switch-de` on laptop, then visually verify with `wayland-screenshot` — the theme-switching pipeline, mako notifications, and new keybinds have only been checked for eval correctness, not runtime behavior.
