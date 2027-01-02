#!/bin/bash
# Blocks dangerous shell commands (PreToolUse Bash).

source "${BASH_SOURCE[0]%/*}/_ran.sh" 2>/dev/null
source "$(dirname "$0")/_parse-input.sh"
source "$(dirname "$0")/_git-cmd.sh"
[ -z "$HOOK_COMMAND" ] && exit 0

emit() {
  local decision="$1" reason="$2"
  reason=${reason//\\/\\\\}
  reason=${reason//\"/\\\"}
  printf '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"%s","permissionDecisionReason":"%s"}}\n' "$decision" "$reason"
  # exit 0 so Claude Code honors the JSON permissionDecision (allow/ask/deny).
  # exit 2 would force a hard block and read stderr (empty here) instead,
  # silently swallowing every ask/deny — which is the bug this replaces.
  exit 0
}
deny() { emit deny "DANGER: $1"; }
# An ask waits until every check has run, so a deny later in the command still wins.
ASK=""
ask()  { [ -n "$ASK" ] || ASK="$1"; }

C="$HOOK_COMMAND"
# Every git invocation in the command, with the repo it targets (git -C, cd …&&).
gc_parse "$C" "$HOOK_CWD"
# The command without the heredoc bodies no shell reads (a python script): what the text
# matches for git's destructive commands read. Every other check reads the whole command.
gc_loose "$C"
T=$GC_LOOSE

# ── Git push protections ──
# A bare force push is denied. A push to main is asked in a repo without a develop branch. In a repo with one,
# the kitsune pre-push git hook refuses it (git-hooks/pre-push), as it refuses a branch name the app generated,
# so this gate leaves both to the hook, which sees the real refs.
# The same lookup as the hook: a local develop, or develop on any remote.
uses_develop() { gc_git "$1" show-ref --verify --quiet refs/heads/develop || [ -n "$(gc_git "$1" for-each-ref --count=1 'refs/remotes/*/develop' 2>/dev/null)" ]; }
for i in $(gc_find push); do
  # refspecs: the arguments that are neither options nor option values, after the
  # remote (which --repo names instead)
  gc_argv "$i"; POS=(); SKIP=0; REPO=0
  for a in "${GC_ARGV[@]}"; do
    if [ "$SKIP" = 1 ]; then SKIP=0
    else
      case $a in
        --repo) SKIP=1; REPO=1 ;;
        --repo=*) REPO=1 ;;
        -o|--push-option|--receive-pack|--exec) SKIP=1 ;;
        -*) ;;
        *) POS+=("$a") ;;
      esac
    fi
  done
  [ "$REPO" = 1 ] || POS=("${POS[@]:1}")
  FORCE=0; TO_MAIN=0; CURRENT=0
  # gc_flag_all where a found flag is stricter (past `--`, `-o -- --force`), gc_flag where it relaxes.
  # -f or --force overwrites without the lease check even next to --force-with-lease (measured with
  # git 2.56, in either order), so it is denied whatever else the push holds. So are +refspec and --mirror.
  gc_flag_all "$i" f --force && FORCE=1
  gc_flag_all "$i" '' --mirror && FORCE=1            # force-updates and deletes remote refs
  gc_flag_all "$i" '' --all --branches && TO_MAIN=1  # every branch, main included
  # nothing named (no refspec, no --all/--mirror/--tags): pushes the current branch
  [ ${#POS[@]} -eq 0 ] && ! gc_flag "$i" '' --all --branches --mirror --tags && CURRENT=1
  for r in "${POS[@]}"; do
    case $r in +*) FORCE=1; r=${r#+} ;; esac       # +refspec force-pushes that ref
    case $r in :*) continue ;; esac                 # an empty source deletes the remote ref
    r=${r##*:}; r=${r#refs/heads/}
    case $r in main|master) TO_MAIN=1 ;; HEAD) CURRENT=1 ;; esac
  done
  [ "$FORCE" = 1 ] && deny "force push blocked. Use --force-with-lease."
  # A variable or `cd -` hides the repo: the session's repo would be the wrong one to judge (ask or allow by
  # accident), so the push is asked.
  if ! gc_known "$i" && { [ "$TO_MAIN" = 1 ] || [ "$CURRENT" = 1 ]; }; then
    ask "this push's repo is not known before it runs (a variable or cd - on the way to it), so its develop branch cannot be checked. A repo with develop takes main only through release PRs. Confirm the push?"
    continue
  fi
  if [ "$TO_MAIN" = 1 ] && ! uses_develop "$i"; then
    ask "pushing to main/master. Fine for personal repos; use a branch + PR for shared/client repos. Confirm?"
  fi
  if [ "$CURRENT" = 1 ]; then
    CB=$(gc_git "$i" branch --show-current 2>/dev/null)
    if { [ "$CB" = "main" ] || [ "$CB" = "master" ]; } && ! uses_develop "$i"; then
      ask "you are on $CB. Confirm push?"
    fi
  fi
