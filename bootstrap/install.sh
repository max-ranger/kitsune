#!/bin/bash
# Sets up a macOS (or Linux) machine from this kitsune checkout: Homebrew packages, uv,
# Basic Memory, the kitsune plugin from the checkout, the global Claude config, the git
# defaults, the kitsune git hooks and the brain project. Every step checks first and changes only what differs,
# so a second run prints "nothing to do" for each step.
#
#   bash bootstrap/install.sh               run every step
#   bash bootstrap/install.sh --dry-run     print what each step would do, change nothing
#   bash bootstrap/install.sh --only brain  run one step
#
# Steps: brew uv bm marketplace claude-config settings git git-hooks brain
# The checkout is this script's own parent folder, never a fixed path.
set -u

STEPS="brew uv bm marketplace claude-config settings git git-hooks brain"
DRY=0
ONLY=""
usage() {
  sed -n '2,12p' "$0" | sed 's/^# \{0,1\}//'
}
while [ $# -gt 0 ]; do
  case $1 in
    --dry-run) DRY=1 ;;
    --only)
      ONLY=${2:-}
      case " $STEPS " in *" $ONLY "*) ;; *) echo "install.sh: --only needs one of: $STEPS" >&2; exit 2 ;; esac
      shift ;;
    -h|--help) usage; exit 0 ;;
    *) echo "install.sh: unknown argument $1 (see --help)" >&2; exit 2 ;;
  esac
  shift
done

HERE=$(cd "$(dirname "$0")" && pwd -P)
KITSUNE=$(cd "$HERE/.." && pwd -P)
CLAUDE_HOME="$HOME/.claude"
BM_CONFIG_DIR=${BASIC_MEMORY_CONFIG_DIR:-$HOME/.basic-memory}
RC=0

say() { echo "== $1: $2"; }
# act <step> <what it does> [quiet] <command...>: runs the command, or prints it in a dry
# run. `quiet` drops the command's own output.
act() {
  local step=$1 what=$2 q=0 ok; shift 2
  [ "$1" = quiet ] && { q=1; shift; }
  if [ "$DRY" = 1 ]; then
    say "$step" "would $what: $(printf '%q ' "$@")"
    return 0
  fi
  if [ "$q" = 1 ]; then "$@" >/dev/null; ok=$?; else "$@"; ok=$?; fi
  if [ "$ok" = 0 ]; then say "$step" "$what"; else say "$step" "FAILED to $what"; RC=1; return 1; fi
}
# cp_into <file> <target>: copies one file, making the target's folder first.
cp_into() { mkdir -p "$(dirname "$2")" && cp "$1" "$2"; }
# cp_hook <file> <target>: copies to a dot-named temp file in the target's folder, then moves it
# over the target, so the old file stays when the copy fails. A move replaces a symlink and
# leaves its target as it was. A folder in the target's place is a failed copy. The temp file
# is removed on failure, and the dot name is skipped by the `*` globs of the step. The tools'
# own stderr is dropped: the step names the file itself.
cp_hook() {
  local tmp
  if [ -d "$2" ]; then
    # a link to a folder would take the move into that folder
    if [ -L "$2" ]; then rm -f "$2" 2>/dev/null || return 1; else return 1; fi
  fi
  mkdir -p "$(dirname "$2")" 2>/dev/null || return 1
  tmp=$(mktemp "$(dirname "$2")/.kitsune-hook.XXXXXX" 2>/dev/null) || return 1
  if cp "$1" "$tmp" 2>/dev/null && chmod 755 "$tmp" 2>/dev/null && mv -f "$tmp" "$2" 2>/dev/null; then return 0; fi
  rm -f "$tmp"; return 1
}
find_bm() {
  if [ -x "$HOME/.local/bin/bm" ]; then echo "$HOME/.local/bin/bm"; else command -v bm 2>/dev/null; fi
}

step_brew() {
  if ! command -v brew >/dev/null 2>&1; then
    say brew "nothing to do (Homebrew is not installed, see bootstrap/README.md)"; return
  fi
  if HOMEBREW_NO_AUTO_UPDATE=1 brew bundle check --no-upgrade --file="$HERE/Brewfile" >/dev/null 2>&1; then
    say brew "nothing to do"; return
  fi
  act brew "install the Brewfile" brew bundle --file="$HERE/Brewfile"
}

step_uv() {
  if command -v uv >/dev/null 2>&1; then say uv "nothing to do"; return; fi
  if ! command -v brew >/dev/null 2>&1; then say uv "not installed and no Homebrew: install uv by hand"; RC=1; return; fi
  act uv "install uv" brew install uv
}

step_bm() {
  if [ -n "$(find_bm)" ]; then say bm "nothing to do"; return; fi
  if ! command -v uv >/dev/null 2>&1 && [ "$DRY" = 0 ]; then say bm "uv is missing, run the uv step first"; RC=1; return; fi
  act bm "install Basic Memory" uv tool install basic-memory
}

