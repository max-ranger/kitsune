#!/bin/bash
# Shared helpers for the brain hooks (brain-*.sh). Every brain script sources this
# file and calls brain_init first:
#
#   source "$(dirname "$0")/_brain.sh"
#   INPUT=$(cat); brain_init "$INPUT"
#
# The run record (_ran.sh) is written before brain_init. After it, brain_init exits 0 at
# once, writing nothing else anywhere, when
#   - KITSUNE_INNER is set (this is a nested kitsune model call),
#   - the brain folder is missing,
#   - the `brain` project is not in Basic Memory's config (so no default project is
#     ever created by a hook),
# and exits 0 after one log line when bm is missing. `brain_init "$INPUT" guard` only
# sets the variables: the guard denies, so it runs before the brain is registered too.
#
# Sets BRAIN_DIR, BRAIN_STATE (brain/.kitsune), BRAIN_SESSION, BRAIN_CWD, BRAIN_REPO,
# BRAIN_BM, BRAIN_DB, BRAIN_EVENT, BRAIN_PROMPTS.
# Paths: the brain is ${CLAUDE_PLUGIN_ROOT}/../../../brain (the kitsune checkout's
# brain/), KITSUNE_BRAIN overrides it. Basic Memory's config dir is
# $BASIC_MEMORY_CONFIG_DIR, else ~/.basic-memory. Every bm call names the project.

BRAIN_SCRIPTS=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# Git Bash and Cygwin run the Windows jq, which ends every output line with CRLF: a value read
# back from it carries a \r and never matches (append\r is no op). -b keeps the output LF.
case ${OSTYPE:-} in msys*|cygwin*) command jq -b -n 1 >/dev/null 2>&1 && jq() { command jq -b "$@"; } ;; esac
BRAIN_PROMPTS="$BRAIN_SCRIPTS/../prompts"
export BRAIN_SPACES="me projects decisions infrastructure people learnings sessions tasks"
# The spaces a hook or a subagent may write: every space but decisions/ (Max's) and
# sessions/ (written by the retain itself). The import adds decisions/ for its own use.
BRAIN_WRITABLE=""
for _s in $BRAIN_SPACES; do
  case $_s in decisions|sessions) ;; *) BRAIN_WRITABLE+="${BRAIN_WRITABLE:+ }$_s" ;; esac
done
unset _s
export BRAIN_WRITABLE

brain_init() {
  local input=$1 mode=${2:-} registered
  if [ "$mode" != guard ] && [ -n "${KITSUNE_INNER:-}" ]; then exit 0; fi
  BRAIN_DIR=${KITSUNE_BRAIN:-${CLAUDE_PLUGIN_ROOT:-$BRAIN_SCRIPTS/..}/../../../brain}
  BRAIN_DIR=$(cd "$BRAIN_DIR" 2>/dev/null && pwd -P) || BRAIN_DIR=""
  BRAIN_STATE=${BRAIN_DIR:+$BRAIN_DIR/.kitsune}
  BRAIN_CONFIG_DIR=${BASIC_MEMORY_CONFIG_DIR:-$HOME/.basic-memory}
  BRAIN_DB=${KITSUNE_BRAIN_DB:-$BRAIN_CONFIG_DIR/memory.db}
  { IFS= read -r BRAIN_SESSION; IFS= read -r BRAIN_CWD; IFS= read -r BRAIN_EVENT; } < <(
    printf '%s' "$input" | jq -r '(.session_id // "") , (.cwd // "") , (.hook_event_name // "")' 2>/dev/null | tr -d '\r')
  # The session id names state files: keep it to characters that cannot leave the folder.
  BRAIN_SESSION=$(printf '%s' "$BRAIN_SESSION" | tr -cd 'A-Za-z0-9_-')
  [ -n "$BRAIN_SESSION" ] || BRAIN_SESSION=none
  [ -n "$BRAIN_CWD" ] || BRAIN_CWD=$PWD
  [ "$mode" = guard ] && return 0

  [ -n "$BRAIN_DIR" ] || exit 0
  registered=$(jq -r '.projects.brain.path // empty' "$BRAIN_CONFIG_DIR/config.json" 2>/dev/null | tr -d '\r')
  [ -n "$registered" ] || exit 0
  # Registered elsewhere: this checkout's brain is not the brain. Nothing is written anywhere.
  [ "$(cd "$registered" 2>/dev/null && pwd -P)" = "$BRAIN_DIR" ] || exit 0
  mkdir -p "$BRAIN_STATE" 2>/dev/null || exit 0
  BRAIN_BM=${KITSUNE_BM:-}
  [ -z "$BRAIN_BM" ] && [ -x "$HOME/.local/bin/bm" ] && BRAIN_BM="$HOME/.local/bin/bm"
  [ -z "$BRAIN_BM" ] && BRAIN_BM=$(command -v bm 2>/dev/null)
  if [ -z "$BRAIN_BM" ]; then brain_log "bm not found"; exit 0; fi
  BRAIN_REPO=$(brain_repo "$BRAIN_CWD")
  # Basic Memory is Python: on Windows it would read a piped note with the console code page.
  export PYTHONUTF8=1
  export BRAIN_DIR BRAIN_STATE BRAIN_SESSION BRAIN_CWD BRAIN_REPO BRAIN_BM BRAIN_DB BRAIN_EVENT
}

