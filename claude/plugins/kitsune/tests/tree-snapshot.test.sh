#!/bin/bash
# Tests scripts/tree-snapshot.sh against throwaway repos.
#   bash claude/plugins/kitsune/tests/tree-snapshot.test.sh
SCRIPT="$(cd "$(dirname "$0")/../scripts" && pwd)/tree-snapshot.sh"
T=$(mktemp -d "${TMPDIR:-/tmp}/ranger-snapshot.XXXXXX")
trap 'rm -rf "$T"' EXIT
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
PASS=0; FAIL=0
check() {  # check <label> <want> <got>
  if [ "$2" = "$3" ]; then PASS=$((PASS + 1)); else FAIL=$((FAIL + 1)); printf 'FAIL  %s\n  want: %s\n  got:  %s\n' "$1" "$2" "$3"; fi
}
repo() {  # repo <dir>: one commit with kept.txt, gone.txt and a .gitignore that hides *.log
  git init -q -b main "$1"
  ( cd "$1" && printf 'one\n' > kept.txt && printf 'bye\n' > gone.txt && printf '*.log\n' > .gitignore \
    && git add -A && git -c user.name=t -c user.email=t@example.invalid commit -q -m "chore: start" )
}
# What a snapshot must leave alone: the staged entries, HEAD, the status and every file's bytes.
state() { ( cd "$1" && git ls-files -s && git rev-parse HEAD && git status --porcelain && find . -path ./.git -prune -o -type f -print0 | sort -z | xargs -0 cksum ); }

# ── R33: an untracked file is in the snapshot, an ignored file is not ──
R="$T/r1"; repo "$R"
printf 'new\n' > "$R/fresh.txt"; printf 'noise\n' > "$R/debug.log"
id=$(cd "$R" && bash "$SCRIPT"); rc=$?
check "untracked: exit 0" 0 "$rc"
check "untracked: the id is a tree" tree "$(cd "$R" && git cat-file -t "$id" 2>/dev/null)"
check "untracked: the files in it" ".gitignore fresh.txt gone.txt kept.txt" "$(cd "$R" && git ls-tree -r --name-only "$id" | sort | tr '\n' ' ' | sed 's/ $//')"
check "untracked: its bytes are the file's" new "$(cd "$R" && git cat-file -p "$id:fresh.txt")"

# ── R34: the index, HEAD and the files are as before ──
R="$T/r2"; repo "$R"
printf 'two\n' > "$R/kept.txt"; printf 'new\n' > "$R/fresh.txt"; printf 'staged\n' > "$R/staged.txt"
( cd "$R" && git add staged.txt )
before=$(state "$R")
( cd "$R" && bash "$SCRIPT" >/dev/null )
check "untouched: index, HEAD, status and files" "$before" "$(state "$R")"
check "untouched: no index of its own is left" "" "$(ls "$R/.git/ranger" 2>/dev/null)"

# ── R35: an unchanged tree gives the same id ──
a=$(cd "$R" && bash "$SCRIPT"); b=$(cd "$R" && bash "$SCRIPT")
check "unchanged: the same id twice" "$a" "$b"
printf 'three\n' > "$R/kept.txt"
c=$(cd "$R" && bash "$SCRIPT")
check "changed: another id" differs "$([ "$a" = "$c" ] && echo same || echo differs)"

# ── R36: the diff of two ids shows a changed, an added and a deleted file ──
R="$T/r3"; repo "$R"
a=$(cd "$R" && bash "$SCRIPT")
printf 'changed\n' > "$R/kept.txt"; printf 'added\n' > "$R/added.txt"; rm "$R/gone.txt"; printf 'noise\n' > "$R/run.log"
b=$(cd "$R" && bash "$SCRIPT")
check "diff: changed, added and deleted" "A added.txt D gone.txt M kept.txt" "$(cd "$R" && git diff --name-status "$a" "$b" | sort | tr '\t\n' '  ' | sed 's/ $//')"
check "diff: the changed line" "+changed" "$(cd "$R" && git diff "$a" "$b" -- kept.txt | grep '^+[^+]')"

# ── a repo with no commit and no index yet ──
R="$T/r4"; git init -q -b main "$R"; printf 'x\n' > "$R/only.txt"
id=$(cd "$R" && bash "$SCRIPT"); rc=$?
check "no commit yet: exit 0" 0 "$rc"
check "no commit yet: the file is in it" only.txt "$(cd "$R" && git ls-tree -r --name-only "$id")"
check "no commit yet: no real index was made" no "$([ -f "$R/.git/index" ] && echo yes || echo no)"

# ── a linked worktree: its own tree, and the main checkout's index untouched ──
R="$T/r5"; repo "$R"
( cd "$R" && git worktree add -q "$T/w5" -b side )
printf 'side\n' > "$T/w5/side.txt"
before=$(state "$R")
id=$(cd "$T/w5" && bash "$SCRIPT"); rc=$?
check "worktree: exit 0" 0 "$rc"
check "worktree: its new file is in it" side "$(cd "$R" && git cat-file -p "$id:side.txt")"
check "worktree: the main checkout is as before" "$before" "$(state "$R")"

# ── R37: outside a repo, a reason, no id, exit 1 ──
mkdir -p "$T/plain"
out=$(cd "$T/plain" && GIT_CEILING_DIRECTORIES="$T" bash "$SCRIPT" 2>"$T/err"); rc=$?
check "no repo: exit 1" 1 "$rc"
check "no repo: no id" "" "$out"
check "no repo: the reason" "tree-snapshot: not in a git repository" "$(cat "$T/err")"

echo "tree-snapshot: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
