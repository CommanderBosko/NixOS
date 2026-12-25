#!/usr/bin/env bash
# deploy-state-lib.sh — how a host's running commit relates to a git ref. Shared by
# deploy-state.sh and fleet-status.sh so the two never disagree. SOURCE it (do not
# run it); the git calls work on the current directory, so cd into the repo first.
#
#   ds_classify <rev> <ref_sha>          one word: NO-REVISION, UNKNOWN-COMMIT, LIVE,
#                                        SAME-TREE, BEHIND, AHEAD or DIVERGED
#   ds_host_files <base> <ref> <host>    line 1 "<docs> <others> <mine>", then one line
#                                        per file that can change <host>
# <rev> is nixos-version --configuration-revision (full sha, maybe "-dirty").

# Files that never change a host's closure: docs, CI, project-local skills.
# (.claude/hosts.json is read by Nix, and hosts/**.md are deployed, so neither counts.)
ds_is_docs() {
  case "$1" in
    .claude/hosts.json) return 1 ;;
    README.md|CLAUDE.md|project-state*.md|session-summary*.md|docs/*|.claude/*|.github/*|.gitignore) return 0 ;;
    *) return 1 ;;
  esac
}

ds_classify() {
  local rev="$1" ref="$2" base
  base="${rev%-dirty}"
  if [ -z "$rev" ] || [ "$rev" = unknown ]; then echo NO-REVISION
  elif ! git cat-file -e "$base^{commit}" 2>/dev/null; then echo UNKNOWN-COMMIT
  elif [ "$(git rev-parse "$base^{commit}")" = "$ref" ]; then echo LIVE
  # Same files, other commit (a PR-branch head after its merge or squash). Must come
  # before the ancestor tests: a PR head is an ancestor of its merge commit.
  # Clean builds only: a -dirty build holds edits its commit does not.
  elif [ "$rev" = "$base" ] && [ "$(git rev-parse "$base^{tree}")" = "$(git rev-parse "$ref^{tree}")" ]; then echo SAME-TREE
  elif git merge-base --is-ancestor "$base" "$ref"; then echo BEHIND
  elif git merge-base --is-ancestor "$ref" "$base"; then echo AHEAD
  else echo DIVERGED
  fi
}

# A file counts for <host> unless it is docs/CI/project skills, or belongs to another
# host (hosts/<other>/, secrets/hosts/<other>.*).
ds_host_files() {
  local base="$1" ref="$2" host="$3" f docs=0 others=0
  local mine=()
  while IFS= read -r f; do
    [ -n "$f" ] || continue
    if ds_is_docs "$f"; then docs=$((docs + 1)); continue; fi
    case "$f" in
      "hosts/$host/"*|"secrets/hosts/$host."*) mine+=("$f") ;;
      hosts/*|secrets/hosts/*) others=$((others + 1)) ;;
      *) mine+=("$f") ;;
    esac
  done < <(git diff --name-only "$base" "$ref")
  echo "$docs $others ${#mine[@]}"
  [ "${#mine[@]}" -eq 0 ] || printf '%s\n' "${mine[@]}"
}
