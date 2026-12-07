# The action table

`assets/action-table.tsv` is the only source of the commands review-pr prints under "What you must do next". `assess.sh` matches every changed path (a rename under both names) against it; PR text never contributes a command.

## Format

Tab-separated, one row per line, `#` lines are comments:

`repo<TAB>ERE for the path<TAB>label<TAB>command<TAB>stop<TAB>order`

- **repo** - exact `owner/name`. A repository with no rows gets "no fixed instruction" (never a guess).
- **ERE** - an extended regular expression matched against the whole repo-relative path.
- **label** - plain words for the user; it is printed before the command.
- **command** - the exact command, or `none` when nothing has to be run. Only the command, as it should be pasted: no "(then reboot)" or other prose (put that in the label), so a pasted command never fails on a stray parenthesis.
- **stop** - `stop` ends the search for that path, so a gaming-only file does not also get the generic "shared config" row. Leave it empty to let later rows add to it (the Hermes restart is added on top of the gaming rebuild).
- **order** - empty, or `after` to print the row after all the others. The Hermes restart is `after` so the rebuild it depends on is listed first.

Rows are tried in file order and every matching row is shown once with how many changed files matched it. Order is meaning: put narrow rows before broad ones.

## Facts the rows rest on (re-check when the repo changes)

- Global skills and agents under `dotfiles/bosko/claude/` are Home Manager symlinks: they only appear in `~/.claude` after `nh os boot /home/bosko/NixOS` and a reboot (`new-skill`'s `references/write-global-hm-managed.md`).
- `.claude/` in the repo is project-local: live once the checkout has the commit.
- `modules/hermes-agent.nix` and `hosts/gaming/hermes-agent.nix` are imported by gaming only (`gamingModules` in `flake.nix`); `flake.nix` is the source of truth for which host imports which module, so the generic `modules/` row sends the user to `/fleet-rollout` rather than naming hosts.
- Pi hosts (pi-hole, famdash) are deployed from gaming with `deploy-pi-host`, never rebuilt on the Pi; pi-hole is the household DNS box.
- The Hermes row only matters when the rebuild is applied live (`nh os switch`): after `nh os boot` and a reboot Hermes starts fresh, so the label says nothing more is needed. Its command is `hermes gateway restart -y`, the one the repo's own comment in `modules/hermes-agent.nix` names. `project-state.md` notes that `hermes gateway restart` has hung in the foreground before and that `hermes mcp list` shows the live tool list, which is why the label carries that caveat. If it is confirmed to always work (or to need a different form), change the row here.
- `systemctl reboot` is the row for boot, graphics and kernel-level files; it is text for the user to run, never run by this skill.

## Adding a repository

Add rows with that repo's `owner/name` in column one. Keep commands to what its own docs or skills name; if you are unsure of a command, leave the row out: a missing row prints "no fixed instruction", which is safer than a wrong command.
