#!/bin/bash
# Checks the byte copies of a pinned source against the pin in their folder's manifest.txt, and copies them out
# of a local clone of that source. The source is pstack by default: its files in references/pstack, from
# https://github.com/cursor/plugins. A manifest with a line `source <word>` names another one.
#   bash scripts/vendor-pstack.sh check [<dest> [<host file>...]]
#   bash scripts/vendor-pstack.sh copy <clone> [<dest>]
# A host file is a file of Kitsune's that holds pinned lines between marker lines. Each pinned range has its block
# in exactly one of the host files given. Without one, check reads pstack's: claude/rules/principles.md.
# Exit 0 when everything agrees, 1 for a finding with the reason on stderr, 2 for a wrong call.
# It never fetches. The clone has to hold the manifest's commit already.
set -u
export LC_ALL=C  # a-z is 26 letters, and any other byte counts against a path

# From here on the real stderr is fd 3, and only usage, bad and the trap below write to it. What the shell
# and every tool print as an error goes to /dev/null, so no path reaches a person that bad has not escaped.
exec 3>&2 2>/dev/null
RC=0; STAGE=''
# On every way out the staging folder goes. An exit other than 0 that printed no line gets one here,
# so that a fault of the script itself never ends it without a word.
leave() {
  local last=$?
  [ -z "$STAGE" ] || rm -rf "$STAGE"
  [ "$last" -eq 0 ] || [ "$RC" -ne 0 ] || echo "vendor-pstack: stopped without a finding" >&3
}
trap leave EXIT

usage() { echo "usage: vendor-pstack.sh copy <clone> [<dest>] | check [<dest> [<host file>...]]" >&3; RC=2; exit 2; }
CMD=${1:-}; CLONE=
case "$CMD" in
  check) shift ;;
  copy) { [ $# -ge 2 ] && [ $# -le 3 ]; } || usage; CLONE=$2; shift 2 ;;
  *) usage ;;
esac
PLUGIN=$(cd "$(dirname "$0")/.." && pwd) || exit 1
DEST=${1:-$PLUGIN/references/pstack}
HOSTS=("${2:-$PLUGIN/../../rules/principles.md}")
[ $# -le 2 ] || HOSTS=("${@:2}")

# bad <outside text> <reason>: one finding, one line. %q escapes a control character in the outside text.
bad() { printf 'vendor-pstack: %q %s\n' "$1" "$2" >&3; RC=1; }

# The folder of copies is judged by its own name. With a slash at the end, or . or .. as the last part,
# every test below would see the folder a link leads to and never the link.
while [[ $DEST == */ && $DEST != / ]]; do DEST=${DEST%/}; done
case "/$DEST" in */. | */..) bad "$DEST" "ends in . or .., which hides a link there. Name the folder itself"; exit 1 ;; esac
MANIFEST="$DEST/manifest.txt"

# ── the manifest: every line is read and judged before any other file is touched ──
COMMIT=''; COMMITS=0
SOURCE=pstack; SOURCES=0  # the source's word, which its marker lines carry
IDS=(); PATHS=(); FILES=0
SUMS=(); BLOCKS=(); SPANS=0
path_ok() {
  case "/$1/" in //*|*/../*) return 1 ;; esac
  [[ $1 =~ ^[A-Za-z0-9._/-]+$ ]]
}
read_manifest() {
  local line n=0 a_source='^source ([a-z][a-z0-9]*)$' a_commit='^commit ([0-9a-f]{40})$' a_blob='^blob ([0-9a-f]{40}) (.+)$' a_sum='^sha256 ([0-9a-f]{64}) (.+) ([0-9]+(-[0-9]+)?)$'
  # Asked here, because a manifest the loop below cannot open would read as one without a commit line.
  { [ -f "$MANIFEST" ] && [ -r "$MANIFEST" ]; } || { bad "$MANIFEST" "is missing or cannot be read"; return; }
  while IFS= read -r line || [ -n "$line" ]; do
    n=$((n + 1))
    case "$line" in '#'*) continue ;; esac
    if [[ $line =~ $a_commit ]]; then
      COMMIT=${BASH_REMATCH[1]}; COMMITS=$((COMMITS + 1)); continue
    elif [[ $line =~ $a_source ]]; then
      SOURCE=${BASH_REMATCH[1]}; SOURCES=$((SOURCES + 1)); continue
    elif [[ $line =~ $a_blob ]]; then
      IDS[FILES]=${BASH_REMATCH[1]}; PATHS[FILES]=${BASH_REMATCH[2]}; FILES=$((FILES + 1))
    elif [[ $line =~ $a_sum ]]; then
      SUMS[SPANS]=${BASH_REMATCH[1]}; BLOCKS[SPANS]="${BASH_REMATCH[2]} ${BASH_REMATCH[3]}"; SPANS=$((SPANS + 1))
    else
      bad "$line" "is no line of a manifest (line $n)"; continue
    fi
    path_ok "${BASH_REMATCH[2]}" || bad "$line" "names a path that is not allowed (line $n)"
  done < "$MANIFEST"
  [ "$COMMITS" -eq 1 ] || bad "$MANIFEST" "needs one commit line and has $COMMITS"
  [ "$SOURCES" -le 1 ] || bad "$MANIFEST" "may hold one source line and has $SOURCES"
}