step_marketplace() {
  local did=0
  if ! command -v claude >/dev/null 2>&1; then
    say marketplace "claude is not installed (curl -fsSL https://claude.ai/install.sh | bash)"; RC=1; return
  fi
  if ! claude plugin marketplace list --json 2>/dev/null | jq -e 'any(.[]; .name == "ranger")' >/dev/null; then
    act marketplace "add this checkout as the ranger marketplace" claude plugin marketplace add "$KITSUNE"; did=1
  fi
  if ! claude plugin list --json 2>/dev/null | jq -e 'any(.[]; .id == "kitsune@ranger" and .scope == "user")' >/dev/null; then
    act marketplace "install kitsune@ranger" claude plugin install kitsune@ranger; did=1
  fi
  [ "$did" = 1 ] || say marketplace "nothing to do"
}

step_claude_config() {
  local src rel dst n=0
  while IFS= read -r src; do
    rel=${src#"$KITSUNE/claude/"}
    dst="$CLAUDE_HOME/$rel"
    cmp -s "$src" "$dst" && continue
    act claude-config "copy $rel to ~/.claude" cp_into "$src" "$dst"
    n=$((n + 1))
  done < <({ echo "$KITSUNE/claude/CLAUDE.md"; find "$KITSUNE/claude/rules" "$KITSUNE/claude/docs" -type f -name '*.md'; } | sort)
  [ "$n" -gt 0 ] || say claude-config "nothing to do"
  # What the live copies load in every session, counted after the copy (in a dry run: as they are now).
  local load
  load=$(bash "$KITSUNE/claude/plugins/kitsune/scripts/instruction-load.sh" "$CLAUDE_HOME" 2>/dev/null | tail -1)
  [ -z "$load" ] || say claude-config "$load"
}

# The repo's settings win, permissions.allow is the union, and a live ranger marketplace
# entry is kept as it is, so a machine that reads the plugin from its checkout keeps doing so.
# Without one, ranger points at this checkout, like the marketplace step.
step_settings() {
  local live="$CLAUDE_HOME/settings.json" repo="$KITSUNE/claude/settings.json" tmp merged
  tmp=$(mktemp "${TMPDIR:-/tmp}/kitsune-settings.XXXXXX") || { RC=1; return; }
  if [ -f "$live" ] && ! jq -e . "$live" >/dev/null 2>&1; then
    say settings "$live is not valid JSON, left alone"; RC=1; rm -f "$tmp"; return
  fi
  merged=$(jq -n --slurpfile repo "$repo" --arg k "$KITSUNE" \
    --argjson live "$( [ -f "$live" ] && cat "$live" || echo '{}')" '
    ($repo[0]) as $r
    | ($live * $r)
    | .permissions.allow = ((($live.permissions.allow // []) + ($r.permissions.allow // [])) | unique)
    | .extraKnownMarketplaces.ranger = ($live.extraKnownMarketplaces.ranger
        // {source: {source: "directory", path: $k}})')
  printf '%s\n' "$merged" > "$tmp"
  if [ -f "$live" ] && [ "$(jq -S . "$live")" = "$(jq -S . "$tmp")" ]; then
    say settings "nothing to do"; rm -f "$tmp"; return
  fi
  diff -u <( [ -f "$live" ] && jq -S . "$live") <(jq -S . "$tmp") | sed '1,2d; s/^/   /'
  act settings "merge claude/settings.json into ~/.claude/settings.json" cp_into "$tmp" "$live"
  rm -f "$tmp"
}

# The default branch for new repos. Identity and SSH signing need the machine's own key
# and stay manual (bootstrap/README.md). bootstrap/git/gitignore is a project template,
# copied into each repo, never a global excludes file: its packages/ and build/ rules
# would hide new files in every monorepo.
step_git() {
  if [ -n "$(git config --global --get init.defaultBranch 2>/dev/null)" ]; then
    say git "nothing to do"
  else
    act git "set init.defaultBranch to main" git config --global init.defaultBranch main
  fi
  [ "$(git config --global --get commit.gpgsign 2>/dev/null)" = true ] \
    || say git "commit signing is not set up, see bootstrap/README.md"
}

# The kitsune git hooks, the secret scan and the push check, for every repo on the machine:
# the plugin's git-hooks folder is copied to ~/.claude/git-hooks and the global
# core.hooksPath points there. The value is the literal ~/.claude/git-hooks, which git
# expands, so no machine path is written. A core.hooksPath that points somewhere else is
# Max's own and is left alone, and kitsune's hooks do not run. ~/.claude/git-hooks is kitsune's
# own folder: a file in it that the plugin's folder does not have is removed and named.
# Run it from the main checkout after a merge: it installs the hooks of the checkout it runs from.
step_git_hooks() {
  local src="$KITSUNE/claude/plugins/kitsune/git-hooks" dst="$CLAUDE_HOME/git-hooks" f name cur n=0 failed=""
  # A link would send the copy and the removal below into another folder.
  if [ -L "$dst" ]; then
    say git-hooks "$dst is a symlink, left alone, so nothing was installed. Replace it with a plain folder and run this step again."
    RC=1; return
  fi
  for f in "$src"/*; do
    name=${f##*/}
    [ -f "$dst/$name" ] && [ ! -L "$dst/$name" ] && cmp -s "$f" "$dst/$name" && [ -x "$dst/$name" ] && continue
    act git-hooks "copy $name to ~/.claude/git-hooks" cp_hook "$f" "$dst/$name" || failed="$failed $name"
    # A dry run does not run cp_hook, so a folder in the hook's place (a link to one is replaced)
    # is counted as the failed copy the real run would make (R35, R87).
    if [ "$DRY" = 1 ] && [ -d "$dst/$name" ] && [ ! -L "$dst/$name" ]; then failed="$failed $name"; fi
    n=$((n + 1))
  done
  # The folder is kitsune's own: a hook file the plugin no longer has would keep running.
  for f in "$dst"/*; do
    { [ -f "$f" ] || [ -L "$f" ]; } || continue
    name=${f##*/}
    [ -e "$src/$name" ] && continue
    # rm's own stderr is dropped: the step's FAILED line names the file
    act git-hooks "remove $name from ~/.claude/git-hooks, the plugin does not have it" rm -f "$f" 2>/dev/null
    n=$((n + 1))
  done
  cur=$(git config --global --get core.hooksPath 2>/dev/null)
  # A folder with a hook file missing would fail every commit, so it is not put in effect.
  if [ -n "$failed" ]; then
    # shellcheck disable=SC2088  # the tilde is meant literally: git expands it
    case $cur in
      '') say git-hooks "could not copy$failed, so the global core.hooksPath was not set. Fix the file in ~/.claude/git-hooks and run this step again." ;;
      '~/.claude/git-hooks'|'~/.claude/git-hooks/'|"$dst"|"$dst/")
        say git-hooks "could not copy$failed, so the global core.hooksPath was left as it was ($cur). Fix the file in ~/.claude/git-hooks and run this step again." ;;
      *) say git-hooks "could not copy$failed, and the global core.hooksPath is $cur, left alone, so kitsune's git hooks do not run. Fix the file in ~/.claude/git-hooks, unset the value (git config --global --unset core.hooksPath) and run this step again." ;;
    esac
    RC=1; return
  fi
  # shellcheck disable=SC2088  # the tilde is meant literally: git expands it
  case $cur in
    '')
      act git-hooks "set the global core.hooksPath to ~/.claude/git-hooks" git config --global core.hooksPath '~/.claude/git-hooks'
      n=$((n + 1)) ;;
    '~/.claude/git-hooks'|'~/.claude/git-hooks/'|"$dst"|"$dst/") ;;
    *)
      say git-hooks "the global core.hooksPath is $cur, left alone, so kitsune's git hooks do not run. Unset it (git config --global --unset core.hooksPath) and run this step again."
      RC=1; n=$((n + 1)) ;;
  esac
  [ "$n" -gt 0 ] || say git-hooks "nothing to do"
}