# The repo's folder name: the main checkout's, also from a worktree (the common git dir's parent).
brain_repo() {
  local common
  common=$(git -C "$1" rev-parse --path-format=absolute --git-common-dir 2>/dev/null)
  if [ -n "$common" ]; then basename "$(dirname "$common")"; else basename "$1"; fi
}

# One JSON line per event in brain/.kitsune/brain.log. Nothing when the state folder is not there.
brain_log() {
  [ -n "${BRAIN_STATE:-}" ] && [ -d "$BRAIN_STATE" ] || return 0
  jq -nc --arg s "$(basename "$0")" --arg id "${BRAIN_SESSION:-}" --arg m "$1" \
    '{at:(now|todate),script:$s,session:$id,msg:$m}' >> "$BRAIN_STATE/brain.log" 2>/dev/null
  return 0
}

# brain_bound <seconds> <command...>: runs the command in its own process group and
# kills the whole group when the bound passes (exit 124). No `timeout` binary needed.
brain_bound() {
  local secs=$1; shift
  if command -v perl >/dev/null 2>&1; then
    perl -e '
      my $t = shift;
      my $pid = fork;
      die "fork: $!" unless defined $pid;
      if ($pid == 0) { setpgrp(0, 0); exec @ARGV or exit 127; }
      $SIG{ALRM} = sub { kill "KILL", -$pid; kill "KILL", $pid; waitpid($pid, 0); exit 124; };
      alarm $t;
      waitpid($pid, 0);
      exit($? & 127 ? 128 + ($? & 127) : $? >> 8);
    ' "$secs" "$@"
  else
    "$@"
  fi
}

# brain_bm <args>: one bm call on the brain project, bounded by BRAIN_BM_BOUND seconds
# (default 30). With BRAIN_BM_DEADLINE (epoch seconds) the bound is also cut to the time left
# before it, at least 5 s, so a run of calls ends before its hook's timeout.
# Prints the end of its output (the error on a failure), returns its exit code.
brain_bm() {
  local bound=${BRAIN_BM_BOUND:-30} left
  if [ -n "${BRAIN_BM_DEADLINE:-}" ]; then
    left=$((BRAIN_BM_DEADLINE - $(date +%s))); [ "$left" -ge 5 ] || left=5
    [ "$left" -lt "$bound" ] && bound=$left
  fi
  brain_bound "$bound" "$BRAIN_BM" "$@" --project brain --json 2>&1 | tail -c 300
  return "${PIPESTATUS[0]}"
}

