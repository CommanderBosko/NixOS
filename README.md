# NixOS Configuration

Bosko's single-flake NixOS config for five hosts: three niri desktops and two Raspberry Pi 4 appliances. All track `nixos-unstable`, and CI deep-evaluates every host on each push.

## The fleet

| Host | Role |
|------|------|
| `gaming` | Main desktop. Steam with GE-Proton, Jellyfin, Immich, Pinchflat, Prometheus monitoring, and the Hermes Agent |
| `laptop` | Desktop |
| `natalie-laptop` | Desktop, pinned to an older zen kernel because its Intel AX201 Wi-Fi crashes on newer ones |
| `famdash` | Pi 4 running the FamDash family dashboard |
| `pi-hole` | Pi 4 serving household DNS |

## How it fits together

- **Layered modules.** `flake.nix` builds each host with `mkSystem` from `commonModules`, then `desktopModules`, then the host's own files under `hosts/<name>/`.
- **One Home Manager config.** `bosko` and `natty` share a single `home.nix`. Per-user differences live in `modules/users.nix`.
- **Swappable desktops.** Desktop environments are modules. A weekly CI job deep-evaluates the ones no host currently uses.
- **Secrets stay encrypted.** sops-nix keeps them in the repo, which is why it can be public.
- **Hardened by default.** AppArmor, auditd, kexec off, full ASLR.
- **Private networking.** A Tailscale mesh links the fleet, and Proton VPN masks egress.

## Beyond the OS

- **Hermes Agent** runs on gaming only. Its tools sit in a rootless podman sandbox, and mail goes through a broker that enforces limits it can't override.
- **Claude Code tooling** is declarative: a managed policy, a library of repo-owned skills and a few custom subagents.
- **Homelab services** on gaming: media, photos, YouTube archiving and Prometheus monitoring, scoped to the LAN and Tailscale.

## Status

Under active development. `main` is protected: changes land through PRs with green CI. Live state, open issues and next steps are in `project-state.md`. Rebuild commands and conventions are in `CLAUDE.md`.

## License

Personal configuration, no formal license.
