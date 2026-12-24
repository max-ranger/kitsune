#!/bin/bash
# The import (R28): turns Markdown documents into brain notes on Sonnet.
#   brain-import.sh <file or folder> [--dry-run] [--decisions]
#   brain-import.sh <spec folder or document> --shipped [--dry-run | --plan <file> | --apply <file>]
#
# Without --shipped: per document one model call, given the space templates, the existing notes
# (path and title) and the document. The answer is {"notes":[{path,title,type,tags,update,body}]}:
#   a new path                       bm tool write --identifier <path>
#   an existing path                 bm tool edit <path> --command append (its observation lines)
# An existing note is never overwritten, `update` or not: the model saw only its title.
# Every new note's frontmatter gets `source: <absolute path of the document>`. sessions/ and
# schema/ are refused. decisions/ is Max's and refused too, unless --decisions says the
# documents are his own. A folder is read for *.md, leaving out MEMORY.md (an auto-memory index)
# and README.md of a folder named memory. The model writes this JSON by hand, and a long answer
# can come back broken: then nothing is written and the line says where the JSON breaks.
#
# --shipped is the retro's import of a merged feature's spec folder: its spec.md, plan.md and
# rulings.md in one model call, or one document. The only note it writes is the project note of
# the repo the documents are in. The script finds that note, the model names no path, and no
# other note is written, so decisions/ stays closed. A folder in no git repo has no such note
# and is refused. The model gets the note's observation
# lines and answers in plain lines, the last one END. An answer without it may be cut, and
# nothing is written. A line is added when it is an observation in a category of the projects
# template other than state and next, which the session sets by hand, and the note does not
# hold it yet. The script adds the source and the date.
#
# --dry-run asks the model and prints every line it would write, writing nothing. A later run
# asks the model again and gets other lines. So with --shipped, --plan <file> is a dry run that
# also saves its lines to <file>, and --apply <file> writes the lines of such a file after the
# same checks, without a model call: what a person read and cut is what is written. The plan
# file never lies in the brain folder, where only bm writes.
# A document, or a spec folder's documents together, over 100000 characters is refused, never
# read in part.
# A path from the model is used only as a Basic Memory identifier, never as a file path.
source "$(dirname "$0")/_brain.sh"

# From here on the real stderr is fd 3, and only usage and the trap below write to it. What the
# shell and every tool print as an error goes to /dev/null, so no path and no model's word
# reaches a person that say has not escaped.
exec 3>&2 2>/dev/null
RC=0; WORK=""; INIT=""
# On every way out the work folder goes. brain_init exits 0 without a word when the brain is not
# reachable: the reason is said here. An exit other than 0 that printed no line gets one too.
leave() {
  local last=$?
  [ -z "$WORK" ] || rm -rf "$WORK"
  if [ "$INIT" = started ]; then
    echo "brain-import: nothing imported. The brain project is not registered (bash bootstrap/install.sh --only brain), bm is missing, or this runs inside a nested kitsune call." >&3
    exit 1
  fi
  [ "$last" -eq 0 ] || [ "$RC" -ne 0 ] || echo "brain-import: stopped with exit $last and no reason of its own" >&3
}
trap leave EXIT

# say <text>: one or more lines for the person. A document's path and a model's words are text
# from outside, so every control character but the line end is shown escaped, and none of them
# can draw a line of its own or move the cursor.
say() { printf '%s\n' "$1" | perl -CSD -pe 's/([^\P{C}\n]|\p{Zl}|\p{Zp})/sprintf("\\x{%X}", ord($1))/ge'; }

usage() {
  { echo "usage: brain-import.sh <file or folder> [--dry-run] [--decisions]"
    echo "       brain-import.sh <spec folder or document> --shipped [--dry-run | --plan <file> | --apply <file>]"
    [ -z "${1:-}" ] || say "$1"; } >&3
  RC=2; exit 2
}
TARGET=""; DRY=0; SHIPPED=0; DECISIONS=0; PLAN=""; APPLY=""
while [ $# -gt 0 ]; do
  case $1 in
    --dry-run) DRY=1 ;;
    --shipped) SHIPPED=1 ;;
    --decisions) DECISIONS=1 ;;
    --plan) [ -n "${2:-}" ] || usage "--plan needs a file"; PLAN=$2; shift ;;
    --apply) [ -n "${2:-}" ] || usage "--apply needs a file"; APPLY=$2; shift ;;
    -h|--help) awk 'NR > 1 && /^#/ { sub(/^# ?/, ""); print; next } NR > 1 { exit }' "$0"; exit 0 ;;
    -*) usage "unknown option $1" ;;
    *) TARGET=$1 ;;
  esac
  shift
