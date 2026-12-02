# Session Summary Log

_Older entries are in [session-summary-archive.md](session-summary-archive.md)._

---

## Session: 2026-12-01 (session 163) — Vesktop screen share fixed: setuid `novpn-run` replaces `sg novpn`

**Focus**: The user reported Vesktop's "Share your screen" doing nothing on gaming; find the cause, fix it, apply it and land it. A side question asked for a Lutris equivalent of `proton-ge-bin` (no change).

### What changed (and why)
- **`hosts/gaming/vesktop-direct.nix` (#178, `56fa20c`):** the portal and niri config were fine; a D-Bus monitor during a click showed `CreateSession` failing with `AccessDenied: Unable to open /proc/<pid>/root`. `sg novpn` had made `novpn` Vesktop's primary gid, and xdg-desktop-portal's `/proc/<pid>/root` check only accepts a target whose primary gids match the caller's. Replaced `sg` with `novpn-run`, a static setuid launcher (members of `novpn` only) that adds the supplementary group `vpnbypass` (gid 5280) and drops back to the caller; the mangle and ip6tables rules now match `--gid-owner 5280 --suppl-groups`.
- **Verified live, then landed:** the user ran `nh os switch` from the PR branch (gaming gen 530), restarted Vesktop and confirmed the fix; groups show gid 100 plus 5280, `novpn-run curl` exits via the home IP and plain `curl` via Proton. `land-prs` merged after CI and deleted the branch (tree identical to the branch).

### Decisions
- Supplementary group through a setuid helper, because adding a group needs privilege and the primary gid must stay `users`; `novpn` stays as the launch gate so no re-login is needed.
- `vpnbypass` gets no members, ever (a login group would bypass the VPN for the whole session), and the launcher falls back to plain Vesktop if `novpn-run` cannot run.

### Issues / surprises
- The old Vesktop instance stops bypassing the VPN the moment the rules change, so it had to be quit from the tray and relaunched; closing the window only minimizes it.
- `novpn-run` is a new setuid-root binary; an independent read-only review found no exploitable defects and its fixes were applied.

### Next session
- Carried over unchanged from session 162: restart Steam and confirm GE-Proton under Settings > Compatibility; famdash coredump check; pi-hole gravity run; laptop and natalie-laptop verification; Hermes follow-ups (details in `project-state.md`).

**Commits**: `fbea1d0..56fa20c` (1 commit plus its merge)

Secret-scan: clean (tree + 2,190 commits, all 5 `secrets/*.yaml` encrypted).

---

## Session: 2026-12-01 (session 162) — GE-Proton added for Steam and live on gaming

**Focus**: The user asked to add `proton-ge-bin` to `modules/gaming.nix`, then to land it; a side question asked whether Lutris would see it too.

### What changed (and why)
- **`programs.steam.extraCompatPackages = [ pkgs.proton-ge-bin ];` (#176, `454dc61`):** the option rather than `systemPackages`, because Steam only lists compat tools handed to it through `STEAM_EXTRA_COMPAT_TOOLS_PATHS`, which the module sets and merges with the existing `extraEnv` override. The dry-run showed one new path (143 KiB), Steam's FHS envs rebuilt, no kernel or driver change, recommendation `switch`.
- **Landed and applied:** committed on a new branch (main is protected), pushed, PR opened, `land-prs` waited for CI and merged pinned to the checked head; the merged tree matched the branch and both branches were deleted. The user rebuilt (gen 529, live switch) and the closure holds the tool.

### Decisions
- Lutris stays out: the Lutris 0.5.22 source only reads the env var inside Steam's wrapper and lists *subdirectories* of each path, while the Nix output has `proton` at its root. The user picked Steam-only over an untested Home Manager symlink.

### Issues / surprises
- #173 (weekly sweep) and #175 (previous close) had both merged before this conversation, so project-state's "open PR #173" was stale; fixed in this close.
- Not checked: GE-Proton in Steam's dropdown after a fresh launch, and a game run under it.

### Next session
- Restart Steam on gaming and confirm GE-Proton under Settings > Compatibility; then the carried-over checks in project-state.md (famdash coredumps, pi-hole gravity run, laptop verification, Hermes).

**Commits**: `69688a6..454dc61` (1 commit plus its merge; the range since the last close also holds #173 and #175, not narrated here)

Secret-scan: clean (tree + 2,186 commits, all 5 `secrets/*.yaml` encrypted).

---

## Session: 2026-11-30 (session 161) — famdash stops dying with SIGSYS: @chown re-allowed and deployed

**Focus**: Hermes diagnosed famdash's crash from the Pi's core dump and asked for the fix in `hosts/famdash/famdash.nix`; the user then asked to land it and deploy it to the Pi.

### What changed (and why)
- **The unit's `SystemCallFilter` now ends in `"@chown"` (#174, `eaee179`):** `famdash.service` died with SIGSYS at 17:08:01 on 11-30 because `~@privileged` includes `fchown`/`fchownat`, which libuv's `fs.copyFile` calls to copy ownership when the app rewrites `db.json`. The behaviour was reproduced on gaming with a transient user unit before editing (old filter exits 159, new filter 0), and the rendered unit shows the three filter lines in order.
- **Landed and deployed:** `land-prs` merged #174 (CI green, merge pinned to the checked head, merged tree identical to the branch) and deleted the branch. `deploy-pi-host` built the aarch64 toplevel on gaming; the user ran the hand-off; the Pi is now on gen 5.

### Decisions
- Re-allow only `@chown` instead of dropping `~@privileged` as Hermes also suggested: the rest of `@privileged` (setuid, setgroups, kexec) stays denied for a service that only needs ownership copying.
- After the deploy turned out to be staged, not live, the user chose a reboot over re-running the hand-off as `switch`, which the assistant had recommended.

### Issues / surprises
- The hand-off was run as `boot` (the Pi's journal says `action = boot`) although the printed command said `switch`; cause not established. `verify --mode switch` reported it as a FAIL, which was correct, and `verify --mode boot` passed 3/3 after the reboot (about 2 minutes on Wi-Fi).
- The crash path itself has not run since the fix; only the repro and the live unit text show it works. The Pi's clock read March 2026 right after boot until NTP synced.

### Next session
- Check `coredumpctl list` and the famdash journal on the Pi after a few days for a new SIGSYS; then review the open weekly improve-system PR #173 and the carried-over checks in project-state.md.

**Commits**: `6659a71` (PR #174, merge `eaee179`); the range since the last close also holds #170/#171 from session 160, not narrated here.

Secret-scan: clean (tree + 2,181 commits, all 5 `secrets/*.yaml` encrypted).

---

## Session: 2026-11-27 (session 160) — 11-27 flake bump merged and rolled out to the whole fleet

**Focus**: Close-only. Five conversations since the session 159 close: the 2026-11-27 flake bump (#169), a full `/fleet-rollout` of it, gaming's reboot and a `/fleet-status` sweep. Nothing else was committed.

### What changed (and why)
- **Flake bump #169:** dms, famdash, hermes-agent, home-manager, mnemosyne and sops-nix moved; nixpkgs did not (still `2786a2a7`). mnemosyne upstream is still 4.2.0 / 0.7.8, so its hardcoded label needed no edit. `flake-check` and `deep-eval-check` passed on all five hosts. Landed with `land-prs` (main is protected).
- **Fleet rollout (boot mode, Training Mode on):** natalie-laptop gen 124 (zen 7.2.10 pin held, Wi-Fi and tailnet fine), laptop gen 223 (nixpkgs 11-13 to 11-21, kernel 7.3.4 to 7.3.5), famdash gen 4, gaming gen 527 (user rebooted; clean boot), pi-hole untouched at gen 2. `cleanup-host` ran on both laptops. `/fleet-status` afterwards: all five hosts failed none, staged no, reboot no.

### Decisions
- pi-hole was skipped because its built toplevel was identical to the running one (checked before asking for a downtime window), so household DNS never blipped.
- famdash skipped `cleanup-host` (flatpak step does not apply; the Pi has its own `nix-gc.timer`); gaming stayed in boot mode although the dry-run script said `switch` (only `dms-shell` and `dux-qt-base` changed).

### Issues / surprises
- The first famdash verify and sweep raced the Pi's boot and reported it unreachable; one retry a minute later passed. `fleet-rollout` has no post-boot retry for the Pis and its Step 6b does not know they differ (recorded in Known Issues).
- Claude could not reboot gaming (polkit refused, sudo needs a password), so it was a user hand-off. Gaming's config revision is not recorded, so "gen 527 includes #169" is inferred from build time, not proven.

### Next session
- Check NIX_LD, the native `claude` build, the Hermes tool list and the memory hook on both laptops; watch pi-hole's first weekly gravity run (Sun 2026-11-29 04:00 EST); then the carried-over Hermes verification, stale local-model cleanup and gaming checks listed in project-state.md.

**Commits**: `d80517d..b4f6aef` (PR #169: flake.lock bump plus its merge)

Secret-scan: clean (tree + 2,174 commits, all 5 `secrets/*.yaml` encrypted).

---

## Session: 2026-11-27 (session 159) — Both Pis on NixOS: famdash and pi-hole cut over, Hermes manages Tailscale

**Focus**: Move both Raspberry Pis from Raspberry Pi OS to NixOS (famdash first, then the pi-hole), land the Pi skills, and finish the housekeeping. The range since the last close also holds #158-#161 (dream fixes, Immich on gaming, the gvfs/dconf fix, Hermes interview rules) from other conversations; they are not narrated here.

### What changed (and why)
- **famdash (#162-#164):** the image is the flake's own `sdImage` built on gaming under binfmt, because there is no generic Pi ISO and nixos-anywhere was out (no kexec on the Pi OS kernel, Wi-Fi-only, would wipe the only `db.json`). It runs from its own SD card with the host key and `tailscaled.state` copied on, `db.json` restored byte-identical, Wi-Fi from a sops env file, and a node-exporter scrape on gaming.
- **Shared Pi base (#162, #166):** nixpkgs' `expand-root-partition` fails on first boot with util-linux 2.42 (`lsblk` pads MAJ:MIN), so the root partition never grew. A `lib.mkForce` replacement now lives in `modules/pi-sd-image.nix` and was proven on real hardware (root at 99%).
- **pi-hole (#166):** flashed over its own SD card (no spare), same Tailscale node 100.92.242.60, static 10.0.0.19 on `end0`, Pi-hole v6 with local unbound, 25 declared adlists, a weekly gravity timer, and groups and clients from a sops list. 14/14 boot checks, about a minute of gravity at a 259 MB peak.
- **`fleetExclude` and `pihole-api` (#166):** a `hosts.json` reason keeps pi-hole out of the default `/fleet-rollout` (a fleet reboot takes household DNS down); `pihole-api` reads `cli_pw` through one NOPASSWD sudo rule for exactly that command.
- **Hermes and Tailscale (#167):** trusted write access to the Tailscale MCP minus the four credential-minting tools. The nameserver swap during the cutover needed it.
- **Skills (#165):** `pi-sd-flash`, `pi-cutover`, `deploy-pi-host` and `pi-host.sh`, built by the manager agent and reviewed here.

### Decisions
- Flash the pi-hole over its own card with a verified full-card image as rollback, then delete that image once both Pis proved themselves; carry each Pi's Tailscale identity by copying `tailscaled.state` instead of new nodes plus an auth key.
- Hermes keeps Tailscale write access but not credential minting (the OAuth scopes could mint keys); `tools.include = null` because the live config is deep-merged.
- `pihole-api` gets one narrow sudo rule over blanket NOPASSWD or a sops-exposed password, accepting that anyone holding bosko's SSH key can call the Pi-hole API.

### Issues / surprises
- The first pi-hole deploy hand-off was reported done but the Pi still showed generation 1; comparing the Pi's generations and store path against the build caught it, and the second attempt worked.
- Hermes used curl and the OAuth secret when its MCP tools were read-only, and its running daemon kept the 39-tool list after the config edit. Its self-reports are unreliable, so every claim was checked with a read-only MCP call.
- The Tailscale MCP `set_nameservers` dropped `useWithExitNode` on both Hermes's change and mine; the user re-ticked it in the admin console.
- Remote `rm -rf` was blocked by auto mode, so the staging-directory deletions were user hand-offs.

### Next session
- Watch the first weekly pi-hole gravity run (Sun 2026-11-29 04:00 EST), roll laptop and natalie-laptop forward with `/fleet-rollout`, then the carried-over Hermes verification, stale local-model cleanup and gaming checks listed in project-state.md.

**Commits**: `22539d9..06b68ff` (PRs #162-#167)

Secret-scan: clean (tree + 2,170 commits, all 5 `secrets/*.yaml` encrypted).

---