# The id of a file's raw bytes. Without the flag the repo's attributes give other line endings the same id.
blob_id() { git hash-object --no-filters -- "$1"; }

# ── check ──
# named <word> <list>...: the word is one of the list, compared exactly.
named() {
  local want=$1 have; shift
  for have; do [ "$have" = "$want" ] && return 0; done
  return 1
}

check_files() {
  local i file err dir at
  local dirs=("")  # the folders that may exist: the folder of copies, "", and every parent of a blob path
  for ((i = 0; i < FILES; i++)); do
    file="$DEST/${PATHS[i]}"
    if [ -L "$file" ] || [ ! -f "$file" ]; then bad "${PATHS[i]}" "is no regular file here"
    elif [ "$(blob_id "$file")" != "${IDS[i]}" ]; then bad "${PATHS[i]}" "differs from upstream's bytes"; fi
    dir=${PATHS[i]}
    while [[ $dir == */* ]]; do
      dir=${dir%/*}
      named "$dir" "${dirs[@]}" || dirs[${#dirs[@]}]=$dir
    done
  done
  # A link here would hide what it leads to from the listing.
  [ ! -L "$DEST" ] || bad "$DEST" "is a link"
  # Only the folders above are listed, one level each. Any other folder is a finding and is never entered.
  for dir in "${dirs[@]}"; do
    at=$DEST${dir:+/$dir}
    # One that is missing or a link: its files fail above, and its parent's listing names a link.
    { [ -d "$at" ] && [ ! -L "$at" ]; } || continue
    # A folder find cannot list may hold anything. Its error text goes through bad like every outside text.
    err=$(find "$at" -mindepth 1 -maxdepth 1 2>&1 >/dev/null) || bad "$err" "stops the listing of the folder"
    while IFS= read -r -d '' file; do
      file=${file#"$DEST"/}
      if [ -d "$DEST/$file" ] && [ ! -L "$DEST/$file" ]; then
        named "$file" "${dirs[@]}" || bad "$file" "is a folder the manifest does not need"
      else
        named "$file" manifest.txt ${PATHS[@]+"${PATHS[@]}"} || bad "$file" "is not in the manifest"
      fi
    done < <(find "$at" -mindepth 1 -maxdepth 1 -print0)
  done
}

# Every tool below reads a host file on its standard input and never gets the name, which it could take for an option.
# block "<path> <lines>" <host file>: the lines of the file between that block's marker lines, or exit 1.
# With several host files, lines that run into another begin marker of the source are not one whole block.
block() {
  local begin end next=''
  begin=$(grep -nxF -e "<!-- $SOURCE:begin $1 -->" < "$2" | cut -d: -f1)
  [[ $begin =~ ^[0-9]+$ ]] || return 1
  [ "${#HOSTS[@]}" -eq 1 ] || next="<!-- $SOURCE:begin "
  end=$(awk -v b="$begin" -v e="<!-- $SOURCE:end -->" -v n="$next" \
    'NR > b && n != "" && index($0, n) == 1 { exit } NR > b && $0 == e { print NR; exit }' < "$2")
  [ -n "$end" ] && [ "$end" -gt $((begin + 1)) ] || return 1
  sed -n "$((begin + 1)),$((end - 1))p" < "$2"
}

# absent <file>: nothing has that name. A link to nothing is there, and so is what a closed folder hides.
absent() {
  local err
  [ ! -e "$1" ] && [ ! -L "$1" ] || return 1
  err=$( { : < "$1"; } 2>&1 )
  [[ $err == *": No such file or directory" ]]
}

# The folder of every index entry, by upstream's rule: the name the entry gives, or its title in kebab case.
ENTRIES=(); COUNT=0
read_entries() {
  local line title folder named='^ \(\*\*(principle-[A-Za-z0-9-]+)\*\*\)'
  while IFS= read -r line; do
    case "$line" in '- **'*'**'*) ;; '- **'*) bad "$line" "is an index entry without a title"; continue ;; *) continue ;; esac
    line=${line#'- **'}; title=${line%%'**'*}; line=${line#*'**'}
    if [[ $line =~ $named ]]; then folder=${BASH_REMATCH[1]}
    else folder=principle-$(printf '%s' "$title" | tr 'A-Z' 'a-z' | tr -cd 'a-z0-9 -' | tr ' ' '-'); fi
    ENTRIES[COUNT]=$folder; COUNT=$((COUNT + 1))
  done
}

check_index() {
  local i j n text folder line file host nowhere changed why unread=0
  # Every begin marker needs its sha256 line, or its block is text nobody compares.
  for file in "${HOSTS[@]}"; do
    if [ ! -f "$file" ] || [ ! -r "$file" ]; then
      # A single host file needs no line here: its ranges have no block below, and that line names it.
      [ "${#HOSTS[@]}" -eq 1 ] || absent "$file" || { bad "$file" "is a host file that cannot be read"; unread=1; }
      continue
    fi
    while IFS= read -r line || [ -n "$line" ]; do
      # At a boundary: the marker of a longer word that ends in this one is another source's.
      case "$line" in "$SOURCE:begin"* | *[!a-z0-9]"$SOURCE:begin"*) ;; *) continue ;; esac
      for ((i = 0; i < SPANS; i++)); do [ "$line" = "<!-- $SOURCE:begin ${BLOCKS[i]} -->" ] && continue 2; done
      line=${line#*"$SOURCE:begin "}
      bad "${line% -->}" "is a marked block that no sha256 line pins"
    done < "$file"
  done
  # Which file holds which block is unknown while one of them is unread.
  [ "$unread" -eq 0 ] || return
  nowhere="in the rule file $(printf '%q' "${HOSTS[0]}")"; changed="in the rule file"
  [ "${#HOSTS[@]}" -eq 1 ] || { nowhere="in any of the files given"; changed="in the file that holds its block"; }
  for ((i = 0; i < SPANS; i++)); do
    n=0; host=${HOSTS[0]}; why="has no block between marker lines $nowhere"
    for file in "${HOSTS[@]}"; do
      grep -qxF -e "<!-- $SOURCE:begin ${BLOCKS[i]} -->" < "$file" && { n=$((n + 1)); host=$file; }
    done
    [ "${#HOSTS[@]}" -eq 1 ] || [ "$n" -eq 0 ] || why="has its begin marker, but not exactly one whole block, in the file $(printf '%q' "$host")"
    [ "$n" -le 1 ] || { bad "${BLOCKS[i]}" "has a block in more than one file"; continue; }
    # The dot keeps the line breaks at the block's end, which $(...) would cut.
    text=$(block "${BLOCKS[i]}" "$host" && echo .) || { bad "${BLOCKS[i]}" "$why"; continue; }
    text=${text%.}
    [ "$(printf '%s' "$text" | shasum -a 256 | cut -d' ' -f1)" = "${SUMS[i]}" ] || bad "${BLOCKS[i]}" "differs from upstream's lines $changed"
    # Through a pipe: a here-string is a temporary file in this bash, and the check writes no file.
    [ "$SOURCE" != pstack ] || read_entries < <(printf '%s\n' "$text")
  done
  [ "$SOURCE" = pstack ] || return  # only pstack has an index of principles
  for ((i = 0; i < COUNT; i++)); do
    for ((j = 0; j < FILES; j++)); do [ "${PATHS[j]}" = "skills/${ENTRIES[i]}/SKILL.md" ] && continue 2; done
    bad "${ENTRIES[i]}" "is named by the index and has no folder"
  done
  for ((j = 0; j < FILES; j++)); do
    case "${PATHS[j]}" in skills/principle-*) ;; *) continue ;; esac
    folder=${PATHS[j]#skills/}; folder=${folder%%/*}; n=0
    for ((i = 0; i < COUNT; i++)); do [ "${ENTRIES[i]}" = "$folder" ] && n=$((n + 1)); done
    [ "$n" -eq 1 ] || bad "$folder" "is named by $n index entries and needs one"
  done
}

# ── copy ──
# target_ok <path>: no folder on the way there is a link or a file, and the target is a regular file or not there.
target_ok() {
  local at="$DEST" rest="$1/"
  while [ -n "$rest" ]; do
    if [ -L "$at" ] || { [ -e "$at" ] && [ ! -d "$at" ]; }; then return 1; fi
    at="$at/${rest%%/*}"; rest=${rest#*/}
  done
  [ ! -L "$at" ] && { [ ! -e "$at" ] || [ -f "$at" ]; }
}

copy_files() {
  local i path entry
  # Asked once here, because a manifest that names no file would never ask it below.
  [ ! -L "$DEST" ] || { bad "$DEST" "is a link"; return; }
  # Only what the clone holds: no fetch of a missing object, no replacement for a named one.
  export GIT_NO_LAZY_FETCH=1 GIT_NO_REPLACE_OBJECTS=1
  git -C "$CLONE" rev-parse --git-dir >/dev/null || { bad "$CLONE" "is no git repository"; return; }
  git -C "$CLONE" cat-file -e "$COMMIT^{commit}" || { bad "$CLONE" "does not hold the commit $COMMIT"; return; }
  for ((i = 0; i < FILES; i++)); do
    path=${PATHS[i]}
    entry=$(git -C "$CLONE" ls-tree --full-tree "$COMMIT" -- "$ROOT$path")
    case "$entry" in
      "100644 blob ${IDS[i]}"$'\t'"$ROOT$path" | "100755 blob ${IDS[i]}"$'\t'"$ROOT$path")
        target_ok "$path" || bad "$path" "has a link or a folder in its place here" ;;
      # A link is a blob too, and writing it would leave a file that holds the link's target.
      *" blob ${IDS[i]}"$'\t'"$ROOT$path") bad "$path" "is no plain file in upstream's tree" ;;
      *) bad "$path" "has another id in upstream's tree, or is not in it" ;;
    esac
  done
  [ "$RC" -eq 0 ] || return
  # What the copy makes, its owner can read, write and remove, whatever the caller's umask takes from the
  # owner. The bits of the group and of others stay the caller's.
  umask u=rwx
  # Every file is staged in the target folder and hashed before the first one is moved into place.
  STAGE=$(mktemp -d "$DEST/.copy.XXXXXX") || { bad "$DEST" "cannot be written"; return; }
  for ((i = 0; i < FILES; i++)); do
    git -C "$CLONE" cat-file blob "${IDS[i]}" > "$STAGE/$i"
    [ "$(blob_id "$STAGE/$i")" = "${IDS[i]}" ] && continue
    # The staged bytes are not the blob's. Read once more through a pipe, with no file in between, the
    # clone shows which side failed: it cannot give the blob, or the target folder cannot hold it.
    if [ "$(git -C "$CLONE" cat-file blob "${IDS[i]}" | git hash-object --no-filters --stdin)" = "${IDS[i]}" ]; then
      bad "$DEST" "cannot be written"
    else
      bad "${PATHS[i]}" "cannot be read from the clone"
    fi
    return
  done
  for ((i = 0; i < FILES; i++)); do
    path="$DEST/${PATHS[i]}"
    [ -f "$path" ] && [ "$(blob_id "$path")" = "${IDS[i]}" ] && continue
    { mkdir -p "$(dirname "$path")" && mv -f "$STAGE/$i" "$path"; } || { bad "${PATHS[i]}" "cannot be written"; return; }
  done
}

read_manifest
[ "$RC" -eq 0 ] || exit 1
ROOT=''  # the folder of upstream's tree the manifest's paths sit in
[ "$SOURCE" != pstack ] || ROOT=pstack/
case "$CMD" in
  check) check_files; check_index ;;
  copy) copy_files ;;
esac
exit "$RC"
