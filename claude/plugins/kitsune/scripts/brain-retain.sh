#!/bin/bash
# Stop (async) and PreCompact: the retain (R13 to R16). Reads the transcript since the
# last retain, extracts the facts worth keeping (Sonnet), searches the brain per fact,
# triages each against the matching notes (Sonnet) and applies the answer as bm edits
# and writes. Appends the session note. Logs everything to brain/.kitsune/retain.log.
#   Stop: runs when the transcript grew by 40 lines, or by 10 lines and ten minutes passed.
#   PreCompact: the short form. Extraction and the session note only, the facts are
#     queued in `pending` for the next Stop run to triage first.
#   --force: skips the debounce (tests, the verifier).
# A path from the model is used only as a Basic Memory identifier, never as a file path.
source "$(dirname "$0")/_brain.sh"
INPUT=$(cat)
brain_init "$INPUT"
FORCE=0; [ "${1:-}" = --force ] && FORCE=1
TRANSCRIPT=$(printf '%s' "$INPUT" | jq -r '.transcript_path // empty' 2>/dev/null)
if [ -z "$TRANSCRIPT" ] || [ ! -f "$TRANSCRIPT" ]; then brain_log "retain: no transcript"; exit 0; fi

LOCK="$BRAIN_STATE/lock-$BRAIN_SESSION"
# A lock older than 15 minutes is left over from a run that was killed.
find "$LOCK" -maxdepth 0 -mmin +15 -exec rmdir {} \; 2>/dev/null
mkdir "$LOCK" 2>/dev/null || exit 0
WORK=$(mktemp -d "${TMPDIR:-/tmp}/kitsune-retain.XXXXXX") || { rmdir "$LOCK"; exit 0; }
trap 'rmdir "$LOCK" 2>/dev/null; rm -rf "$WORK"' EXIT

STATEF="$BRAIN_STATE/retain-$BRAIN_SESSION.json"
STATE=$(jq -c 'select(type == "object")' "$STATEF" 2>/dev/null)
[ -n "$STATE" ] || STATE='{"offset":0,"at":0,"pending":[]}'
OFFSET=$(printf '%s' "$STATE" | jq -r '.offset // 0')
AT=$(printf '%s' "$STATE" | jq -r '.at // 0')
PENDING=$(printf '%s' "$STATE" | jq -c '.pending // [] | if type == "array" then . else [] end')
TOTAL=$(wc -l < "$TRANSCRIPT" | tr -d ' ')
[ "$OFFSET" -le "$TOTAL" ] 2>/dev/null || OFFSET=0
NEW=$((TOTAL - OFFSET))
NOW=$(date +%s)
DATE=$(date +%F)
SHORT=0; [ "$BRAIN_EVENT" = PreCompact ] && SHORT=1
MODE=full; [ "$SHORT" = 1 ] && MODE=short
SID8=${BRAIN_SESSION:0:8}
SOURCE="session $SID8, $DATE"

if [ "$FORCE" = 0 ] && [ "$SHORT" = 0 ]; then
  [ "$NEW" -ge 40 ] || { [ "$NEW" -ge 10 ] && [ $((NOW - AT)) -ge 600 ]; } || exit 0
fi
[ "$NEW" -gt 0 ] || { [ "$SHORT" = 0 ] && [ "$PENDING" != "[]" ]; } || exit 0

