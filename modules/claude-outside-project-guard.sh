# PreToolUse guard for Claude Code's file tools (Read, Edit, Write, Glob, Grep,
# NotebookEdit), wired in modules/claude-code.nix as claude-outside-project-guard
# (writeShellApplication supplies the shebang, strict mode and PATH).
#
# Stays silent (normal permission flow, i.e. no prompt) for a path inside the
# project, and answers permissionDecision "ask" for anything else, so the user
# gets a permission prompt before Claude touches a file outside the project.
#
#   project root  the git toplevel of the session cwd, else the cwd itself
#   always fine   /tmp, ~/.claude (but not its settings*.json), and read-only
#                 /nix/store (Read, Glob, Grep)
#
# A symlink inside the project that points elsewhere counts as outside (paths are
# resolved with realpath). The /nix/store and ~/.claude exemptions look at the
# path as written instead: on NixOS /etc/* and ~/.claude/skills are symlinks into
# the store, and resolving them first would wave /etc through as "store". Shell commands are NOT covered: a Bash
# command is free text, so only the sandbox could gate those.
# The "always fine" list mirrors the "Stay Inside the Project" rule in
# dotfiles/bosko/claude/skills/claude-rules/assets/rules.md; change both together.

tilde='~' # matched literally below; Claude can pass "~/x" unexpanded
input=$(cat)
tool=$(jq -r '.tool_name // empty' <<<"$input")
cwd=$(jq -r '.cwd // empty' <<<"$input")
path=$(jq -r '.tool_input.file_path // .tool_input.notebook_path // .tool_input.path // empty' <<<"$input")

# Glob can name an absolute directory only inside its pattern: take the part
# before the first glob character, minus a trailing partial component.
if [ -z "$path" ] && [ "$tool" = Glob ]; then
  pat=$(jq -r '.tool_input.pattern // empty' <<<"$input")
  case $pat in
    /* | "$tilde"*)
      path=${pat%%[*?[{]*}
      [[ $path == */ ]] || path=${path%/*}
      path=${path:-/}
      ;;
  esac
fi

# Nothing to judge (Grep/Glob without a path default to the cwd).
[ -n "$cwd" ] && [ -n "$path" ] || exit 0

case $path in
  "$tilde") path=$HOME ;;
  "$tilde/"*) path=$HOME/${path#"$tilde/"} ;;
esac
[[ $path == /* ]] || path=$cwd/$path

lex=$(realpath -m -s -- "$path") # normalised, symlinks not followed
target=$(realpath -m -- "$path")   # symlinks followed
root=$(git -C "$cwd" rev-parse --show-toplevel 2>/dev/null) || root=$cwd
root=$(realpath -m -- "$root")
claude_dir=$(realpath -m -s -- "${HOME:-/nonexistent}/.claude")

within() { [[ $1 == "$2" || $1 == "$2"/* ]]; }

if within "$target" "$root" || within "$target" /tmp; then
  exit 0
fi

if within "$lex" "$claude_dir"; then
  case $lex in
    "$claude_dir"/settings.json | "$claude_dir"/settings.local.json) ;;
    *) exit 0 ;;
  esac
fi

# Read-only store access: a store path named directly, or a project symlink
# (e.g. ./result) that leads into the store.
case $tool in
  Read | Glob | Grep)
    if within "$target" /nix/store && { within "$lex" /nix/store || within "$lex" "$root"; }; then
      exit 0
    fi
    ;;
esac

jq -n --arg r "Outside the project ($root): $target" \
  '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "ask", permissionDecisionReason: $r}}'
