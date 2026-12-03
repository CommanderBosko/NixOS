# AGENTS.md

Orientation for local agents. Claude Code reads `CLAUDE.md`. Hermes's instructions (rules, sandbox facts, NixOS gotchas) live in `hosts/gaming/hermes-sandbox-AGENTS.md`: it loads them from its sandbox workspace, not from this repo.

## Layout
- `flake.nix` composes five hosts: `gaming`, `laptop` and `natalie-laptop` (desktops) plus the Raspberry Pis `famdash` and `pi-hole`.
- `modules/` shared system modules, `dotfiles/` Home Manager, `hosts/<name>/` per-host files.