done
[ -n "$TARGET" ] && [ -e "$TARGET" ] || usage
if [ "$SHIPPED" = 0 ] && [ -n "$PLAN$APPLY" ]; then usage "--plan and --apply go with --shipped"; fi
if [ "$SHIPPED" = 1 ] && [ "$DECISIONS" = 1 ]; then usage "--shipped never writes decisions/"; fi
if [ -n "$APPLY" ] && { [ "$DRY" = 1 ] || [ -n "$PLAN" ]; }; then usage "--apply writes, so it goes with neither --dry-run nor --plan"; fi
if [ -n "$APPLY" ] && [ ! -f "$APPLY" ]; then usage "no plan file $APPLY"; fi
[ -n "$PLAN" ] && DRY=1

INIT=started
brain_init "$(jq -nc --arg d "$PWD" '{session_id:"import",cwd:$d,hook_event_name:"import"}')"
INIT=ready

WORK=$(mktemp -d "${TMPDIR:-/tmp}/kitsune-import.XXXXXX") || exit 1
DATE=$(date +%F)
# One call reads its documents whole, up to LIMIT characters, and may take BOUND seconds.
# Measured with --shipped: three documents of 64769 characters with a project note of 135712
# characters were 78661 input tokens and took 15 s. The old limit of 20000 cut a plan of 35004.
LIMIT=100000
BOUND=300

export BRAIN_BM_BOUND=60   # read by brain_bm

# nothing <document> <reason>: the line and the log entry of a document that wrote nothing.
nothing() { say "$1: nothing written, $2"; brain_log "import $1: nothing written, $2"; RC=1; }

# chars <file>: its length in characters.
chars() { local n; n=$(perl -CSD -0777 -ne 'print length($_)' "$1"); echo "${n:-0}"; }

# add_lines <note path> <observation lines>: adds them to an existing note, above its Relations
# section when it has one. Prints bm's answer, returns its exit code.
add_lines() {
  if brain_has_relations "$BRAIN_DIR/$1"; then
    brain_bm tool edit "$1" --command insert_before_section --section Relations --content "$2"
  else
    brain_bm tool edit "$1" --command append --content "
$2"
  fi
}

# The templates' bodies, once.
TEMPLATES=""
for s in $BRAIN_SPACES; do
  [ "$s" = sessions ] && continue
  TEMPLATES+="
### Space $s (note type $(brain_space_type "$s"))