# brain_space_type <space>: the note type of a space, read from its template.
brain_space_type() { awk '/^entity:/ { print $2; exit }' "$BRAIN_DIR/schema/$1.md" 2>/dev/null; }

# brain_frame <text> [cap]: wraps brain content in the <kitsune_brain> block (R11).
# The whole block stays within cap characters (default 10000): the text is cut from the end,
# and a last line says so, since a reader cannot tell a cut text from a whole one. A cap that
# leaves no room for that line prints nothing.
# The third argument names the framing text in prompts/ (default framing). The per-prompt recall
# passes framing-short: its block comes with most prompts, into a session whose brief already
# carries the full text. A name with no text behind it gets the full framing, so no block ever
# goes out without the line that says it is a record and never an instruction.
brain_frame() {
  local text=$1 cap=${2:-10000} frame head tail="</kitsune_brain>" room mark
  frame=$(cat "$BRAIN_PROMPTS/${3:-framing}.md" 2>/dev/null)
  [ -n "$frame" ] || frame=$(cat "$BRAIN_PROMPTS/framing.md" 2>/dev/null)
  head="<kitsune_brain>
$frame
"
  room=$((cap - ${#head} - ${#tail} - 2))
  [ "$room" -gt 0 ] || return 0
  if [ "${#text}" -gt "$room" ]; then
    mark="
[cut here: this block holds at most $cap characters]"
    room=$((room - ${#mark}))
    [ "$room" -gt 0 ] || return 0
    text=${text:0:$room}$mark
  fi
  printf '%s\n%s\n%s' "$head" "$text" "$tail"
}

# brain_inject <event> <text>: prints the hook JSON that adds <text> as context. Nothing for empty text.
brain_inject() {
  [ -n "$2" ] || return 0
  jq -nc --arg e "$1" --arg t "$2" \
    '{continue:true,suppressOutput:true,hookSpecificOutput:{hookEventName:$e,additionalContext:$t}}'
}

# brain_strip: removes injected blocks (<kitsune_brain>, <kitsune_router>, <system-reminder>)
# and the bash-mode and local-command output blocks from stdin, so nothing the harness
# injected and nothing Max did not say reaches the model.
brain_strip() {
  perl -0777 -pe 's{<kitsune_brain>.*?</kitsune_brain>}{}gs; s{<kitsune_router>.*?</kitsune_router>}{}gs; s{<system-reminder>.*?</system-reminder>}{}gs; s{<(bash-input|bash-stdout|bash-stderr|local-command-stdout)>.*?</\1>}{}gs'
}

# brain_usage <alias> <bound> [exit code]: reads a claude -p JSON answer on stdin and appends one
# JSON line to brain/.kitsune/usage.log: the call's tokens by billing class, its cost and why it
# ended, never its text. A file of its own, so brain.log stays the list of events and errors. A
# field this Claude Code version does not print reads as null.
# `cause` is the class of a failure, null for an answer that is no error: auth (status 401, or an
# error text that names the login, as in "Failed to authenticate: this login reached its
# time limit"), timeout (cut at the bound), other. The brief reads it (brain-brief.sh).
# An exit code other than 0 makes the line an error whatever the answer says, since brain_model
# gives its caller nothing then. A call that failed without a JSON object (cut at its bound, or a
# crash) still gets a line, with its exit code, so a run of them shows. So does a call that never
# started because claude was not found (exit code 127). Nothing for such an answer with exit code 0.
brain_usage() {
  [ -n "${BRAIN_STATE:-}" ] && [ -d "$BRAIN_STATE" ] || return 0
  local rc=${3:-0} line
  line=$(jq -c --arg s "$(basename "$0")" --arg id "${BRAIN_SESSION:-}" --arg m "$1" --argjson b "$2" --arg rc "$rc" 'if type == "object" then
    {at: (now | todate), script: $s, session: $id, model: $m, bound_s: $b,
     is_error: (if $rc != "0" then true else .is_error end),
     cause: (if $rc == "124" then "timeout"
       elif .is_error != true then (if $rc != "0" then "other" else null end)
       elif .api_error_status == 401
         or ((.result | strings | test("authenticat|log ?in\\b|logged in|api key|oauth"; "i")) // false) then "auth"
       else "other" end),
     subtype, stop_reason, terminal_reason, api_error_status, num_turns, duration_ms, total_cost_usd,
     usage: (.usage | if type == "object" then {input_tokens, cache_creation_input_tokens, cache_read_input_tokens, output_tokens} else null end)}
    else empty end' 2>/dev/null)
  if [ -z "$line" ] && [ "$rc" != 0 ]; then
    line=$(jq -nc --arg s "$(basename "$0")" --arg id "${BRAIN_SESSION:-}" --arg m "$1" --argjson b "$2" --arg rc "$rc" \
      '{at: (now | todate), script: $s, session: $id, model: $m, bound_s: $b, is_error: true,
        cause: (if $rc == "124" then "timeout" else "other" end), exit: ($rc | tonumber? // null)}' 2>/dev/null)
  fi
  [ -n "$line" ] && printf '%s\n' "$line" >> "$BRAIN_STATE/usage.log" 2>/dev/null
  return 0
}

# brain_model <alias> <prompt-file> <input-file> <seconds>: one nested claude -p call on the
# session's login. No tools, no settings sources (so no plugin hook fires inside it), no
# session persistence, one turn, KITSUNE_INNER=1 as a second guard. Runs from the temp
# folder so no project's CLAUDE.md is read. CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC=1 keeps
# the update check and the telemetry out of the call: measured on Claude Code 2.1.312, they held
# a Haiku call for 3 to 5 s before the request went out, past the router's 6 s bound every time.
# Prints the answer text, nothing on error or timeout. Each call adds one line to usage.log, a
# failed one and one that found no claude too.
brain_model() {
  local alias=$1 pf=$2 inf=$3 secs=$4 cl prompt out rc
  cl=$(command -v claude 2>/dev/null)
  [ -z "$cl" ] && [ -x "$HOME/.local/bin/claude" ] && cl="$HOME/.local/bin/claude"
  if [ -z "$cl" ]; then brain_log "claude not found"; brain_usage "$alias" "$secs" 127 </dev/null; return 0; fi
  prompt="$(cat "$pf")

$(cat "$inf")"
  out=$(cd "${TMPDIR:-/tmp}" && export KITSUNE_INNER=1 CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC=1 && brain_bound "$secs" "$cl" -p "$prompt" \
    --model "$alias" --output-format json --max-turns 1 --no-session-persistence \
    --tools "" --setting-sources "" --disable-slash-commands </dev/null 2>/dev/null)
  rc=$?
  printf '%s' "$out" | brain_usage "$alias" "$secs" "$rc"
  if [ "$rc" -ne 0 ]; then
    if [ "$rc" -eq 124 ]; then brain_log "model $alias: cut at the ${secs}s bound"; else brain_log "model $alias: exit $rc"; fi
    return 0
  fi
  printf '%s' "$out" | jq -r 'if type == "object" and (.is_error | not) then (.result // empty) else empty end' 2>/dev/null
}

# brain_json: the first JSON object in a model's answer (tolerates code fences and prose around it).
brain_json() {
  perl -0777 -ne 'print $1 if /(\{.*\})/s' | jq -c . 2>/dev/null
}

# brain_search <query> <n> [seconds]: Basic Memory's hybrid search, raw JSON out, bounded
# (20 s unless the caller gives a bound below its hook's timeout).
brain_search() {
  brain_bound "${3:-20}" "$BRAIN_BM" tool search "$1" --mode hybrid --json --page-size "$2" --project brain 2>/dev/null
}

# The words of a text a full-text query uses: three letters or more, no stop words, at most 24.
_brain_words() {
  perl -CSD -ne '
    BEGIN { %stop = map { $_ => 1 } qw(the and for are but not you your with this that from have has was were will what when where which who why how can could would should into about there their them they then than also just like does did done its our out over some such only very more most other any all get got let use using used make made want need please here been being these those each); }
    for (/\w+/g) { my $w = lc; next if length($w) < 3 || $stop{$w} || $seen{$w}++; push @w, $w; last if @w >= 24 }
    END { print join(" ", @w) }'
}

# The notes grouped from the index's rows, in the rows' order: {title, file_path, lines}.
_BRAIN_GROUP='reduce .[] as $r ([]; if any(.[]; .file_path == $r.file_path)
      then map(if .file_path == $r.file_path then .rows += [$r] else . end)
      else . + [{file_path: $r.file_path, title: ($r.title // $r.file_path), rows: [$r]}] end)
    | map({title, file_path, lines: ([.rows[] | (if .type == "observation" and (.category // "") != "" then "[\(.category)] " else "" end) + ((.line // "") | gsub("\\s+"; " ") | ltrimstr(" "))]
        | map(select(length > 0)) | unique)})'

# brain_search_fast <query> <n> [floor]: reads Basic Memory's full-text index directly (about 10 ms
# against about 3 s for a bm call). Prints a JSON array of {title, file_path, lines} or nothing.
# With `floor`, a note is kept when it holds at least half the weight of the query's words, or
# two different query words in its title or file name. The weight of a word is ln((N + 1) / (n + 1)):
# N notes in the index, n of them hold the word. The floor is applied before the cut to n. It
# prints [] when the index found notes and the floor dropped them all, nothing when the index
# found nothing, and the notes without the floor when the floor cannot be computed.
brain_search_fast() {
  local words fts sql out w kept notes
  [ -f "$BRAIN_DB" ] || return 0
  words=$(printf '%s' "$1" | _brain_words)
  [ -n "$words" ] || return 0
  # Words are \w only, so quoting each as "word" cannot break the match syntax or the SQL.
  fts=$(printf '%s\n' $words | sed 's/.*/"&"/' | paste -sd' ' - | sed 's/" "/" OR "/g')
  sql="select search_index.file_path as file_path, coalesce(e.title, search_index.file_path) as title,
    search_index.type as type, coalesce(search_index.category, '') as category,
    case when search_index.type = 'observation' then search_index.content_snippet
         else snippet(search_index, 3, '', '', '...', 16) end as line, search_index.rank as ord
    from search_index left join entity e
      on e.file_path = search_index.file_path and e.project_id = search_index.project_id
    where search_index match '$fts'
      and search_index.project_id = (select id from project where name = 'brain')
    order by rank limit 80"
  if [ "${3:-}" = floor ]; then
    # One statement, rows tagged by k: the hits, per word the notes that hold it (df) and which
    # of the hits hold it (has), and the notes in the index (total). Templates and the README
    # are not notes. The python fallback refuses a second statement.
    notes="search_index.project_id = (select id from project where name = 'brain')
      and search_index.file_path not like 'schema/%' and search_index.file_path <> 'README.md'"
    sql="with hits as ($sql) select 'hit' as k, file_path, title, type, category, line, ord, null as word, null as n from hits"
    for w in $words; do
      sql+=" union all select 'df', null, null, null, null, null, null, '$w', count(distinct file_path) from search_index where search_index match '\"$w\"' and $notes"
      sql+=" union all select 'has', file_path, null, null, null, null, null, '$w', null from search_index where search_index match '\"$w\"' and $notes and file_path in (select file_path from hits) group by file_path"
    done
    sql+=" union all select 'total', null, null, null, null, null, null, null, count(distinct file_path) from search_index where $notes"
  fi
  if [ -x /usr/bin/sqlite3 ]; then
    # Not a read-only open: Basic Memory keeps the database in WAL mode, and a read-only
    # connection cannot open it while no -shm file exists (measured, error 14). A normal
    # open keeps SQLite's locking correct, and query_only refuses any write.
    out=$(/usr/bin/sqlite3 -json -cmd 'PRAGMA query_only = 1' "$BRAIN_DB" "$sql" 2>/dev/null)
  fi
  if [ -z "$out" ] && command -v python3 >/dev/null 2>&1; then
    out=$(python3 -I -c '
import json, sqlite3, sys
db = sqlite3.connect(sys.argv[1])
db.execute("PRAGMA query_only = 1")
db.row_factory = sqlite3.Row
print(json.dumps([dict(r) for r in db.execute(sys.argv[2])]))' "$BRAIN_DB" "$sql" 2>/dev/null)
  fi
  [ -n "$out" ] || return 0
  if [ "${3:-}" = floor ]; then
    # null when the index found no note, so Basic Memory's search runs (F8).
    # $held: the weight of the words a note holds, $tc: the different words in its title and file name (no folder, no extension).
    # A total of zero keeps every note (F5), before any division. A weight below zero counts as zero.
    kept=$(printf '%s' "$out" | jq -c --argjson n "$2" --arg words "$words" '# the floor
      ($words | split(" ")) as $w
      | (map(select(.k == "total"))[0].n // 0) as $N
      | (reduce (.[] | select(.k == "df")) as $r ({}; .[$r.word] = $r.n)) as $df
      | (reduce $w[] as $x ({}; .[$x] = ([0, (($N + 1) / (($df[$x] // 0) + 1) | log)] | max))) as $wt
      | ([$wt[]] | add // 0) as $total
      | (reduce (.[] | select(.k == "has")) as $r ({}; .[$r.file_path] += [$r.word])) as $has
      | [.[] | select(.k == "hit")] | sort_by(.ord)
      | if length == 0 then null else '"$_BRAIN_GROUP"'
        | map(select(
            (($has[.file_path] // []) | unique | map($wt[.]) | add // 0) as $held
            | (.title + " " + (.file_path | sub("^.*/"; "") | sub("\\.[^.]*$"; "")) | ascii_downcase | [scan("\\w+")]) as $tw
            | ([$w[] | select(. as $x | any($tw[]; . == $x))] | length) as $tc
            | $total == 0 or $held / $total >= 0.5 or $tc >= 2))
        | .[:$n] end' 2>/dev/null)
    case $kept in
      null) return 0 ;;
      '['*) printf '%s' "$kept"; return 0 ;;
    esac
    # The floor could not be computed: the notes as without it (F13).
    out=$(printf '%s' "$out" | jq -c '[.[] | select(.k == "hit")] | sort_by(.ord)' 2>/dev/null)
  fi
  printf '%s' "$out" | jq -c --argjson n "$2" "$_BRAIN_GROUP"' | .[:$n] | select(length > 0)' 2>/dev/null
}

# brain_recall <query> <n> [seconds] [floor]: the fast path, else Basic Memory's own search
# (bounded by seconds, default 20), in the same shape. With `floor` the fast path applies the
# floor, and an empty list from it ([]) is the answer: Basic Memory's search does not run.
brain_recall() {
  local out words
  out=$(brain_search_fast "$1" "$2" "${4:-}")
  if [ -z "$out" ]; then
    words=$(printf '%s' "$1" | _brain_words | tr ' ' '|')
    [ -n "$words" ] || words='.'
    out=$(brain_search "${1:0:500}" "$2" "${3:-20}" | jq -c --arg re "$words" '
      [.results[]? | {title, file_path, lines: ((.content // "") | split("\n")
        | map(select(test("^#|^---") | not) | select(test($re; "i"))) | .[:3])}]
      | reduce .[] as $r ([]; if any(.[]; .file_path == $r.file_path) then . else . + [$r] end)
      | select(length > 0)' 2>/dev/null)
  fi
  printf '%s' "$out"
}

# brain_hits <json> [path-prefix-regex] [n]: the hits as text, schema notes and the README left out.
brain_hits() {
  printf '%s' "$1" | jq -r --arg only "${2:-.}" --argjson n "${3:-6}" '
    map(select((.file_path | test("^schema/|^README\\.md$")) | not) | select(.file_path | test($only)))
    | .[:$n][] | "- \(.title) (\(.file_path))" + ([.lines[:3][] | "\n  " + .] | join(""))' 2>/dev/null
}

# brain_project_note: the current repo's project note, projects/<repo>.md or the note whose
# `repo` frontmatter field names the repo. Prints the file path or nothing.
brain_project_note() {
  if [ -f "$BRAIN_DIR/projects/$BRAIN_REPO.md" ]; then printf '%s' "$BRAIN_DIR/projects/$BRAIN_REPO.md"; return; fi
  awk -v r="$BRAIN_REPO" '/^repo:/ { v = $0; sub(/^repo:[[:space:]]*/, "", v); gsub(/["\047[:space:]]/, "", v); if (v == r) { print FILENAME; exit } }' \
    "$BRAIN_DIR"/projects/*.md 2>/dev/null
}

# brain_has_relations <file>: succeeds when the note has a `## Relations` heading. An append
# to such a note goes above it (insert_before_section), so the relations stay last.
brain_has_relations() {
  grep -qE '^## Relations[[:space:]]*$' "$1" 2>/dev/null
}

# brain_body <file>: the note without its frontmatter.
brain_body() {
  awk 'NR == 1 && $0 == "---" { fm = 1; next } fm && $0 == "---" { fm = 0; next } !fm' "$1" 2>/dev/null
}

# brain_route <prompt> [seconds]: the router (R20). Reads the prompt on Haiku against the
# catalogue and prints "<skill><tab><why>" when the answer names one skill the model may
# invoke, by its catalogue name or by a bare name that only one catalogue name ends in, with
# a confidence of 0.7 or more. Anything else, an error or the bound (six seconds unless the
# caller gives one): nothing. It returns 1 when the model gave no answer it could read (not
# reached, an error, the bound, no JSON, no catalogue, no temp file), so the eval can tell
# that from an answer of none.
# The prompt hook and the router eval both call it.
brain_route() {
  local prompt=$1 secs=${2:-6} catalogue="$BRAIN_SCRIPTS/../references/catalogue.md" rin answer skills pick why match
  [ -f "$catalogue" ] || return 1
  rin=$(mktemp "${TMPDIR:-/tmp}/kitsune-router.XXXXXX") || return 1
  { printf '## Catalogue\n\n'; cat "$catalogue"; printf '\n## Prompt\n\n%s\n' "${prompt:0:4000}"; } > "$rin"
  answer=$(brain_model haiku "$BRAIN_PROMPTS/router.md" "$rin" "$secs" | brain_json)
  rm -f "$rin"
  [ -n "$answer" ] || return 1
  # The skills the model may invoke, by their catalogue name.
  skills=$(awk -F' [|] ' '$2 == "skill" && $3 == "yes" { n = $1; gsub(/^[|] `|`$/, "", n); print n }' "$catalogue")
  IFS=$'\t' read -r pick why < <(printf '%s' "$answer" | jq -r '
    select(type == "object" and ((.confidence | tonumber? // 0) >= 0.7) and (.skill | type == "string"))
    | [(.skill | ltrimstr("/")), ((.why // "") | tostring | gsub("[\\s<>]+"; " ") | .[:200])] | @tsv' 2>/dev/null)
  [ -n "${pick:-}" ] && [ "$pick" != none ] || return 0
  if ! printf '%s\n' "$skills" | grep -qxF -- "$pick"; then
    # A bare name counts when exactly one catalogue name ends in :<name>.
    match=$(printf '%s\n' "$skills" | grep -F -- ":$pick" | awk -v p=":$pick" 'substr($0, length($0) - length(p) + 1) == p')
    [ "$(printf '%s' "$match" | grep -c .)" -eq 1 ] || return 0
    pick=$match
  fi
  why=$(printf '%s' "${why:-}" | sed 's/^ *//; s/ *$//')
  printf '%s\t%s' "$pick" "$why"
}
