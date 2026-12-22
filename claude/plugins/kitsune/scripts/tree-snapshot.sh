#!/bin/bash
# Prints one id for the working tree as it is now: tracked and untracked files, ignored files left out.
# The pipeline takes one before a fix round and one after it, and `git diff <before> <after>` is then
# exactly what the fix round changed, new and deleted files included. Nothing is committed before the
# ship, so there is no commit to compare with, and `git stash create` leaves out untracked files.
#
# It stages into an index of its own under the git folder and removes it on exit. The real index, HEAD
# and the files stay as they are. The id is a tree, so it holds until git prunes loose objects.
# The bytes of every untracked file that is not ignored land in the local object store on the way. No ref names
# them, so no push carries them, and git prunes them with its other loose objects.
#   bash scripts/tree-snapshot.sh        (in the repo; prints the id, exit 0)
set -u
GITDIR=$(git rev-parse --absolute-git-dir 2>/dev/null) || { echo "tree-snapshot: not in a git repository" >&2; exit 1; }
REAL=$(git rev-parse --path-format=absolute --git-path index 2>/dev/null) || { echo "tree-snapshot: cannot find the index" >&2; exit 1; }
mkdir -p "$GITDIR/ranger" || { echo "tree-snapshot: cannot write under $GITDIR" >&2; exit 1; }
IDX="$GITDIR/ranger/snapshot-index.$$"
trap 'rm -f "$IDX" "$IDX.lock"' EXIT
# Start from the real index, so only changed files are hashed again. A repo without one starts empty.
[ -f "$REAL" ] && cp "$REAL" "$IDX"
GIT_INDEX_FILE="$IDX" git -c advice.addEmbeddedRepo=false add -A >/dev/null || { echo "tree-snapshot: git add failed" >&2; exit 1; }
TREE=$(GIT_INDEX_FILE="$IDX" git write-tree) || { echo "tree-snapshot: git write-tree failed" >&2; exit 1; }
printf '%s\n' "$TREE"
