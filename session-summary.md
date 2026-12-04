# Session Summary Log

_Older entries are in [session-summary-archive.md](session-summary-archive.md)._

---

## Session: 2026-12-03 (session 167) — `dix` on famdash, deployed; pi-hole was already deployed

**Focus**: The user asked whether `dix` was on famdash yet; it was not, so it was added, landed and deployed, and a follow-up question showed pi-hole had already been deployed.

### What changed (and why)
- **`dix` on famdash (#196, merge `328674f`):** one line in `hosts/famdash/configuration.nix`, the same as pi-hole's `9a25129`. nh needs `dix` >= 3.0.0 on the target to show the closure diff of a remote deploy; famdash's nixpkgs has 3.0.0. Evaluated before the commit (toplevel `drvPath`), CI green, merged tree equal to the branch tree, branch deleted.
- **Deployed with `deploy-pi-host` (switch):** built on gaming, the user ran the hand-off, `verify` passed 3 of 3 (running toplevel == built, no failed units, no reboot pending). famdash is gen 6; `dix 3.0.0` is on its PATH.
- **`tmux` stays on famdash:** asked whether it is needed; nothing depends on it, it is the `new-host` template's convention. Left alone.

### Decisions
- Treat a memory note's "deploy owed" as a lead, not a fact: the assistant told the user pi-hole's `dix`, #194 and #195 were still waiting; a live check showed pi-hole running exactly `main`'s toplevel (gen 5, 20:23 EST). The stale lines in two memory notes were corrected and a feedback note was added.

### Issues / surprises
- The range since the session 166 close also holds #191-#195 from other conversations (Hermes proposal queue; pi-hole group-scoped lists, 9 more clients, the boot gravity race fix, the clients retry and API logout, `dix`). They were not witnessed here; their state is recorded from commits and memory notes, and pi-hole's gen 5 contains all of them.
- The famdash hand-off ran as a real switch this time, unlike the 11-30 one that recorded `action = boot`; the cause of that one is still unknown.

### Next session
- famdash: `coredumpctl list` and `journalctl -u famdash | grep 'status=31'` (no entry expected after 2026-11-30 17:08:01); confirm nh prints a closure diff on the next deploy.
- pi-hole: next weekly gravity run Sun 2026-12-06 04:00 EST; after its next reboot check blocked domains and the 17 clients.
- Hermes proposal queue: rebuild gaming and run `hermes chat -Q -q` once to confirm a well-formed proposal.

**Commits**: `31673b1..328674f` (9 non-merge commits, one from this conversation: `e5d79cc`)

Secret-scan: clean (tree + 2,239 commits, all 6 `secrets/*.yaml` encrypted).

---

## Session: 2026-12-03 (session 166) — Hermes gets homelab credentials, a podman sandbox and read-only mail, and moves to gaming only

**Focus**: The user asked to give Hermes sops access for home-network work; it grew into scoped credentials, OpenRouter privacy routing, a rootless podman sandbox, a read-only mail broker and moving Hermes to gaming alone. A second conversation set Hermes's clarify timeout to unlimited.

### What changed (and why)
- **Credentials (#184):** a dedicated `secrets/hermes.yaml` (Jellyfin, Immich, Pi-hole) merged into Hermes's `.env` instead of any sops access; the user created every value. `hermes-homelab-api` and the `homelab-apis` skill reach the four APIs (Jellyfin 12.4 needs `Authorization: MediaBrowser`; Pi-hole logs in and out per call). Hermes's `gh` login is cut and `sops *` denied. Gens 533-536.
- **Privacy (#185):** `provider_routing.data_collection = "deny"`; the user also set OpenRouter's account to ZDR-only (verified: DeepSeek-direct, Baidu, SiliconFlow and Google endpoints return 404).
- **Sandbox (#186):** Hermes's shell, file and `execute_code` tools run in rootless podman (nix-built image, no `~/.ssh`, sops key, `gh`, keyring or sockets, host network); a socket-activated host broker gives it read-only himalaya; its AGENTS.md is a read-only store file; Hermes is imported from gaming only, so the laptops lose it on their next rebuild. Live on gen 539.
- **Docs and /dream (#187, #188):** stale "all desktops" wording fixed; `/dream` ran (55 candidates, `MEMORY.md` compacted); `CLAUDE.md` now says five hosts and to explain options before AskUserQuestion.
- **#189:** `agent.clarify_timeout = 0` in Nix (gen 540), not `hermes config set`, which would drift.

### Decisions
- Podman over a bwrap wrapper or a separate Unix user: upstream-maintained, covers all three tool paths; cost is host networking and only the tool layer being contained.
- Mail is read-only (no send) so an injected email cannot send; no herdr broker or Claude delegation ("drop herdr and claude for now").
- No re-key or rotation of the laptop sops keys: Natalie having the homelab credentials is fine.

### Issues / surprises
- Every real mail command failed on the first live run: systemd's `StandardError` inherits the socket, so the broker's log line corrupted the JSON reply. Fixed and re-verified on gen 539.
- The first stored Pi-hole password was wrong (Pi-hole rejected it directly); replaced. Hermes's first sandbox session hit "hostname: command not found". The `pihole-api` skill wrongly said the API is Pi-only.
- `hermes -z` loads no AGENTS.md, so it cannot test it. The assistant first undersold podman, then corrected itself from Hermes's source. The user answered four of five AskUserQuestion prompts with a counter-question, which became a CLAUDE.md rule.

### Next session
- Read OpenRouter's activity page after a few days; decide on a full competency run (the 88.5 baseline is stale) and on Phase 3 (read-only credentials, human-approved writes, Tailscale MCP write scope). The laptops' next rebuild removes Hermes. Carried-over items are in `project-state.md`.

**Commits**: `e0adba9..38dbda4` (16 commits plus 6 merges)

Secret-scan: clean (tree + 2,222 commits, all 6 `secrets/*.yaml` encrypted).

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