$(brain_body "$BRAIN_DIR/schema/$s.md")
"
done
WRITABLE="${BRAIN_WRITABLE// /|}"
[ "$DECISIONS" = 1 ] && WRITABLE+="|decisions"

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
  local file=$1 abs answer notes written=0 updated=0 refused=0 errors=0 op p why title tags meta msg rc body lines n
  abs="$(cd "$(dirname "$file")" && pwd -P)/$(basename "$file")"
  # Windows: name the source as C:/... on purpose. Git Bash would rewrite /c/... that way anyway
  # on its way into bm, and only for some arguments.
  command -v cygpath >/dev/null 2>&1 && abs=$(cygpath -m "$abs")
  if [ ! -r "$file" ]; then nothing "$abs" "it cannot be read"; return; fi
  n=$(chars "$file")
  if [ "$n" -gt "$LIMIT" ]; then
    nothing "$abs" "its $n characters are over the $LIMIT that one call reads whole. Split the document"; return
  fi
  { echo "Date: $DATE"; echo "Source file: $abs"; echo; echo "## Templates"; printf '%s' "$TEMPLATES"
    echo; echo "## Existing notes"; echo; existing; echo; echo "## The document"; echo; cat "$file"; } > "$WORK/input"
  answer=$(brain_model sonnet "$BRAIN_PROMPTS/import.md" "$WORK/input" "$BOUND")
  if [ -z "$answer" ]; then nothing "$abs" "no answer from the model"; return; fi
  # The first { to the last }: the object, also with a code fence or prose around it.
  printf '%s' "$answer" | perl -0777 -ne 'print $1 if /(\{.*\})/s' > "$WORK/object"
  if [ ! -s "$WORK/object" ]; then nothing "$abs" "the answer holds no JSON object"; return; fi
  if ! msg=$(jq -e 'type == "object"' "$WORK/object" 2>&1 >/dev/null); then
    msg=$(printf '%s' "$msg" | head -1); msg=${msg#jq: }; msg=${msg#error: }
    nothing "$abs" "the answer is not valid JSON (${msg:-jq could not read it}). The model writes it by hand, so a second run may give a valid one"; return
  fi
  notes=$(jq -c '.notes | select(type == "array") | map(select(type == "object"))' "$WORK/object")
  if [ -z "$notes" ]; then nothing "$abs" "the answer has no list of notes"; return; fi
  while IFS= read -r note; do
    # Each field is checked for its type before it is used. A path is one line of plain text.
    # A body is lines of text: of the control characters only the line end and the tab pass.
    why=$(jq -r 'if (.path | type) != "string" then "its path is not text"
      elif .path | test("[\\p{C}\\p{Zl}\\p{Zp}\ufffd]") then "its path holds a control character"
      elif (.body | type) != "string" then "its body is not text"
      elif .body | gsub("\r\n"; "\n") | test("[^\\P{C}\\n\\t]|\\p{Zl}|\\p{Zp}|\ufffd") then "its body holds a control character"
      else "" end' <<< "$note")
    p=""; body=""
    if [ -z "$why" ]; then
      p=$(jq -r '.path | ltrimstr("./")' <<< "$note")
      body=$(jq -r '.body | gsub("\r\n"; "\n")' <<< "$note")
    else
      p=$(jq -r 'if (.path | type) == "string" then .path | gsub("[\\p{C}\\p{Zl}\\p{Zp}\ufffd]"; "?") else "a note" end' <<< "$note")
    fi
    [ -z "$why" ] && case /$p/ in */../*|*/./*|//*) why="path leaves its space" ;; esac
    [ -z "$why" ] && case $p in sessions/*|schema/*) why="${p%%/*}/ is not written by the import" ;; esac
    [ -z "$why" ] && [ "$DECISIONS" = 0 ] && case $p in decisions/*) why="decisions/ is Max's. Only --decisions opens it, for documents he wrote himself" ;; esac
    [ -z "$why" ] && ! printf '%s' "$p" | grep -qE "^($WRITABLE)/[a-z0-9][a-z0-9._-]*\.md\$" && why="not a note path in a space"
    [ -z "$why" ] && [ -z "$body" ] && why="no body"
    if [ -n "$why" ]; then
      refused=$((refused + 1)); say "  refused $p: $why"; brain_log "import $abs: refused $p: $why"; continue
    fi
    if [ -f "$BRAIN_DIR/$p" ]; then
      op="append"
      lines=$(printf '%s\n' "$body" | grep -E '^- \[[^]]+\] ' || true)
      if [ -z "$lines" ]; then
        refused=$((refused + 1)); say "  refused $p: no observation lines to add"; brain_log "import $abs: refused $p: no observation lines to add"; continue
      fi
      if [ "$DRY" = 1 ]; then
        say "  would append $(wc -l <<< "$lines" | tr -d ' ') lines to $p"; say "$(sed 's/^/    /' <<< "$lines")"
        updated=$((updated + 1)); continue
      fi
      msg=$(add_lines "$p" "$lines"); rc=$?
    else
      op="write"
      # A title and a tag are one line each: a line break in them becomes a space, and one that
      # still holds a control character is left out.
      title=$(jq -r 'def line: gsub("\\s+"; " ") | sub("^ "; "") | sub(" $"; "") | select(test("[\\p{C}\\p{Zl}\\p{Zp}\ufffd]") | not);
        [.title | strings | line][0] // ""' <<< "$note")
      [ -n "$title" ] || title=$(basename "$p" .md)
      tags=()
      while IFS= read -r t; do [ -n "$t" ] && tags+=(--tags "$t"); done < <(
        jq -r 'def line: gsub("\\s+"; " ") | sub("^ "; "") | sub(" $"; "") | select(test("[\\p{C}\\p{Zl}\\p{Zp}\ufffd]") | not);
          .tags | arrays | .[] | strings | line' <<< "$note")
      [ ${#tags[@]} -gt 0 ] || tags=(--tags "${p%%/*}")
      meta=$(jq -nc --arg s "$abs" '{source:$s}')
      if [ "$DRY" = 1 ]; then
        say "  would write $p ($title)"; say "$(sed 's/^/    /' <<< "$body")"; written=$((written + 1))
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
  say "$abs: $msg"
  brain_log "import $abs: $msg"
}

# import_shipped <spec folder or document>: see the header.
import_shipped() {
  local target=$1 dir abs files=() f n=0 repo notef note cats src answer need_end=1 tag a b msg pd
  local lines="" detail="" added=0 refused=0 have=0
  if [ -d "$target" ]; then
    dir=$(cd "$target" && pwd -P); abs=$dir
    for f in spec.md plan.md rulings.md; do [ -f "$dir/$f" ] && files+=("$dir/$f"); done
  else
    dir=$(cd "$(dirname "$target")" && pwd -P); abs="$dir/$(basename "$target")"; files=("$abs")
  fi
  command -v cygpath >/dev/null 2>&1 && abs=$(cygpath -m "$abs")
  if [ ${#files[@]} -eq 0 ]; then nothing "$abs" "the folder holds no spec.md, plan.md or rulings.md"; return; fi
  # The plan file is checked before the model is asked. It never lies in the brain folder, where
  # only bm writes and a file named like a note would replace it, and it is no link.
  # Case-insensitive on both sides: APFS keeps case but ignores it.
  if [ -n "$PLAN" ]; then
    pd=$(cd "$(dirname "$PLAN")" && pwd -P)
    if [ -z "$pd" ] || [ ! -w "$pd" ] || [ -d "$PLAN" ] || [ -L "$PLAN" ] || { [ -e "$PLAN" ] && [ ! -w "$PLAN" ]; }; then
      nothing "$abs" "the plan file $PLAN cannot be written"; return
    fi
    case "$(printf '%s/' "$pd" | tr '[:upper:]' '[:lower:]')" in
      "$(printf '%s' "$BRAIN_DIR" | tr '[:upper:]' '[:lower:]')"/*)
        nothing "$abs" "the plan file $PLAN would lie in the brain folder. Name a file outside it"; return ;;
    esac
  fi
  # The target is the project note of the repo the documents are in, not of the folder this runs
  # in. Outside a git repo no project note is the folder's own: brain_repo would fall back to the
  # folder's name, and a note that only shares that name would take the lines.
  if ! git -C "$dir" rev-parse --git-dir >/dev/null; then
    nothing "$abs" "it is in no git repo, so no project note is its own"; return
  fi
  repo=$(brain_repo "$dir")
  notef=$(BRAIN_REPO=$repo brain_project_note)
  if [ -z "$notef" ] || [ ! -f "$notef" ]; then
    nothing "$abs" "the brain has no project note for the repo $repo. Write projects/$repo.md first"; return
  fi
  note=${notef#"$BRAIN_DIR"/}
  # The categories of the projects template, without the two a session sets by hand.
  cats=$(awk '/^schema:/ { s = 1; next } s && /^[^ ]/ { exit }
    s && /^  [a-z][a-z-]*[?(]/ { c = $1; sub(/[?(].*/, "", c); if (c != "state" && c != "next") { printf "%s%s", sep, c; sep = " " } }' \
    "$BRAIN_DIR/schema/projects.md")
  if [ -z "$cats" ]; then nothing "$abs" "the projects template names no category"; return; fi
  # The source of a line: the feature's folder, and the document when only one is imported.
  src=$(basename "$dir"); [ -d "$target" ] || src="$src $(basename "$target" .md)"
  src=$(printf '%s' "$src" | tr -cd 'A-Za-z0-9._ -'); [ -n "$src" ] || src=import

  if [ -n "$APPLY" ]; then
    need_end=0; cp "$APPLY" "$WORK/answer" || { nothing "$abs" "the plan file could not be read"; return; }
  else
    for f in "${files[@]}"; do
      if [ ! -r "$f" ]; then nothing "$abs" "$(basename "$f") cannot be read"; return; fi
      n=$((n + $(chars "$f")))
    done
    if [ "$n" -gt "$LIMIT" ]; then
      nothing "$abs" "its $n characters are over the $LIMIT that one call reads whole. Import its documents one by one, or split the document"; return
    fi
    { echo "Date: $DATE"; echo "Project note: $note"; echo "Categories you may use: $cats"; echo
      echo "## Template"; echo; brain_body "$BRAIN_DIR/schema/projects.md"; echo
      echo "## The note's lines now"; echo; grep -E '^- \[' "$notef" || true; echo
      echo "## The documents"
      for f in "${files[@]}"; do echo; echo "### $(basename "$f")"; echo; cat "$f"; done; } > "$WORK/input"
    answer=$(brain_model sonnet "$BRAIN_PROMPTS/import-shipped.md" "$WORK/input" "$BOUND")
    if [ -z "$answer" ]; then nothing "$abs" "no answer from the model"; return; fi
    printf '%s\n' "$answer" > "$WORK/answer"
  fi
  # Every line of the answer, or of the plan, is checked here and nowhere else. K is a line to
  # add, H one the note already holds, R one that is refused, C an answer without its END line.
  # A line is one line by now: white space runs, line breaks included, are single spaces.
  if ! jq -Rnr --arg cats "$cats" --arg tail " ($src, $DATE)" --arg need_end "$need_end" --rawfile note "$notef" '
      def flat: gsub("\\s+"; " ") | sub("^ "; "") | sub(" $"; "");
      def bare: sub(" \\([^()]*, [0-9]{4}-[0-9]{2}-[0-9]{2}\\)$"; "");
      [inputs | flat | select(. != "")] as $all
      | if $need_end == "1" and ($all | last) != "END" then "C"
        else
          reduce (if $need_end == "1" then $all[:-1] else $all end)[] as $l (
            {have: ($note | split("\n") | map(flat | select(test("^- \\[")) | bare | {key: ., value: true}) | from_entries), out: []};
            if $l | test("[\\p{C}\\p{Zl}\\p{Zp}\ufffd]") then .out += ["R\tholds a control character\t" + $l]
            elif $l | test("^- \\[[a-z][a-z-]*\\] \\S") | not then .out += ["R\tis no observation line\t" + $l]
            else ($l | capture("^- \\[(?<c>[a-z][a-z-]*)\\] ").c) as $c | ($l | bare) as $b
              | if $c | IN($cats | split(" ")[]) | not then .out += ["R\thas the category \($c), which this import does not write\t" + $l]
                elif .have[$b] then .out += ["H\t" + $l]
                else .have[$b] = true | .out += ["K\t" + $b + $tail] end
            end)
          | .out[]
        end' < "$WORK/answer" > "$WORK/checked"; then
    nothing "$abs" "the answer could not be read"; return
  fi
  while IFS=$'\t' read -r tag a b; do
    case $tag in
      C) nothing "$abs" "the answer does not end with the line END, so it may be cut"; return ;;
      K) added=$((added + 1)); lines+="${lines:+$'\n'}$a" ;;
      H) have=$((have + 1)); detail+="  already in the note: $a"$'\n' ;;
      R) refused=$((refused + 1)); detail+="  refused, $a${b:+: $b}"$'\n' ;;
    esac
  done < "$WORK/checked"

  if [ "$DRY" = 1 ]; then
    [ "$added" -gt 0 ] && { say "  would add to $note:"; say "$(sed 's/^/    /' <<< "$lines")"; }
    if [ -n "$PLAN" ]; then
      if ! printf '%s' "${lines:+$lines$'\n'}" > "$PLAN"; then nothing "$abs" "the plan file $PLAN could not be written"; return; fi
      say "  plan: $PLAN"
    fi
    msg="dry run, $added lines for $note"
  else
    if [ "$added" -gt 0 ]; then
      if ! msg=$(add_lines "$note" "$lines"); then
        brain_log "import $abs: append $note failed: $msg"; nothing "$abs" "the write to $note failed"; return
      fi
      say "  added to $note:"; say "$(sed 's/^/    /' <<< "$lines")"
    fi
    msg="$added lines added to $note"
  fi
  [ -n "$detail" ] && say "${detail%$'\n'}"
  [ "$refused" -gt 0 ] && msg+=", $refused refused"
  [ "$have" -gt 0 ] && msg+=", $have already in the note"
  say "$abs: $msg"
  brain_log "import $abs: $msg"
}

if [ "$SHIPPED" = 1 ]; then
  import_shipped "$TARGET"
elif [ -d "$TARGET" ]; then
  while IFS= read -r f; do import_one "$f"; done < <(
    find "$TARGET" -name '*.md' -type f ! -name MEMORY.md ! -path '*/memory/README.md' | sort)
else
  import_one "$TARGET"
fi
exit $RC