# merge_cap <pending-json> <new-json>: sets MERGED to the two queues joined, at most 30 facts.
# The oldest facts over the cap are dropped and logged.
merge_cap() {
  MERGED=$(jq -c --argjson n "$2" '. + $n' <<< "$1")
  if [ "$(jq length <<< "$MERGED")" -gt 30 ]; then
    DROPPED=$(jq -c --argjson m "$MERGED" '. + [$m[:($m | length - 30)][] | {reason: "pending queue over 30 facts, oldest dropped", fact: .}]' <<< "$DROPPED")
    MERGED=$(jq -c '.[-30:]' <<< "$MERGED")
  fi
}
save_state() { # save_state <offset> <pending-json>
  jq -nc --argjson o "$1" --argjson a "$NOW" --argjson p "$2" '{offset:$o,at:$a,pending:$p}' > "$STATEF"
}
ERRORS='[]'; DROPPED='[]'; OPS_LOG='[]'; VERDICTS='[]'; FACTS='[]'
err() { ERRORS=$(jq -c --arg e "$1" '. + [$e]' <<< "$ERRORS"); }
log_run() {
  jq -nc --arg s "$BRAIN_SESSION" --arg ev "$BRAIN_EVENT" --arg m "$MODE" --argjson n "$NEW" \
    --argjson sk "${SKIPPED:-0}" --argjson f "$FACTS" --argjson v "$VERDICTS" --argjson o "$OPS_LOG" \
    --argjson d "$DROPPED" --argjson e "$ERRORS" \
    '{at:(now|todate),session:$s,event:$ev,mode:$m,lines:$n,skipped:$sk,facts:$f,verdicts:$v,ops:$o,dropped:$d,errors:$e}' \
    >> "$BRAIN_STATE/retain.log"
  # A note written through bm is already indexed: it must not count as a hand edit at the next
  # start. The marker moves only when every operation succeeded and no other note is newer
  # than it, so a hand edit made earlier still triggers the reindex.
  local mark="$BRAIN_STATE/last-reindex" f hand=0 wrote
  if [ "$OPS_LOG" != '[]' ] && [ -f "$mark" ] && jq -e 'all(.[]; .result == "ok")' <<< "$OPS_LOG" >/dev/null 2>&1; then
    wrote=$(jq -r '.[].path' <<< "$OPS_LOG")
    while IFS= read -r f; do
      printf '%s\n' "$wrote" | grep -qxF -- "${f#"$BRAIN_DIR"/}" || { hand=1; break; }
    done < <(find "$BRAIN_DIR" -name '*.md' -type f -newer "$mark" -not -path '*/.kitsune/*' 2>/dev/null)
    [ "$hand" = 0 ] && touch "$mark"
  fi
  write_pane_state
  return 0
}
# state.json for the pane (R23): written by every run that reaches log_run, so the pane shows
# the last run, also a PreCompact run, a run with no facts and a run that failed.
write_pane_state() {
  local notes='{}' n s old
  for s in $BRAIN_SPACES; do
    n=$(find "$BRAIN_DIR/$s" -name '*.md' -type f 2>/dev/null | wc -l | tr -d ' ')
    notes=$(jq -c --arg s "$s" --argjson n "$n" '. + {($s): $n}' <<< "$notes")
  done
  old=$(jq -c '.recent // [] | if type == "array" then . else [] end' "$BRAIN_STATE/state.json" 2>/dev/null); [ -n "$old" ] || old='[]'
  jq -nc --arg s "$BRAIN_SESSION" --arg ev "$BRAIN_EVENT" --argjson f "$(jq length <<< "$FACTS")" --argjson o "$OPS_LOG" \
    --argjson e "$(jq length <<< "$ERRORS")" --argjson d "$(jq length <<< "$DROPPED")" --argjson n "$notes" --argjson old "$old" '
    (now | todate) as $at
    | {at: $at, session: $s, event: $ev, facts: $f, ops: ($o | map(select(.result == "ok")) | length), errors: ($e + $d), notes: $n,
       recent: (([$o[] | select(.result == "ok") | {at: $at, op, path}] | reverse) + $old | .[:5])}' \
    > "$BRAIN_STATE/state.json.tmp" && mv "$BRAIN_STATE/state.json.tmp" "$BRAIN_STATE/state.json"
}
# The PreCompact hook must finish within a minute (R13): extract 40 s plus one session-note
# bm call of 15 s. The Stop run is async with a 900 s hook timeout.
BRAIN_BM_BOUND=30; [ "$SHORT" = 1 ] && BRAIN_BM_BOUND=15
# Windows: one bm call takes about 30 s (measured on Basic Memory 1.0), so 30 s cuts writes
# that land and 15 s cuts every one. Each call gets up to 60 s, and no more than what is left of
# the run's budget: the PreCompact minute, or 880 s of the Stop hook's 900 s timeout.
case ${OSTYPE:-} in msys*|cygwin*)
  BRAIN_BM_BOUND=60
  if [ "$SHORT" = 1 ]; then BRAIN_BM_DEADLINE=$((NOW + 62)); else BRAIN_BM_DEADLINE=$((NOW + 880)); fi
  export BRAIN_BM_DEADLINE ;;
