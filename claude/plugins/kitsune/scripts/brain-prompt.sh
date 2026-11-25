#!/bin/bash
# UserPromptSubmit: the recall (R8), then the router (R20).
# Recall: a prompt of five words or more that is not a slash command brings up to six
# notes found by search on the prompt, each as title, path and up to three matching
# lines. A note injected in this session is not injected again for ten prompts. No model call.
# The fast index answers first. Basic Memory's own search runs only when the index finds
# nothing or fails, and it is bounded at four seconds so the hook stays under five (R8).
# The fast index applies the floor here only (F1 to F13): a note that holds too little of the
# prompt's weight and has fewer than two of its words in its title or file name is dropped.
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
$(brain_hits "$HITS")" 5000)
        printf '%s' "$HITS" | jq -r --arg n "$N" '.[] | "\($n)\t\(.file_path)"' >> "$SEEN"
      fi
    fi
    ;;
esac

# Router (R20): a prompt of twelve words or more that is not a slash command is read on
# Haiku against the catalogue. One model-invocable skill named with confidence 0.7 or more
# gives one <kitsune_router> line. Anything else, an error or the six-second bound: nothing.
ROUTER=""
CATALOGUE="$BRAIN_SCRIPTS/../references/catalogue.md"
case $PROMPT in
  /*) ;;
  *)
    if [ "${KITSUNE_ROUTER:-}" != off ] && [ "$WORDS" -ge 12 ] && [ -f "$CATALOGUE" ] \
      && RIN=$(mktemp "${TMPDIR:-/tmp}/kitsune-router.XXXXXX"); then
      { printf '## Catalogue\n\n'; cat "$CATALOGUE"; printf '\n## Prompt\n\n%s\n' "${PROMPT:0:4000}"; } > "$RIN"
      ANSWER=$(brain_model haiku "$BRAIN_PROMPTS/router.md" "$RIN" 6 | brain_json)
      rm -f "$RIN"
      # The skills the model may invoke, by their catalogue name.
      SKILLS=$(awk -F' [|] ' '$2 == "skill" && $3 == "yes" { n = $1; gsub(/^[|] `|`$/, "", n); print n }' "$CATALOGUE")
      IFS=$'\t' read -r PICK WHY < <(printf '%s' "$ANSWER" | jq -r '
        select(type == "object" and ((.confidence | tonumber? // 0) >= 0.7) and (.skill | type == "string"))
        | [(.skill | ltrimstr("/")), ((.why // "") | tostring | gsub("[\\s<>]+"; " ") | .[:200])] | @tsv' 2>/dev/null)
      if [ -n "${PICK:-}" ] && [ "$PICK" != none ]; then
        if ! printf '%s\n' "$SKILLS" | grep -qxF -- "$PICK"; then
          # A bare name counts when exactly one catalogue name ends in :<name>.
          MATCH=$(printf '%s\n' "$SKILLS" | grep -F -- ":$PICK" | awk -v p=":$PICK" 'substr($0, length($0) - length(p) + 1) == p')
          if [ "$(printf '%s' "$MATCH" | grep -c .)" -eq 1 ]; then PICK=$MATCH; else PICK=""; fi
        fi
        if [ -n "$PICK" ]; then
          WHY=$(printf '%s' "${WHY:-}" | sed 's/^ *//; s/ *$//')
          ROUTER="<kitsune_router>Kitsune's router read this prompt against the skill catalogue and suggests invoking $PICK first${WHY:+ ($WHY)}. The user's own words win over this suggestion.</kitsune_router>"
          brain_log "router: $PICK"
        fi
      fi
    fi
    ;;
esac

CONTEXT="$RECALL"
[ -n "$ROUTER" ] && CONTEXT="${CONTEXT:+$CONTEXT

}$ROUTER"
brain_inject UserPromptSubmit "$CONTEXT"
exit 0
