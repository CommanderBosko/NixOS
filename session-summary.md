# Session Summary Log

_Older entries are in [session-summary-archive.md](session-summary-archive.md)._

---

## Session: 2026-12-03 (session 165) — Hermes follows OpenRouter's rolling DeepSeek Flash alias

**Focus**: The user asked whether Hermes can use the latest DeepSeek Flash declaratively instead of a frozen version; make the change, apply it on gaming and land it.

### What changed (and why)
- **`modules/hermes-agent.nix` (#182, `d886ff8`, merge `f2f8a8b`):** `default` is now `~deepseek/deepseek-flash-latest`, OpenRouter's rolling alias (v4.1-flash-1017 today), replacing `deepseek/deepseek-v4-flash`, a frozen April snapshot three Flash releases behind. The header comment says the alias is unbenchmarked and the `~` id was unverified at the switch.
- **Applied and smoke-tested:** dry-run on gaming was clean (14 derivations of config churn, `switch` recommended); the user switched from the PR branch (gen 532, 08:15 EST), then `hermes -z "Reply with exactly one word: pong"` returned `pong` in about 6 s and the live `~/.hermes/config.yaml` shows the alias. Merged after that with CI already green, merged tree equal to the branch.
- **Price read, not measured:** input $0.02 vs $0.09 per M, cached input about 18x cheaper, output $0.20 vs $0.18; the cheapest provider serves fp4 weights where the old model's endpoints were fp8.

### Decisions
- Take the rolling alias knowingly: the model, and the bill, can now change with no commit. The user judged it "unlikely to be worse" and skipped the roughly 41-minute, $0.25 quick-slice benchmark; the 88.5 competency score covers only the old snapshot.
- `~deepseek/deepseek-flash-latest`, not `~deepseek/deepseek-v4-flash-latest`, which is stuck at 0731.

### Issues / surprises
- `hermes -z` printed "install out of sync (node/npm/pnpm not installed or outdated)", the same warning `hermes mcp list` already showed (session 149); not diagnosed.
- gaming's booted generation is 531 now (529 at the last close), so it rebooted since; most likely the nightly shutdown, uptime was not read.
- The smoke test was a plain chat call: no tool task, memory save or cron has run on the alias.

### Next session
- Run a real Hermes tool task and a memory save on the alias, and read OpenRouter's activity page for cost after a few days; benchmark with `remote-run.sh` only if behavior looks worse. laptop and natalie-laptop get the alias on their next rebuild. Carried-over items are in `project-state.md`.

**Commits**: `9175de6..f2f8a8b` (1 commit plus its merge)

Secret-scan: clean (tree + 2,198 commits, all 5 `secrets/*.yaml` encrypted).

---

## Session: 2026-12-02 (session 164) — No old-Pinchflat leftovers; tmp dir cleaned and aged out by a tmpfiles rule

**Focus**: The user asked whether the old Pinchflat left extraneous files behind after the switch to pinchflat-ngx, then had the cruft cleaned and a rule added; a side question about a "Season 2026" card in Jellyfin was explained and left alone.

### What changed (and why)
- **Nothing was orphaned by the package switch:** pinchflat-ngx reuses the `pinchflat` user, `/var/lib/pinchflat` and the DB, and the repo has no old package or option. The real cruft was Pinchflat's own tmp dir (3.3 GB of yt-dlp metadata JSON and thumbnails back to 2026-08-03; it is never pruned) and `~/pinchflat-db-backup-20261024` from the closed PR #57 attempt. The user ran the cleanup: tmp went 3.3 GB to 581 MB, nothing older than 14 days left, the service stayed active.
- **`hosts/gaming/pinchflat.nix` (#180, `5335cce`):** `"e /var/lib/pinchflat/tmp - - - 14d -"` so the dir ages itself out instead of regrowing. Dry-run clean (+12.5 KiB, no kernel or service change), applied by the user as gaming gen 531, rule confirmed loaded.
- **"Season 2026" card:** traced to the 2026-11-29 output template change (`Season {{ upload_year }}`), which created `Season 2026/` folders next to 36 old per-video folders; they age out by ~2026-12-12. The user chose to leave it.

### Decisions
- A tmpfiles `e` rule rather than a repeat manual delete, because the directory only grows.
- Keep `~/pinchflat-db-backup-20261114` (only pre-NGX rollback), delete the October one.
- Keep the Season folder in the template: removing it would stop `tvshow.nfo` and series art again.

### Issues / surprises
- The post-merge tree check first printed a mismatch (`origin/main` at the pre-merge tree); a re-check showed both trees equal (`a10645b`) and the merge diff was only the PR's +6/-2, so it was a stale read, not a real difference.
- The first `git show` of `project-state.md` in the REPL came back truncated to 8 KB (the shell wrapper filters output); redirect it to a file before reading.
- The Season-card explanation comes from files and the Pinchflat DB; nobody looked at the Jellyfin UI.

### Next session
- Around 2026-12-12 confirm the old per-video folders are gone and each channel shows only Season 2026; after 12-16 check the tmp dir stays small; bump nixpkgs when Pinchflat-NGX 2026.11.3 lands (details in `project-state.md`).

**Commits**: `7f38634..5335cce` (1 commit plus its merge)

Secret-scan: clean (tree + 2,194 commits, all 5 `secrets/*.yaml` encrypted).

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

