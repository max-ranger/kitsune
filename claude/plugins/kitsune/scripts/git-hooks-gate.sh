#!/bin/bash
# The Claude side of the kitsune git hooks (PreToolUse Bash). The secret scan and the push
# check are git hooks (git-hooks/); this gate asks Max when a command would skip them:
# - a git invocation that sets core.hooksPath for itself (-c, --config-env)
# - git config that writes core.hooksPath, or removes the core section or opens an editor
# - git commit --no-verify / -n, git push --no-verify (any argument, a prefix too: gc_flag_all)
# - a git commit or push behind a command the parser does not read through (GC_VIA: sudo,
#   xargs, timeout), or with HOME, PATH, XDG_CONFIG_HOME or a GIT_ variable outside the pass
#   list set for it (GC_ENV)
# - a git commit or push in a repo where the hooks are not in effect (_git-hooks.sh), or
#   whose repo the command does not name readably (gc_known)
# Every invocation in the command is read. The first ask wins, except that an ask for the flag
# or the config (--no-verify, core.hooksPath) replaces an earlier ask for the repo or its state,
# so the reason names the stronger cause. It never denies.

source "${BASH_SOURCE[0]%/*}/_ran.sh" 2>/dev/null
source "$(dirname "$0")/_parse-input.sh"
source "$(dirname "$0")/_git-cmd.sh"
source "$(dirname "$0")/_git-hooks.sh"
[ -z "$HOOK_COMMAND" ] && exit 0
gc_parse "$HOOK_COMMAND" "$HOOK_CWD"
[ "$GC_N" -gt 0 ] || exit 0

ASK=""; WEAK=0
# ask: the repo is unknown or the hooks are not in effect there. First one wins, a strong ask replaces it.
ask() { [ -n "$ASK" ] || { ASK="$1"; WEAK=1; }; }
# ask_strong: the command skips the hooks itself. First strong ask wins.
ask_strong() { { [ -z "$ASK" ] || [ "$WEAK" = 1 ]; } && { ASK="$1"; WEAK=0; }; }

# git config options, from `git config -h` (git 2.56). Git takes any unique prefix of a long
# option, so a check that only knew exact spellings would miss --unset-a or --rem.
# CFG_VALUE: they take the next word as their value (unless given as --opt=value), as does -f.
# CFG_READONLY: options that never write. A git config that names core.hooksPath and
# holds any option not in this list (known or not, a prefix included) asks.
CFG_VALUE=(--file --blob --type --default)
CFG_READONLY='--global --system --local --worktree -f --file --blob --type --default --get --get-all --get-regexp --get-urlmatch --list -l --show-origin --show-scope --name-only -z --null --includes --no-includes --all --regexp --fixed-value --bool --int --bool-or-int --path --expiry-date --no-type'

# config_words <i>: CFG_OPTS=(the options, value options with their value as one entry,
# --file=x stays as it is) and CFG_WORDS=(every other argument).
config_words() {
  local a skip=0
  CFG_OPTS=(); CFG_WORDS=()
  gc_argv "$1"
  for a in "${GC_ARGV[@]}"; do
    if [ "$skip" = 1 ]; then skip=0; continue; fi
    case $a in
      -f) CFG_OPTS+=("$a"); skip=1 ;;
      --*=*|--) CFG_OPTS+=("$a") ;;
      --*) CFG_OPTS+=("$a"); _gc_is_prefix "$a" "${CFG_VALUE[@]}" && skip=1 ;;
      -?*) CFG_OPTS+=("$a"); case $a in -*f) skip=1 ;; esac ;;
      *) CFG_WORDS+=("$a") ;;
    esac
  done
}

# config_edits_core <i>: the config invocation can change core.hooksPath without naming the
# key: an option that is a prefix of --remove-section or --rename-section (ambiguous ones
# like --re too) or the subcommand remove-section or rename-section, with a word core in any
# case. Or a prefix of --edit, a short cluster with e, or the subcommand edit.
config_edits_core() {
  local a sec=0 w
  config_words "$1"
  for a in "${CFG_OPTS[@]}"; do
    case $a in
      --*) _gc_is_prefix "${a%%=*}" --edit && return 0
           _gc_is_prefix "${a%%=*}" --remove-section --rename-section && sec=1 ;;
      -*e*) return 0 ;;
    esac
  done
  for w in "${CFG_WORDS[@]}"; do
    case $w in edit) return 0 ;; remove-section|rename-section) sec=1 ;; esac
  done
  [ "$sec" = 1 ] || return 1
  for w in "${CFG_WORDS[@]}"; do
    case $w in [Cc][Oo][Rr][Ee]) return 0 ;; esac
  done
  return 1
}

