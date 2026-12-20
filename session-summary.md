# Session Summary Log

_Older entries are in [session-summary-archive.md](session-summary-archive.md)._

---

## Session: 2026-12-19 (session 172) — fleet staged on the 12-18 bump, Hermes sandbox visibility, agent teams, NixOS 26.11 review, strict rpfilter, security hardening

**Focus**: A close over nine conversations since session 171 (I only read their transcripts, PR texts and live state): gaming, laptop and natalie-laptop all run `main` `48e6ae2` (gens 569, 234, 133), no PR is open as far as the transcripts show, and the Pis owe a deploy.

### What changed (and why)
- **12-18 bump and staging (#246, #247):** six inputs (nixpkgs, dms, hermes-agent, home-manager, mnemosyne, ponytail), green on all 5 hosts and the hermes package built on gaming; `/fleet-rollout` staged built toplevels with `nix copy` and the user ran every `nh os boot`. Hermes's memory-check hook needs re-approval after each bump (new store paths).
- **Hermes sandbox (#245):** read-only config copy, repo copy and a filtered `~/projects` mirror; skills left alone (the bundled ones are mode 555).
- **Agent teams (#244):** `CLAUDE_CODE_EXPERIMENTAL_AGENT_TEAMS=1`; the update channel is pinned to `latest` (the assistant first set `stable` by mistake).
- **NixOS 26.11 review (#248, #249, #250):** build-log retention 30 d on all hosts, natalie-laptop's charge cap after resume (`post-resume.target` is gone), and strict rpfilter again with connmark exemptions for Proton WireGuard and Tailscale; a bare pin breaks both. Rolled out gaming, laptop, natalie-laptop in that order; DROP counters stayed flat.
- **#251:** `wireguard-tools` on the Proton desktops; VirtualBox removed from natalie-laptop.
- **Security review and #252:** scored 6.5/10; SSH and Samba now tailnet-only (Pis keep LAN SSH, Samba keeps guest access), `kptr_restrict` 2, `slab_nomerge`. The laptop agent's post-reboot check on gaming passed 12 of 12.

### Decisions
- Strict rpfilter with the fix, against the assistant's recommendation to stay loose; GRUB stays; disk encryption still deferred; only `kptr_restrict` of the sysctls (the others were already live).
- Samba keeps guest access (real auth would break the mounts until three hosts change together); the Pis keep LAN SSH (headless).

### Issues / surprises
- `gh` on gaming has an invalid token (HTTP 401) at close time, so PR creation and `land-prs` could not run; SSH push works. Run `gh auth login -h github.com`.
- `scan-session.sh transcript` printed 316 KB, nearly all the invoked skills' own text; its cutoff was right this time.
- The assistant miscounted three sysctls as missing and first recommended a bare strict pin; both corrected before any change.

### Next session
- `gh auth login`, then the famdash and pi-hole deploys (`deploy-pi-host`), natalie-laptop's post-boot checks, the 12-17 gaming launches, Proton auto-connect, the 12-20 weekly sweep PR. Details in `project-state.md`.

**Commits**: `ccaeb9f..48e6ae2` (11 non-merge commits, none from this close's own conversation)

Secret-scan: clean (tree + 2,367 commits, all 6 `secrets/*.yaml` encrypted).

---

## Session: 2026-12-18 (session 171) — 12-13 bump and sweep landed, financeguru on the system Qt, a rule added then reverted, Flatpaks to nixpkgs, Proton VPN OpenVPN plugin

**Focus**: A close over about eleven conversations since session 170 (I only read their transcripts, PR texts and live state): gaming is now fully current (gen 565), the desktops gained concord-tui and nixpkgs builds of Deezer, digikam and Gear Lever, and Proton VPN works again.

### What changed (and why)
- **12-13 bump and sweep (#233, #231, #229):** nixpkgs `a349d4b3` and seven other inputs, green on all 5 hosts; the weekly cloud sweep fixed a skill-roster gap and left three structural proposals for a human. The user landed both and the session 170 close with `/land-prs`.
- **financeguru (#232, #236):** follows the system nixpkgs because Qt 6.11 versus 6.12 made it reject the `qt6ct` theme plugin and draw the light palette; then bumped to FinanceGuru `main`.
- **zram (#234, #235):** laptop and natalie-laptop rebuilds were being OOM-killed (15 GB, no swap).
- **concord-tui (#237)** on all desktops; whether it needs Vesktop's Proton bypass on gaming is open.
- **Deezer, digikam, Gear Lever to nixpkgs (#240, #241):** the user took the swap although the assistant first recommended keeping the Deezer Flatpak; gaming rebuilt (gen 564) and nix-flatpak removed all three.
- **Proton VPN fixed (#242, 12-18):** it was "not working at all" because the app had been set to OpenVPN by hand on 12-13 and NixOS had no NetworkManager OpenVPN plugin, so every connect failed with "Support for given configuration is not implemented". `networkmanager-openvpn` added in `modules/proton-vpn.nix` (all desktops); OpenVPN TCP then connected, and the user went back to WireGuard, which also connects (2 s). Live on gaming in gen 565; laptops pick it up at their next rebuild.
- **A rule added and reverted (#238, #239):** "Stay Inside the Project" plus a PreToolUse guard hook was merged and live for a day; `@` mentions bypass hooks and Bash was never gated, so the user had it all undone.

### Decisions
- Keep the OpenVPN plugin on every desktop (user's call; about 6 MiB, the fallback for UDP-blocking networks); no change to the Vesktop bypass, which is inert on OpenVPN but not needed while Discord answers 200.
- No outside-project rule or hook again; the only real fix is a sandbox, which the user declined.
- Stack #241 on #240; leftover Flatpak data in `~/.var/app` kept on purpose (the digikam library lives there).
- Adopt nothing from Hermes's upstream Nix changes (12-14 review); proposals from the 12-13 sweep stay with the user.

### Issues / surprises
- `scan-session.sh transcript` showed only the two close invocations: a stray second `/session-closer` in another transcript became the cutoff, and it needs the repo path, not the transcripts directory. Nine transcripts were read by hand.
- `session-closer` STEP 6's `git commit -F -` still fails without stdin; committed from a message file.
- The session 170 "installed skill is stale" issue is gone: gaming's gen 564 equals `main` and the installed skill equals the repo copy.
- The first attempt at this close was cut off before committing; its edits sat uncommitted through the whole Proton conversation (12-18), so this pass re-read three transcripts (the scan's cutoff was that attempt, which worked), added #242 and committed everything together. My first transcript call passed the projects directory instead of the repo path and failed, the same trap as above.

### Next session
- Proton: decide on auto-connect (off since 12-13); the user's checks: launch Deezer, digikam, Gear Lever and concord-tui on gaming; Hermes's Sent folder; Path of Exile 2; rebuild natalie-laptop (gen 130) and laptop (unreachable).
- Fix the closer's transcript cutoff and STEP 6; review the 12-20 weekly sweep PR.

**Commits**: `3c60f02..20b1149` (about 22 non-merge commits, none from this close's own conversation)

Secret-scan: clean (tree + 2,345 commits, all 6 `secrets/*.yaml` encrypted).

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