esac
export BRAIN_BM_BOUND   # read by brain_bm

# The spaces with their note types and categories, read from the templates.
SPACES=""
for s in $BRAIN_SPACES; do
  line=$(awk '/^---$/ { n++; next } n == 1 && /^entity:/ { e = $2 }
    n == 1 && /^schema:/ { s = 1; next } n == 1 && s && /^  [a-z]/ { k = $1; sub(/[?(:].*/, "", k); c = c (c ? ", " : "") k; next }
    n == 1 && s && /^[a-z]/ { s = 0 } END { print e ": " c }' "$BRAIN_DIR/schema/$s.md" 2>/dev/null)
  SPACES+="- $s (note type $line)
"
done

# ── The delta: user and assistant text and tool-call names, injected blocks removed ──
SKIPPED=0
NEWFACTS='[]'; SESSION_NOTE='{}'
if [ "$NEW" -gt 0 ]; then
  tail -n +$((OFFSET + 1)) "$TRANSCRIPT" | head -n "$NEW" > "$WORK/lines"
  PARSED=$(jq -R 'fromjson? | 1' < "$WORK/lines" 2>/dev/null | wc -l | tr -d ' ')
  SKIPPED=$((NEW - PARSED))
  jq -R -r 'fromjson? | select(type == "object" and (.type == "user" or .type == "assistant") and (.isMeta | not) and (.isCompactSummary | not))
    | .type as $who | (.message.content // "") as $c
    | (if ($c | type) == "string" then [$c]
       elif ($c | type) == "array" then [$c[] | select(type == "object")
         | if .type == "text" then .text elif .type == "tool_use" then "[tool: \(.name)]" else empty end]
       else [] end) as $parts
    | select($parts | length > 0)
    | "\($who): \($parts | join("\n"))"' < "$WORK/lines" 2>/dev/null \
    | brain_strip | perl -CSD -0777 -ne 'print length($_) > 30000 ? substr($_, -30000) : $_' > "$WORK/delta"

  if [ -s "$WORK/delta" ] && grep -q '[[:alnum:]]' "$WORK/delta"; then
    { echo "Date: $DATE"; echo "Repo: $BRAIN_REPO"; echo; echo "Spaces:"; printf '%s' "$SPACES"
      echo; echo "Transcript:"; cat "$WORK/delta"; } > "$WORK/extract-input"
    BOUND=120; [ "$SHORT" = 1 ] && BOUND=40
    ANSWER=$(brain_model sonnet "$BRAIN_PROMPTS/retain-extract.md" "$WORK/extract-input" "$BOUND")
    if [ -z "$ANSWER" ]; then
      # the model was not reached: keep the offset, so the next run tries this part again
      err "extract: no answer from the model"; save_state "$OFFSET" "$PENDING"; log_run; exit 0
    fi
    EXTRACT=$(printf '%s' "$ANSWER" | brain_json)
    if ! printf '%s' "$EXTRACT" | jq -e '(.facts | type == "array") and ((.session // {}) | type == "object")' >/dev/null 2>&1; then
      err "extract: the answer is not the expected JSON: ${ANSWER:0:200}"
    else
      ALL=$(printf '%s' "$EXTRACT" | jq -c '[.facts[] | select(type == "object" and (.what | type) == "string" and (.space | type) == "string")
        | {what, space, category: (.category // "context"), search: (.search // .what), kind: (.kind // "state")}] | .[:10]')
      NEWFACTS=$(jq -c --arg sp "$BRAIN_WRITABLE" '($sp | split(" ")) as $ok | map(select(.space as $s | $ok | index($s)))' <<< "$ALL")
      DROPPED=$(jq -c --arg sp "$BRAIN_WRITABLE" '($sp | split(" ")) as $ok
        | map(select(.space as $s | $ok | index($s) | not) | {reason: "fact for a space the retain may not write", fact: .})' <<< "$ALL")
      SESSION_NOTE=$(printf '%s' "$EXTRACT" | jq -c '.session // {}')
    fi
  fi
fi

# ── The session note: sessions/<date>-<repo>.md, written on first use, appended after ──
BLOCK=$(jq -r --arg src "$SOURCE" '
  [(.worked_on // [])[] | "- [worked-on] \(.) (\($src))"] + [(.decided // [])[] | "- [decided] \(.) (\($src))"]
  + [(.open // [])[] | "- [open] \(.) (\($src))"] | join("\n")' <<< "$SESSION_NOTE" 2>/dev/null)
if [ -n "$BLOCK" ]; then
  SPATH="sessions/$DATE-$BRAIN_REPO.md"
  BLOCK="
## $(date +%H:%M) session $SID8

$BLOCK"
  session_append() { MSG=$(brain_bm tool edit "$SPATH" --command append --content "$BLOCK"); RC=$?; }
  if [ -f "$BRAIN_DIR/$SPATH" ]; then
    session_append
  else
    MSG=$(printf '# %s %s\n\nSessions in %s on %s.\n%s\n' "$DATE" "$BRAIN_REPO" "$BRAIN_REPO" "$DATE" "$BLOCK" \
      | brain_bm tool write --identifier "$SPATH" --title "$DATE $BRAIN_REPO" --note-type session \
          --tags session --tags "$BRAIN_REPO" --metadata "$(jq -nc --arg s "session $BRAIN_SESSION $DATE" '{source:$s}')"); RC=$?
    # Another session of the same day wrote the note between the check and the write: append
    # instead. The PreCompact run retries only while its one-minute bound leaves room.
    if [ "$RC" -ne 0 ] && [ -f "$BRAIN_DIR/$SPATH" ] && { [ "$SHORT" = 0 ] || [ $(($(date +%s) - NOW)) -le 45 ]; }; then
      session_append
    fi
  fi
  if [ "$RC" -eq 0 ]; then OPS_LOG=$(jq -c --arg p "$SPATH" '. + [{op:"session",path:$p,result:"ok"}]' <<< "$OPS_LOG")
  else err "session note: $MSG"; fi
fi

if [ "$SHORT" = 1 ]; then
  FACTS=$NEWFACTS
  merge_cap "$PENDING" "$NEWFACTS"
  save_state "$TOTAL" "$MERGED"
  log_run
  exit 0
fi

# ── Triage: the queue first, then the new facts, each with its matching notes ──
merge_cap "$PENDING" "$NEWFACTS"
FACTS=$(jq -c '. | to_entries | map(.value + {id: "F\(.key + 1)"})' <<< "$MERGED")
if [ "$FACTS" = "[]" ]; then save_state "$TOTAL" '[]'; log_run; exit 0; fi
BUDGET=15000
FALLBACK_LEFT=60   # seconds of slow bm searches for the whole triage
TRIAGE_FACTS='[]'
while IFS= read -r fact; do
  q=$(jq -r '.search' <<< "$fact")
  # The full-text index first (about 10 ms), Basic Memory's own search only when it finds nothing.
  cand='[]'
  fast=$(brain_search_fast "$q" 3)
  if [ -n "$fast" ]; then
    cand=$(jq -r '.[].file_path' <<< "$fast" | while IFS= read -r fp; do
      [[ $fp == *..* || $fp == /* ]] && continue
      [ -f "$BRAIN_DIR/$fp" ] || continue
      jq -nc --arg p "$fp" --arg b "$(head -c 2000 "$BRAIN_DIR/$fp")" '{path: $p, body: $b}'
    done | jq -sc 'map(select(.path | test("^schema/|^README\\.md$") | not))' 2>/dev/null)
    [ -n "$cand" ] || cand='[]'
  fi
  if [ "$cand" = '[]' ] && [ "$FALLBACK_LEFT" -gt 0 ]; then
    fb=$(( FALLBACK_LEFT < 10 ? FALLBACK_LEFT : 10 )); t0=$(date +%s)
    cand=$(brain_search "$q" 3 "$fb" | jq -c '[.results[]? | select((.file_path // "") | test("^schema/|^README\\.md$") | not)
      | {path: .file_path, body: ((.content // "")[:2000])}]' 2>/dev/null)
    FALLBACK_LEFT=$(( FALLBACK_LEFT - ($(date +%s) - t0) ))
  fi
  matches=$(jq -c --argjson b "$BUDGET" '
    reduce .[] as $m ([]; if ((map(.body | length) | add // 0) + ($m.body | length)) <= $b then . + [$m] else . end)' <<< "${cand:-[]}" 2>/dev/null)
  [ -n "$matches" ] || matches='[]'
  BUDGET=$((BUDGET - $(jq '[.[].body | length] | add // 0' <<< "$matches")))
  [ "$BUDGET" -lt 0 ] && BUDGET=0
  TRIAGE_FACTS=$(jq -c --argjson f "$fact" --argjson m "$matches" '. + [$f + {matching_notes: $m}]' <<< "$TRIAGE_FACTS")
done < <(jq -c '.[]' <<< "$FACTS")
{ echo "Date: $DATE"; echo "Source for each observation: $SOURCE"; echo; echo "Spaces:"; printf '%s' "$SPACES"
  echo; echo "Facts and their matching notes:"; jq . <<< "$TRIAGE_FACTS"; } > "$WORK/triage-input"
ANSWER=$(brain_model sonnet "$BRAIN_PROMPTS/retain-triage.md" "$WORK/triage-input" 180)
if [ -z "$ANSWER" ]; then
  # not reached: the facts wait in the queue for the next run
  err "triage: no answer from the model"; save_state "$TOTAL" "$(jq -c 'map(del(.id))' <<< "$FACTS")"; log_run; exit 0
fi
TRIAGE=$(printf '%s' "$ANSWER" | brain_json)
if ! printf '%s' "$TRIAGE" | jq -e '.ops | type == "array"' >/dev/null 2>&1; then
  # the facts wait in the queue, as for a missing answer
  err "triage: the answer is not the expected JSON: ${ANSWER:0:200}"; save_state "$TOTAL" "$(jq -c 'map(del(.id))' <<< "$FACTS")"; log_run; exit 0
fi
# The operations the apply loop sees: objects only, the first 15. The rest is dropped and logged.
OPS=$(jq -c '[.ops[] | select(type == "object")]' <<< "$TRIAGE")
if [ "$(jq length <<< "$OPS")" -gt 15 ]; then
  DROPPED=$(jq -c --argjson o "$OPS" '. + [$o[15:][] | {reason: "more than 15 operations in one run", op: .}]' <<< "$DROPPED")
fi
VERDICTS=$(jq -c '.verdicts // [] | if type == "array" then . else [] end' <<< "$TRIAGE")

# ── Apply: each operation checked, then one bm call ──
# The offset is saved first: a run killed in the loop must not extract the same part again.
save_state "$TOTAL" '[]'
WRITABLE=${BRAIN_WRITABLE// /|}
while IFS= read -r op; do
  { IFS= read -r OP; IFS= read -r P; } < <(jq -r '(.op // "" | tostring), (.path // "" | tostring | ltrimstr("./"))' <<< "$op")
  WHY=""
  case $OP in append|find_replace|write) ;; *) WHY="unknown op" ;; esac
  case /$P/ in */../*|*/./*|//*) WHY="path leaves its space" ;; esac
  [ -z "$WHY" ] && case $P in decisions/*) WHY="decisions/ is Max's" ;; sessions/*) WHY="sessions/ is written by the retain itself" ;; esac
  [ -z "$WHY" ] && ! printf '%s' "$P" | grep -qE "^($WRITABLE)/[^/]+\.md\$" && WHY="not a note path in a writable space"
  # A note named after a date is a record of work, not a thing: the session note holds that.
  [ -z "$WHY" ] && [ "$OP" = write ] && printf '%s' "$P" | grep -qE '[0-9]{4}-[0-9]{2}-[0-9]{2}' && WHY="a note named after a date is a log, not a thing"
  CONTENT=$(jq -r '.content // "" | tostring' <<< "$op")
  if [ -z "$WHY" ] && [ "$OP" = write ] && [ -f "$BRAIN_DIR/$P" ]; then
    # bm refuses a write over an existing note: the observation lines are appended instead.
    CONTENT=$(printf '%s\n' "$CONTENT" | grep -E '^- \[[^]]+\] ' || true)
    OP=append; [ -n "$CONTENT" ] || WHY="write to an existing note without observation lines"
  fi
  FIND=$(jq -r '.find // "" | tostring' <<< "$op")
  [ -z "$WHY" ] && [ "$OP" != find_replace ] && [ -z "$CONTENT" ] && WHY="no content"
  [ -z "$WHY" ] && [ "$OP" = find_replace ] && [ -z "$FIND" ] && WHY="find_replace without find"
  if [ -n "$WHY" ]; then
    DROPPED=$(jq -c --arg w "$WHY" --argjson o "$op" '. + [{reason: $w, op: $o}]' <<< "$DROPPED")
    continue
  fi
  case $OP in
    append)
      if brain_has_relations "$BRAIN_DIR/$P"; then
        MSG=$(brain_bm tool edit "$P" --command insert_before_section --section Relations --content "$CONTENT"); RC=$?
      else
        MSG=$(brain_bm tool edit "$P" --command append --content "$CONTENT"); RC=$?
      fi ;;
    find_replace) MSG=$(brain_bm tool edit "$P" --command find_replace --find-text "$FIND" --content "$CONTENT"); RC=$? ;;
    write)
      SPACE=${P%%/*}
      TITLE=$(jq -r '.title // "" | tostring' <<< "$op"); [ -n "$TITLE" ] || TITLE=$(basename "$P" .md)
      TAGS=()
      while IFS= read -r t; do [ -n "$t" ] && TAGS+=(--tags "$t"); done < <(jq -r '.tags // [] | if type == "array" then .[] else empty end | tostring' <<< "$op")
      [ ${#TAGS[@]} -gt 0 ] || TAGS=(--tags "$SPACE")
      MSG=$(printf '%s\n' "$CONTENT" | brain_bm tool write --identifier "$P" --title "$TITLE" --note-type "$(brain_space_type "$SPACE")" \
        "${TAGS[@]}" --metadata "$(jq -nc --arg s "session $BRAIN_SESSION $DATE" '{source:$s}')"); RC=$? ;;
  esac
  if [ "$RC" -eq 0 ]; then
    OPS_LOG=$(jq -c --arg o "$OP" --arg p "$P" '. + [{op:$o,path:$p,result:"ok"}]' <<< "$OPS_LOG")
  else
    OPS_LOG=$(jq -c --arg o "$OP" --arg p "$P" --arg m "$MSG" '. + [{op:$o,path:$p,result:("error: " + $m)}]' <<< "$OPS_LOG")
    err "$OP $P: $MSG"
  fi
done < <(jq -c '.[:15][]' <<< "$OPS")

log_run
exit 0