step_brain() {
  local bm cfg="$BM_CONFIG_DIR/config.json" path did=0
  bm=$(find_bm)
  if [ -z "$bm" ]; then
    if [ "$DRY" = 1 ]; then bm=bm; else say brain "bm is missing, run the bm step first"; RC=1; return; fi
  fi
  path=$(jq -r '.projects.brain.path // empty' "$cfg" 2>/dev/null)
  if [ -z "$path" ]; then
    act brain "register $KITSUNE/brain as the brain project" quiet "$bm" project add brain "$KITSUNE/brain" --default --local || return
    did=1
  elif [ "$(cd "$path" 2>/dev/null && pwd -P)" != "$KITSUNE/brain" ]; then
    say brain "the brain project points at $path, not at $KITSUNE/brain: fix it by hand"; RC=1; return
  fi
  if jq -e '.projects.main' "$cfg" >/dev/null 2>&1; then
    act brain "remove the default project main" quiet "$bm" project remove main --local; did=1
  fi
  if [ -d "$HOME/basic-memory" ] && [ -z "$(ls -A "$HOME/basic-memory")" ]; then
    act brain "remove the empty ~/basic-memory" rmdir "$HOME/basic-memory"; did=1
  fi
  if [ "$did" = 1 ]; then
    act brain "reindex the brain" quiet "$bm" reindex --project brain
  else
    say brain "nothing to do"
  fi
}

[ "$DRY" = 1 ] && echo "Dry run: nothing is changed. Checkout: $KITSUNE"
for s in $STEPS; do
  [ -n "$ONLY" ] && [ "$s" != "$ONLY" ] && continue
  "step_${s//-/_}"
done
exit $RC
