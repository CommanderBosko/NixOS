# Session Summary Log

_Older entries are in [session-summary-archive.md](session-summary-archive.md)._

---

## Session: 2026-12-13 (session 170) — flat 50 mail cap, Hermes skills handed back, README summary, `deploy-state`

**Focus**: A close over about ten conversations since session 169, written by the `manager` delegate from their transcripts, `deploy-state` and git (it did not take part in them): the mail send cap lost its ramp, the repo stopped pinning Hermes's skills, the README became a short summary, and the improve-system sweep added a `deploy-state` skill.

### What changed (and why)
- **Mail cap (#224):** one cap of 50 letters per rolling 24 h replaces the first-week ramp of 10, then 25; the user answered that no ramp was wanted. Live on gaming in gen 557 (`ff614ee`).
- **Hermes's skills handed back (#226):** a proposal to fix duplicate and stale mail skills was declined, three of its claims false (the repo deploys only `proton-mail`, `homelab-monitoring` and `homelab-apis`; synced skills survive rebuilds; the `*.rollback-broken` directories are not the repo's). The user's follow-up led to dropping those three repo copies: the broker enforces every limit in code, so a drifting skill costs Hermes a refused call. A second proposal, a Chromium in the sandbox for the 13 form-only data brokers, was declined (host-network container, untrusted pages beside the mail socket); no PR for either.
- **README (#227):** cut from 219 lines to a 36-line summary; `session-closer` STEP 5 and its template now edit the README only when the project's shape changed and never add Recent Changes, build steps or live state.
- **improve-system (#228):** new `deploy-state` skill, `plan-checks.sh` adds `deep-eval-check` for another host's files, 5 read-only allow entries, a `git-commit` stdin gotcha, 16 stale-fact fixes; the Discord step was not sent.
- **Also:** #225 (`__pycache__/` ignored, the `/verify` wording in the Verification Plan rule), the session 169 close #223 landed, the stale remote branch `improve-system/weekly-2026-12-06` deleted, and a Path of Exile 2 lag traced to the Proton tunnel (10-20% loss through it, 0% without; no repo change).

### Decisions
- This close followed the repo's `session-closer` STEP 5, not the installed copy, which is the pre-#227 text until gaming rebuilds; the README was left alone (README unchanged).
- The close PR is left open: the delegate cannot ask the merge question and does not merge its own PR, so landing it is the user's `/land-prs`.
- Corrected two wrong facts in the state files by checking live state: natalie-laptop runs `54dbac4` (#219 merge), so it was not missing #212-#219; `hosts/gaming/__pycache__/` and the remote branch are gone.

### Issues / surprises
- The installed `session-closer` would have rebuilt the README the user just cut (its template still lists Current Status, Features, Getting Started, Recent Changes, Roadmap) and still says `git commit -F -`, which fails in a REPL-only session; both are fixed in the repo copy or noted, and live after the next gaming rebuild.
- #226's first commit message says a rebuild removes the symlinks; it does not (Hermes's module copies files and never deletes). It stays in history; the PR body corrects it.

### Next session
- The user's own checks: rebuild gaming (Claude-skill changes go live; then `deploy-state` reads LIVE); the Sent folder and replies for the 10 letters of 12-10 and a new Hermes session; a Proton server or `novpn-run` for Path of Exile 2; later laptop and natalie-laptop rebuilds; famdash `deploy-pi-host` for the 12-10 bump.

**Commits**: `a0579b0..ee7ab8c` (9 non-merge commits, none from this close's own conversation)

Secret-scan: clean (tree + 2,317 commits, all 6 `secrets/*.yaml` encrypted); public-repo-guard SAFE, 0 genuine, baseline unchanged.

---

## Session: 2026-12-10 (session 169) — Hermes's mail broker grows send, trash and folders; 12-10 bump; bootvine

**Focus**: A close over about eleven unclosed conversations since session 168 (I only read their transcripts and checked live state): the `/hermes-inbox` proposals turned the read-only mail broker into a bounded actor, the 12-10 flake bump landed, and bootvine went onto the desktops.

### What changed (and why)
- **Mail broker (#213-#215, #218, #219, #221, #222):** a never-delete list matched on From or To (exit 3 protected, exit 4 could not check), delete as a move to Trash (at most 25 ids, one protected message refuses the batch), All Mail deletes refused up front, a `send` verb for the data-broker letters from a dedicated Proton address kept in a sops secret (capped 10 a day the first week, ledger outside the container mount), and `mailbox create Folders/NAME` (2 a day) plus `message move` into `Folders/` for broker mail only. The user wanted Hermes to need the NixOS config less now that it is sandboxed; every limit is enforced by the broker, not a prompt.
- **Live on gaming (gen 555):** all of it, checked through the broker socket. Hermes sent its first 10 letters at 17:40 EST (Bridge accepted the dedicated From); `Folders/Data Broker` exists and holds one Sent letter. gaming's toplevel at `main` equals what runs.
- **Flake bump (#220):** eight inputs, nixpkgs `f13cc22`; flake check and deep-eval passed on all 5 hosts. Only gaming has it so far.
- **bootvine (#217):** `services.bootvine.enable = true` on the three desktops; the journal shows it handing over at both 12-10 boots. Also `nixos_generation_info` metric (#212), `land-prs` gotchas (#216), and a Wanted/Lutris update-loop fix saved as a memory note.

### Decisions
- Proposals are checked against live state before implementing; #218 was only partly true, so only its real fixes went in, and the user's mail was never read to test (ids, exit codes and refusals only).
- Hermes's reference-file edits (#215 item 4) were declined: a street address and personal folder names, public repo.
- The recipient list stays in the sandbox workspace (the user's choice), so the fixed sender, one recipient per letter, the `req-` rule and the cap bound misuse, not the list.

### Issues / surprises
- #213's guard parsed himalaya's old move syntax and would never have matched a real move; #214 fixed it. himalaya's own `delete` removes mail for good once in Trash, so the broker never runs it.
- A rebuild from `main` before #219 merged would have reverted the encrypted list; the merge followed at once.
- A heredoc terminator not on its own line put `EOF 2>&1` into a commit message (caught before pushing); the auto-mode classifier denied `rm -rf`, so `hosts/gaming/__pycache__/` is still untracked.

### Next session
- The user's own checks: Sent folder and replies for the 10 letters; a new Hermes session to file the rest and fix its own cleanup skill; later rebuild of laptop and natalie-laptop (both offline at the close); famdash deploy of the 12-10 bump.

**Commits**: `92d199e..3b73682` (14 non-merge commits, none from this close's own conversation)

Secret-scan: clean (tree + 2,302 commits, all 6 `secrets/*.yaml` encrypted).

---

## Session: 2026-12-07 (session 168) — FamDash MCP live for Hermes, 12-03 bump rolled out, `dix` everywhere, `/review-pr`

**Focus**: A close over about ten unclosed conversations since session 167 (I only read their transcripts and memory notes): Hermes got the FamDash MCP server proven end to end on the real Pi, the 12-03 flake bump went out to the fleet, and `/review-pr` landed.

### What changed (and why)
- **FamDash MCP for Hermes (NixOS #200, #205, #207, #208; FamDash #7-#13):** 21 tools registered on gaming with trust `full` and an audit log outside every sandbox mount. D2 (dev server, fixture) and D4 (one shopping add + delete on the live Pi, after a `db.json` backup) passed first time; D3 (live read-only) failed once because the Pi's per-user task buckets are capitalized and the lib looked up lowercase (a live write would have created a ghost bucket). FamDash #12 fixed the mapping and the fixture, D3 re-ran identical to a read-only `GET`.
- **Hermes (#202, #203, #204):** Tailscale MCP trust `full` (the old `trusted` was an invalid value and prompted every call); `/workspace` is a write-safe root, proven live, because the guard resolves paths on the host where `/workspace` is a store link.
- **Fleet (#198, #199):** `dix` in `commonModules`; the 12-03 bump (nixpkgs `c555305`) was first reverted because natalie-laptop's pinned zen 7.2.10 kernel set rejects the new VirtualBox recipe, then fixed by extending the pinned set. Rolled out: laptop gen 226, natalie-laptop 125, famdash 7, gaming 549; pi-hole stays on gen 5.
- **`/review-pr` (#206):** global read-only PR explainer; samples accepted, first real run on FamDash #12. Its housekeeping PRs #209, #210 and FamDash #13 merged.

### Decisions
- Live FamDash registration stayed on a dead address until D2 passed, so D2 could not touch the Pi; `famdash-dev` was retired with `enabled = false` because Hermes's config merge never removes a deleted server.
- `/review-pr` keeps judgment on "removes a safeguard" instead of a hard Look closer: decisions the user made themselves would always read Look closer and train them to ignore the verdict.
- Pi-hole's vm-test fixture password is baselined in public-repo-guard (the user merged #210 after a Look closer).

### Issues / surprises
- gaming's toplevel changes on every commit, even docs-only ones: `files.nix` uses `${self}`, so a "toplevel equals main" check goes stale at once (nix-diff showed only the home-manager files source differing).
- `flake-check` passed on the 12-03 bump while `deep-eval-check` failed on natalie-laptop; the shallow check is not enough after a nixpkgs bump.
- A fixture with lowercase keys hid the live bucket-case bug through D1 and D2.

### Next session
- The user's own checks: the hub Shopping widget no longer shows the D4 test item; laptop and natalie-laptop rebuild later (laptop also: read access to the private FamDash repo).
- Hermes follow-ups (host-path write guard, heredoc memory, gateway supervisor), the weekly branch to delete, and the carried gaming/Pi checks are listed in `project-state.md`.

**Commits**: `9fa7b91..05cea79` (22 non-merge commits, none from this close's own conversation)

Secret-scan: clean (tree + 2,275 commits, all 6 `secrets/*.yaml` encrypted).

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