# config_writes_hookspath <i>: the config invocation names core.hooksPath (in any letter case:
# git reads section and key that way) and is not a read. Old-style git config stops reading
# options at the key and takes every word after it as the value (`core.hooksPath --list` writes
# "--list"), so a read is one shape only: the key is the last argument, and every argument
# before it is a CFG_READONLY option, spelled exactly, with its value where it takes one, or
# one subcommand word get. Anything else asks.
config_writes_hookspath() {
  local a k n named=0 skip=0 get=0
  gc_argv "$1"
  for a in "${GC_ARGV[@]}"; do _gc_hookspath "$a" && named=1; done
  [ "$named" = 1 ] || return 1
  n=${#GC_ARGV[@]}
  a=${GC_ARGV[n-1]}
  case $a in *=*) return 0 ;; esac
  _gc_hookspath "$a" || return 0
  for ((k = 0; k < n - 1; k++)); do
    a=${GC_ARGV[k]}
    if [ "$skip" = 1 ]; then skip=0; continue; fi
    case $a in
      get) [ "$get" = 0 ] || return 0; get=1; continue ;;
      -*) case " $CFG_READONLY " in *" ${a%%=*} "*) ;; *) return 0 ;; esac ;;
      *) return 0 ;;
    esac
    case $a in -f|--file|--blob|--type|--default) skip=1 ;; esac
  done
  # the key itself is the value of the option before it: no key is read
  [ "$skip" = 0 ] || return 0
  return 1
}

for ((i = 0; i < GC_N; i++)); do
  if gc_sets_hookspath "$i"; then
    ask_strong "this git command sets core.hooksPath for itself, so the kitsune git hooks (secret scan, push check) may not run. Confirm?"
  fi
  case ${GC_SUB[i]} in
    config)
      config_writes_hookspath "$i" \
        && ask_strong "this git config changes core.hooksPath, which decides whether the kitsune git hooks (secret scan, push check) run. Confirm?"
      config_edits_core "$i" \
        && ask_strong "this git config removes or renames the core section or opens the config in an editor, which can change core.hooksPath and so whether the kitsune git hooks (secret scan, push check) run. Confirm?" ;;
    commit)
      gc_flag_all "$i" n --no-verify \
        && ask_strong "git commit --no-verify skips the git hooks: the kitsune secret scan and the repo's own pre-commit and commit-msg. Confirm?" ;;
    push)
      gc_flag_all "$i" '' --no-verify \
        && ask_strong "git push --no-verify skips the git hooks: the kitsune push check and the repo's own pre-push. Confirm?" ;;
  esac
  case ${GC_SUB[i]} in
    commit|push)
      # Behind a command the parser does not read through, its repo, arguments and environment are not known.
      if gc_via "$i"; then
        ask "this git ${GC_SUB[i]} stands behind ${GC_VIA[i]}, which the gates do not read through, so the gate cannot tell whether the kitsune git hooks (secret scan, push check) run for it. Confirm?"
        continue
      fi
      # Such a variable can point git at another config, repo or hooks folder.
      if gc_env "$i"; then
        ask "this git ${GC_SUB[i]} runs with ${GC_ENV[i]} set, which can change the config, the repo or the hooks git uses, so the gate cannot tell whether the kitsune git hooks (secret scan, push check) run for it. Confirm?"
        continue
      fi
      # A variable or `cd -` hides the repo: the session's repo would be the wrong one to judge.
      if ! gc_known "$i"; then
        ask "this git ${GC_SUB[i]}'s repo could not be read from the command (a variable or cd - on the way to it), so the gate cannot tell whether the kitsune git hooks (secret scan, push check) run there. Confirm?"
        continue
      fi
      gc_opts "$i"
      STATE=$(gh_state "${GC_OPTS[@]}")
      if [ "$STATE" != ok ]; then
        REPO=$(gc_git "$i" rev-parse --show-toplevel 2>/dev/null) || REPO=${GC_DIR[i]}
        ask "$(gh_reason "$STATE" "$REPO" "${GC_OPTS[@]}")"
      fi ;;
  esac
done

if [ -n "$ASK" ]; then
  # exit 0 so Claude Code honors the JSON ask: exit 2 would discard it. jq escapes any path.
  # Without a working jq the ask is a constant that holds no value, so it is valid JSON too.
  OUT=$(jq -nc --arg r "GitHooks: $ASK" '{hookSpecificOutput:{hookEventName:"PreToolUse",permissionDecision:"ask",permissionDecisionReason:$r}}' 2>/dev/null)
  [ -n "$OUT" ] || OUT='{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"ask","permissionDecisionReason":"GitHooks: this command may skip the kitsune git hooks (secret scan, push check) or run where they are not in effect. jq failed, so the exact reason is not shown. Confirm?"}}'
  printf '%s\n' "$OUT"
fi
exit 0
