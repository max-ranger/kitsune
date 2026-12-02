#!/bin/bash
# SubagentStart for kitsune: agents (R10): the current repo's project note and the
# learnings/ notes that match the agent's prompt, at most 4,000 characters.
source "${BASH_SOURCE[0]%/*}/_ran.sh" 2>/dev/null
source "$(dirname "$0")/_brain.sh"
INPUT=$(cat)
brain_init "$INPUT"
TEXT=""
PROJECT=$(brain_project_note)
if [ -n "$PROJECT" ]; then
  BODY=$(brain_body "$PROJECT")
  [ "${#BODY}" -gt 2500 ] && BODY="${BODY:0:2500}..."
  TEXT="## Project note: projects/${PROJECT##*/}
$BODY
"
fi
# The brief: SubagentStart carries no prompt (Claude Code 2.1.312 sends only the common
# fields, agent_id and agent_type), so it is the prompt of the last Agent or Task call in the
# parent transcript. A `prompt` field in the input wins when a later version sends one.
PROMPT=$(printf '%s' "$INPUT" | jq -r '.prompt // empty' 2>/dev/null | head -c 2000)
if [ -z "$PROMPT" ]; then
  TRANSCRIPT=$(printf '%s' "$INPUT" | jq -r '.transcript_path // empty' 2>/dev/null)
  if [ -n "$TRANSCRIPT" ] && [ -f "$TRANSCRIPT" ]; then
    # The call whose subagent_type is this agent's type (kitsune:builder or builder), else the last call.
    ATYPE=$(printf '%s' "$INPUT" | jq -r '.agent_type // empty' 2>/dev/null)
    PROMPT=$(tail -n 400 "$TRANSCRIPT" | jq -R -c 'fromjson? | select(type == "object" and .type == "assistant")
        | (.message.content // [])[]? | select(type == "object" and .type == "tool_use" and (.name == "Agent" or .name == "Task"))
        | {t: ((.input.subagent_type // "") | tostring), p: ((.input.prompt // "") | tostring)} | select(.p != "")' 2>/dev/null \
      | jq -rs --arg a "$ATYPE" '(map(select(.t as $t | $t != "" and ($a == $t or ($a | endswith(":" + $t))))) | last) // last | .p // empty' 2>/dev/null | head -c 2000)
  fi
fi
if [ -n "$PROMPT" ]; then
  LIST=$(brain_hits "$(brain_recall "$PROMPT" 12 7)" '^learnings/' 4)
  [ -n "$LIST" ] && TEXT="$TEXT
## Learnings that match the task
$LIST"
fi
[ -n "$TEXT" ] && brain_inject SubagentStart "$(brain_frame "$TEXT" 4000)"
exit 0
