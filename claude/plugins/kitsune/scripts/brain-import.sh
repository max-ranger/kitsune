#!/bin/bash
# The import (R28): turns Markdown documents into brain notes on Sonnet.
#   brain-import.sh <file or folder> [--dry-run]
# Per document one model call, given the space templates, the existing notes (path and
# title) and the document. The answer is {"notes":[{path,title,type,tags,update,body}]}:
#   a new path                       bm tool write --identifier <path>
#   an existing path                 bm tool edit <path> --command append (its observation lines)
# An existing note is never overwritten, `update` or not: the model saw only its title.
# Every new note's frontmatter gets `source: <absolute path of the document>`. decisions/
# is allowed here (the documents are Max's), sessions/ and schema/ are refused. A folder is
# read for *.md, leaving out MEMORY.md (an auto-memory index) and README.md of a folder named
# memory. --dry-run asks the model and prints what it would write, writing nothing.
# A path from the model is used only as a Basic Memory identifier, never as a file path.
source "$(dirname "$0")/_brain.sh"

TARGET=""; DRY=0
for a in "$@"; do
  case $a in
    --dry-run) DRY=1 ;;
    -h|--help) sed -n '2,13p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) TARGET=$a ;;
  esac
done
if [ -z "$TARGET" ] || [ ! -e "$TARGET" ]; then
  echo "usage: brain-import.sh <file or folder> [--dry-run]" >&2; exit 2
fi

# brain_init exits 0 without a word when the brain is not reachable: say why here.
READY=""
trap '[ -n "$READY" ] || { echo "brain-import: nothing imported. The brain project is not registered (bash bootstrap/install.sh --only brain), bm is missing, or this runs inside a nested kitsune call." >&2; exit 1; }' EXIT
brain_init "$(jq -nc --arg d "$PWD" '{session_id:"import",cwd:$d,hook_event_name:"import"}')"
READY=1
trap - EXIT

WORK=$(mktemp -d "${TMPDIR:-/tmp}/kitsune-import.XXXXXX") || exit 1
trap 'rm -rf "$WORK"' EXIT
DATE=$(date +%F)
RC=0

export BRAIN_BM_BOUND=60   # read by brain_bm

# The templates' bodies, once.
TEMPLATES=""
for s in $BRAIN_SPACES; do
  [ "$s" = sessions ] && continue
  TEMPLATES+="
### Space $s (note type $(brain_space_type "$s"))

$(brain_body "$BRAIN_DIR/schema/$s.md")
"
done
# The import may write decisions/ too: its documents are Max's own.
WRITABLE="${BRAIN_WRITABLE// /|}|decisions"

# The existing notes as `path: title`, read fresh per document so a later document sees
# what an earlier one wrote.
existing() {
  (cd "$BRAIN_DIR" && find . -path ./.kitsune -prune -o -path ./schema -prune -o -name '*.md' -type f -print) \
    | sed 's|^\./||' | grep -v '^README\.md$' | sort | while IFS= read -r p; do
      t=$(awk 'NR == 1 && $0 != "---" { exit } NR > 1 && $0 == "---" { exit } /^title:/ { sub(/^title:[[:space:]]*/, ""); print; exit }' "$BRAIN_DIR/$p")
      printf '%s: %s\n' "$p" "${t:-$(basename "$p" .md)}"
    done
}

