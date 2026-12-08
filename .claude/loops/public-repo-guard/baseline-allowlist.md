# public-repo-guard — baseline allowlist

Accepted, known-intentional findings. The loop reads this at start and treats anything
listed here as NOT a genuine finding. Add to it only with explicit approval (Training
Mode ON). Each entry: what it is, where, and why it's safe.

## Accepted

- **sops-encrypted ciphertext is expected, not a leak** — `secrets/*.yaml` and any
  sops-managed files contain AES-encrypted blobs + age recipients, never plaintext. A
  scanner flagging "high-entropy string" inside a sops file is a false positive. Genuine
  finding = plaintext secret OUTSIDE the sops envelope. See [[project_sops_secrets]].
- **fwupd "ESP not detected" warning on gaming** — intentional/unfixable via config (MBR
  type 0x0c, no LVFS, Secure Boot off). Not a security gap. See [[project_fwupd_esp]].
- **AppArmor SDDM PAM `text` overrides (`modules/sddm.nix`)** — `lib.mkForce` clearing the
  `rules` attrset for `sddm`/`sddm-autologin` is a deliberate nixpkgs-bug workaround that
  preserves identical PAM behaviour, not a weakening. See CLAUDE.md Security Module.
- **`security.audit.rules` comment sentinel** — a non-empty rules list with only a comment
  is a deliberate workaround for an audit-4.1.2 blank-line parse error. See
  [[feedback_audit_rules_empty]].
- **Repo is intentionally public** — flipped public 2026-06-15 after history purge; the
  guard exists *because* it's public. Public-ness itself is not a finding.
- **vpn-server `security.auditd.enable = lib.mkForce false`
  (`hosts/vpn-server/configuration.nix`)** — the Oracle Cloud ARM kernel doesn't support
  the audit subsystem, so auditd would fail on every boot. Accepted 2026-10-19. The host
  was retired and the file deleted 2026-11-03; entry kept because git history still
  contains it, which a history scan will still flag.
- **vpn-server `security.sudo.wheelNeedsPassword = false`
  (`hosts/vpn-server/configuration.nix`)** — remote deploys SSH in as bosko and run sudo
  non-interactively; a password prompt would stall the batch session. The only NOPASSWD
  host, and SSH there is key-only. See [[feedback_sudo_gated_skill_steps]]. Accepted
  2026-10-19. File deleted 2026-11-03 with the host; entry kept for the same history reason.
- **gaming Hermes `api_key = "local"` (`hosts/gaming/hermes-agent.nix`)** — a non-empty
  dummy for the localhost-only llama server at `127.0.0.1:8080` (the OpenAI client rejects
  an empty key); it authenticates nothing and is not a credential. Accepted 2026-10-26.
  Local llama block removed 2026-11-19; entry kept because git history still contains it.
- **pi-hole VM test fixture password (`hosts/pi-hole/vm-test.nix:70`)** — the literal
  `FTLCONF_webserver_api_password=fixture-password` is a throwaway password for the
  `pihole-vm-test` NixOS VM test (`nix build .#packages.x86_64-linux.pihole-vm-test`): a
  password makes FTL's API answer 401, so the clients unit's CLI-password login is really
  exercised. The VM has no network (`*.fixture.org` decoy zones only) and the real pi-hole's
  web password comes from the sops secret `pihole-web-env` (`hosts/pi-hole/configuration.nix`),
  so it authenticates nothing real and is not a credential. `audit-sweep.sh`'s password grep
  lists the line on every run. Flagged by the 2026-12-06 run, accepted 2026-12-07 (the PR
  that adds this entry is the approval).
