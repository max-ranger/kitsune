#!/bin/bash
# Shared helper: the run record. Every script the hook wiring names sources it first,
#   source "${BASH_SOURCE[0]%/*}/_ran.sh" 2>/dev/null
# and so leaves the file ran/<script file name> in the state folder, its modification
# time the start. The source line needs a slash in the script's path, so a hand run from
# inside the scripts folder leaves no record (accepted). The state folder is KITSUNE_STATE, else ~/.claude/kitsune, and is
# exported as KITSUNE_STATE_DIR. Builtins only: no process starts once ran/ exists
# (mkdir runs only when it is missing). Prints nothing and leaves no exit code, also
# when the folder cannot be created or written. project-context.sh reads the records.
# The record is written only when it is missing or a plain file that is not a symbolic
# link: a named pipe would block the hook and a link would empty its target. The -L test
# comes first, so a dangling link is refused too. A file swapped in between the test and
# the write is not caught (accepted, rulings).
KITSUNE_STATE_DIR=${KITSUNE_STATE:-${HOME:-}/.claude/kitsune}
export KITSUNE_STATE_DIR
{
  [ -d "$KITSUNE_STATE_DIR/ran" ] || mkdir -p "$KITSUNE_STATE_DIR/ran"
  KITSUNE_RAN_FILE="$KITSUNE_STATE_DIR/ran/${0##*/}"
  if [ ! -L "$KITSUNE_RAN_FILE" ] && { [ -f "$KITSUNE_RAN_FILE" ] || [ ! -e "$KITSUNE_RAN_FILE" ]; }; then
    printf '%s\n' "$$" > "$KITSUNE_RAN_FILE"
  fi
  unset KITSUNE_RAN_FILE
} 2>/dev/null
:
