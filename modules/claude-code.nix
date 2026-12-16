# Claude Code policy — enforced via system-level managed settings.
#
# Deployed to /etc/claude-code/managed-settings.json on every host. Managed
# settings are the highest-precedence scope and cannot be overridden; deny/ask
# rules and hooks MERGE on top of each user's personal ~/.claude/settings.json,
# which stays fully writable for personal prefs (model, theme, plugins, allow).
#
# Contents:
#   - deny: filesystem-destruction and disk/partition commands (incl. sudo variants)
#   - ask:  git history/remote, NixOS gc/rollback, and system/process commands
#   - PreToolUse hooks (both matcher: "Bash", both fire independently):
#       - blocks the classic self-recursive fork bomb
#       - routes commands through rtk (installed below) to cut token usage;
#         rtk itself defers to Claude's native deny/ask rules on match, so the
#         two hooks don't fight each other
#       - matcher "Read|Edit|Write|Glob|Grep|NotebookEdit": asks before a file
#         tool touches a path outside the project (claude-outside-project-guard.sh);
#         shell commands are not covered
#   - boss-session hooks (bossHook below) on session, prompt, stop,
#     notification, permission, AskUserQuestion/ExitPlanMode, and post-tool
#     events, exec'ing ~/projects/boss/bin/boss-hook when it exists
#
# Deliberately NOT set up via `rtk init -g`: that writes the hook straight into
# ~/.claude/settings.json, which the trimClaudeSettings HM activation
# (dotfiles/bosko/claude-hm/settings.nix) strips clean on every rebuild once this managed file
# exists. Declaring it here is the only form that survives a rebuild.
#
# Also owns bosko's claude-code binary and rtk on every host. The MCP servers
# and their sops secrets are desktop-only — see claude-mcp.nix.
{ pkgs, ... }:

let
  # jq inspects the Bash command and denies the fork bomb pattern
  # `name(){ ... | ... & }; name`. Pinned to the store path so it resolves
  # regardless of the user's PATH. Backslashes are doubled for jq string escaping.
  forkBombGuard = ''
    ${pkgs.jq}/bin/jq -c 'if (.tool_input.command // "") | test("([\\w:]+)\\s*\\(\\)\\s*\\{[^}]*\\|[^}]*&[^}]*\\}\\s*;\\s*\\1") then {hookSpecificOutput:{hookEventName:"PreToolUse",permissionDecision:"deny",permissionDecisionReason:"fork bomb pattern blocked"}} else empty end' 2>/dev/null || true
  '';

  # Boss-session hooks (~/projects/boss): a tiny guard that hands the hook JSON
  # (stdin, kept by exec) to the boss's own script when it exists, so the boss
  # can iterate on its logic without a rebuild. A no-op on hosts/users without
  # the script; the script itself no-ops unless a live boss marker exists.
  bossHook = {
    type = "command";
    command = ''f="$HOME/projects/boss/bin/boss-hook"; [ -x "$f" ] && exec "$f"; exit 0'';
    timeout = 5;
  };
  bossEntry = { hooks = [ bossHook ]; };

  # Asks before a file tool reaches outside the project; the logic and its
  # exemptions live in claude-outside-project-guard.sh. Store-pinned so it
  # resolves regardless of the user's PATH.
  outsideProjectGuard = pkgs.writeShellApplication {
    name = "claude-outside-project-guard";
    runtimeInputs = with pkgs; [
      jq
      coreutils
      git
    ];
    text = builtins.readFile ./claude-outside-project-guard.sh;
  };

  managedSettings = {
    permissions = {
      deny = [
        "Bash(rm -rf /)"
        "Bash(rm -rf /*)"
        "Bash(rm -rf ~)"
        "Bash(rm -rf ~/*)"
        "Bash(rm -rf /home/*)"
        "Bash(shred *)"
        "Bash(wipe *)"
        "Bash(find * -delete*)"
        "Bash(find * -exec rm*)"
        "Bash(dd *)"
        "Bash(mkfs*)"
        "Bash(wipefs*)"
        "Bash(sgdisk*)"
        "Bash(parted*)"
        "Bash(fdisk*)"
        "Bash(cfdisk*)"
        "Bash(cryptsetup luksFormat*)"
        "Bash(sudo rm -rf /)"
        "Bash(sudo rm -rf /*)"
        "Bash(sudo rm -rf ~)"
        "Bash(sudo rm -rf ~/*)"
        "Bash(sudo rm -rf /home/*)"
        "Bash(sudo shred *)"
        "Bash(sudo wipe *)"
        "Bash(sudo find * -delete*)"
        "Bash(sudo find * -exec rm*)"
        "Bash(sudo dd *)"
        "Bash(sudo mkfs*)"
        "Bash(sudo wipefs*)"
        "Bash(sudo sgdisk*)"
        "Bash(sudo parted*)"
        "Bash(sudo fdisk*)"
        "Bash(sudo cfdisk*)"
        "Bash(sudo cryptsetup luksFormat*)"
      ];
      ask = [
        "Bash(git push --force*)"
        "Bash(git push -f*)"
        "Bash(git reset --hard*)"
        "Bash(git clean *)"
        "Bash(git branch -D*)"
        "Bash(nix-collect-garbage*)"
        "Bash(nix-store --gc*)"
        "Bash(nix store delete*)"
        "Bash(nixos-rebuild --rollback*)"
        "Bash(nixos-rebuild * --rollback*)"
        "Bash(shutdown*)"
        "Bash(reboot*)"
        "Bash(poweroff*)"
        "Bash(halt*)"
        "Bash(pkill *)"
        "Bash(kill -9 *)"
        "Bash(chmod -R *)"
        "Bash(chown -R *)"
      ];
    };

    hooks = {
      PreToolUse = [
        {
          matcher = "Bash";
          hooks = [
            {
              type = "command";
              command = forkBombGuard;
              statusMessage = "Checking for fork bomb";
            }
          ];
        }
        {
          matcher = "Bash";
          hooks = [
            {
              type = "command";
              command = "rtk hook claude";
              statusMessage = "Routing through rtk";
            }
          ];
        }
        {
          matcher = "Read|Edit|Write|Glob|Grep|NotebookEdit";
          hooks = [
            {
              type = "command";
              command = "${outsideProjectGuard}/bin/claude-outside-project-guard";
              timeout = 5;
            }
          ];
        }
        {
          matcher = "AskUserQuestion|ExitPlanMode";
          hooks = [ bossHook ];
        }
      ];
      SessionStart = [ bossEntry ];
      SessionEnd = [ bossEntry ];
      UserPromptSubmit = [ bossEntry ];
      Stop = [ bossEntry ];
      Notification = [ bossEntry ];
      PermissionRequest = [ bossEntry ];
      PostToolUse = [ bossEntry ];
    };
  };
in
{
  environment.etc."claude-code/managed-settings.json".text =
    builtins.toJSON managedSettings;

  users.users.bosko.packages = with pkgs; [
    claude-code
    rtk # Claude Code token-optimizing Bash proxy (hook above)
  ];
}
