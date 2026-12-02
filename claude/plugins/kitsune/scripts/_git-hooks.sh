#!/bin/bash
# Shared helper: are the kitsune git hooks (the secret scan and the push check, the
# plugin's git-hooks/ folder) in effect in a repo? Used by git-hooks-gate.sh and the
# session start (project-context.sh).
#
#   source "$(dirname "$0")/_git-hooks.sh"
#   state=$(gh_state -C "$repo")             # ok | missing | stale | overridden
#   [ "$state" = ok ] || gh_reason "$state" "$repo" -C "$repo"

_GH_PLUGIN="$(dirname "${BASH_SOURCE[0]}")/../git-hooks"

# gh_state <git option>...: one word for the repo those git options select.
#   ok          the folder git reads hooks from holds every plugin hook file, byte for byte
#               and executable
#               (when the options select no repo yet, `git init` or `git clone` in the same
#               command makes one, so the global core.hooksPath folder is judged instead)
#   missing     that folder has no kitsune pre-commit
#   stale       it has one, but a file differs or is absent
#   overridden  the value of core.hooksPath in effect comes from a scope other than global
#               (the repo's local or worktree config, an include there, the system config)
#               and the state is not ok. A -c core.hooksPath (scope command) never reaches
#               here: the options gh_state gets select the repo only, and the gate asks for
#               the -c itself.
gh_state() {
  local dir f st=ok repo=1 tab=$'\t'
  dir=$(git "$@" rev-parse --path-format=absolute --git-path hooks 2>/dev/null) \
    || { repo=0; dir=$(git config --global --type=path --get core.hooksPath 2>/dev/null); }
  if [ -z "$dir" ] || ! grep -qs '^# kitsune pre-commit' "$dir/pre-commit"; then
    st=missing
  else
    for f in "$_GH_PLUGIN"/*; do
      # git skips a hook file without the executable bit, so such a copy is not in effect
      { cmp -s "$f" "$dir/${f##*/}" && [ -x "$dir/${f##*/}" ]; } || { st=stale; break; }
    done
  fi
  if [ "$st" != ok ] && [ "$repo" = 1 ]; then
    case $(git "$@" config --show-scope --get core.hooksPath 2>/dev/null) in
      ''|global"$tab"*) ;;
      *) st=overridden ;;
    esac
  fi
  echo "$st"
}

# gh_reason <state> <repo> <git option>...: the sentence for a state that is not ok. The git
# options are the ones gh_state got, so an overridden value is read from the same repo (a
# separate --git-dir included). The fix is Max's: the bootstrap step changes the machine's
# global git config, so it never tells the agent to run it.
gh_reason() {
  local st=$1 repo=$2 fix="Max installs them by running bash bootstrap/install.sh --only git-hooks from the main kitsune checkout." sv tab=$'\t'
  shift 2
  case $st in
    missing) echo "The kitsune git hooks (secret scan, push check) are missing in $repo, so its commits and pushes are not checked. $fix" ;;
    stale) echo "The kitsune git hooks in $repo are out of date: they differ from the plugin's git-hooks folder. $fix" ;;
    overridden)
      sv=$(git "$@" config --show-scope --get core.hooksPath 2>/dev/null)
      echo "The kitsune git hooks (secret scan, push check) do not run in $repo: the ${sv%%"$tab"*} config sets core.hooksPath (${sv#*"$tab"}), which the bootstrap step does not change. Max decides whether to remove it." ;;
  esac
}
