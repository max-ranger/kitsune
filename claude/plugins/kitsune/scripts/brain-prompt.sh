#!/bin/bash
# UserPromptSubmit: the recall (R8), then the router (R20).
# Recall: a prompt of five words or more that is not a slash command brings up to six
# notes found by search on the prompt, each as title, path and up to three matching
# lines. A note injected in this session is not injected again for ten prompts. No model call.
# The block carries the short framing (prompts/framing-short.md), since the session's brief
# already carries the full one.
# The fast index answers first. Basic Memory's own search runs only when the index finds
# nothing or fails, and it is bounded at four seconds so the hook stays under five (R8).
# The fast index applies the floor here only (F1 to F13): a note that holds too little of the
# prompt's weight and has fewer than two of its words in its title or file name is dropped.
source "${BASH_SOURCE[0]%/*}/_ran.sh" 2>/dev/null
source "$(dirname "$0")/_brain.sh"
INPUT=$(cat)
brain_init "$INPUT"
PROMPT=$(printf '%s' "$INPUT" | jq -r '.prompt // empty' 2>/dev/null)

# The prompt counter of this session, counted for every prompt.
COUNT_FILE="$BRAIN_STATE/prompt-$BRAIN_SESSION.count"
N=$(( $(cat "$COUNT_FILE" 2>/dev/null || echo 0) + 1 ))
echo "$N" > "$COUNT_FILE"

RECALL=""
WORDS=$(printf '%s' "$PROMPT" | wc -w | tr -d ' ')
case $PROMPT in
  /*) ;;
  *)
    if [ "$WORDS" -ge 5 ]; then
      SEEN="$BRAIN_STATE/seen-$BRAIN_SESSION.txt"
      # paths injected fewer than ten prompts ago
      RECENT=$(awk -F"\t" -v n="$N" '$1 > n - 10 { print $2 }' "$SEEN" 2>/dev/null | sort -u | jq -R . | jq -sc .)
      HITS=$(brain_recall "$PROMPT" 12 4 floor | jq -c --argjson seen "${RECENT:-[]}" '
        map(select((.file_path | test("^schema/|^README\\.md$")) | not)
            | select(.file_path as $p | $seen | index($p) | not)) | .[:6]' 2>/dev/null)
      if [ -n "$HITS" ] && [ "$HITS" != "[]" ]; then
        RECALL=$(brain_frame "Notes that match the prompt:
$(brain_hits "$HITS")" 5000 framing-short)
        printf '%s' "$HITS" | jq -r --arg n "$N" '.[] | "\($n)\t\(.file_path)"' >> "$SEEN"
      fi
    fi
    ;;
esac

# Router (R20): a prompt of twelve words or more that is not a slash command is read on
# Haiku against the catalogue. One model-invocable skill named with confidence 0.7 or more
# gives one <kitsune_router> line. Anything else, an error or the six-second bound: nothing.
ROUTER=""
case $PROMPT in
  /*) ;;
  *)
    if [ "${KITSUNE_ROUTER:-}" != off ] && [ "$WORDS" -ge 12 ]; then
      IFS=$'\t' read -r PICK WHY < <(brain_route "$PROMPT")
      if [ -n "${PICK:-}" ]; then
        ROUTER="<kitsune_router>Kitsune's router read this prompt against the skill catalogue and suggests invoking $PICK first${WHY:+ ($WHY)}. The user's own words win over this suggestion.</kitsune_router>"
        brain_log "router: $PICK"
      fi
    fi
    ;;
esac

CONTEXT="$RECALL"
[ -n "$ROUTER" ] && CONTEXT="${CONTEXT:+$CONTEXT

}$ROUTER"
brain_inject UserPromptSubmit "$CONTEXT"
exit 0
