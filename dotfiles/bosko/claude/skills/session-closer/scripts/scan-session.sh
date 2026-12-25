#!/usr/bin/env bash
# Mechanical scan helpers for the session-closer skill.
# Usage:
#   scan-session.sh git-changes [repo-root]     — gh auth preflight + baseline commit + diff/status/stat
#   scan-session.sh transcript [project-dir]    — JSONL since session-closer's last run
#                                                  (all sessions since then), user+assistant turns,
#                                                  harness noise filtered (extract-transcript.py).
#                                                  project-dir: the repo root or its
#                                                  ~/.claude/projects/<slug> transcript dir.
#                                                  FULL=1 / TRANSCRIPT_MAX_CHARS=<n> set the size cap.
set -uo pipefail

MODE="${1:-}"

# An invalid gh token only shows up at the very end (the PR step of the push), so check it first.
# Reports, never fails the scan.
gh_preflight() {
  local url out
  echo "--- gh auth preflight ---"
  url="$(git remote get-url origin 2>/dev/null)" || { echo "skipped: no origin remote"; return 0; }
  case "$url" in
    *github.com*) ;;
    *) echo "skipped: origin is not on github.com"; return 0 ;;
  esac
  if ! command -v gh >/dev/null 2>&1; then
    echo "GH AUTH FAILED: gh is not on PATH, so no PR can be opened"
  elif out="$(timeout 30 gh auth status --hostname github.com 2>&1)"; then
    echo "ok: gh is authenticated for github.com"
  else
    echo "GH AUTH FAILED: no PR can be opened until this is fixed (gh auth login -h github.com)"
    grep -vi 'token.*:' <<<"$out"
  fi
  return 0
}

case "$MODE" in
  git-changes)
    ROOT="${2:-.}"
    cd "$ROOT" || { echo "no such repo root: $ROOT" >&2; exit 1; }

    gh_preflight

    # No --all here: it pulls in stash entries (refs/stash shows up as "WIP on
    # main:"/"index on main:" commits) and other branches' unrelated history,
    # flooding the range with noise that has nothing to do with this session.
    BASELINE="$(git log --oneline | grep "chore(session):" | head -1 | cut -d' ' -f1)"
    if [ -z "$BASELINE" ]; then
      echo "--- no prior chore(session) commit found; falling back to --since=midnight ---"
      echo "--- commits since midnight ---"
      git log --oneline --since='midnight'
    else
      echo "--- baseline: $BASELINE ---"
      echo "--- commits since baseline ---"
      git log --oneline "$BASELINE"..HEAD
    fi

    echo "--- diff vs origin/main (unpushed) ---"
    git diff origin/main...HEAD

    echo "--- git status ---"
    git status

    if [ -n "$BASELINE" ]; then
      echo "--- stat since baseline ---"
      git log --stat "$BASELINE"..HEAD
    fi
    ;;

  transcript)
    ARG="${2:-$(pwd)}"
    SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
    LIB_DIR="$(cd "$SCRIPT_DIR/../../lib" && pwd)"
    if [ ! -d "$ARG" ]; then
      echo "no such directory: $ARG (pass the repo root or its ~/.claude/projects/<slug> dir)" >&2
      exit 1
    fi
    ABS="$(cd "$ARG" && pwd -P)"
    PROJECTS="$(cd "$HOME/.claude/projects" 2>/dev/null && pwd -P)"
    if [ -n "$PROJECTS" ] && [[ "$ABS" == "$PROJECTS"/* ]]; then
      # Given the transcript dir itself: its bare slug works as the project dir in the lib
      # helpers (find-transcript-dir.sh maps a slash-free name to ~/.claude/projects/<name>).
      PROJECT_DIR="${ABS#"$PROJECTS"/}"
      PROJECT_DIR="${PROJECT_DIR%%/*}"
    else
      PROJECT_DIR="$(cd "$ARG" && pwd)"
    fi
    DIR="$("$LIB_DIR/find-transcript-dir.sh" "$PROJECT_DIR")" || exit 1

    # Scope to every transcript touched since session-closer's own last run,
    # so a close spanning several unclosed sessions reads all of them, not
    # just the single most-recently-modified file.
    CUTOFF="$("$LIB_DIR/find-last-skill-invocation.sh" session-closer "$PROJECT_DIR" 2>/dev/null)"

    if [ -n "$CUTOFF" ]; then
      echo "--- transcripts since last session-closer run ($CUTOFF) ---"
      FILES="$("$LIB_DIR/list-transcripts-since.sh" "$CUTOFF" "$PROJECT_DIR")"
    else
      echo "--- no prior session-closer run found; using latest transcript only ---"
      FILES="$(cd "$DIR" && ls -t -- *.jsonl 2>/dev/null | head -1)"
    fi

    if [ -z "$FILES" ]; then
      echo "no transcript found under $DIR" >&2
      exit 1
    fi

    PATHS=()
    while IFS= read -r FN; do
      [ -n "$FN" ] && PATHS+=("$DIR/$FN")
    done <<< "$FILES"

    python3 -I "$SCRIPT_DIR/extract-transcript.py" "${PATHS[@]}"
    ;;

  *)
    echo "usage: scan-session.sh {git-changes [repo-root]|transcript [project-dir]}" >&2
    exit 1
    ;;
esac
