#!/bin/bash
# PostToolUseFailure on Bash, Edit, Write and MultiEdit (R9): up to three learnings/ or
# projects/ notes that match the error text, so a known gotcha shows up when it bites.
source "${BASH_SOURCE[0]%/*}/_ran.sh" 2>/dev/null
source "$(dirname "$0")/_brain.sh"
INPUT=$(cat)
brain_init "$INPUT"
ERROR=$(printf '%s' "$INPUT" | jq -r '(.error // .tool_response.error // "") | tostring' 2>/dev/null | head -c 300)
[ -n "$ERROR" ] || exit 0
HITS=$(brain_recall "$ERROR" 12 7)
LIST=$(brain_hits "${HITS:-[]}" '^(learnings|projects)/' 3)
[ -n "$LIST" ] && brain_inject PostToolUseFailure "$(brain_frame "Notes that match this error:
$LIST" 4000)"
exit 0
