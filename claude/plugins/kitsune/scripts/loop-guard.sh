#!/bin/bash
# Loop guard: deny a subagent's call when its history ends in the same block of one,
# two or three completed calls three times in a row, with the same results each time,
# and the call is the next one of that block. Two modes, one tool call:
#   PreToolUse, `loop-guard.sh check`: denies the next call of a cycle; on allow it
#     notes the call's hash under the tool call's id.
#   PostToolUse and PostToolUseFailure, `loop-guard.sh record`: appends one line, the
#     call's hash and a hash of its result (or error text), to the agent's history.
#     One short append per call, so two calls recorded at once never lose a line.
# Results are compared exactly: only the engine's two timing fields of a response,
# durationMs and totalDurationMs, are dropped, and the text itself is hashed as it is.
# A call without an agent id is a main session's: left alone, no state. Only hashes
# are written. Every path exits 0; a deny is one JSON object on stdout.
source "${BASH_SOURCE[0]%/*}/_ran.sh" 2>/dev/null
INPUT=$(cat)
# a main session leaves here, before any other program starts
case $INPUT in *'"agent_id"'*) ;; *) exit 0 ;; esac

source "$(dirname "$0")/_markers.sh"
# agent id, tool call id and event in one jq run, each reduced to [A-Za-z0-9_-]
IFS=, read -r AID ID EVENT < <(printf '%s' "$INPUT" \
  | _j '[.agent_id, .tool_use_id, .hook_event_name] | map(. // "" | tostring | gsub("[^A-Za-z0-9_-]"; "")) | join(",")')
[ -n "$AID" ] || exit 0
mk_init "$INPUT"
[ -n "$MK_DIR" ] || exit 0
HIST="$MK_DIR/loop-$AID.hist"
# histories of agents idle for a day, and notes of calls that never reported a result
find "$MK_DIR" -maxdepth 1 -name 'loop-*' -mmin +1440 -delete 2>/dev/null

# a git blob hash of stdin; nothing at all for empty input, so an empty step never
# looks like a result
blob_hash() {
  local d
  d=$(tr -d '\r')
  [ -n "$d" ] || return 0
  printf '%s' "$d" | git hash-object --stdin 2>/dev/null
}
# the tool name, a newline, and the input with its keys sorted; for Bash without the
# description the agent gives for the call (another tool's description can be content)
call_hash() {
  printf '%s' "$INPUT" | jq -r -S -c '(.tool_name // "") as $t | $t,
    (.tool_input | if $t == "Bash" and type == "object" then del(.description) else . end)' 2>/dev/null | blob_hash
}

if [ "${1:-}" = check ]; then
  C=$(call_hash)
  [ -n "$C" ] || exit 0
  # only the last nine completed calls matter; a line that is not two hashes of one
  # length, 40 digits or 64 (a repo with SHA-256 object ids), starts the history again
  LAST=$(tail -n 9 "$HIST" 2>/dev/null | tr -d '\r')
  if [ -n "$LAST" ] && printf '%s\n' "$LAST" | grep -qvxE '[0-9a-f]{40} [0-9a-f]{40}|[0-9a-f]{64} [0-9a-f]{64}'; then
    : > "$HIST" 2>/dev/null; LAST=""
  fi
  # for each cycle length the history ends in, the next call of that cycle: the call
  # hash of the first line of the last block, when the last three blocks are equal
  NEXT=$(printf '%s' "$LAST" | awk '{ l[NR] = $0 } END {
    for (k = 1; k <= 3; k++) {
      if (NR < 3 * k) continue
      b1 = ""; b2 = ""; b3 = ""
      for (j = 1; j <= k; j++) { b1 = b1 l[NR - k + j] ";"; b2 = b2 l[NR - 2 * k + j] ";"; b3 = b3 l[NR - 3 * k + j] ";" }
      if (b1 == b2 && b2 == b3) { split(l[NR - k + 1], f, " "); print f[1] }
    }
  }')
  if printf '%s\n' "$NEXT" | grep -qxF "$C"; then
    TOOL=$(printf '%s' "$INPUT" | _j '.tool_name // "tool"')
    # a blocking wait on a background task is a bounded wait already: never denied,
    # but recorded like any call
    if [ "$TOOL" != TaskOutput ]; then
      jq -nc --arg t "$TOOL" '{hookSpecificOutput:{hookEventName:"PreToolUse",permissionDecision:"deny",
        permissionDecisionReason:("Loop guard: " + $t + " is denied. The same call, or the same round of calls, came back with the same result three times in a row. Change the call, or change something first, or record a blocker and go on to the next step. If you are waiting for something to change, wait inside one command with a bound (a loop with a sleep and a limit), and do not repeat the call.")}}'
      exit 0
    fi
  fi
  [ -n "$ID" ] && printf '%s\n' "$C" > "$MK_DIR/loop-call-$ID" 2>/dev/null
  exit 0
fi

[ "${1:-}" = record ] || exit 0
# a result the guard could not read is unique to its call, so it ends a cycle and
# never equals another result
unreadable() { R=$(printf 'unreadable %s' "${ID:-$$-$RANDOM}" | blob_hash); }
R=""
if [ "$EVENT" = PostToolUseFailure ]; then
  # the error text as a JSON string, so every character of it is kept as it is; the
  # guard's own deny prints nothing, and an empty error text is a fixed marker
  if ERR=$(printf '%s' "$INPUT" | jq -c '.error // "" | tostring
      | if startswith("Loop guard:") then empty
        elif gsub("\\s"; "") == "" then "loop-guard:empty-error" else . end' 2>/dev/null); then
    # the guard's own deny, reported as a failure, must not end the cycle it answers
    [ -n "$ERR" ] || exit 0
    R=$(printf '%s' "$ERR" | blob_hash)
  fi
# a report with no result field at all is unreadable too: it must not hash like a null result
elif J=$(printf '%s' "$INPUT" | jq -S -c 'if has("tool_response") then .tool_response else error("no result") end
    | walk(if type == "object" then del(.durationMs, .totalDurationMs) else . end)' 2>/dev/null); then
  R=$(printf '%s' "$J" | blob_hash)
fi
[ -n "$R" ] || unreadable
[ -n "$R" ] || exit 0
C=""
if [ -n "$ID" ] && [ -f "$MK_DIR/loop-call-$ID" ]; then
  C=$(tr -cd '0-9a-f' < "$MK_DIR/loop-call-$ID"); rm -f "$MK_DIR/loop-call-$ID"
fi
[ -n "$C" ] || C=$(call_hash)
# a call the guard could not read is unique too: the completed call still enters the
# history and ends a cycle, and it is never the next call of one
[ -n "$C" ] || C=$(printf 'unreadable call %s' "${ID:-$$-$RANDOM}" | blob_hash)
[ -n "$C" ] || exit 0
# one short line in one append: no read, so a call recorded at the same moment keeps
# its line too
printf '%s %s\n' "$C" "$R" >> "$HIST" 2>/dev/null
exit 0
