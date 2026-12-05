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
# A command longer than the parser reads (bit 2 of GC_DEEP: the work budget ran out) can hold a push the
# loop above never saw. So its text is matched loosely, per part between ;, &, | and line breaks, once a
# backslash at a line's end has joined it to the next line and each redirect operator with an & (>&, <&,
# &>) is read as a space: the word git (also after a / and with .exe),
# later the word push, then a force spelling the loop also takes (--force as a whole word, a short cluster
# with f, --mirror, a +refspec). Words end at whitespace, quotes, the backtick, parentheses, braces and
# the redirect characters < and > ($(git, `git, -f>/dev/null).
# A force push in a hidden spelling there (g"i"t, --forc) is asked by the git-hooks gate, not denied.
if [ $((GC_DEEP & 2)) -ne 0 ]; then
  B="[[:space:]\"'\`(){}<>]" W="[^[:space:]\"'\`(){}<>]"
  printf '%s\n' "$C" | LC_ALL=C sed -E 's/[<>]&|&>/ /g' \
    | LC_ALL=C awk '{ if (sub(/\\$/, "")) printf "%s ", $0; else print }' \
    | tr ';&|' '\n' \
    | LC_ALL=C grep -qE "(^|$B|/)git(\.[Ee][Xx][Ee])?($B|$B.*$B)push($B|$B.*$B)(--force|--mirror|-[[:alnum:]]*f[[:alnum:]]*|\+$W+)($B|\$)" \
    && deny "force push blocked: this command is longer than the gates read, and its text holds a git push with a force flag. Use --force-with-lease, or put the long script in a file."
fi

# ── rm -rf on broad paths ──
if echo "$C" | grep -qE 'rm[[:space:]]+(-[a-zA-Z]*r[a-zA-Z]*f|-[a-zA-Z]*f[a-zA-Z]*r)[[:space:]]+(/([[:space:]]|$|\*)|~/?(\*|$|[[:space:]])|\$HOME|\.\./\.\.)'; then
  deny "rm -rf on root/home/parent blocked."
fi

# ── Git destructive (ask first) ──
# Each also keeps its loose text match from before the parser: an ask costs one
# confirmation, and the match covers quoted text the parser keeps as data
# (`ssh host 'git reset --hard'`, `watch 'git clean -fd'`). A call behind sudo or
# xargs is read by the parser.
RESET="git reset --hard discards uncommitted work. Confirm?"
CLEAN="git clean -f permanently deletes untracked files. Confirm?"
BRANCH_D="git branch -D force-deletes unmerged branch. Confirm?"
for i in $(gc_find reset); do gc_flag_all "$i" '' --hard && ask "$RESET"; done
for i in $(gc_find clean); do gc_flag_all "$i" f --force && ask "$CLEAN"; done
for i in $(gc_find branch); do
  if gc_flag_all "$i" D || { gc_flag_all "$i" d --delete && gc_flag_all "$i" f --force; }; then ask "$BRANCH_D"; fi
done
echo "$C" | grep -qE 'git[[:space:]]+reset[[:space:]]+--hard' && ask "$RESET"
echo "$C" | grep -qE 'git[[:space:]]+clean[[:space:]]+-[a-zA-Z]*f' && ask "$CLEAN"
echo "$C" | grep -qE 'git[[:space:]]+branch[[:space:]]+-D' && ask "$BRANCH_D"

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
# <project>-<reason or branch slug> (rules/git.md), so the merge cleanup finds it by name: --name on docker run,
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
    ask "docker run without --name gets a made-up name nobody can clean up by. Name it <project>-<reason or branch slug> (rules/git.md). Run it unnamed anyway?"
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
