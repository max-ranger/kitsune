#!/bin/bash
# Stop (async) and PreCompact: the retain (R13 to R16). Reads the transcript since the
# last retain, extracts the facts worth keeping (Sonnet), searches the brain per fact,
# triages each against the matching notes (Sonnet) and applies the answer as bm edits
# and writes. Appends the session note. Logs everything to brain/.kitsune/retain.log.
# Only a fact Max said or confirmed (basis max) or one the work showed (observed, never for a
# `next`) reaches the triage. Every other fact is held back: a [proposed] line in the session
# note and an entry in the session's open list, until an extract names its id as confirmed.
#   Stop: runs when the transcript grew by 40 lines, or by 10 lines and ten minutes passed.
#   PreCompact: the short form. Extraction and the session note only, the facts are
#     queued in `pending` for the next Stop run to triage first.
#   --force: skips the debounce (tests, the verifier).
# A path from the model is used only as a Basic Memory identifier, never as a file path.
source "${BASH_SOURCE[0]%/*}/_ran.sh" 2>/dev/null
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
# The open list: the held-back facts of this session, each with an id P<n>, until Max confirms
# or rejects them. The next id is the next_proposal rounded down, and at least one more than the
# highest id in the list, so a next_proposal that is not a whole number or is too low gives no id in use.
PROPOSALS=$(printf '%s' "$STATE" | jq -c '.proposals // [] | if type == "array" then map(select(type == "object" and (.id | type) == "string" and (.what | type) == "string")) else [] end')
NEXT_PROPOSAL=$(printf '%s' "$STATE" | jq -r '([.proposals // [] | arrays | .[] | objects | .id | strings | ltrimstr("P") | tonumber?] | max // 0) as $hi
  | .next_proposal | if type == "number" then ([floor, $hi + 1] | max) else $hi + 1 end')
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
# save_state <offset> <pending-json>: the open list comes from PROPOSALS and NEXT_PROPOSAL.
# Through a temp file, so a failed jq never leaves an empty state file behind.
save_state() {
  jq -nc --argjson o "$1" --argjson a "$NOW" --argjson p "$2" --argjson r "$PROPOSALS" --argjson np "$NEXT_PROPOSAL" \
    '{offset:$o,at:$a,pending:$p,proposals:$r,next_proposal:$np}' > "$STATEF.tmp" && mv "$STATEF.tmp" "$STATEF" || rm -f "$STATEF.tmp"
}
ERRORS='[]'; DROPPED='[]'; OPS_LOG='[]'; VERDICTS='[]'; FACTS='[]'; HELD='[]'; CONFIRMED='[]'; REJECTED='[]'; EXTRA='[]'; REPEATED='[]'
err() { ERRORS=$(jq -c --arg e "$1" '. + [$e]' <<< "$ERRORS"); }
log_run() {
  jq -nc --arg s "$BRAIN_SESSION" --arg ev "$BRAIN_EVENT" --arg m "$MODE" --argjson n "$NEW" \
    --argjson sk "${SKIPPED:-0}" --argjson f "$FACTS" --argjson v "$VERDICTS" --argjson o "$OPS_LOG" \
    --argjson d "$DROPPED" --argjson e "$ERRORS" --argjson pr "$HELD" --argjson cf "$CONFIRMED" --argjson rj "$REJECTED" --argjson rp "$REPEATED" \
    '{at:(now|todate),session:$s,event:$ev,mode:$m,lines:$n,skipped:$sk,facts:$f,proposed:$pr,confirmed:$cf,rejected:$rj,verdicts:$v,repeated:$rp,ops:$o,dropped:$d,errors:$e}' \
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
    --argjson e "$(jq length <<< "$ERRORS")" --argjson d "$(jq '[.[] | select((.reason // "") | IN("id not in the open list", "confirmed is not a list", "rejected is not a list", "open list over 20 proposals, oldest dropped", "repeats verdict without a note path", "more than 10 facts of one kind in one extract") | not)] | length' <<< "$DROPPED")" --argjson n "$notes" --argjson old "$old" '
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
    | brain_strip > "$WORK/delta-all"
  # A part over 30000 characters keeps its end. The cut is logged, and a line above the part says
  # so in the extract's input. The line is not part of delta, which decides whether there is text.
  CHARS=$(perl -CSD -0777 -ne 'print length($_)' < "$WORK/delta-all"); CUT_LINE=""
  if [ "${CHARS:-0}" -gt 30000 ]; then
    brain_log "retain: transcript part cut, the last 30000 of $CHARS characters kept"
    CUT_LINE="[The start of this part was cut: the last 30000 of $CHARS characters follow.]"
    perl -CSD -0777 -ne 'print substr($_, -30000)' < "$WORK/delta-all" > "$WORK/delta"
  else
    mv "$WORK/delta-all" "$WORK/delta"
  fi

  if [ -s "$WORK/delta" ] && grep -q '[[:alnum:]]' "$WORK/delta"; then
    { echo "Date: $DATE"; echo "Repo: $BRAIN_REPO"; echo; echo "Spaces:"; printf '%s' "$SPACES"
      if [ "$PROPOSALS" != '[]' ]; then echo; echo "Open proposals:"; jq -r '.[] | "\(.id): \(.what)"' <<< "$PROPOSALS"; fi
      echo; echo "Transcript:"; if [ -n "$CUT_LINE" ]; then echo "$CUT_LINE"; fi; cat "$WORK/delta"; } > "$WORK/extract-input"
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
      # The split by basis, the one place it happens. For the triage: `max`, or `observed` for any
      # category but `next`. Everything else is held back and never joins NEWFACTS, PENDING or FACTS.
      # Each group is cut to ten on its own (P29), then the basis is removed. The facts over ten
      # are logged as dropped. A fact for the triage
      # keeps its correction mark, true only for the boolean true with the basis max, and the
      # mark travels with it through the queue. A held-back fact drops it.
      { IFS= read -r FORTRIAGE; IFS= read -r HELD; IFS= read -r OVER; } < <(printf '%s' "$EXTRACT" | jq -c '
        [.facts[] | select(type == "object" and (.what | type) == "string" and (.space | type) == "string")
          | {what, space, category: (.category // "context"), search: (.search // .what), kind: (.kind // "state"), basis,
             correction: (.correction == true and .basis == "max")}]
        | def ok: .basis == "max" or (.basis == "observed" and .category != "next");
          # a held-back text is one line wherever it is written (P33)
          def one: gsub("\\s+"; " ") | sub("^ "; "") | sub(" $"; "");
          (map(select(ok)) | .[:10] | map(del(.basis))),
          (map(select(ok | not) | .what |= one | select(.what != "")) | .[:10] | map(del(.basis, .correction))),
          ((map(select(ok)) | .[10:]) + (map(select(ok | not) | .what |= one | select(.what != "")) | .[10:]))')
      if [ -n "$OVER" ] && [ "$OVER" != '[]' ]; then
        DROPPED=$(jq -c --argjson o "$OVER" '. + [$o[] | {reason: "more than 10 facts of one kind in one extract", fact: .}]' <<< "$DROPPED")
      fi
      # confirmed and rejected: only an id of the open list counts, anything else is logged. An id
      # in both lists is rejected (P19).
      IDS=$(printf '%s' "$EXTRACT" | jq -c --argjson open "$PROPOSALS" '
        [$open[].id] as $ids
        | def list(k): (.[k] // []) as $v | if ($v | type) == "array" then {ok: $v, bad: []}
            else {ok: [], bad: [{reason: "\(k) is not a list", value: $v}]} end;
          def known: type == "string" and test("^P[0-9]+$") and (. as $i | any($ids[]; . == $i));
        list("confirmed") as $c | list("rejected") as $r
        | ($r.ok | map(select(known)) | unique) as $rej
        | {rej: $rej, conf: ($c.ok | map(select(known)) | unique | map(select(. as $i | any($rej[]; . == $i) | not))),
           bad: ($c.bad + $r.bad + [($c.ok + $r.ok)[] | select(known | not) | {reason: "id not in the open list", id: .}])}')
      CONFIRMED=$(jq -c '.conf' <<< "$IDS"); REJECTED=$(jq -c '.rej' <<< "$IDS")
      DROPPED=$(jq -c --argjson i "$IDS" '. + $i.bad' <<< "$DROPPED")
      # The open list: confirmed and rejected leave it, then the new held-back facts join it with
      # the next ids. A text that is in the list as it was read, or already added in this run, is not
      # added again (P31), also when its proposal is confirmed or rejected in this run. Over 20, the
      # oldest proposals whose line is in the session note go first, then the oldest of the others (P14).
      LIST=$(jq -c --argjson h "$HELD" --argjson n "$NEXT_PROPOSAL" --argjson ids "$IDS" '
        . as $orig
        | (map(select(.id as $i | any($ids.conf[]; . == $i))) | map(del(.id, .noted))) as $conf
        | reduce $h[] as $f ({l: map(select(.id as $i | any(($ids.conf + $ids.rej)[]; . == $i) | not)), a: [], n: $n};
            if any($orig[]; .what == $f.what) or any(.a[]; .what == $f.what) then .
            else ($f + {id: "P\(.n)", noted: false}) as $p | .l += [$p] | .a += [$p] | .n += 1 end)
        | (.l | length - 20) as $over
        | (if $over > 0 then ((.l | map(select(.noted))) + (.l | map(select(.noted | not))) | .[:$over]) else [] end) as $gone
        | {conf: $conf, n, over: $gone, l: (.l | map(select(.id as $i | any($gone[]; .id == $i) | not)))}' <<< "$PROPOSALS")
      PROPOSALS=$(jq -c '.l' <<< "$LIST"); NEXT_PROPOSAL=$(jq -r '.n' <<< "$LIST")
      DROPPED=$(jq -c --argjson l "$LIST" '. + [$l.over[] | {reason: "open list over 20 proposals, oldest dropped", proposal: .}]' <<< "$DROPPED")
      # A dropped proposal without a line still gets its line in this run's block (P14).
      EXTRA=$(jq -c '[.over[] | select(.noted | not)]' <<< "$LIST")
      # The confirmed proposals join the new facts, outside the cut to ten, through the same space filter.
      ALL=$(jq -c --argjson l "$LIST" '. + $l.conf' <<< "$FORTRIAGE")
      NEWFACTS=$(jq -c --arg sp "$BRAIN_WRITABLE" '($sp | split(" ")) as $ok | map(select(.space as $s | $ok | index($s)))' <<< "$ALL")
      DROPPED=$(jq -c --arg sp "$BRAIN_WRITABLE" --argjson all "$ALL" '($sp | split(" ")) as $ok
        | . + [$all[] | select(.space as $s | $ok | index($s) | not) | {reason: "fact for a space the retain may not write", fact: .}]' <<< "$DROPPED")
      SESSION_NOTE=$(printf '%s' "$EXTRACT" | jq -c '.session // {}')
    fi
  fi
fi

# ── The session note: sessions/<date>-<repo>.md, written on first use, appended after ──
# Only a `decided` entry with the basis `max` is [decided], every other one is [proposed]. Each
# proposal without a line yet gets one, also one that left the list over the cap in this run. A field
# that is not a list counts as empty. Every line is one line, and an entry that is not text, or is
# empty, gives none (P33).
BLOCK=$(jq -r --arg src "$SOURCE" --argjson props "$PROPOSALS" --argjson extra "$EXTRA" '
  def list(k): .[k] // [] | if type == "array" then . else [] end;
  def txt: select(type == "string") | gsub("\\s+"; " ") | sub("^ "; "") | sub(" $"; "") | select(. != "");
  # a `decided` entry that is not `max` and repeats a proposal of the open list or of this block is skipped (P34)
  ([($extra + $props)[] | .what | txt]) as $seen
  | [list("worked_on")[] | txt | "- [worked-on] \(.) (\($src))"]
  + [list("decided")[] | if type == "object" then (.what | txt) as $t | (.basis == "max") as $m
        | select($m or ($t as $x | any($seen[]; . == $x) | not)) | "- [\(if $m then "decided" else "proposed" end)] \($t) (\($src))"
      else txt | select(. as $x | any($seen[]; . == $x) | not) | "- [proposed] \(.) (\($src))" end]
  + [($extra + ($props | map(select(.noted | not))))[] | .what | txt | "- [proposed] \(.) (\($src))"]
  + [list("open")[] | txt | "- [open] \(.) (\($src))"] | join("\n")' <<< "$SESSION_NOTE" 2>/dev/null)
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
  if [ "$RC" -eq 0 ]; then
    OPS_LOG=$(jq -c --arg p "$SPATH" '. + [{op:"session",path:$p,result:"ok"}]' <<< "$OPS_LOG")
    PROPOSALS=$(jq -c 'map(.noted = true)' <<< "$PROPOSALS")
  else err "session note: $MSG"; fi   # the proposals keep noted false: the next block carries their lines (P25)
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
LEFT_OUT=0
# note_head <file>: the note's first 2000 bytes for the triage. A longer note ends at the last
# line end inside them, and a last line says how much of it is shown, so the model knows it has
# not read all of it.
note_head() {
  local size; size=$(wc -c < "$1" | tr -d ' ')
  if [ "${size:-0}" -le 2000 ]; then cat "$1"; return; fi
  head -c 2000 "$1" | perl -0777 -pe 's/[^\n]*\z//'
  printf '[cut: only the start of this note is shown, under 2000 of its %s bytes]\n' "$size"
}
while IFS= read -r fact; do
  q=$(jq -r '.search' <<< "$fact")
  # The full-text index first (about 10 ms), Basic Memory's own search only when it finds nothing.
  cand='[]'
  # Eight notes are fetched, the templates and session notes filtered out, and the first three kept:
  # session notes would otherwise take the places of the real notes.
  fast=$(brain_search_fast "$q" 8)
  if [ -n "$fast" ]; then
    cand=$(jq -r '.[].file_path' <<< "$fast" | while IFS= read -r fp; do
      [[ $fp == *..* || $fp == /* ]] && continue
      [ -f "$BRAIN_DIR/$fp" ] || continue
      jq -nc --arg p "$fp" --arg b "$(note_head "$BRAIN_DIR/$fp")" '{path: $p, body: $b}'
    done | jq -sc 'map(select(.path | test("^schema/|^sessions/|^README\\.md$") | not)) | .[:3]' 2>/dev/null)
    [ -n "$cand" ] || cand='[]'
  fi
  if [ "$cand" = '[]' ] && [ "$FALLBACK_LEFT" -gt 0 ]; then
    fb=$(( FALLBACK_LEFT < 10 ? FALLBACK_LEFT : 10 )); t0=$(date +%s)
    cand=$(brain_search "$q" 8 "$fb" | jq -c '[.results[]? | select((.file_path // "") | test("^schema/|^sessions/|^README\\.md$") | not)
      | (.content // "") as $c
      # A long note ends at the last line end inside its first 2000 characters. bm cuts the content
      # itself at 4000, so the whole length is not known here and the line does not name one.
      | {path: .file_path, body: (if ($c | length) > 2000
          then ($c[:2000] | sub("[^\n]*\\z"; "")) + "[cut: only the start of this note is shown, under 2000 characters of a longer note]" else $c end)}] | .[:3]' 2>/dev/null)
    FALLBACK_LEFT=$(( FALLBACK_LEFT - ($(date +%s) - t0) ))
  fi
  matches=$(jq -c --argjson b "$BUDGET" '
    reduce .[] as $m ([]; if ((map(.body | length) | add // 0) + ($m.body | length)) <= $b then . + [$m] else . end)' <<< "${cand:-[]}" 2>/dev/null)
  [ -n "$matches" ] || matches='[]'
  BUDGET=$((BUDGET - $(jq '[.[].body | length] | add // 0' <<< "$matches")))
  [ "$BUDGET" -lt 0 ] && BUDGET=0
  # Notes that matched but did not fit the budget: the fact says how many, and the run logs the sum.
  left=$(( $(jq length <<< "${cand:-[]}" 2>/dev/null || echo 0) - $(jq length <<< "$matches") ))
  [ "$left" -gt 0 ] 2>/dev/null || left=0
  LEFT_OUT=$((LEFT_OUT + left))
  TRIAGE_FACTS=$(jq -c --argjson f "$fact" --argjson m "$matches" --argjson n "$left" \
    '. + [$f + {matching_notes: $m} + (if $n > 0 then {notes_left_out: $n} else {} end)]' <<< "$TRIAGE_FACTS")
done < <(jq -c '.[]' <<< "$FACTS")
[ "$LEFT_OUT" -gt 0 ] && brain_log "retain: triage left out $LEFT_OUT matching notes, the 15000 character budget was used up"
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
# Repeated corrections, after the offset is saved: a run killed here loses a count
# rather than counting it twice. A corrected fact the triage judged `repeats` counts once for the
# note it names, when that note is one the retain gave it for the fact (compared exactly). Another
# path is dropped and logged, and so is a `repeats` verdict with no text path (the pane does not
# count that one as an error). The count is state in repeats.json, never a note line.
REP=$(jq -c --argjson f "$FACTS" --argjson t "$TRIAGE_FACTS" '
  . as $v
  | [$f[] | select(.correction == true) | .id as $id
      | ([$t[] | select(.id == $id) | (.matching_notes // [])[] | .path | strings]) as $given
      | [$v[] | objects | select(.fact == $id and .verdict == "repeats" and (.path | type) == "string") | .path] | unique[]
      | {fact: $id, path: ., ok: (. as $p | any($given[]; . == $p))}] as $r
  | [$f[] | select(.correction == true) | .id as $id
      | select(any($v[]; type == "object" and .fact == $id and .verdict == "repeats" and (.path | type) != "string"))
      | {reason: "repeats verdict without a note path", fact: $id}] as $np
  | {ok: [$r[] | select(.ok) | .path], bad: ([$r[] | select(.ok | not) | {reason: "repeat for a note the triage was not given", fact, path}] + $np)}' <<< "$VERDICTS" 2>/dev/null)
if [ -n "$REP" ]; then
  DROPPED=$(jq -c --argjson r "$REP" '. + $r.bad' <<< "$DROPPED")
  # One entry per repeat counted, so a note two facts repeated is listed twice, as its count rose by 2.
  REPEATED=$(jq -c '.ok' <<< "$REP")
  RF="$BRAIN_STATE/repeats.json"
  if [ "$REPEATED" != '[]' ]; then
    OLD=$(jq -cs 'if length == 1 and (.[0] | type) == "object" then .[0] else {} end' "$RF" 2>/dev/null); [ -n "$OLD" ] || OLD='{}'
    jq -c --argjson r "$REP" --arg d "$DATE" '
      reduce $r.ok[] as $p (.; .[$p] = {n: ((.[$p] | if type == "object" then .n else null end | if type == "number" then . else 0 end) + 1), last: $d})' \
      <<< "$OLD" > "$RF.$$" && mv "$RF.$$" "$RF" || rm -f "$RF.$$"
  fi
fi
# The checks of an operation run in jq on the decoded JSON value, before any text reaches a shell
# variable: $(...), a here-string and read drop NUL bytes and trailing line feeds, and earlier
# checks on such text let through what the JSON held. The shell only moves values that passed.
# JQ_TARGET decides the op and the path. Its first line is the reason, empty when both pass, and only
# then come the op and the path, which hold no control character or line break by that point.
read -r -d '' JQ_TARGET <<'JQ'
(.op // "" | tostring) as $o | (.path // "" | tostring | ltrimstr("./")) as $p
| (if ($o + $p) | test("[\\p{C}\\p{Zl}\\p{Zp}\ufffd]") then "op or path holds a control character"
   elif ("/" + $p + "/") | test("/\\.\\./|/\\./|\\A//") then "path leaves its space"
   elif ($o | IN("append", "find_replace", "write") | not) then "unknown op"
   elif $p | startswith("decisions/") then "decisions/ is Max's"
   elif $p | startswith("sessions/") then "sessions/ is written by the retain itself"
   elif $p | test("\\A(" + ($w | split(" ") | map(select(. != "")) | join("|")) + ")/[a-z0-9_-]+\\.md\\z") | not then "not a note path in a writable space"
   # A note named after a date is a record of work, not a thing: the session note holds that.
   elif $o == "write" and ($p | test("[0-9]{4}-[0-9]{2}-[0-9]{2}")) then "a note named after a date is a log, not a thing"
   else "" end) as $why
| $why, (if $why == "" then $o, $p else empty end)
JQ
# JQ_BODY decides the content and the find, and prints the reason, the op, the find and the content.
# An observation line (R31) is `- [category] text` with only letters, marks, numbers, punctuation,
# symbols and space separators after the category. jq reads invalid UTF-8 as U+FFFD, so that
# character fails the line too. An append adds observation lines only, once the lines that are
# empty or only ASCII whitespace are removed. A find_replace replaces or removes exactly one whole
# observation line of the note, contained in no other line, and only the empty text removes it. A
# write to an existing note keeps its observation lines and becomes an append. A new note is not
# checked. The find printed is a value that passed: one observation line, so it holds no NUL and no
# line break, and the shell keeps it exactly as the note was compared with it.
read -r -d '' JQ_BODY <<'JQ'
def obs: test("\\A- \\[[a-z][a-z0-9-]*\\] [\\p{L}\\p{M}\\p{N}\\p{P}\\p{S}][\\p{L}\\p{M}\\p{N}\\p{P}\\p{S}\\p{Zs}]*\\z") and (test("\ufffd") | not);
def lines: split("\n") | map(select(test("\\A[ \t\u000b\f\r]*\\z") | not));
def empty_text: test("\\A\n*\\z");
.op as $o | .content as $c | .find as $f
| (if $o == "write" and $exists then
     ($c // "" | tostring | split("\n") | map(select(obs))) as $l
     | if $l == [] then {why: "write to an existing note without observation lines"} else {op: "append", content: ($l | join("\n"))} end
   elif $o == "write" then
     if $c // "" | tostring | empty_text then {why: "no content"} else {op: "write"} end
   elif $o == "append" then
     if ($c | type) != "string" then {why: "content is not text"}
     elif $c | empty_text then {why: "no content"}
     else ($c | lines) as $l
       | if $l != [] and all($l[]; obs) then {op: "append", content: ($l | join("\n"))}
         else {why: "append content is not observation lines"} end end
   elif ($f | type) != "string" then {why: "find is not text"}
   elif ($c | type) != "string" then {why: "content is not text"}
   else ($f | rtrimstr("\n")) as $f
     | ($note | gsub("\r"; "") | split("\n")) as $nl
     | if $f == "" then {why: "find_replace without find"}
       elif $f | obs | not then {why: "find is not one observation line"}
       elif any($nl[]; . == $f) | not then {why: "find is not a line of the note"}
       elif [$nl[] | select(index($f) != null)] | length != 1 then {why: "find matches more than one line of the note"}
       elif $c == "" then {op: "find_replace", find: $f, content: ""}
       else ($c | lines) as $l
         | if ($l | length) == 1 and ($l[0] | obs) then {op: "find_replace", find: $f, content: $l[0]}
           else {why: "find_replace content is not one observation line"} end end end)
| "\(.why // "")\n\(.op // "")\n\(.find // "")\n\(.content // "")"
JQ
while IFS= read -r op; do
  { IFS= read -r WHY; IFS= read -r OP; IFS= read -r P; } < <(jq -r --arg w "$BRAIN_WRITABLE" "$JQ_TARGET" <<< "$op" 2>/dev/null)
  # A jq that failed printed nothing: the operation is refused, never applied unchecked.
  [ -z "$WHY" ] && case $OP in append|find_replace|write) ;; *) WHY="the check did not run" ;; esac
  FIND=""; CONTENT=""
  if [ -z "$WHY" ]; then
    EXISTS=false; NOTE=(--arg note "")
    if [ -f "$BRAIN_DIR/$P" ]; then
      EXISTS=true; [ "$OP" = find_replace ] && NOTE=(--rawfile note "$BRAIN_DIR/$P")
    fi
    { IFS= read -r WHY; IFS= read -r OP; IFS= read -r FIND; IFS= read -r -d '' CONTENT; } \
      < <(jq -j --argjson exists "$EXISTS" "${NOTE[@]}" "$JQ_BODY" <<< "$op" 2>/dev/null)
    [ -z "$WHY" ] && case $OP in append|find_replace|write) ;; *) WHY="the check did not run" ;; esac
  fi
  # A new note keeps its handling from before these checks (R36).
  [ -z "$WHY" ] && [ "$OP" = write ] && CONTENT=$(jq -r '.content // "" | tostring' <<< "$op")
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