import_one() {
  local file=$1 abs answer notes written=0 updated=0 refused=0 errors=0 op p why title tags meta msg rc body lines chars cut=""
  abs="$(cd "$(dirname "$file")" && pwd -P)/$(basename "$file")"
  # Windows: name the source as C:/... on purpose. Git Bash would rewrite /c/... that way anyway
  # on its way into bm, and only for some arguments.
  command -v cygpath >/dev/null 2>&1 && abs=$(cygpath -m "$abs")
  { echo "Date: $DATE"; echo "Source file: $abs"; echo; echo "## Templates"; printf '%s' "$TEMPLATES"
    echo; echo "## Existing notes"; echo; existing; echo; echo "## The document"; echo
    # A document over 20000 characters is read up to there. A last line says so to the model,
    # and the summary line and the log say so to the person.
    perl -CSD -0777 -ne 'my $n = length($_); print $n > 20000
      ? substr($_, 0, 20000) . "\n[cut here: the first 20000 of $n characters of this document are shown]\n" : $_' "$file"; } > "$WORK/input"
  chars=$(perl -CSD -0777 -ne 'print length($_)' "$file")
  [ "${chars:-0}" -gt 20000 ] && cut=", only the first 20000 of $chars characters were read"
  answer=$(brain_model sonnet "$BRAIN_PROMPTS/import.md" "$WORK/input" 120)
  notes=$(printf '%s' "$answer" | brain_json | jq -c '.notes | select(type == "array") | map(select(type == "object"))' 2>/dev/null)
  if [ -z "$notes" ]; then
    if [ -z "$answer" ]; then msg="no answer from the model"; else msg="the answer is not the expected JSON: ${answer:0:200}"; fi
    echo "$abs: nothing written, $msg"; brain_log "import $abs: $msg"; RC=1; return
  fi
  while IFS= read -r note; do
    p=$(jq -r '.path // "" | tostring | ltrimstr("./")' <<< "$note")
    body=$(jq -r '.body // "" | tostring' <<< "$note")
    why=""
    case /$p/ in */../*|*/./*|//*) why="path leaves its space" ;; esac
    [ -z "$why" ] && case $p in sessions/*|schema/*) why="${p%%/*}/ is not written by the import" ;; esac
    [ -z "$why" ] && ! printf '%s' "$p" | grep -qE "^($WRITABLE)/[a-z0-9][a-z0-9._-]*\.md\$" && why="not a note path in a space"
    [ -z "$why" ] && [ -z "$body" ] && why="no body"
    if [ -n "$why" ]; then
      refused=$((refused + 1)); brain_log "import $abs: refused $p: $why"; continue
    fi
    if [ -f "$BRAIN_DIR/$p" ]; then
      op="append"
      lines=$(printf '%s\n' "$body" | grep -E '^- \[[^]]+\] ' || true)
      if [ -z "$lines" ]; then refused=$((refused + 1)); brain_log "import $abs: refused $p: no observation lines to add"; continue; fi
      if [ "$DRY" = 1 ]; then echo "  would append $(wc -l <<< "$lines" | tr -d ' ') lines to $p"; updated=$((updated + 1)); continue; fi
      if brain_has_relations "$BRAIN_DIR/$p"; then
        msg=$(brain_bm tool edit "$p" --command insert_before_section --section Relations --content "$lines"); rc=$?
      else
        msg=$(brain_bm tool edit "$p" --command append --content "
$lines"); rc=$?
      fi
    else
      op="write"
      title=$(jq -r '.title // "" | tostring' <<< "$note"); [ -n "$title" ] || title=$(basename "$p" .md)
      tags=()
      while IFS= read -r t; do [ -n "$t" ] && tags+=(--tags "$t"); done < <(jq -r '.tags // [] | if type == "array" then .[] else empty end | tostring' <<< "$note")
      [ ${#tags[@]} -gt 0 ] || tags=(--tags "${p%%/*}")
      meta=$(jq -nc --arg s "$abs" '{source:$s}')
      if [ "$DRY" = 1 ]; then
        echo "  would write $p ($title)"; written=$((written + 1))
        continue
      fi
      msg=$(printf '%s\n' "$body" | brain_bm tool write --identifier "$p" --title "$title" \
        --note-type "$(brain_space_type "${p%%/*}")" "${tags[@]}" --metadata "$meta"); rc=$?
    fi
    if [ "$rc" -ne 0 ]; then
      errors=$((errors + 1)); brain_log "import $abs: $op $p failed: $msg"
    elif [ "$op" = write ]; then written=$((written + 1))
    else updated=$((updated + 1)); fi
  done < <(jq -c '.[]' <<< "$notes")
  msg="$written notes written, $updated updated"
  [ "$refused" -gt 0 ] && msg+=", $refused refused"
  [ "$errors" -gt 0 ] && { msg+=", $errors failed"; RC=1; }
  [ "$DRY" = 1 ] && msg="dry run, $msg"
  msg+=$cut
  echo "$abs: $msg"
  brain_log "import $abs: $msg"
}

if [ -d "$TARGET" ]; then
  while IFS= read -r f; do import_one "$f"; done < <(
    find "$TARGET" -name '*.md' -type f ! -name MEMORY.md ! -path '*/memory/README.md' | sort)
else
  import_one "$TARGET"
fi
exit $RC
