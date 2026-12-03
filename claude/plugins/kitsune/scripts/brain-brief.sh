#!/bin/bash
# SessionStart (R7): the brain brief, read from the note files, no model and no bm call.
# The me/ notes, the current repo's project note, the space map, the three newest
# session notes. At most 8,000 characters. Then a reindex in the background when a
# note changed since the last one, so a hand edit is searchable.
source "${BASH_SOURCE[0]%/*}/_ran.sh" 2>/dev/null
source "$(dirname "$0")/_brain.sh"
INPUT=$(cat)
brain_init "$INPUT"

part() { # part <file> <cap>: the note's body without frontmatter, cut at cap characters
  local body; body=$(brain_body "$1")
  [ "${#body}" -gt "$2" ] && body="${body:0:$2}..."
  printf '%s' "$body"
}

# Order and budget (R7): the short parts first, so a brain full of long notes never
# crowds them out. Space map, newest sessions, the project note (2500), the me/ notes
# (900 each, 2800 together). With the framing that stays under 8,000 characters.
MAP=""
for s in $BRAIN_SPACES; do
  n=$(find "$BRAIN_DIR/$s" -name '*.md' -type f 2>/dev/null | wc -l | tr -d ' ')
  MAP+="${MAP:+, }$s $n"
done
TEXT="## Notes per space
$MAP

"

# The three newest session notes by mtime: title and first paragraph.
RECENT=""
while IFS= read -r f; do
  [ -n "$f" ] || continue
  title=$(awk 'NR == 1 && $0 != "---" { exit } /^title:/ { sub(/^title:[[:space:]]*/, ""); print; exit }' "$f")
  first=$(brain_body "$f" | awk '/^#/ || /^[[:space:]]*$/ { if (p) exit; next } { p = 1; print }' | head -c 400)
  RECENT+="- ${title:-${f##*/}} (sessions/${f##*/}): $first
"
done < <(ls -t "$BRAIN_DIR"/sessions/*.md 2>/dev/null | head -3)
[ -n "$RECENT" ] && TEXT+="## Newest sessions
$RECENT
"

PROJECT=$(brain_project_note)
[ -n "$PROJECT" ] && TEXT+="## Project note: projects/${PROJECT##*/}
$(part "$PROJECT" 2500)

"

# The me/ notes: first those Max had to repeat a correction for (repeats.json from the retain),
# the most repeats first, then the one repeated last. Then the others, newest first. A heading
# says "1 time" or "N times", and names the last day only when the entry has one. A repeats file
# that is not a plain file (a named pipe, a link) counts as missing. A key must be a note path in the
# shape the retain checks (\A, \z and the same file name allowlist), so no line break reaches a heading.
ME=""; LISTED=""; RF="$BRAIN_STATE/repeats.json"
while IFS=$'\t' read -r p n last; do
  f="$BRAIN_DIR/$p"
  [ -f "$f" ] || continue
  LISTED+="$f
"
  UNIT="times"; [ "$n" = 1 ] && UNIT="time"
  ME+="## $p (correction repeated $n $UNIT${last:+, last $last})
$(part "$f" 900)

"
done < <(brain_plain "$RF" && jq -r 'if type == "object" then [to_entries[] | select((.key | test("\\Ame/[a-z0-9_-]+\\.md\\z")) and (.value | type) == "object"
    and (.value.n | type) == "number" and .value.n >= 1) | {p: .key, n: (.value.n | floor), last: (.value.last | strings // "")}]
  | sort_by(.n, .last) | reverse[] | "\(.p)\t\(.n)\t\(.last)" else empty end' "$RF" 2>/dev/null | tr -d '\r')
while IFS= read -r f; do
  [ -f "$f" ] || continue
  case $LISTED in *"$f
"*) continue ;; esac
  ME+="## me/${f##*/}
$(part "$f" 900)

"
done < <(ls -t "$BRAIN_DIR"/me/*.md 2>/dev/null)
[ "${#ME}" -gt 2800 ] && ME="${ME:0:2800}..."
TEXT+="$ME"

brain_inject SessionStart "$(brain_frame "$TEXT" 8000)"

# Reindex in the background when a note is newer than the last reindex (hand edits).
MARK="$BRAIN_STATE/last-reindex"
if [ ! -f "$MARK" ] || [ -n "$(find "$BRAIN_DIR" -name '*.md' -newer "$MARK" -not -path '*/.kitsune/*' 2>/dev/null | head -1)" ]; then
  # The marker moves only when the reindex succeeded: a failed one is tried again next start.
  ( brain_bound 120 "$BRAIN_BM" reindex --project brain >/dev/null 2>&1 \
      && touch "$MARK" || brain_log "reindex failed" ) </dev/null >/dev/null 2>&1 &
fi
exit 0
