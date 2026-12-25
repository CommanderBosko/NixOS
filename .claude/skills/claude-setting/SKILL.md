---
name: claude-setting
description: Change a Claude Code setting declaratively in dotfiles/bosko/claude-hm/settings.nix and mirror that one key into the live ~/.claude/settings.json so a rebuild does not reset it. Use when the user says "change my claude setting", "turn off a claude code option", "set this in claude settings", or "mirror this setting into nix".
---

# Claude Setting

Change one Claude Code setting in Nix and in the live file, so both agree now and after a rebuild. (Bucket: Utility)

## Arguments

- **setting** -- the key or behavior to change, from the invocation.
- **value** -- the wanted value, or "off". If either is unclear, ask with AskUserQuestion.

## Rules

- Change only what was asked. Never add permission grants or loosen safety settings (`permissions`, `autoMode`, `hooks`, sandbox, prompt skipping) on your own.
- Never put a token or other secret in `settings.nix` (public repo) or in the script's arguments (it prints old and new values).

## Steps

1. **Find the key and its owner.** Confirm the exact key name, type and off value in the current Claude Code docs unless the repo already uses it. Then check who already sets it:
   - `/etc/claude-code/managed-settings.json` (`modules/claude-code.nix`) overrides user settings. A key set there is changed in that module, with no live mirror; stop following this skill.
   - `permissions.allow`: the `claudeAllowList` block. It only adds, so a removed entry must also be removed from the live file.
   - `autoMode`: `claude-hm/auto-mode.json`. MCP servers: `claude-hm/mcp.nix`; they live in `~/.claude.json`, so skip step 4 for them, and since the module never removes entries, remove a live one with `claude mcp remove <name>`. Plugins: `claude-hm/plugins.nix`.
2. **Edit** `/home/bosko/NixOS/dotfiles/bosko/claude-hm/settings.nix`. Change the existing block for the key, or add one `home.activation.claude<Name>` block that reconciles only that key with `shell.jqEdit` / `claude_jq_edit` and keeps sibling entries. Copy `claudeUpdateChannel` (top-level key) or `claudeCodeMode` (`env` key). Comment why, and how to opt out.
   - Turning something off: deleting a block leaves the key in the live file. Either reconcile the off value explicitly, or delete the block and use `del` in step 4.
3. **Parse-check:** `nix-instantiate --parse /home/bosko/NixOS/dotfiles/bosko/claude-hm/settings.nix >/dev/null` (`jq empty` for `auto-mode.json`).
4. **Mirror the one key into the live file** (backs it up first):
   ```bash
   bash /home/bosko/NixOS/.claude/skills/claude-setting/scripts/mirror-setting.sh set env.SOME_VAR '"1"'
   # or: ... set autoUpdatesChannel '"latest"'    or: ... del env.SOME_VAR
   ```
   If the harness refuses the call, do not work around it (no other tool, wrapper or direct edit). Give the user that exact command to run in a terminal on this host, and go on to step 5.
5. **Verify.** The script only replaces the file with valid JSON; confirm the value with `mirror-setting.sh get <key>`. If you wrote or changed a block, run its jq filter on the backup and compare, since a dry run never executes activation:
   ```bash
   diff <(jq -S '<filter from the block>' <backup path>) <(jq -S . ~/.claude/settings.json)
   ```
   Then dry-run with the `nixos-dry-run` skill.
6. **Report** the old and new value, the backup path, and when it takes effect:
   - Live file: new Claude Code sessions. Restart the current one, especially for `env` keys.
   - Nix: after `nh os boot /home/bosko/NixOS` and a reboot, on each host. The mirror covers this host only.
   - Home Manager activation runs on every boot, so rebooting before the new build is staged puts the old value back for any key the current build reconciles.
   - Not committed: `main` is protected, so it needs a branch and PR (offer `ship-nix-change`).

## Scripts

- `scripts/mirror-setting.sh get <key> | set <key> <json> | del <key>` -- steps 4 and 5. `<key>` is a dotted path, or a JSON array when a key contains a dot (`'["a","b.c"]'`). Honors `CLAUDE_SETTINGS_FILE`. Exit 0 done or unchanged, 1 failed with the file untouched, 2 usage.
- `scripts/mirror-setting.test.sh` -- fixture tests; never touches the live file. Run after editing the script.