done

# ── rm -rf on broad paths ──
if echo "$C" | grep -qE 'rm[[:space:]]+(-[a-zA-Z]*r[a-zA-Z]*f|-[a-zA-Z]*f[a-zA-Z]*r)[[:space:]]+(/([[:space:]]|$|\*)|~/?(\*|$|[[:space:]])|\$HOME|\.\./\.\.)'; then
  deny "rm -rf on root/home/parent blocked."
fi

# ── Git destructive (ask first) ──
# Each also keeps its loose text match from before the parser: an ask costs one
# confirmation, and the match covers quoted text the parser keeps as data
# (`ssh host 'git reset --hard'`, `watch 'git clean -fd'`). It reads T, so not a python
# script in a heredoc: in two months of sessions every ask on such a body was a mention, none a command.
RESET="git reset --hard discards uncommitted work. Confirm?"
CLEAN="git clean -f permanently deletes untracked files. Confirm?"
BRANCH_D="git branch -D on main, master or develop, or on a name that is not readable before it runs (a variable, a substitution, xargs). Confirm?"
BRANCH_D_TEXT='git[[:space:]]+branch[[:space:]]+-D'
# A forced branch delete passes when every name it gives is a plain word and none is main, master or develop.
# It asks for those three, alone or as the last part of a name (origin/main), in any case (on macOS
# `git branch -D MAIN` deletes main, tried with git 2.56), for a
# name that is not a plain word (a variable, a substitution, a glob), for no name at all and behind a command
# the parser does not read through (xargs, sudo): there the names that decide are not known.
branch_d_names_ask() {                       # the words after `branch`, flags included
  local a n=0
  for a in "$@"; do
    case $a in
      -*) continue ;;
      *[!A-Za-z0-9._/+@-]*) return 0 ;;
    esac
    case ${a##*/} in                         # origin/main too: -r deletes the tracking ref
      [Mm][Aa][Ii][Nn]|[Mm][Aa][Ss][Tt][Ee][Rr]|[Dd][Ee][Vv][Ee][Ll][Oo][Pp]) return 0 ;;
    esac
    n=$((n + 1))
  done
  [ "$n" -eq 0 ]
}
branch_d_asks() {
  gc_via "$1" && return 0
  gc_argv "$1"
  branch_d_names_ask "${GC_ARGV[@]}"
}
# The same test for `git branch -D` in text the parser keeps as data (`ssh host 'git branch -D main'`, but also
# a test input, a heredoc or a title that only mention it). The words that decide are the ones behind each
# match, up to the first quote or the end of the line. A word with any other character asks, as above, and so
# does a quote with more of a word behind it (ma"in"): only a blank, the end or one of })],;|& may follow it.
# It runs once grep found a match, and asks when it can read none itself.
branch_d_text_asks() {
  local line rest names words found=0 re="$BRANCH_D_TEXT(.*)"
  while IFS= read -r line; do
    rest=$line
    while [[ $rest =~ $re ]]; do
      found=1
      rest=${BASH_REMATCH[1]}
      names=${rest%%[\'\"]*}
      case ${rest:${#names}+1:1} in
        ''|[[:space:]]|[\}\)\],\;\|\&]) ;;
        *) return 0 ;;
      esac
      read -r -a words <<< "-D$names"
      branch_d_names_ask "${words[@]}" && return 0
    done
  done <<< "$T"
  [ "$found" = 0 ]
}
for i in $(gc_find reset); do gc_flag_all "$i" '' --hard && ask "$RESET"; done
for i in $(gc_find clean); do gc_flag_all "$i" f --force && ask "$CLEAN"; done
FORCED=0
for i in $(gc_find branch); do
  if gc_flag_all "$i" D || { gc_flag_all "$i" d --delete && gc_flag_all "$i" f --force; }; then
    FORCED=1
    branch_d_asks "$i" && ask "$BRANCH_D"
  fi
done
echo "$T" | grep -qE 'git[[:space:]]+reset[[:space:]]+--hard' && ask "$RESET"
echo "$T" | grep -qE 'git[[:space:]]+clean[[:space:]]+-[a-zA-Z]*f' && ask "$CLEAN"
# The loose match stays for a command in which the parser read no forced delete of its own, so quoted text
# (`ssh host 'git branch -D main'`) asks as before. Where it read one, the names decided above.
[ "$FORCED" = 0 ] && echo "$T" | grep -qE "$BRANCH_D_TEXT" && branch_d_text_asks && ask "$BRANCH_D"

# ── SQL destructive ──
echo "$C" | grep -qiE 'DROP[[:space:]]+(TABLE|DATABASE|SCHEMA)[[:space:]]' && deny "DROP TABLE/DATABASE/SCHEMA blocked."
echo "$C" | grep -qiE 'TRUNCATE[[:space:]]+TABLE' && deny "TRUNCATE TABLE blocked."
if echo "$C" | grep -qiE 'DELETE[[:space:]]+FROM[[:space:]]+[a-zA-Z_.]+[[:space:]]*($|;)' && ! echo "$C" | grep -qiE 'WHERE'; then
  deny "DELETE FROM without WHERE blocked."
fi

# ── System / disk ──
echo "$C" | grep -qE '(mkfs|dd[[:space:]]+if=|>[[:space:]]*/dev/sd|>[[:space:]]*/dev/nvme)' && deny "destructive disk op blocked."
echo "$C" | grep -qE '(curl|wget)[[:space:]][^|]*\|[[:space:]]*(sudo[[:space:]]+)?(bash|sh|zsh)([[:space:]]|$)' && ask "pipe-to-shell. Confirm the source is trusted (e.g. a known install script)?"
echo "$C" | grep -qE 'chmod[[:space:]]+(-R[[:space:]]+)?777' && ask "chmod 777 gives world write+exec. Confirm?"

# ── Containers without a name (ask first) ──
# Loose text matches like the git asks above, per command segment. A container a session starts is named
# <project>-<reason or branch slug> (rules/git.md), so nobody has to guess what it is. The merge cleanup goes by the compose project or the kitsune.cleanup label: --name on docker run,
# -p or --project-name before the subcommand on docker compose, or name: in a compose file the segment names
# (-f, any of them) or the default one in its directory. SEGDIR follows a `cd <dir>` segment earlier in the command.
compose_named() {
  local f files
  echo "$C" | grep -q 'COMPOSE_PROJECT_NAME=' && return 0
  files=$(echo "$1" | grep -oE '(^|[[:space:]])(-f|--file)[[:space:]=]+["'"'"']?[^"'"'"'[:space:]]+' | sed -E 's/^[[:space:]]*(-f|--file)[[:space:]=]+["'"'"']?//')
  [ -n "$files" ] || files=$(cd "$SEGDIR" 2>/dev/null && ls compose.yaml compose.yml docker-compose.yaml docker-compose.yml 2>/dev/null)
  while IFS= read -r f; do
    [ -n "$f" ] || continue
    case $f in /*) ;; *) f="$SEGDIR/$f" ;; esac
    [ -f "$f" ] && grep -qE '^name:[[:space:]]*[^[:space:]]' "$f" && return 0
  done <<< "$files"
  return 1
}
SEGDIR=$HOOK_CWD
while IFS= read -r seg; do
  # A part with neither text changes no SEGDIR and asks for nothing, so it starts no process.
  case $seg in *cd*|*docker*) ;; *) continue ;; esac
  d=$(echo "$seg" | sed -nE 's/^[[:space:]]*cd[[:space:]]+["'"'"']?([^"'"'"'[:space:]]+).*/\1/p')
  case $d in '') ;; /*) SEGDIR=$d ;; *) SEGDIR="$SEGDIR/$d" ;; esac
  if echo "$seg" | grep -qE '(^|[[:space:]])docker[[:space:]]+(container[[:space:]]+)?run([[:space:]]|$)' \
     && ! echo "$seg" | grep -qE -- '--name([[:space:]=]|$)'; then
    ask "docker run without --name gets a made-up name nobody can clean up by. Name it <project>-<reason or branch slug>, and for one branch add --label kitsune.cleanup=<project>-<branch slug> (rules/git.md). Run it unnamed anyway?"
  fi
  if echo "$seg" | grep -qE '(^|[[:space:]])docker([[:space:]]+compose|-compose)[[:space:]]+([^[:space:]].*[[:space:]]+)?(up|run)([[:space:]]|$)'; then
    opts=${seg%% up*}; opts=${opts%% run*}             # the global options, before the subcommand
    if ! echo "$opts" | grep -qE '(^|[[:space:]])(-p|--project-name)([[:space:]=]|$)' && ! compose_named "$seg"; then
      ask "docker compose without a project name names its containers after the folder. Pass -p <project>-<reason or branch slug> or set name: in the compose file (rules/git.md). Run it as is?"
    fi
  fi
done < <(echo "$C" | tr ';&|' '\n')

# ── Accidental publishing ──
echo "$C" | grep -qE '(^|[;&|])[[:space:]]*(npm|yarn|pnpm|bun)[[:space:]]+publish' && deny "package publish blocked. Use CI."
echo "$C" | grep -qE '(^|[;&|])[[:space:]]*cargo[[:space:]]+publish' && deny "cargo publish blocked. Use CI."

[ -n "$ASK" ] && emit ask "DANGER: $ASK"
exit 0
