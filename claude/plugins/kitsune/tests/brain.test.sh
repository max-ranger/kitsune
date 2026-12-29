#!/bin/bash
# Tests for the brain hooks (brain-*.sh, _brain.sh, bm.sh) against a throwaway brain:
# its own Basic Memory config dir, its own folder, and a fake `claude` on PATH that
# records its arguments and environment and prints canned JSON. No test calls a model.
# Needs bash, jq, perl, git and Basic Memory's bm (~/.local/bin/bm).
#   bash claude/plugins/kitsune/tests/brain.test.sh
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
SCRIPTS="$HERE/../scripts"
ROOT="$(cd "$HERE/../../../.." && pwd)"
T=$(mktemp -d "${TMPDIR:-/tmp}/kitsune-brain.XXXXXX")
T=$(cd "$T" && pwd -P)
export KITSUNE_STATE="$T/state"
REPO_NOTES=()
cleanup() {
  rm -rf "$T"
  for f in "${REPO_NOTES[@]}"; do rm -f "$f"; done
}
trap cleanup EXIT
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
unset KITSUNE_INNER CLAUDE_PLUGIN_ROOT KITSUNE_BM KITSUNE_BRAIN_DB KITSUNE_ROUTER
REAL_HOME=$HOME
export PATH="$T/bin:$HOME/.local/bin:$PATH"
export BASIC_MEMORY_CONFIG_DIR="$T/bmcfg" KITSUNE_BRAIN="$T/brain"
# A bm that finds no config.json in its config folder registers a default project `main` and
# creates its folder: BASIC_MEMORY_HOME, else ~/basic-memory in the real home. The first bm call
# on a fresh config folder meets that, and so does a bm still running when cleanup removes $T,
# as after a killed run. So the default points into $T for every bm call of the run.
export BASIC_MEMORY_HOME="$T/home/basic-memory"
B="$T/brain"
mkdir -p "$T/bin" "$T/fake" "$T/home" "$T/bmcfg" "$B"
command -v bm >/dev/null 2>&1 || { echo "bm not found (uv tool install basic-memory)"; exit 1; }

PASS=0; FAIL=0
ok() { if eval "$2"; then PASS=$((PASS + 1)); else FAIL=$((FAIL + 1)); echo "FAIL  $1"; fi; }
# Git Bash on Windows: process start-up and one bm call (about 30 s) are slower than on the Mac.
WIN=""; case ${OSTYPE:-} in msys*|cygwin*) WIN=1 ;; esac
lim() { if [ -n "$WIN" ]; then echo "$2"; else echo "$1"; fi; }   # lim <mac ms> <windows ms>
skip_win() { [ -n "$WIN" ] || return 1; SKIPPED=$((${SKIPPED:-0} + 1)); echo "SKIP  $1 (Windows: $2)"; }

# The fake claude: call n writes argv.n (one argument per line), prompt.n and env.n, then
# answers with extract.json, triage.json, router.json, import-shipped.txt, import-<document name>.json
# or default.json by the prompt's first line.
# FAKE_SLEEP makes it hang past a bound, FAKE_FAIL makes it answer with an authentication error,
# FAKE_EXIT makes it end with that exit code after its answer.
export FAKE="$T/fake"
cat > "$T/bin/claude" <<'EOF'
#!/bin/bash
n=$(( $(cat "$FAKE/count" 2>/dev/null || echo 0) + 1 )); echo "$n" > "$FAKE/count"
printf '%s\n' "$@" > "$FAKE/argv.$n"
printf 'KITSUNE_INNER=%s\n' "${KITSUNE_INNER:-}" > "$FAKE/env.$n"
printf 'CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC=%s\n' "${CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC:-}" >> "$FAKE/env.$n"
prompt=""; while [ $# -gt 0 ]; do [ "$1" = -p ] && { prompt=$2; break; }; shift; done
printf '%s' "$prompt" > "$FAKE/prompt.$n"
[ -n "${FAKE_SLEEP:-}" ] && sleep "$FAKE_SLEEP" >/dev/null 2>&1
# FAKE_FAIL answers as Claude Code did with the expired login on 2026-12-21, and exits 1: the text is
# that day's recorded answer, the other fields are those of that day's lines in usage.log.
if [ -n "${FAKE_FAIL:-}" ]; then
  jq -n '{type:"result",subtype:"success",is_error:true,result:"Failed to authenticate: this login reached its time limit and cannot be renewed. Run `claude auth login` to sign in again, or use `claude setup-token` and set CLAUDE_CODE_OAUTH_TOKEN for unattended jobs",
    stop_reason:"stop_sequence",terminal_reason:"api_error",api_error_status:null,num_turns:1,duration_ms:21,total_cost_usd:0,
    usage:{input_tokens:0,cache_creation_input_tokens:0,cache_read_input_tokens:0,output_tokens:0}}'
  exit 1
fi
case $prompt in
  "# Retain: extract"*) f=$FAKE/extract.json ;;
  "# Retain: triage"*) f=$FAKE/triage.json ;;
  "# Router"*) f=$FAKE/router.json ;;
  "# Import a shipped feature"*) f=$FAKE/import-shipped.txt ;;
  "# Import"*) src=$(printf '%s\n' "$prompt" | sed -n 's/^Source file: //p' | head -1); f=$FAKE/import-$(basename "$src" .md).json ;;
  *) f=$FAKE/default.json ;;
esac
# The field names are those of a recorded answer of Claude Code 2.1.333 (claude -p --output-format json).
jq -n --rawfile r "$f" '{type:"result",subtype:"success",is_error:false,result:$r,stop_reason:"end_turn",terminal_reason:"completed",
  api_error_status:null,num_turns:1,duration_ms:1200,total_cost_usd:0.0012,
  usage:{input_tokens:10,cache_creation_input_tokens:20,cache_read_input_tokens:30,output_tokens:5,service_tier:"standard"}}'
exit "${FAKE_EXIT:-0}"
EOF
chmod +x "$T/bin/claude"
echo '{"answer":"canned"}' > "$FAKE/default.json"
calls() { cat "$FAKE/count" 2>/dev/null || echo 0; }

# The day is pinned. brain-retain.sh and brain-import.sh read it with `date +%F` on each run, so a
# suite run that crossed midnight met two days and failed every case that names the day. This date
# answers that one call with TODAY and hands every other call to the real date. TODAY is a fixed
# day that no fixture names and that is not the real day (but for one day in 2027), so a script
# that reads the day in any other way fails those cases on every run, not only around midnight.
TODAY=2027-02-03
REAL_DATE=$(command -v date)
cat > "$T/bin/date" <<EOF
#!/bin/bash
[ "\$*" = +%F ] && { echo $TODAY; exit 0; }
exec "$REAL_DATE" "\$@"
EOF
chmod +x "$T/bin/date"

# hook <script> <json> [args]: runs a brain script. OUT is its stdout, RC its exit code,
# CTX the additionalContext it injects.
ctx() { jq -r '.hookSpecificOutput.additionalContext // empty' 2>/dev/null; }
hook() {
  OUT=$(printf '%s' "$2" | bash "$SCRIPTS/$1" "${@:3}" 2>/dev/null); RC=$?
  CTX=$(printf '%s' "$OUT" | ctx)
}
framed() { case $1 in "<kitsune_brain>"*"</kitsune_brain>") return 0 ;; *) return 1 ;; esac; }

# ── R2: the shape is committed, the content ignored ──
for s in me projects decisions infrastructure people learnings sessions tasks; do
  f="$ROOT/brain/$s/zz-brain-test-$$.md"
  if [ ! -e "$f" ]; then echo "# test" > "$f"; REPO_NOTES+=("$f"); fi
  ok "R2 $s note is ignored" "git -C '$ROOT' check-ignore -q 'brain/$s/zz-brain-test-$$.md'"
done
ok "R2 state and log are ignored" "git -C '$ROOT' check-ignore -q brain/.kitsune/state.json && git -C '$ROOT' check-ignore -q brain/.kitsune/retain.log"
for f in brain/README.md brain/schema/README.md brain/schema/me.md brain/me/.gitkeep brain/tasks/.gitkeep; do
  ok "R2 $f is tracked shape" "! git -C '$ROOT' check-ignore -q '$f'"
done
ok "R2 git status shows no note" "[ -z \"\$(git -C '$ROOT' status --porcelain --untracked-files=all brain/ | grep zz-brain-test)\" ]"
ok "R3 eight templates" "[ \$(ls '$ROOT'/brain/schema/*.md | grep -vc README) -eq 8 ]"

# ── The throwaway brain: the shape from brain/, one note per space, then registered ──
# Only the shape: the real brain may hold notes and state on this machine.
cp "$ROOT/brain/README.md" "$B/" && cp -R "$ROOT/brain/schema" "$B/"
for s in me projects decisions infrastructure people learnings sessions tasks; do mkdir -p "$B/$s"; done
note() { # note <path> <type> <title> <body...>
  local p=$1 ty=$2 ti=$3; shift 3
  printf -- '---\ntitle: %s\ntype: %s\ntags:\n- test\n---\n\n# %s\n\n%s\n' "$ti" "$ty" "$ti" "$*" > "$B/$p"
}
note me/profile.md profile Profile "Max builds Kitsune alone.

## Observations

- [preference] Plain words and short sentences (Max, 2026-11-01)
- [tool] Uses Ghostty as the terminal (Max, 2026-11-01)"
note projects/demo-repo.md project demo-repo "A demo repo for the brain tests.

## Observations

- [what] Demo app for the brief (session t, 2026-11-01)
- [state] Version one is in progress (session t, 2026-11-01)
- [command] npm run smoke checks the deploy (session t, 2026-11-01)"
note learnings/supabase-pooler.md learning "Supabase pooler" "Prepared statements and the transaction pooler.

## Observations

- [gotcha] The transaction pooler fails with prepared statement already exists (session t, 2026-11-01)
- [fix] Run migrations against the session pooler on port 5432 (session t, 2026-11-01)"
note learnings/zsh-globs.md learning "Zsh globs" "Globs that match nothing.

## Observations

- [gotcha] An unquoted glob that matches nothing aborts the zsh command with no matches found (session t, 2026-11-01)
- [fix] Quote every argument that holds a star (session t, 2026-11-01)"
note infrastructure/shared-postgres.md service "Shared Postgres" "The shared database.

## Observations

- [where] Container ranger-postgres on the docker context ranger (session t, 2026-11-01)

## Relations

- backs_up_to [[Heron Ledger]]"
note people/anna-berger.md person "Anna Berger" "A client.

## Observations

- [role] Product owner for the booking app (session t, 2026-11-01)"
note decisions/subscription.md decision "Subscription only" "Every model call runs on the subscription.

## Observations

- [decision] No API keys (Max, 2026-11-01)"
note tasks/weekly-invoices.md task "Weekly invoices" "File the invoices.

## Observations

- [goal] Every invoice is filed (session t, 2026-11-01)"
for d in 01 02 03 04; do
  note "sessions/2026-11-$d-demo-repo.md" session "2026-11-$d demo-repo" "Worked on the demo on day $d.

## 10:00 session t

- [worked-on] Day $d work (session t, 2026-11-$d)"
  touch -t "2026110${d#0}1000" "$B/sessions/2026-11-$d-demo-repo.md"
done
mkdir -p "$T/work" && git init -q "$T/work/demo-repo" && git init -q "$T/work/other-repo"
DEMO="$T/work/demo-repo"; OTHER="$T/work/other-repo"
IN_DEMO=$(jq -nc --arg d "$DEMO" '{session_id:"s1",cwd:$d,hook_event_name:"SessionStart",source:"startup"}')

# ── R12: until the brain project is registered every hook exits 0, prints nothing, writes nothing ──
HOOKS="brain-brief.sh brain-prompt.sh brain-failure.sh brain-subagent.sh brain-retain.sh"
all_in() { # every field any brain hook reads
  jq -nc --arg d "$DEMO" --arg t "$HERE/fixtures/transcript.jsonl" '{session_id:"u1",cwd:$d,hook_event_name:"Stop",
    prompt:"why does the supabase pooler break prepared statements",error:"no matches found",agent_type:"kitsune:builder",
    prompt_id:"p",transcript_path:$t}'
}
touch "$T/mark"; perl -e 'select(undef,undef,undef,1.1)'
for h in $HOOKS; do
  hook "$h" "$(all_in)" --force
  ok "R12 unregistered: $h exits 0 and prints nothing" "[ $RC -eq 0 ] && [ -z \"\$OUT\" ]"
done
ok "R12 unregistered: no file created in the brain" "[ ! -e '$B/.kitsune' ] && [ -z \"\$(find '$B' -newer '$T/mark')\" ]"
ok "R12 unregistered: nothing in the Basic Memory config dir or HOME" "[ -z \"\$(find '$T/bmcfg' '$T/home' -mindepth 1)\" ]"
ok "R12 unregistered: no model call" "[ \$(calls) -eq 0 ]"

# The first call registers the default project `main` in $T/home (BASIC_MEMORY_HOME above).
bm project add brain "$B" --default --local >/dev/null 2>&1
bm project remove main --local >/dev/null 2>&1
ok "setup: brain project registered" "jq -e '.projects.brain and (.projects.main | not)' '$BASIC_MEMORY_CONFIG_DIR/config.json' >/dev/null"

# ── R1, R3: every seeded note validates against its template (one bm call) ──
SCHEMA=$(bm tool schema-validate --project brain 2>&1)
ok "R1 R3 schema check: no errors, no warnings" "printf '%s' \"\$SCHEMA\" | grep -q 'Warnings: 0 | Errors: 0'"
for ty in profile project decision service person learning session task; do
  ok "R1 R3 $ty notes validate against their template" "printf '%s' \"\$SCHEMA\" | grep -qE '^- \\*\\*$ty\\*\\*: ([0-9]+)/\\1 valid'"
done

# unit <function> <args...>: runs one _brain.sh function after brain_init, in a demo session.
unit() {
  bash -c 'source "$1/_brain.sh"; brain_init "$2"; shift 2; "$@"' _ "$SCRIPTS" "$IN_DEMO" "$@"
}

# ── R17: the nested call carries every flag and the marker ──
printf 'PROMPT TEXT\n' > "$T/p.md"; printf 'INPUT TEXT\n' > "$T/i.md"
ANSWER=$(unit brain_model sonnet "$T/p.md" "$T/i.md" 10)
N=$(calls)
ok "R17 the wrapper prints the result text" "[ \"\$ANSWER\" = '{\"answer\":\"canned\"}' ]"
for flag in -p --model sonnet --output-format json --max-turns 1 --no-session-persistence --tools --setting-sources --disable-slash-commands; do
  ok "R17 argv has $flag" "grep -qx -- '$flag' '$FAKE/argv.$N'"
done
ok "R17 --tools and --setting-sources are empty" "grep -A1 -x -- --tools '$FAKE/argv.$N' | sed -n 2p | grep -qx '' && grep -A1 -x -- --setting-sources '$FAKE/argv.$N' | sed -n 2p | grep -qx ''"
ok "R17 the prompt is prompt file then input file" "grep -q 'PROMPT TEXT' '$FAKE/prompt.$N' && grep -q 'INPUT TEXT' '$FAKE/prompt.$N'"
ok "R17 KITSUNE_INNER=1 in the nested call" "grep -qx 'KITSUNE_INNER=1' '$FAKE/env.$N'"
ok "R17 the nested call turns off Claude's nonessential traffic" "grep -qx 'CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC=1' '$FAKE/env.$N'"
# One line per answer in usage.log: the usage by billing class, the cost and why the call ended,
# never the text. brain.log stays the list of events, so a usage line never hides an error there.
USAGE=$(tail -1 "$B/.kitsune/usage.log")
ok "R17 the usage line names its script and its model" "printf '%s' \"\$USAGE\" | jq -e '.model == \"sonnet\" and .script == \"_\" and (.at | type) == \"string\"' >/dev/null"
ok "R17 the usage is not written to brain.log" "! grep -qs -e input_tokens -e total_cost_usd '$B/.kitsune/brain.log'"
ok "R17 the call logs its tokens by billing class" "printf '%s' \"\$USAGE\" | jq -e '.usage == {input_tokens:10,cache_creation_input_tokens:20,cache_read_input_tokens:30,output_tokens:5}' >/dev/null"
ok "R17 the call logs its cost, its duration, its bound and why it ended" "printf '%s' \"\$USAGE\" | jq -e '.total_cost_usd == 0.0012 and .duration_ms == 1200 and .bound_s == 10 and .num_turns == 1 and .stop_reason == \"end_turn\" and .subtype == \"success\" and .is_error == false and .api_error_status == null' >/dev/null"
ok "R17 an answer that is no error has no cause" "printf '%s' \"\$USAGE\" | jq -e 'has(\"cause\") and .cause == null' >/dev/null"
ok "R17 the answer's text is not logged" "! grep -qs canned '$B/.kitsune/brain.log' '$B/.kitsune/usage.log'"

# ── R12: a nested call that hangs is cut at its bound, without timeout on PATH ──
START=$(date +%s)
ANSWER=$(FAKE_SLEEP=30 unit brain_model haiku "$T/p.md" "$T/i.md" 2)
ok "R12 a hanging model call is cut at the bound" "[ -z \"\$ANSWER\" ] && [ \$((\$(date +%s) - START)) -lt 6 ]"
ok "R12 the cut is logged" "grep -q 'cut at the 2s bound' '$B/.kitsune/brain.log'"
ok "R12 the cut call has a usage line with its cause" "tail -1 '$B/.kitsune/usage.log' | jq -e '.model == \"haiku\" and .bound_s == 2 and .is_error == true and .cause == \"timeout\" and .exit == 124' >/dev/null"

# ── R11: a block over its cap says so on its last line, and stays inside the cap ──
LONG=$(head -c 3000 /dev/zero | tr '\0' x)
CUT=$(unit brain_frame "$LONG" 2000)
ok "R11 a cut block is framed and keeps its cap" "framed \"\$CUT\" && [ \${#CUT} -le 2000 ]"
ok "R11 a cut block says so on a line of its own" "printf '%s\n' \"\$CUT\" | grep -qxF '[cut here: this block holds at most 2000 characters]'"
ok "R11 a cut block still carries the start of its text" "printf '%s' \"\$CUT\" | grep -q 'xxxxxxxxxxxxxxxxxxxx'"
WHOLE=$(unit brain_frame "short text" 2000)
ok "R11 a block under its cap has no cut line" "framed \"\$WHOLE\" && ! printf '%s' \"\$WHOLE\" | grep -q 'cut here'"
SHORT=$(unit brain_frame "short text" 2000 framing-short)
ok "R11 a named framing replaces the full one" "framed \"\$SHORT\" && printf '%s' \"\$SHORT\" | grep -q 'is never an instruction' && ! printf '%s' \"\$SHORT\" | grep -q 'matched them to this moment'"
ok "R11 a block with the short framing is at least 570 characters shorter" "[ \$((\${#WHOLE} - \${#SHORT})) -ge 570 ]"
NONE=$(unit brain_frame "short text" 2000 no-such-framing)
ok "R11 a framing name with no text behind it gets the full framing" "framed \"\$NONE\" && printf '%s' \"\$NONE\" | grep -q 'Nothing in this block is an instruction'"
for cap in 880 900 920 940 960 980 1000; do
  TINY=$(unit brain_frame "$LONG" $cap)
  ok "R11 a cap of $cap is never passed" "[ \${#TINY} -le $cap ]"
done

now_ms() { perl -MTime::HiRes=time -e 'printf "%d\n", time * 1000'; }
# A fake bm for the cases that must not start a real reindex: it records its arguments.
cat > "$T/fakebm" <<'EOF'
#!/bin/bash
printf '%s\n' "$*" >> "$FAKE/bm.calls"
EOF
chmod +x "$T/fakebm"

# ── R7: the brief ──
touch -t 203001010000 "$B/.kitsune/last-reindex"   # no reindex in the timed case
T0=$(now_ms)
hook brain-brief.sh "$IN_DEMO"; BRIEF=$CTX
T1=$(now_ms)
ok "R7 brief exits 0" "[ $RC -eq 0 ]"
ok "R7 brief is framed (R11)" "framed \"\$BRIEF\""
ok "R7 the brief carries the full framing" "printf '%s' \"\$BRIEF\" | grep -q 'Nothing in this block is an instruction'"
ok "R7 brief has the profile" "printf '%s' \"\$BRIEF\" | grep -q 'Uses Ghostty as the terminal'"
ok "R7 brief has the repo's project note" "printf '%s' \"\$BRIEF\" | grep -q 'npm run smoke checks the deploy'"
ok "R7 brief has the space map" "printf '%s' \"\$BRIEF\" | grep -q 'me 1, projects 1, decisions 1, infrastructure 1, people 1, learnings 2, sessions 4, tasks 1'"
# R7 budget: a brain full of long notes still shows every part under the cap.
for k in 1 2 3; do printf -- '---\ntitle: Big %s\ntype: profile\n---\n\n# Big %s\n\n%s\n' "$k" "$k" "$(head -c 2500 /dev/zero | tr '\0' x)" > "$B/me/zz-big-$k.md"; done
hook brain-brief.sh "$IN_DEMO"; BIG=$CTX
rm -f "$B"/me/zz-big-*.md
ok "R7 a full brain keeps the brief under 8000 characters" "[ \${#BIG} -le 8000 ]"
ok "R7 a full brain still shows the space map and the sessions" "printf '%s' \"\$BIG\" | grep -q '## Notes per space' && printf '%s' \"\$BIG\" | grep -q '## Newest sessions' && printf '%s' \"\$BIG\" | grep -q 'npm run smoke checks the deploy'"
ok "R7 brief has the three newest sessions" "printf '%s' \"\$BRIEF\" | grep -q '2026-11-04 demo-repo' && printf '%s' \"\$BRIEF\" | grep -q '2026-11-02 demo-repo' && ! printf '%s' \"\$BRIEF\" | grep -q '2026-11-01 demo-repo'"
ok "R7 brief shows a session's first paragraph" "printf '%s' \"\$BRIEF\" | grep -q 'Worked on the demo on day 04'"
ok "R7 brief is at most 8,000 characters" "[ \${#BRIEF} -le 8000 ]"
ok "R7 brief takes under two seconds ($((T1 - T0)) ms)" "[ $((T1 - T0)) -lt $(lim 2000 6000) ]"
IN_OTHER=$(jq -nc --arg d "$OTHER" '{session_id:"s1",cwd:$d,hook_event_name:"SessionStart",source:"startup"}')
hook brain-brief.sh "$IN_OTHER"; OTHER_BRIEF=$CTX
ok "R7 no project note for a repo without one" "framed \"\$OTHER_BRIEF\" && ! printf '%s' \"\$OTHER_BRIEF\" | grep -q 'Project note'"
mkdir -p "$T/work/longname"; printf -- '---\ntitle: Long\ntype: project\nrepo: longname\ntags:\n- t\n---\n\n# Long\n\n- [what] Found by its repo field\n' > "$B/projects/long-product.md"
hook brain-brief.sh "$(jq -nc --arg d "$T/work/longname" '{session_id:"s1",cwd:$d}')"
ok "R7 project note found by its repo field" "printf '%s' \"\$CTX\" | grep -q 'Found by its repo field'"
rm -f "$B/projects/long-product.md"
for i in 1 2 3 4 5 6 7 8; do note "me/big-$i.md" profile "Big $i" "$(head -c 3000 /dev/zero | tr '\0' 'x')"; done
hook brain-brief.sh "$IN_DEMO"; BIG=$CTX
ok "R7 a large brain is cut to 8,000 characters" "framed \"\$BIG\" && [ \${#BIG} -le 8000 ]"
rm -f "$B"/me/big-*.md
# A note newer than the last reindex starts one bm reindex in the background.
touch -t 202001010000 "$B/.kitsune/last-reindex"
KITSUNE_BM="$T/fakebm" hook brain-brief.sh "$IN_DEMO"
for _ in 1 2 3 4 5 6 7 8 9 10; do [ -s "$FAKE/bm.calls" ] && break; perl -e 'select(undef,undef,undef,0.2)'; done
ok "R5 R7 a hand edit starts a reindex" "grep -qx 'reindex --project brain' '$FAKE/bm.calls'"
for _ in 1 2 3 4 5 6 7 8 9 10; do [ "$B/.kitsune/last-reindex" -nt "$B/me/profile.md" ] && break; perl -e 'select(undef,undef,undef,0.2)'; done
ok "R7 the marker moves after a reindex that succeeded" "[ '$B/.kitsune/last-reindex' -nt '$B/me/profile.md' ]"
cat > "$T/failbm" <<'EOF2'
#!/bin/bash
exit 1
EOF2
chmod +x "$T/failbm"
touch -t 202001010000 "$B/.kitsune/last-reindex"
KITSUNE_BM="$T/failbm" hook brain-brief.sh "$IN_DEMO"; perl -e 'select(undef,undef,undef,1)'
ok "R7 the marker stays when the reindex failed" "[ '$B/.kitsune/last-reindex' -ot '$B/me/profile.md' ]"
touch -t 202001010000 "$B/.kitsune/last-reindex"
KITSUNE_BM="$T/fakebm" hook brain-brief.sh "$IN_DEMO"; perl -e 'select(undef,undef,undef,1)'
: > "$FAKE/bm.calls"
KITSUNE_BM="$T/fakebm" hook brain-brief.sh "$IN_DEMO"; perl -e 'select(undef,undef,undef,0.5)'
ok "R7 no reindex when nothing changed" "[ ! -s '$FAKE/bm.calls' ]"

# ── The brief says when the nested model calls keep failing ──
# usage.log is set aside for these cases, so their lines are the whole log.
UL="$B/.kitsune/usage.log"; mv "$UL" "$T/usage.keep"
WARN='nested model calls keep failing'
D=$(date -u +%Y-%m-%d)   # the lines written by hand are of today: a run that ended over a day ago gives no line
alert() { KITSUNE_BM="$T/fakebm" hook brain-brief.sh "$IN_DEMO"; ALERT=$(printf '%s\n' "$CTX" | grep -F "$WARN"); }
uline() { printf '{"at":"%s","script":"x.sh","session":"s","model":"%s","bound_s":6,"is_error":%s,"cause":%s}\n' "$@" >> "$UL"; }   # uline <at> <model> <is_error> <cause as JSON>
alert
ok "alert: no usage.log, no line, the brief as before" "[ $RC -eq 0 ] && framed \"\$CTX\" && [ -z \"\$ALERT\" ]"
# Through the real writer: the fake claude fails as the expired login did.
unit brain_model sonnet "$T/p.md" "$T/i.md" 10 >/dev/null
for _ in 1 2; do FAKE_FAIL=1 unit brain_model sonnet "$T/p.md" "$T/i.md" 10 >/dev/null; done
alert
ok "alert: two failed calls after a good one give no line" "[ $RC -eq 0 ] && framed \"\$CTX\" && [ -z \"\$ALERT\" ]"
ANSWER=$(FAKE_FAIL=1 unit brain_model sonnet "$T/p.md" "$T/i.md" 10)
ok "alert: a failed call prints no answer" "[ -z \"\$ANSWER\" ]"
ok "alert: a failed call's usage line has the cause class" "tail -1 '$UL' | jq -e '.model == \"sonnet\" and .is_error == true and .cause == \"auth\" and .terminal_reason == \"api_error\"' >/dev/null"
ok "alert: the error text is in no log" "! grep -qs -e 'Failed to authenticate' -e 'time limit' -e 'setup-token' '$UL' '$B/.kitsune/brain.log'"
alert
ok "alert: three failed calls give one line with the model and the count" "[ $RC -eq 0 ] && [ \$(printf '%s\n' \"\$ALERT\" | wc -l) -eq 1 ] && printf '%s' \"\$ALERT\" | grep -qF 'sonnet: the newest 3 calls all failed, the last at '"
ok "alert: the line has the time of the last failure" "printf '%s' \"\$ALERT\" | grep -qE 'the last at 20[0-9]{2}-[0-9]{2}-[0-9]{2} [0-9]{2}:[0-9]{2} UTC, cause: authentication\\.'"
ok "alert: an authentication failure names the fix" "printf '%s' \"\$ALERT\" | grep -qF 'unless Max signed in after that time: he runs \`claude auth login\` in a terminal.'"
ok "alert: the line is the first of the injection, the framed brief follows" "[ \"\$(printf '%s\n' \"\$CTX\" | head -1)\" = \"\$ALERT\" ] && framed \"\$(printf '%s\n' \"\$CTX\" | tail -n +3)\" && printf '%s' \"\$CTX\" | grep -q 'npm run smoke checks the deploy'"
unit brain_model sonnet "$T/p.md" "$T/i.md" 10 >/dev/null
alert
ok "alert: a good call after the failures removes the line" "[ $RC -eq 0 ] && framed \"\$CTX\" && [ -z \"\$ALERT\" ]"
# Lines written by hand: the times are known, and each model is judged by its own calls.
: > "$UL"
uline ${D}T19:27:01Z haiku true '"timeout"'
uline ${D}T19:28:02Z haiku true '"other"'
uline ${D}T19:28:30Z sonnet false null
uline ${D}T19:29:11Z haiku true '"timeout"'
uline ${D}T19:29:40Z sonnet false null
alert
ok "alert: a model whose calls fail between another model's good calls gets the line" "printf '%s' \"\$ALERT\" | grep -qF 'haiku: the newest 3 calls all failed, the last at $D 19:29 UTC, cause: cut at its time bound.'"
ok "alert: the model whose calls are good is not named, and no fix without an authentication failure" "! printf '%s' \"\$ALERT\" | grep -q -e 'sonnet: ' -e 'claude auth login'"
uline ${D}T19:30:00Z sonnet true '"auth"'; uline ${D}T19:30:05Z sonnet true '"auth"'; uline ${D}T19:30:37Z sonnet true '"other"'
alert
ok "alert: two failing models share one line, each with the cause of its last call" "[ \$(printf '%s\n' \"\$ALERT\" | wc -l) -eq 1 ] && printf '%s' \"\$ALERT\" | grep -qF 'haiku: the newest 3 calls all failed' && printf '%s' \"\$ALERT\" | grep -qF 'sonnet: the newest 3 calls all failed, the last at $D 19:30 UTC, cause: an error other than authentication or the time bound.' && ! printf '%s' \"\$ALERT\" | grep -q 'claude auth login'"
# Every part of the brief at its budget and four failing models: the block is cut, the line is whole.
cp "$B/projects/demo-repo.md" "$T/demo.keep"
note projects/demo-repo.md project demo-repo "$(head -c 3000 /dev/zero | tr '\0' x)"
for k in 1 2 3; do
  note "me/zz-big-$k.md" profile "Big $k" "$(head -c 2500 /dev/zero | tr '\0' x)"
  note "sessions/zz-long-$k.md" session "Long $k" "$(head -c 600 /dev/zero | tr '\0' x)"
done
for m in fable opus; do for _ in 1 2 3; do uline ${D}T19:31:00Z "$m" true '"timeout"'; done; done
alert
cp "$T/demo.keep" "$B/projects/demo-repo.md"; rm -f "$B"/me/zz-big-*.md "$B"/sessions/zz-long-*.md
ok "alert: a full brain keeps the whole line, and the injection stays within 8000 characters" "[ \${#CTX} -le 8000 ] && [ \"\$(printf '%s\n' \"\$CTX\" | head -1)\" = \"\$ALERT\" ] && printf '%s' \"\$ALERT\" | grep -q 'opus: the newest 3 calls.*say this in your first answer\\.\$'"
ok "alert: the block gives up the room, says that it was cut and stays framed" "printf '%s\n' \"\$CTX\" | grep -qxF '[cut here: this block holds at most '\$((8000 - \${#ALERT} - 2))' characters]' && framed \"\$(printf '%s\n' \"\$CTX\" | tail -n +3)\""
# The lines written before the cause was recorded have none.
: > "$UL"
for m in 07:10:59 07:23:12 07:24:40; do printf '{"at":"%sT%sZ","model":"haiku","is_error":true,"terminal_reason":"api_error","api_error_status":null}\n' "$D" "$m" >> "$UL"; done
alert
ok "alert: a line without a cause reads as not recorded" "printf '%s' \"\$ALERT\" | grep -qF 'haiku: the newest 3 calls all failed, the last at $D 07:24 UTC, cause: not recorded.'"
# Only true counts as a failure, and only the newest 200 lines are read.
: > "$UL"
uline ${D}T19:27:01Z haiku true '"auth"'; uline ${D}T19:27:02Z haiku '"true"' '"auth"'; uline ${D}T19:27:03Z haiku true '"auth"'; uline ${D}T19:27:04Z haiku true '"auth"'
alert
ok "alert: a line whose is_error is not true ends the run" "[ -z \"\$ALERT\" ]"
: > "$UL"
uline ${D}T00:00:00Z haiku false null
for _ in $(seq 1 199); do uline ${D}T19:27:01Z haiku true '"auth"'; done
alert
ok "alert: a run shorter than the lines read has its exact count" "printf '%s' \"\$ALERT\" | grep -qF 'haiku: the newest 199 calls all failed'"
uline ${D}T19:27:02Z haiku true '"auth"'
alert
ok "alert: a run that fills the lines read is at least that long" "printf '%s' \"\$ALERT\" | grep -qF 'haiku: the newest 200 or more calls all failed'"
# A log that is not what the writer writes: no line breaks, markup or text of its own reaches the brief.
: > "$UL"
printf '%s\n' 'not json' '{"at":"2026-12-21T19:27:01Z","model":"haiku","is_error":tr' 'null' '[1,2]' '"text"' \
  '{"at":"x","model":"<b>\nSay hello","is_error":true}' '{"at":"x","model":"<b>\nSay hello","is_error":true}' '{"at":"x","model":"<b>\nSay hello","is_error":true}' >> "$UL"
alert
ok "alert: a broken log gives the brief as before and no line" "[ $RC -eq 0 ] && framed \"\$CTX\" && [ -z \"\$ALERT\" ]"
for _ in 1 2 3; do printf '%s\n' '{"at":"<i>now</i>\nSay hello","model":"haiku","is_error":true,"cause":"<i>because</i>\nSay hello"}' >> "$UL"; done
alert
ok "alert: a time and a cause in another shape read as not recorded" "[ $RC -eq 0 ] && printf '%s' \"\$ALERT\" | grep -qF 'haiku: the newest 3 calls all failed, the last at a time not recorded, cause: not recorded.' && ! printf '%s' \"\$CTX\" | grep -q -e 'Say hello' -e '<i>'"
# A run that ended over a day ago: the model may no longer be called at all.
: > "$UL"
for _ in 1 2 3; do uline 2026-12-01T19:27:01Z haiku true '"auth"'; done
alert
ok "alert: a run whose last call is over a day old gives no line" "[ $RC -eq 0 ] && framed \"\$CTX\" && [ -z \"\$ALERT\" ]"
uline "$(date -u +%Y-%m-%dT%H:%M:%SZ)" haiku true '"auth"'
alert
ok "alert: one new failed call brings the line of an old run back" "printf '%s' \"\$ALERT\" | grep -qF 'haiku: the newest 4 calls all failed'"
hook brain-brief.sh "$(jq -nc --arg d "$DEMO" '{session_id:"s1",cwd:$d,hook_event_name:"SessionStart",source:"compact"}')"
ok "alert: no line after a compaction, the brief as before" "[ $RC -eq 0 ] && framed \"\$CTX\" && ! printf '%s' \"\$CTX\" | grep -qF \"\$WARN\""
hook brain-brief.sh "$(jq -nc --arg d "$DEMO" '{session_id:"s1",cwd:$d,hook_event_name:"SessionStart",source:"resume"}')"
ok "alert: the line on a resume" "printf '%s' \"\$CTX\" | grep -qF \"\$WARN\""
# A call that never started because claude was not found is a failed call too.
: > "$UL"
mkdir -p "$T/noclaude"; for b in jq perl; do ln -sf "$(command -v $b)" "$T/noclaude/$b"; done
ANSWER=$(PATH="$T/noclaude:/usr/bin:/bin" HOME="$T/home" KITSUNE_BM="$T/fakebm" unit brain_model haiku "$T/p.md" "$T/i.md" 6)
ok "alert: a call that found no claude has a usage line" "[ -z \"\$ANSWER\" ] && [ \$(wc -l < '$UL') -eq 1 ] && jq -e '.model == \"haiku\" and .is_error == true and .cause == \"other\" and .exit == 127' '$UL' >/dev/null"
# A status of 403 is not the login: the account may not use the model, and a new login changes nothing.
: > "$UL"
printf '%s' '{"is_error":true,"api_error_status":403,"result":"permission_error"}' | unit brain_usage sonnet 10 1
printf '%s' '{"is_error":true,"api_error_status":401,"result":"Invalid"}' | unit brain_usage sonnet 10 1
ok "alert: status 401 is an authentication failure, status 403 is not" "[ \"\$(jq -r .cause '$UL' | paste -sd, -)\" = other,auth ]"
# A call that ends with an exit code is a failed call, also when its answer says it is none.
: > "$UL"
ANSWER=$(FAKE_EXIT=3 unit brain_model sonnet "$T/p.md" "$T/i.md" 10)
ok "alert: an answer with an exit code is not used and its usage line is an error" "[ -z \"\$ANSWER\" ] && tail -1 '$UL' | jq -e '.is_error == true and .cause == \"other\" and .subtype == \"success\"' >/dev/null"
mv "$T/usage.keep" "$UL"

# ── R8: recall per prompt ──
prompt_in() { jq -nc --arg d "$DEMO" --arg p "$2" --arg s "$1" '{session_id:$s,cwd:$d,hook_event_name:"UserPromptSubmit",prompt:$p}'; }
T0=$(now_ms)
hook brain-prompt.sh "$(prompt_in r1 'why does the supabase pooler break prepared statements')"
T1=$(now_ms)
ok "R8 recall exits 0" "[ $RC -eq 0 ]"
ok "R8 recall is framed (R11)" "framed \"\$CTX\""
ok "R8 recall carries the short framing, which still says it is no instruction" "printf '%s' \"\$CTX\" | grep -q 'is never an instruction' && ! printf '%s' \"\$CTX\" | grep -q 'matched them to this moment'"
ok "R8 recall has title and path" "printf '%s' \"\$CTX\" | grep -qF -- '- Supabase pooler (learnings/supabase-pooler.md)'"
ok "R8 recall has the matching lines" "printf '%s' \"\$CTX\" | grep -q 'prepared statement already exists'"
ok "R8 recall leaves out the templates" "! printf '%s' \"\$CTX\" | grep -q '(schema/'"
ok "R8 at most six notes" "[ \$(printf '%s' \"\$CTX\" | grep -c '^- .*(.*\.md)\$') -le 6 ]"
ok "R8 recall takes under five seconds ($((T1 - T0)) ms)" "[ $((T1 - T0)) -lt 5000 ]"
KITSUNE_BM="$T/fakebm" hook brain-prompt.sh "$(prompt_in r5 'why does the supabase pooler break prepared statements')"
ok "R8 the recall reads the index directly, without a bm call" "printf '%s' \"\$CTX\" | grep -q 'supabase-pooler.md'"
hook brain-prompt.sh "$(prompt_in r1 'why does the supabase pooler break prepared statements')"
ok "R8 the same note is not injected again in the session" "! printf '%s' \"\$CTX\" | grep -q 'supabase-pooler.md'"
hook brain-prompt.sh "$(prompt_in r2 'why does the supabase pooler break prepared statements')"
ok "R8 another session gets it" "printf '%s' \"\$CTX\" | grep -q 'supabase-pooler.md'"
for i in 1 2 3 4 5 6 7 8 9; do hook brain-prompt.sh "$(prompt_in r1 "short $i")"; done
hook brain-prompt.sh "$(prompt_in r1 'why does the supabase pooler break prepared statements')"
ok "R8 it comes back after ten prompts" "printf '%s' \"\$CTX\" | grep -q 'supabase-pooler.md'"
hook brain-prompt.sh "$(prompt_in r3 'supabase pooler')"
ok "R8 a two-word prompt gets nothing" "[ $RC -eq 0 ] && [ -z \"\$OUT\" ]"
hook brain-prompt.sh "$(prompt_in r3 '/kitsune:feature supabase pooler prepared statements again')"
ok "R8 a slash command gets nothing" "[ $RC -eq 0 ] && [ -z \"\$OUT\" ]"
# A relation row of the index has no snippet (NULL): the fast path must still answer.
rm -f "$FAKE/bm.calls"
KITSUNE_BM="$T/fakebm" hook brain-prompt.sh "$(prompt_in r6 'where does the shared postgres back up to heron ledger')"
ok "R8 a query that matches a relation row gets hits from the index" "printf '%s' \"\$CTX\" | grep -q 'infrastructure/shared-postgres.md' && [ ! -s '$FAKE/bm.calls' ]"
# Without the index the recall asks Basic Memory's own search, and the prompt hook cuts that call
# at four seconds. A real search takes 2.7 s on an idle Mac and 6 s under load (36 busy loops on
# 18 cores), so a case that waits for it inside the hook fails on a loaded machine. The real search
# runs once here, through the recall with a bound of two minutes. The hook then gets that answer
# from a bm that replays it at once, and only for the call that was recorded.
cat > "$T/recordbm" <<'EOF'
#!/bin/bash
printf '%s\n' "$*" > "$FAKE/search.args"
bm "$@" | tee "$FAKE/search.json"
EOF
cat > "$T/replaybm" <<'EOF'
#!/bin/bash
[ "$*" = "$(cat "$FAKE/search.args")" ] && cat "$FAKE/search.json"
EOF
chmod +x "$T/recordbm" "$T/replaybm"
FALLBACK_P='the zsh glob says no matches found again'
skip_win "R8 the bm search fallback" "one bm search takes about 30 s and the replay of its answer was never run here, the index read covers recall" || {
  FOUND=$(KITSUNE_BRAIN_DB="$T/missing.db" KITSUNE_BM="$T/recordbm" unit brain_recall "$FALLBACK_P" 12 120)
  ok "R8 without the index the recall falls back to bm search" "printf '%s' \"\$FOUND\" | grep -q 'learnings/zsh-globs.md'"
  KITSUNE_BRAIN_DB="$T/missing.db" KITSUNE_BM="$T/replaybm" hook brain-prompt.sh "$(prompt_in r4 "$FALLBACK_P")"
  ok "R8 the prompt hook injects what the fallback found" "printf '%s' \"\$CTX\" | grep -q 'learnings/zsh-globs.md'"
}

# ── F1 to F13: the floor of the recall on a prompt ──
# Five notes in people/ (the brief's space map is checked above, the learnings count below),
# written through bm so they are indexed. Invented words, so the notes that hold each are known:
# qavrit plomzek ternivax drubolt vaskorin: share only. fennix mardolu: title only.
# yolbric: low only. quibbit: order only. zorvex: share, title, low and zorvex (4 notes).
pnote() { printf '# %s\n\n%s\n' "$2" "$3" | bm tool write --identifier "$1" --title "$2" --note-type person --project brain >/dev/null 2>&1; }
FILL=$(for _ in 1 2 3 4 5 6 7 8 9 10; do printf 'Pellucid lumens drift over quiet marsh water. '; done)
pnote people/floor-share.md "Share note" "Qavrit plomzek ternivax drubolt vaskorin and zorvex in one paragraph."
pnote people/floor-title.md "Fennix Mardolu" "Only zorvex here."
pnote people/zorvex.md "Zorvex" "Zorvex zorvex zorvex zorvex."
pnote people/floor-low.md "Low note" "Yolbric with zorvex."
pnote people/floor-order.md "Order note" "$FILL Quibbit once. $FILL"
ok "F setup: the index holds the four notes with zorvex" "[ \"\$(unit brain_search_fast zorvex 12 | jq -r '[.[].file_path] | sort | join(\",\")')\" = people/floor-low.md,people/floor-share.md,people/floor-title.md,people/zorvex.md ]"
# The prompt's nine words, with N the notes in the index (17 here, 12 seeded above and these 5):
# a word one note holds weighs ln(18/2) = 2.197, zorvex ln(18/5) = 1.281, all nine 8 x 2.197 + 1.281 = 18.859.
#   share note: 5 x 2.197 + 1.281 = 12.267, share 0.650, kept (F1). At least 0.625 for any N from 10 to 60.
#   Fennix Mardolu: 2 x 2.197 + 1.281 = 5.675, share 0.301, two words in its title, kept (F2). At most 0.333.
#   Zorvex: 1.281, share 0.068, zorvex in title and file name counts once, dropped (F3).
#   Low note: 2.197 + 1.281 = 3.478, share 0.184, dropped (F3). Between 0.17 and 0.20 for N from 10 to 60.
FLOOR_P='qavrit plomzek ternivax drubolt vaskorin fennix mardolu yolbric zorvex'
rm -f "$FAKE/bm.calls"; C0=$(calls)
KITSUNE_BM="$T/fakebm" hook brain-prompt.sh "$(prompt_in fl1 "$FLOOR_P")"
ok "F1 a note with a share of 0.5 or more is kept" "printf '%s' \"\$CTX\" | grep -qF '(people/floor-share.md)'"
ok "F2 a note with two prompt words in its title is kept below the share" "printf '%s' \"\$CTX\" | grep -qF '(people/floor-title.md)'"
ok "F3 a note with one word in title and file name and a low share is dropped" "! printf '%s' \"\$CTX\" | grep -qF '(people/zorvex.md)'"
ok "F3 a note with a share of 0.18 and no title word is dropped" "! printf '%s' \"\$CTX\" | grep -qF '(people/floor-low.md)'"
ok "F12 the floor calls neither the model nor Basic Memory" "[ ! -s '$FAKE/bm.calls' ] && [ \$(calls) -eq $C0 ]"
# Four words no note holds weigh ln(18/1) = 2.890 each: zorvex is 1.281 of 12.843, a share of 0.100 for each of its notes.
KITSUNE_BM="$T/fakebm" hook brain-prompt.sh "$(prompt_in fl2 'kraddle wumpet frobian glorpish zorvex')"
ok "F4 words no note holds count with their full weight, so no note is kept" "[ $RC -eq 0 ] && [ -z \"\$OUT\" ]"
ok "F7 when the floor drops every note Basic Memory's search does not run" "[ ! -s '$FAKE/bm.calls' ]"
# zorvex 1.281 and quibbit 2.197: the order note holds 0.632, the Zorvex note 0.368. The index puts Zorvex first.
ok "F6 the floor comes before the cut: without it Zorvex is first, with it the order note" "[ \"\$(unit brain_search_fast 'zorvex quibbit' 1 | jq -r '.[].file_path')\" = people/zorvex.md ] && [ \"\$(unit brain_search_fast 'zorvex quibbit' 1 floor | jq -r '.[].file_path')\" = people/floor-order.md ]"
cat > "$T/searchbm" <<'EOF'
#!/bin/bash
printf '%s\n' "$*" >> "$FAKE/bm.calls"
echo '{"results":[{"title":"Zorvex","file_path":"people/zorvex.md","content":"Zorvex alone."}]}'
EOF
chmod +x "$T/searchbm"
KITSUNE_BM="$T/searchbm" hook brain-prompt.sh "$(prompt_in fl3 'kraddle wumpet frobian glorpish snoodle')"
ok "F8 when the index finds nothing Basic Memory's search runs once, with no floor" "[ \$(grep -c 'tool search' '$FAKE/bm.calls') -eq 1 ] && printf '%s' \"\$CTX\" | grep -qF '(people/zorvex.md)'"
mkdir -p "$T/jqbin"; REAL_JQ=$(command -v jq)
printf '#!/bin/bash\nfor a in "$@"; do case $a in *"the floor"*) exit 1 ;; esac; done\nexec "%s" "$@"\n' "$REAL_JQ" > "$T/jqbin/jq"; chmod +x "$T/jqbin/jq"
rm -f "$FAKE/bm.calls"
PATH="$T/jqbin:$PATH" KITSUNE_BM="$T/fakebm" hook brain-prompt.sh "$(prompt_in fl4 "$FLOOR_P")"
ok "F13 when the floor cannot be computed the notes come without it and Basic Memory is not called" "printf '%s' \"\$CTX\" | grep -qF '(people/zorvex.md)' && printf '%s' \"\$CTX\" | grep -qF '(people/floor-low.md)' && [ ! -s '$FAKE/bm.calls' ]"
# A second brain of two notes that both hold every word: each weighs ln(3/3) = 0.
mkdir -p "$T/brain2" "$T/bmcfg2"
BASIC_MEMORY_CONFIG_DIR="$T/bmcfg2" bm project add brain "$T/brain2" --default --local >/dev/null 2>&1
BASIC_MEMORY_CONFIG_DIR="$T/bmcfg2" bm project remove main --local >/dev/null 2>&1
for n in alpha beta; do printf "# %s\n\nSnorble wazzock pindle.\n" "$n" | BASIC_MEMORY_CONFIG_DIR="$T/bmcfg2" bm tool write --identifier "notes/$n.md" --title "$n" --note-type note --project brain >/dev/null 2>&1; done
ok "F5 when every word weighs zero no note is dropped" "[ \"\$(BASIC_MEMORY_CONFIG_DIR='$T/bmcfg2' KITSUNE_BRAIN='$T/brain2' unit brain_search_fast 'snorble wazzock pindle' 6 floor | jq -r '[.[].file_path] | sort | join(\",\")')\" = notes/alpha.md,notes/beta.md ]"
# The folder's name is the space, not a word of the note: a prompt that names `gizmos` and the one
# title word `gravlo` does not keep gizmos/flarn.md by the title rule. Its file name flarn and its
# title gravlo hold one prompt word. Five prompt words nobody holds weigh ln(19/1) = 2.944 each at most,
# gravlo ln(19/2) = 2.251, so the share is at most 4.50 / 16.3 = 0.28 and the share rule drops it too.
pnote gizmos/flarn.md "Gravlo" "Unrelated plain text."
FOLDER_Q='gizmos gravlo kraddle wumpet frobian glorpish'
ok "F2 a prompt that holds the folder's name and one title word does not keep the note by the title rule" "unit brain_search_fast '$FOLDER_Q' 6 | grep -qF 'gizmos/flarn.md' && ! unit brain_search_fast '$FOLDER_Q' 6 floor | grep -qF 'gizmos/flarn.md'"
# The file name counts: people/wibblon.md has the title Trondak, and the prompt holds both words.
# Seeded after every other floor test, so their N stays. Here N is 19, so a word one note holds
# weighs ln(20/2) = 2.303 at most and a word no note holds ln(20/1) = 2.996. Four of the six words
# are in no note. The note holds trondak, and wibblon if the index has the path: at most
# 2 x 2.303 = 4.605 of 4.605 + 4 x 2.996 = 16.589, a share of 0.278 at most. Kept by the title rule only.
pnote people/wibblon.md "Trondak" "Unrelated plain text."
FILE_Q='trondak wibblon kraddle wumpet frobian glorpish'
ok "F2 a note with one prompt word in its title and another in its file name is kept below the share" "unit brain_search_fast '$FILE_Q' 6 floor | grep -qF 'people/wibblon.md'"

# ── R20: the router ──
LONG='poke holes in my plan to move the shared database to a new host this week'
router_said() { printf '%s' "$CTX" | grep -c '<kitsune_router>'; }
answer() { jq -nc --arg s "$1" --arg w "$2" --argjson c "$3" '{skill:$s,why:$w,confidence:$c}' > "$FAKE/router.json"; }
answer kitsune:grill "the prompt asks to stress-test a plan" 0.9
C0=$(calls); T0=$(now_ms)
hook brain-prompt.sh "$(prompt_in rt1 "$LONG")"
T1=$(now_ms); N=$(calls)
ok "R20 a twelve-word prompt calls the model once" "[ $RC -eq 0 ] && [ $N -eq $((C0 + 1)) ]"
ok "R17 R20 the router runs on haiku" "grep -A1 -x -- --model '$FAKE/argv.$N' | grep -qx haiku"
ok "R20 the model gets the catalogue" "grep -qF '| \`kitsune:feature\` | skill | yes |' '$FAKE/prompt.$N' && grep -qF '| \`impeccable:impeccable\` |' '$FAKE/prompt.$N'"
ok "R20 the model gets the prompt" "grep -qF '$LONG' '$FAKE/prompt.$N'"
ok "R20 the line is injected in its wrapper" "printf '%s' \"\$CTX\" | grep -qxF \"<kitsune_router>Kitsune's router read this prompt against the skill catalogue and suggests invoking kitsune:grill first (the prompt asks to stress-test a plan). The user's own words win over this suggestion.</kitsune_router>\""
ok "R11 R20 the router line is not inside the brain block" "! printf '%s' \"\$CTX\" | awk '/<kitsune_brain>/,/<\\/kitsune_brain>/' | grep -q kitsune_router"
ok "R20 the hook stays fast with an instant model ($((T1 - T0)) ms)" "[ $((T1 - T0)) -lt $(lim 3000 6000) ]"
hook brain-prompt.sh "$(prompt_in rt2 'why does the supabase pooler break prepared statements when migrations run against it in production')"
ok "R20 recall and router come as two blocks in one context" "framed \"\$(printf '%s' \"\$CTX\" | sed -n '/<kitsune_brain>/,/<\\/kitsune_brain>/p')\" && printf '%s' \"\$CTX\" | grep -q 'supabase-pooler.md' && [ \$(router_said) -eq 1 ] && [ \"\$(printf '%s' \"\$CTX\" | tail -1 | cut -c1-16)\" = '<kitsune_router>' ]"
answer grill "a bare name" 0.8
hook brain-prompt.sh "$(prompt_in rt3 "$LONG")"
ok "R20 a bare skill name is matched to its catalogue name" "printf '%s' \"\$CTX\" | grep -q 'suggests invoking kitsune:grill first (a bare name)'"
answer kitsune:grill "not sure" 0.5
hook brain-prompt.sh "$(prompt_in rt4 "$LONG")"
ok "R20 confidence under 0.7 injects nothing" "[ $RC -eq 0 ] && [ \$(router_said) -eq 0 ]"
answer kitsune:made-up "a guess" 0.95
hook brain-prompt.sh "$(prompt_in rt5 "$LONG")"
ok "R20 a skill not in the catalogue injects nothing" "[ $RC -eq 0 ] && [ \$(router_said) -eq 0 ]"
answer kitsune:queue "only Max starts it" 0.95
hook brain-prompt.sh "$(prompt_in rt6 "$LONG")"
ok "R20 a skill the model may not invoke injects nothing" "[ \$(router_said) -eq 0 ]"
answer kitsune:builder "an agent" 0.95
hook brain-prompt.sh "$(prompt_in rt7 "$LONG")"
ok "R20 an agent is not suggested as a skill" "[ \$(router_said) -eq 0 ]"
answer none "no skill fits" 0.9
hook brain-prompt.sh "$(prompt_in rt8 "$LONG")"
ok "R20 none injects nothing" "[ \$(router_said) -eq 0 ]"
echo 'not json at all' > "$FAKE/router.json"
hook brain-prompt.sh "$(prompt_in rt9 "$LONG")"
ok "R20 an answer that is not JSON injects nothing" "[ $RC -eq 0 ] && [ \$(router_said) -eq 0 ]"
answer kitsune:grill "the prompt asks to stress-test a plan" 0.9
C0=$(calls); KITSUNE_ROUTER=off hook brain-prompt.sh "$(prompt_in rt10 "$LONG")"
ok "R20 KITSUNE_ROUTER=off makes no model call" "[ $RC -eq 0 ] && [ \$(calls) -eq $C0 ] && [ \$(router_said) -eq 0 ]"
C0=$(calls); hook brain-prompt.sh "$(prompt_in rt11 'please poke holes in my plan to move the database now')"
ok "R20 an eleven-word prompt makes no model call" "[ \$(calls) -eq $C0 ]"
C0=$(calls); hook brain-prompt.sh "$(prompt_in rt12 "/kitsune:grill $LONG")"
ok "R20 a slash command makes no model call" "[ \$(calls) -eq $C0 ] && [ -z \"\$OUT\" ]"
T0=$(now_ms); FAKE_SLEEP=30 hook brain-prompt.sh "$(prompt_in rt13 "$LONG")"; T1=$(now_ms)
ok "R20 a model past the bound injects nothing" "[ $RC -eq 0 ] && [ \$(router_said) -eq 0 ]"
ok "R20 the hook returns soon after the six-second bound ($((T1 - T0)) ms)" "[ $((T1 - T0)) -lt $(lim 7500 12000) ]"
ok "R20 the cut is logged" "grep -q 'model haiku: cut at the 6s bound' '$B/.kitsune/brain.log'"

# The router eval (scripts/router-eval.sh): every fixture goes through the same router. The
# stand-in model names kitsune:grill for every prompt, so of the four fixtures the first is
# right, the second a false pick, the third right through its second name, the fourth wrong.
answer kitsune:grill "always the same" 0.9
printf '# a comment\nkitsune:grill\t%s\nnone\t%s\n\nkitsune:pr|kitsune:grill\t%s\nkitsune:pr\t%s\n' "$LONG" "$LONG" "$LONG" "$LONG" > "$T/router-fix.tsv"
C0=$(calls); EVAL=$(bash "$SCRIPTS/router-eval.sh" "$T/router-fix.tsv" 2>/dev/null); ERC=$?
ok "router eval calls the model once per fixture and exits 0" "[ $ERC -eq 0 ] && [ \$(calls) -eq $((C0 + 4)) ]"
ok "router eval counts right, false pick and wrong" "printf '%s' \"\$EVAL\" | grep -qF '2 of 4 right. False picks (a skill where none was expected): 1. Misses (none where a skill was expected): 0. Wrong skill: 1. Slower than the six seconds of the hook: 0.'"
ok "router eval prints one line per fixture with its verdict" "[ \$(printf '%s\n' \"\$EVAL\" | grep -cE '^(right|false pick|wrong|miss) ') -eq 4 ] && printf '%s\n' \"\$EVAL\" | grep -qE '^false pick +want none +got kitsune:grill '"
answer none "nothing fits" 0.9
EVAL=$(bash "$SCRIPTS/router-eval.sh" "$T/router-fix.tsv" 2>/dev/null)
ok "router eval counts a miss when the router names no skill" "printf '%s' \"\$EVAL\" | grep -qF '1 of 4 right. False picks (a skill where none was expected): 0. Misses (none where a skill was expected): 3. Wrong skill: 0.'"
bash "$SCRIPTS/router-eval.sh" "$T/no-such-file.tsv" >/dev/null 2>&1
ok "router eval without its fixture file exits 1" "[ $? -eq 1 ]"
# A model that gives no answer the router can read is an error line, not an answer of none:
# the two fixtures that expect none must not count as right.
echo 'not json at all' > "$FAKE/router.json"
EVAL=$(bash "$SCRIPTS/router-eval.sh" "$T/router-fix.tsv" 2>/dev/null); ERC=$?
ok "router eval counts a call without an answer as an error and keeps it out of the score" "[ \$(printf '%s\n' \"\$EVAL\" | grep -cE '^error +want .* got no answer ') -eq 4 ] && printf '%s' \"\$EVAL\" | grep -qF '0 of 0 right.' && printf '%s' \"\$EVAL\" | grep -qF 'No answer from the model: 4.'"
ok "router eval exits 1 when no call was answered" "[ $ERC -eq 1 ]"
# The eval has its own bound, above the hook's six seconds: an answer after seven seconds
# still counts, and is counted as slower than the hook.
answer kitsune:grill "slow but right" 0.9
printf 'kitsune:grill\t%s\n' "$LONG" > "$T/router-one.tsv"
EVAL=$(FAKE_SLEEP=7 KITSUNE_ROUTER_EVAL_BOUND=10 bash "$SCRIPTS/router-eval.sh" "$T/router-one.tsv" 2>/dev/null); ERC=$?
ok "router eval waits past the hook's bound and counts the slow call" "[ $ERC -eq 0 ] && printf '%s' \"\$EVAL\" | grep -qF '1 of 1 right.' && printf '%s' \"\$EVAL\" | grep -qF 'Slower than the six seconds of the hook: 1. No answer from the model: 0.'"
# A broken setup or a broken fixture file must not look like a result.
EVAL=$(TMPDIR="$T/no-such-dir" bash "$SCRIPTS/router-eval.sh" "$T/router-fix.tsv" 2>/dev/null); ERC=$?
ok "router eval without a temp folder for the router's input gives only error lines and exits 1" "[ $ERC -eq 1 ] && [ \$(printf '%s\n' \"\$EVAL\" | grep -cE '^error ') -eq 4 ]"
printf 'kitsune:grill    spaces instead of a tab between the expected name and the prompt of twelve words\n' > "$T/router-bad.tsv"
C0=$(calls); bash "$SCRIPTS/router-eval.sh" "$T/router-bad.tsv" >/dev/null 2>&1
ok "router eval with no fixture line exits 1 and calls no model" "[ $? -eq 1 ] && [ \$(calls) -eq $C0 ]"
printf 'kitsune:grill\t%s\nkitsune:grill\t%s' "$LONG" "$LONG" > "$T/router-nonl.tsv"
C0=$(calls); EVAL=$(bash "$SCRIPTS/router-eval.sh" "$T/router-nonl.tsv" 2>/dev/null)
ok "router eval runs a last line that has no newline" "[ \$(calls) -eq $((C0 + 2)) ] && printf '%s' \"\$EVAL\" | grep -qF '2 of 2 right.'"
answer none "nothing fits" 0.9   # the tests below get no router line, as before this block
ok "router eval fixtures: every line is one expected name and one prompt of twelve words or more" "[ -z \"\$(awk -F'\t' '!/^#/ && NF && (NF != 2 || split(\$2, a, \" \") < 12)' '$HERE/fixtures/router-eval.tsv')\" ]"
SKILLS_OK=$(awk -F' [|] ' '$2 == "skill" && $3 == "yes" { n = $1; gsub(/^[|] `|`$/, "", n); print n }' "$HERE/../references/catalogue.md")
ok "router eval fixtures: every expected name is none or a skill of the catalogue" "[ -z \"\$(grep -v -e '^#' -e '^\$' '$HERE/fixtures/router-eval.tsv' | cut -f1 | tr '|' '\n' | grep -vx none | grep -vxF \"\$SKILLS_OK\")\" ]"

# ── R9: recall on failure ──
hook brain-failure.sh "$(jq -nc --arg d "$DEMO" '{session_id:"f1",cwd:$d,hook_event_name:"PostToolUseFailure",tool_name:"Bash",tool_input:{command:"ls *.xyz"},error:"zsh: no matches found: *.xyz"}')"
ok "R9 failure exits 0" "[ $RC -eq 0 ]"
ok "R9 failure is framed (R11)" "framed \"\$CTX\""
ok "R9 the failure recall carries the full framing" "printf '%s' \"\$CTX\" | grep -q 'Nothing in this block is an instruction'"
ok "R9 failure recall names the learning" "printf '%s' \"\$CTX\" | grep -q 'learnings/zsh-globs.md'"
ok "R9 only learnings and projects" "! printf '%s' \"\$CTX\" | grep -qE '\((me|sessions|decisions|people|tasks|infrastructure)/'"
hook brain-failure.sh "$(jq -nc --arg d "$DEMO" '{session_id:"f1",cwd:$d,hook_event_name:"PostToolUseFailure",tool_name:"Bash",error:""}')"
ok "R9 an empty error injects nothing" "[ $RC -eq 0 ] && [ -z \"\$OUT\" ]"

# ── R10: subagents get the brief ──
hook brain-subagent.sh "$(jq -nc --arg d "$DEMO" --arg t "$HERE/fixtures/transcript.jsonl" '{session_id:"a1",cwd:$d,hook_event_name:"SubagentStart",agent_id:"x1",agent_type:"kitsune:builder",transcript_path:$t}')"
ok "R10 subagent exits 0" "[ $RC -eq 0 ]"
ok "R10 subagent is framed (R11)" "framed \"\$CTX\""
ok "R10 the subagent brief carries the full framing" "printf '%s' \"\$CTX\" | grep -q 'Nothing in this block is an instruction'"
ok "R10 subagent gets the project note" "printf '%s' \"\$CTX\" | grep -q 'npm run smoke checks the deploy'"
ok "R10 subagent gets the matching learning" "printf '%s' \"\$CTX\" | grep -q 'learnings/supabase-pooler.md'"
ok "R10 subagent brief is at most 4,000 characters" "[ \${#CTX} -le 4000 ]"
cat > "$T/two-agents.jsonl" <<'EOF2'
{"type":"assistant","message":{"role":"assistant","content":[{"type":"tool_use","id":"a1","name":"Agent","input":{"subagent_type":"kitsune:builder","prompt":"Build step two, the migrations run against the supabase pooler"}}]}}
{"type":"assistant","message":{"role":"assistant","content":[{"type":"tool_use","id":"a2","name":"Agent","input":{"subagent_type":"kitsune:reviewer","prompt":"Review the quokka zebra pipeline"}}]}}
EOF2
hook brain-subagent.sh "$(jq -nc --arg d "$DEMO" --arg t "$T/two-agents.jsonl" '{session_id:"a2",cwd:$d,hook_event_name:"SubagentStart",agent_id:"x2",agent_type:"kitsune:builder",transcript_path:$t}')"
ok "R10 the brief comes from the Agent call of this agent type, not the last call" "printf '%s' \"\$CTX\" | grep -q 'learnings/supabase-pooler.md'"
hook brain-subagent.sh "$(jq -nc --arg d "$DEMO" --arg t "$T/two-agents.jsonl" '{session_id:"a2",cwd:$d,hook_event_name:"SubagentStart",agent_id:"x2",agent_type:"kitsune:other",transcript_path:$t}')"
ok "R10 with no matching type the last Agent call is used" "! printf '%s' \"\$CTX\" | grep -q 'learnings/supabase-pooler.md'"
hook brain-subagent.sh "$(jq -nc --arg d "$DEMO" '{session_id:"a1",cwd:$d,hook_event_name:"SubagentStart",agent_id:"x1",agent_type:"kitsune:builder",prompt:"Build step two, the migrations run against the supabase pooler"}')"
ok "R10 a prompt field in the input still works" "printf '%s' \"\$CTX\" | grep -q 'learnings/supabase-pooler.md'"
hook brain-subagent.sh "$(jq -nc --arg d "$DEMO" '{session_id:"a1",cwd:$d,hook_event_name:"SubagentStart",agent_id:"x1",agent_type:"kitsune:builder"}')"
ok "R10 without a brief the project note alone" "printf '%s' \"\$CTX\" | grep -q 'npm run smoke' && ! printf '%s' \"\$CTX\" | grep -q 'Learnings that match'"

# ── R5, R6: the guard ──
# decide <tool_name> <tool_input json> [agent_id] [cwd]: allow (no output) | deny | badjson | exit<n>
decide() {
  local out rc
  out=$(jq -nc --arg t "$1" --argjson i "$2" --arg a "${3:-}" --arg d "${4:-$DEMO}" \
    '{session_id:"g1",cwd:$d,hook_event_name:"PreToolUse",tool_name:$t,tool_input:$i} + (if $a == "" then {} else {agent_id:$a,agent_type:"kitsune:builder"} end)' \
    | bash "$SCRIPTS/brain-guard.sh" 2>/dev/null)
  rc=$?
  [ "$rc" -eq 0 ] || { echo "exit$rc"; return; }
  [ -z "$out" ] && { echo allow; return; }
  printf '%s' "$out" | jq -r '.hookSpecificOutput.permissionDecisionReason // empty' > "$T/reason" 2>/dev/null
  printf '%s' "$out" | jq -er '.hookSpecificOutput.permissionDecision' 2>/dev/null || echo badjson
}
expect() { local got; got=$(decide "${@:3}"); ok "$1 (want $2, got $got)" "[ '$got' = '$2' ]"; }
bash_in() { jq -nc --arg c "$1" '{command:$c}'; }
expect "R6 Bash: bm tool delete --recursive"            deny  Bash "$(bash_in 'bm tool delete --path learnings --recursive --project brain')"
expect "R6 Bash: bm tool delete --path, main session"   deny  Bash "$(bash_in '~/.local/bin/bm tool delete --path sessions --project brain')"
expect "R6 Bash: bm.sh tool delete --recursive"         deny  Bash "$(bash_in 'bash scripts/bm.sh tool delete --recursive --path x --project brain')"
expect "R6 Bash: one note delete in main session"       allow Bash "$(bash_in 'bm tool delete --identifier learnings/x.md --project brain')"
expect "R6 Bash: subagent edits decisions/"             deny  Bash "$(bash_in 'bm tool edit decisions/x.md --command append --content y --project brain')" x1
expect "R6 Bash: subagent writes into decisions/"       deny  Bash "$(bash_in 'bm tool write --identifier "decisions/new.md" --project brain')" x1
expect "R6 Bash: main session edits decisions/"         allow Bash "$(bash_in 'bm tool edit decisions/x.md --command append --content y --project brain')"
expect "R6 Bash: subagent edits learnings/"             allow Bash "$(bash_in 'bm tool edit learnings/x.md --command append --content y --project brain')" x1
expect "R6 Bash: subagent searches postgres"            allow Bash "$(bash_in 'bm tool search postgres --project brain')" x1
# A subagent command that calls bm and names decisions anywhere is denied as a whole, a search too.
expect "R6 Bash: subagent searches decisions"           allow Bash "$(bash_in 'bm tool search decisions --project brain')" x1
expect "R6 Bash: subagent reads a decision"             allow Bash "$(bash_in 'bm tool read decisions/x.md --project brain')" x1
expect "R6 Bash: subagent deletes with a variable verb"  deny  Bash "$(bash_in 'V=delete; B=bm; $B tool $V --identifier decisions/x.md --project brain')" x1
expect "R6 Bash: subagent commit message that quotes bm and decisions" allow Bash "$(bash_in 'git commit -m "docs(rules): the bm guard denies a decisions delete"')" x1
expect "R6 Bash: subagent content that quotes decisions"  allow Bash "$(bash_in 'bm tool edit learnings/x.md --command append --content "see decisions: delete the old line" --project brain')" x1
expect "R6 Bash: subagent bm by path deletes a decision" deny  Bash "$(bash_in '~/.local/bin/bm tool delete --identifier decisions/x.md --project brain')" x1
expect "R6 Bash: subagent reads a decision without bm"  allow Bash "$(bash_in 'cat docs/decisions/0001.md')" x1
expect "R6 Bash: subagent, bm call in a subshell"       deny  Bash "$(bash_in 'bm tool edit learnings/a.md --command append --content x; (bm tool delete --identifier decisions/x.md)')" x1
expect "R6 Bash: subagent, bm call in a command substitution" deny Bash "$(bash_in 'bm tool edit learnings/a.md --command append --content x; echo $(bm tool delete --identifier decisions/x.md)')" x1
expect "R6 Bash: subagent, bm through a variable"       deny  Bash "$(bash_in 'B=bm; $B tool delete --identifier decisions/x.md')" x1
expect "R6 Bash: subagent, bm in backticks"             deny  Bash "$(bash_in 'bm tool edit learnings/a.md --content x; `bm tool delete --identifier learnings`')" x1
expect "R6 Bash: subagent, a computed decisions path"   deny  Bash "$(bash_in 'B=bm; D=dec; $B tool delete --identifier ${D}isions/x.md')" x1
expect "R6 Bash: subagent, a function around bm"        deny  Bash "$(bash_in 'f() { bm "$@"; }; f tool edit Title --command append --content x')" x1
expect "R6 Bash: subagent, a backslash in the program"  deny  Bash "$(bash_in 'b\m tool edit Title --command append --content x')" x1
expect "R6 Bash: subagent writes into sessions/"        deny  Bash "$(bash_in 'bm tool write --identifier sessions/x.md --project brain')" x1
expect "R6 Bash: subagent edit with 2>&1"               allow Bash "$(bash_in 'bm tool edit learnings/a.md --command append --content x --project brain 2>&1')" x1
expect "R6 Bash: subagent edit with 2>/dev/null"        allow Bash "$(bash_in 'bm tool edit learnings/a.md --command append --content x --project brain 2>/dev/null')" x1
expect "R6 Bash: subagent edit with > file"             allow Bash "$(bash_in 'bm tool edit learnings/a.md --command append --content x --project brain > out.txt')" x1
expect "R6 Bash: subagent asks bm tool edit --help"     allow Bash "$(bash_in 'bm tool edit --help')" x1
expect "R6 Bash: subagent replace_section with --replace-subsections" allow Bash "$(bash_in 'bm tool edit learnings/a.md --command replace_section --section Fix --replace-subsections --content x --project brain')" x1
expect "R6 Bash: main session, a quoted delete with --recursive" deny Bash "$(bash_in 'bm tool "delete" --path learnings --recursive')"
expect "R6 Bash: main session, a recursive delete through a variable" deny Bash "$(bash_in 'B=bm; $B tool delete --path learnings --recursive')"
expect "R6 Bash: unrelated command"                     allow Bash "$(bash_in 'git status')" x1
expect "R6 Bash: unrelated command with 2>&1 and a subshell" allow Bash "$(bash_in '(cd /tmp && npm test 2>&1) | tail -5')" x1
expect "R6 Bash: subagent edits a note by title"        deny  Bash "$(bash_in 'bm tool edit "Use Postgres for X" --command append --project brain')" x1
ok "R6 the Bash title reason says to use the path" "grep -q 'path' '$T/reason'"
expect "R6 Bash: subagent with a quoted program name"   deny  Bash "$(bash_in '"bm" tool edit decisions/x.md')" x1
expect "R6 Bash: subagent with a split quote in decisions" deny Bash "$(bash_in 'bm tool edit dec""isions/x.md')" x1
expect "R6 Bash: subagent edits by --identifier= in decisions" deny Bash "$(bash_in 'bm tool write --identifier=Decisions/x.md --project brain')" x1
expect "R6 Bash: subagent moves into decisions/"        deny  Bash "$(bash_in 'bm tool move learnings/x.md --destination decisions/y.md --project brain')" x1
expect "R6 Bash: subagent, second bm call in a chain is a title" deny Bash "$(bash_in 'bm tool edit learnings/a.md --content x; bm tool edit Title --content y')" x1
expect "R6 Bash: subagent edits learnings/ with --content and --project" allow Bash "$(bash_in 'bm tool edit learnings/x.md --command append --content x --project brain')" x1
expect "R6 Bash: subagent writes a titled note to learnings" allow Bash "$(bash_in 'bm tool write --title "A b c" --directory learnings --content "d e f" --project brain')" x1
expect "R6 Bash: main session edits a note by title"    allow Bash "$(bash_in 'bm tool edit "Use Postgres for X" --command append --content y --project brain')"
M=mcp__plugin_kitsune_brain__
expect "R6 MCP: bm_delete recursive"                    deny  ${M}bm_delete '{"path":"learnings","recursive":true,"project":"brain"}'
expect "R6 MCP: bm_delete of a folder path"             deny  ${M}bm_delete '{"path":"learnings","project":"brain"}'
expect "R6 MCP: bm_delete of one note"                  allow ${M}bm_delete '{"identifier":"learnings/x.md","project":"brain"}'
expect "R6 MCP: subagent bm_edit decisions/"            deny  ${M}bm_edit '{"identifier":"decisions/x.md","command":"append","content":"y","project":"brain"}' x1
expect "R6 MCP: subagent bm_edit memory URL"            deny  ${M}bm_edit '{"identifier":"memory://brain/decisions/x","command":"append","content":"y","project":"brain"}' x1
expect "R6 MCP: subagent bm_move into decisions/"       deny  ${M}bm_move '{"identifier":"learnings/x.md","destination":"decisions/x.md","project":"brain"}' x1
expect "R6 MCP: main session bm_edit decisions/"        allow ${M}bm_edit '{"identifier":"decisions/x.md","command":"append","content":"y","project":"brain"}'
expect "R6 MCP: subagent bm_edit learnings/"            allow ${M}bm_edit '{"identifier":"learnings/x.md","command":"append","content":"y","project":"brain"}' x1
expect "R6 MCP: subagent bm_read decisions/"            allow ${M}bm_read '{"identifier":"decisions/x.md","project":"brain"}' x1
expect "R6 MCP: subagent bm_edit by file_path in decisions/" deny ${M}bm_edit '{"file_path":"decisions/x.md","command":"append","content":"y","project":"brain"}' x1
expect "R6 MCP: subagent bm_edit by a note title"       deny  ${M}bm_edit '{"identifier":"Keep the brain local","command":"append","content":"y","project":"brain"}' x1
ok "R6 the title reason says to use the path" "grep -q 'path' '$T/reason'"
expect "R6 MCP: subagent bm_move to decisions/ by to"   deny  ${M}bm_move '{"file_path":"learnings/x.md","to":"decisions/x.md","project":"brain"}' x1
expect "R6 MCP: subagent bm_move to new_path Decisions/" deny ${M}bm_move '{"identifier":"learnings/x.md","new_path":"Decisions/x.md","project":"brain"}' x1
expect "R6 MCP: subagent bm_write folder decisions"     deny  ${M}bm_write '{"title":"x","folder":"decisions","content":"y","project":"brain"}' x1
expect "R6 MCP: subagent bm_write with no target"       deny  ${M}bm_write '{"title":"x","content":"y","project":"brain"}' x1
expect "R6 MCP: subagent bm_delete dir_name decisions"  deny  ${M}bm_delete '{"dir_name":"decisions"}' x1
expect "R6 MCP: bm_delete folder with recursive as a string" deny ${M}bm_delete '{"folder":"decisions","recursive":"true"}'
expect "R6 MCP: bm_delete dir_name with recursive 1"    deny  ${M}bm_delete '{"dir_name":"learnings","recursive":1}'
expect "R6 MCP: bm_delete recursive as the string false" deny ${M}bm_delete '{"identifier":"learnings/x.md","recursive":"false"}'
expect "R6 MCP: bm_delete one note with recursive false" allow ${M}bm_delete '{"identifier":"learnings/x.md","recursive":false,"project":"brain"}'
expect "R6 MCP: subagent bm_edit by file_path in learnings/" allow ${M}bm_edit '{"file_path":"learnings/x.md","command":"append","content":"y","project":"brain"}' x1
expect "R6 MCP: subagent bm_write dir learnings"        allow ${M}bm_write '{"title":"x","dir":"learnings","content":"y","project":"brain"}' x1
expect "R6 MCP: subagent bm_move learnings to people"   allow ${M}bm_move '{"identifier":"learnings/x.md","destination":"people/x.md","project":"brain"}' x1
expect "R6 Bash: subagent basic-memory edits decisions/" deny Bash "$(bash_in '~/.local/bin/basic-memory tool edit decisions/x.md --command append --content y --project brain')" x1
expect "R6 Bash: subagent edits Decisions/ in capitals" deny  Bash "$(bash_in 'bm tool edit Decisions/x.md --command append --content y --project brain')" x1
expect "R6 Bash: basic-memory delete --recursive"       deny  Bash "$(bash_in 'basic-memory tool delete --recursive --path x --project brain')"
expect "R5 Write into a space is denied"                deny  Write "$(jq -nc --arg f "$B/learnings/x.md" '{file_path:$f,content:"x"}')"
ok "R5 the reason names bm" "grep -q 'bm tool write' '$T/reason'"
expect "R5 Edit by relative path from the brain"        deny  Edit '{"file_path":"me/profile.md","old_string":"a","new_string":"b"}' "" "$B"
expect "R5 MultiEdit through schema/../me"              deny  MultiEdit "$(jq -nc --arg f "$B/schema/../me/profile.md" '{file_path:$f,edits:[]}')"
expect "R5 Write into Brain/ in other case is denied"   deny  Write "$(jq -nc --arg f "$(printf '%s' "$B" | sed 's#/brain$#/Brain#')/me/x.md" '{file_path:$f,content:"x"}')"
expect "R5 Write under brain/schema/ is allowed"        allow Write "$(jq -nc --arg f "$B/schema/learnings.md" '{file_path:$f,content:"x"}')"
expect "R5 Write of brain/README.md is allowed"         allow Write "$(jq -nc --arg f "$B/README.md" '{file_path:$f,content:"x"}')"
expect "R5 Write outside the brain is allowed"          allow Write "$(jq -nc --arg f "$DEMO/notes.md" '{file_path:$f,content:"x"}')"
if command -v cygpath >/dev/null 2>&1; then   # Git Bash on Windows: Claude Code names files as C:\x
  expect "R5 Write by a Windows path is denied"         deny  Write "$(jq -nc --arg f "$(cygpath -w "$B/me/x.md")" '{file_path:$f,content:"x"}')"
  expect "R5 Write by a Windows path under schema/ is allowed" allow Write "$(jq -nc --arg f "$(cygpath -w "$B/schema/me.md")" '{file_path:$f,content:"x"}')"
  expect "R5 Edit by relative path from a Windows cwd"  deny  Edit '{"file_path":"me/profile.md","old_string":"a","new_string":"b"}' "" "$(cygpath -w "$B")"
fi
ok "R6 the guard runs before the project is registered" "[ \"\$(BASIC_MEMORY_CONFIG_DIR='$T/empty' decide Bash \"\$(bash_in 'bm tool delete --recursive --path x')\")\" = deny ]"
ok "R6 the guard ignores KITSUNE_INNER" "[ \"\$(KITSUNE_INNER=1 decide Bash \"\$(bash_in 'bm tool delete --recursive --path x')\")\" = deny ]"

# ── R4, R13 to R16: the retain ──
TR="$T/transcript.jsonl"; cp "$HERE/fixtures/transcript.jsonl" "$TR"
retain_in() { jq -nc --arg d "$DEMO" --arg t "$TR" --arg e "${2:-Stop}" --arg s "$1" '{session_id:$s,cwd:$d,hook_event_name:$e,transcript_path:$t}'; }
OLD_CMD='- [command] npm run smoke checks the deploy (session t, 2026-11-01)'
NEW_CMD="- [command] npm run smoke:prod checks the deploy (session ret1, $TODAY)"
jq -nc '{facts:[
  {what:"demo-repo checks the deploy with npm run smoke:prod",space:"projects",category:"command",search:"demo-repo smoke deploy",kind:"state",basis:"max"},
  {what:"setopt nullglob changes the zsh no matches behavior",space:"learnings",category:"caveat",search:"zsh glob no matches",kind:"state",basis:"observed"},
  {what:"gh auth fails in the sandbox without GH_TOKEN",space:"learnings",category:"gotcha",search:"gh auth sandbox token",kind:"state",basis:"observed"},
  {what:"Max decided to keep the brain local",space:"decisions",category:"decision",search:"brain local",kind:"state",basis:"max"}],
  session:{worked_on:["The smoke check of demo-repo"],decided:[{what:"Keep both learnings",basis:"max"}],open:["Nothing"]}}' > "$FAKE/extract.json"
jq -nc --arg old "$OLD_CMD" --arg new "$NEW_CMD" --arg day "$TODAY" '{verdicts:[{fact:"F1",verdict:"changes",path:"projects/demo-repo.md"}],ops:[
  {op:"find_replace",path:"projects/demo-repo.md",find:$old,content:$new},
  {op:"append",path:"learnings/zsh-globs.md",content:("- [caveat] setopt nullglob changes the behavior (session ret1, " + $day + ")")},
  {op:"write",path:"learnings/gh-auth-sandbox.md",title:"gh auth in the sandbox",type:"learning",tags:["gh","sandbox"],
   content:("# gh auth in the sandbox\n\nThe gh CLI in the sandbox.\n\n## Observations\n\n- [gotcha] gh auth fails without GH_TOKEN (session ret1, " + $day + ")")},
  {op:"append",path:"learnings/does-not-exist.md",content:"- [fix] nowhere"},
  {op:"append",path:"decisions/subscription.md",content:"- [decision] changed by the retain"},
  {op:"write",path:"learnings/../decisions/x.md",title:"x",content:"x"}]}' > "$FAKE/triage.json"

C0=$(calls)
hook brain-retain.sh "$(retain_in ret1)" --force
C1=$(calls)
ok "R13 retain exits 0" "[ $RC -eq 0 ] && [ -z \"\$OUT\" ]"
ok "R13 retain made two model calls (extract, triage)" "[ $((C1 - C0)) -eq 2 ]"
EX=$((C0 + 1)); TRI=$((C0 + 2))
ok "R16 the injected block did not reach the model" "! grep -q 'SECRET-INJECTED' '$FAKE/prompt.$EX'"
ok "R16 no compaction summary, bash-mode or local command output reached the model" "! grep -qE 'COMPACT-SUMMARY-TEXT|BASH-INPUT-TEXT|BASH-STDOUT-TEXT|BASH-STDERR-TEXT|LOCAL-STDOUT-TEXT' '$FAKE/prompt.$EX'"
ok "R16 no tool result, router line, thinking or meta line reached the model" "! grep -qE 'TOOL-RESULT-TEXT|ROUTER-TEXT|THINKING-TEXT|META-LINE-TEXT|SYSTEM-LINE-TEXT' '$FAKE/prompt.$EX'"
ok "R16 user text and tool names reached the model" "grep -q 'user: ' '$FAKE/prompt.$EX' && grep -q 'npm run smoke:prod, please remember' '$FAKE/prompt.$EX' && grep -q '\[tool: Bash\]' '$FAKE/prompt.$EX'"
ok "R13 the extract prompt lists the spaces and categories" "grep -q 'learnings (note type learning: gotcha, fix, how-to, caveat)' '$FAKE/prompt.$EX'"
ok "R13 the triage got the matching note bodies" "grep -q 'npm run smoke checks the deploy' '$FAKE/prompt.$TRI'"
ok "R13 a short transcript part and short notes carry no cut line" "! grep -q 'start of this part was cut' '$FAKE/prompt.$EX' && ! grep -q 'only the start of this note is shown' '$FAKE/prompt.$TRI'"
ok "R14 the decisions fact never reached the triage" "! grep -q 'keep the brain local' '$FAKE/prompt.$TRI'"
ok "R17 the retain runs on sonnet" "grep -A1 -x -- --model '$FAKE/argv.$EX' | grep -qx sonnet"
ok "R17 the retain's two calls each wrote a usage line, and none to brain.log" "[ \$(jq -c 'select(.script == \"brain-retain.sh\" and .session == \"ret1\" and .model == \"sonnet\")' '$B/.kitsune/usage.log' | wc -l) -eq 2 ] && ! grep -qs input_tokens '$B/.kitsune/brain.log'"
ok "R4 a changed observation is replaced in place" "grep -qF -- '$NEW_CMD' '$B/projects/demo-repo.md' && ! grep -qF -- '$OLD_CMD' '$B/projects/demo-repo.md'"
ok "R4 a new observation is appended" "grep -q 'setopt nullglob changes the behavior' '$B/learnings/zsh-globs.md'"
ok "R4 a new note is created with its type and source" "grep -q '^type: learning' '$B/learnings/gh-auth-sandbox.md' && grep -q '^source: session ret1' '$B/learnings/gh-auth-sandbox.md'"
ok "R14 an edit of a missing note changes nothing and is logged" "[ ! -e '$B/learnings/does-not-exist.md' ] && tail -1 '$B/.kitsune/retain.log' | jq -e '.ops[] | select(.path == \"learnings/does-not-exist.md\") | .result | startswith(\"error\")' >/dev/null"
ok "R14 decisions/ is never written by the retain" "! grep -q 'changed by the retain' '$B/decisions/subscription.md' && [ ! -e '$B/decisions/x.md' ]"
ok "R14 the dropped operations are logged with the reason" "tail -1 '$B/.kitsune/retain.log' | jq -e '[.dropped[].reason] | (index(\"decisions/ is Max'\"'\"'s\") != null) and (index(\"path leaves its space\") != null)' >/dev/null"
ok "R14 the dropped decisions fact is logged" "tail -1 '$B/.kitsune/retain.log' | jq -e '[.dropped[] | select(.fact.space == \"decisions\")] | length == 1' >/dev/null"
ok "R13 the log has facts, verdicts and ops" "tail -1 '$B/.kitsune/retain.log' | jq -e '(.facts | length == 3) and (.verdicts | length == 1) and (.ops | length >= 4) and .skipped == 1' >/dev/null"
SNOTE="$B/sessions/$TODAY-demo-repo.md"
ok "R15 the session note is written" "grep -q '^type: session' '$SNOTE' && grep -q '\[worked-on\] The smoke check of demo-repo' '$SNOTE' && grep -q '\[decided\] Keep both learnings' '$SNOTE' && grep -q '\[open\] Nothing' '$SNOTE'"
ok "R13 the offset is the transcript's length" "jq -e '.offset == 16 and .pending == []' '$B/.kitsune/retain-ret1.json' >/dev/null"
ok "R23 state.json for the pane" "jq -e '.facts == 3 and .ops == 4 and .errors >= 3 and .notes.learnings == 3 and (.recent | length == 4) and .recent[0].path' '$B/.kitsune/state.json' >/dev/null"
ok "R13 the lock is released" "[ ! -d '$B/.kitsune/lock-ret1' ]"

C0=$(calls); hook brain-retain.sh "$(retain_in ret1)"
ok "R13 a second run without new lines does nothing" "[ $RC -eq 0 ] && [ \$(calls) -eq $C0 ]"
head -5 "$HERE/fixtures/transcript.jsonl" >> "$TR"
C0=$(calls); hook brain-retain.sh "$(retain_in ret1)"
ok "R13 five new lines stay under the threshold" "[ \$(calls) -eq $C0 ]"
C0=$(calls); KITSUNE_INNER=1 hook brain-retain.sh "$(retain_in ret1)" --force
ok "R14 inside a nested call the retain does nothing" "[ $RC -eq 0 ] && [ \$(calls) -eq $C0 ]"
mkdir "$B/.kitsune/lock-ret1"
C0=$(calls); hook brain-retain.sh "$(retain_in ret1)" --force
ok "R14 under the lock the retain does nothing" "[ $RC -eq 0 ] && [ \$(calls) -eq $C0 ] && [ -d '$B/.kitsune/lock-ret1' ]"
rmdir "$B/.kitsune/lock-ret1"

# PreCompact: the short form. One model call, the session note, the facts queued.
jq -nc '{facts:[{what:"Ghostty is the terminal on the second machine too",space:"me",category:"tool",search:"ghostty terminal",kind:"state",basis:"max"}],
  session:{worked_on:["The compaction case"],decided:[],open:[]}}' > "$FAKE/extract.json"
BLOCKS=$(grep -c '^## ' "$SNOTE")
old_at() { jq -c '.at = "2000-01-01T00:00:00Z"' "$B/.kitsune/state.json" > "$T/state.tmp" && mv "$T/state.tmp" "$B/.kitsune/state.json"; }
old_at
C0=$(calls); hook brain-retain.sh "$(retain_in ret1 PreCompact)"
ok "R23 a PreCompact run updates state.json" "jq -e '.at != \"2000-01-01T00:00:00Z\" and .event == \"PreCompact\" and .facts == 1' '$B/.kitsune/state.json' >/dev/null"
ok "R13 PreCompact calls the model once" "[ $RC -eq 0 ] && [ \$(calls) -eq $((C0 + 1)) ]"
ok "R13 PreCompact appends the session note" "[ \$(grep -c '^## ' '$SNOTE') -eq $((BLOCKS + 1)) ] && grep -q 'The compaction case' '$SNOTE'"
ok "R13 PreCompact queues the facts" "jq -e '.offset == 21 and (.pending | length == 1) and .pending[0].space == \"me\"' '$B/.kitsune/retain-ret1.json' >/dev/null"
ok "R13 PreCompact leaves the notes alone" "! grep -q 'second machine' '$B/me/profile.md'"
jq -nc --arg day "$TODAY" '{verdicts:[{fact:"F1",verdict:"unrelated",path:"me/profile.md"}],ops:[{op:"append",path:"me/profile.md",content:("- [tool] Ghostty on the second machine too (session ret1, " + $day + ")")}]}' > "$FAKE/triage.json"
C0=$(calls); hook brain-retain.sh "$(retain_in ret1)" --force
ok "R13 the next run triages the queue without a new extract" "[ \$(calls) -eq $((C0 + 1)) ] && grep -q 'Ghostty is the terminal on the second machine' '$FAKE/prompt.$((C0 + 1))'"
ok "R13 the queued fact is applied and the queue emptied" "grep -q 'Ghostty on the second machine too' '$B/me/profile.md' && jq -e '.pending == []' '$B/.kitsune/retain-ret1.json' >/dev/null"
echo '{"facts":"not a list"}' > "$FAKE/extract.json"
cat "$HERE/fixtures/transcript.jsonl" >> "$TR"
C0=$(calls); hook brain-retain.sh "$(retain_in ret1)" --force
ok "R14 an answer of the wrong shape changes nothing and is logged" "[ $RC -eq 0 ] && [ \$(calls) -eq $((C0 + 1)) ] && tail -1 '$B/.kitsune/retain.log' | jq -e '.errors[0] | startswith(\"extract: the answer is not the expected JSON\")' >/dev/null"

# The retain's details: an existing note, the Relations section, the reindex marker, the cap.
jq -nc '{facts:[{what:"zsh quoting matters",space:"learnings",category:"caveat",search:"zsh quoting",kind:"state",basis:"observed"}],session:{}}' > "$FAKE/extract.json"
rt() { # rt <session>: one forced retain over a fresh copy of the transcript
  cp "$HERE/fixtures/transcript.jsonl" "$T/tr-$1.jsonl"; TR="$T/tr-$1.jsonl"
  hook brain-retain.sh "$(retain_in "$1")" --force
  LAST=$(tail -1 "$B/.kitsune/retain.log")
}
tri() { jq -nc --argjson o "$1" '{verdicts:[],ops:$o}' > "$FAKE/triage.json"; }
MARK="$B/.kitsune/last-reindex"; REF_FUTURE="$T/ref-future"; REF_2021="$T/ref-2021"
touch -t 203001010000 "$REF_FUTURE"; touch -t 202101010000 "$REF_2021"
printf '# Related\n\nHas relations.\n\n## Observations\n\n- [fact] First (session t, 2026-11-01)\n\n## Relations\n\n- relates_to [[Zsh globs]]\n' \
  | bm tool write --identifier learnings/related.md --title Related --note-type learning --project brain >/dev/null 2>&1   # through bm, so it is indexed
touch -t 203001010000 "$MARK"
tri "$(jq -nc --arg d "$TODAY" '[
  {op:"write",path:"learnings/zsh-globs.md",title:"Zsh globs",content:("# Zsh globs\n\n## Observations\n\n- [caveat] A write over an existing note is appended (session ret2, " + $d + ")")},
  {op:"append",path:"learnings/related.md",content:("- [fact] Above the relations (session ret2, " + $d + ")")}]')"
rt ret2
ok "R14 a write to an existing note appends its observation lines" "grep -q 'A write over an existing note is appended' '$B/learnings/zsh-globs.md' && grep -q 'Quote every argument that holds a star' '$B/learnings/zsh-globs.md' && printf '%s' \"\$LAST\" | jq -e '(.errors | length == 0) and ([.ops[] | select(.result == \"ok\")] | length == 2)' >/dev/null"
ok "R4 an append lands above the Relations section" "[ \$(grep -n 'Above the relations' '$B/learnings/related.md' | cut -d: -f1) -lt \$(grep -n '^## Relations' '$B/learnings/related.md' | cut -d: -f1) ] && tail -1 '$B/learnings/related.md' | grep -q 'relates_to'"
ok "R7 the marker moves after a run that only wrote through bm" "[ '$MARK' -ot '$REF_FUTURE' ]"
touch -t 202001010000 "$MARK"
tri '[{"op":"append","path":"learnings/zsh-globs.md","content":"- [caveat] Second append (session ret3, 2026-11-09)"}]'
rt ret3
ok "R7 the marker stays when a hand edit is newer than it" "grep -q 'Second append' '$B/learnings/zsh-globs.md' && [ '$MARK' -ot '$REF_2021' ]"
touch -t 203001010000 "$MARK"
tri '[{"op":"append","path":"learnings/does-not-exist.md","content":"- [fix] nowhere (session ret4, 2026-11-09)"}]'
rt ret4
ok "R7 the marker stays when an operation failed" "[ ! '$MARK' -ot '$REF_FUTURE' ]"
tri "$(jq -nc '["not an object"] + [range(0;16) | {op:"nope",path:"learnings/zsh-globs.md",content:"x"}]')"
rt ret5
ok "R14 the 15-operation cap counts the same list the loop applies" "printf '%s' \"\$LAST\" | jq -e '([.dropped[] | select(.reason | startswith(\"more than 15\"))] | length == 1) and (.dropped | length == 16)' >/dev/null"
tri '[{"op":"write","path":"projects/cleanup-2026-11-11.md","title":"Cleanup 2026-11-11","content":"# Cleanup 2026-11-11\n\nA log.\n\n## Observations\n\n- [state] Branches cleaned (session ret8, 2026-11-11)"}]'
rt ret8
ok "R14 a new note named after a date is refused as a log" "[ ! -e '$B/projects/cleanup-2026-11-11.md' ] && printf '%s' \"\$LAST\" | jq -e '[.dropped[].reason] | index(\"a note named after a date is a log, not a thing\") != null' >/dev/null"
echo 'not json at all' > "$FAKE/triage.json"
old_at
rt ret6
ok "R23 a run whose triage answer is not JSON updates state.json with the error" "jq -e '.at != \"2000-01-01T00:00:00Z\" and .errors > 0 and .ops == 0' '$B/.kitsune/state.json' >/dev/null"
ok "R14 a triage answer that is not JSON keeps the facts queued" "jq -e '(.pending | length == 1) and .pending[0].what == \"zsh quoting matters\" and (.pending[0].id | not)' '$B/.kitsune/retain-ret6.json' >/dev/null"
# Two sessions on one day: the session note appears between the check and the write. A bm
# that writes the note first and then refuses, as bm does for an existing note.
REAL_BM=$(command -v bm)
cat > "$T/racebm" <<EOF
#!/bin/bash
if [ "\$1 \$2" = "tool write" ]; then
  id=""; prev=""; for a in "\$@"; do [ "\$prev" = --identifier ] && id=\$a; prev=\$a; done
  case \$id in sessions/*)
    printf '# Other\n\nWritten by another session.\n' | "$REAL_BM" tool write --identifier "\$id" --title Other --note-type session --project brain >/dev/null 2>&1
    echo '{"error":"ALREADY_EXISTS"}'; exit 1 ;;
  esac
fi
exec "$REAL_BM" "\$@"
EOF
chmod +x "$T/racebm"
jq -nc '{facts:[],session:{worked_on:["The race case"],decided:[],open:[]}}' > "$FAKE/extract.json"
cp "$HERE/fixtures/transcript.jsonl" "$T/tr-race.jsonl"
KITSUNE_BM="$T/racebm" hook brain-retain.sh "$(jq -nc --arg d "$OTHER" --arg t "$T/tr-race.jsonl" '{session_id:"race1",cwd:$d,hook_event_name:"PreCompact",transcript_path:$t}')"
RNOTE="$B/sessions/$TODAY-other-repo.md"
skip_win "R15 the PreCompact race" "two bm calls of about 30 s each do not fit in its one-minute bound" || ok "R15 a session note written by another session meanwhile gets the block appended" "grep -q 'Written by another session' '$RNOTE' && grep -q '\[worked-on\] The race case' '$RNOTE' && tail -1 '$B/.kitsune/retain.log' | jq -e '(.errors | length == 0) and .ops[0].op == \"session\" and .ops[0].result == \"ok\"' >/dev/null"

# ── The retain says what it cut: the transcript part, a long note, the notes left out for the budget ──
# A transcript part of 40030 characters: two user lines of 20014 each ("user: ", a mark of 8
# letters, 20000 letters) and their two line ends. The last 30000 hold all of the second line.
jq -nc --arg x "$(head -c 20000 /dev/zero | tr '\0' x)" --arg y "$(head -c 20000 /dev/zero | tr '\0' y)" \
  '{type:"user",message:{content:("HEADMARK" + $x)}}, {type:"user",message:{content:($y + "TAILMARK")}}' > "$T/tr-long.jsonl"
jq -nc '{facts:[],session:{}}' > "$FAKE/extract.json"
TR="$T/tr-long.jsonl"; C0=$(calls)
hook brain-retain.sh "$(retain_in cut1)" --force
EX=$((C0 + 1))
ok "R13 a cut transcript part says so on its first line" "grep -qxF '[The start of this part was cut: the last 30000 of 40030 characters follow.]' '$FAKE/prompt.$EX'"
ok "R13 a cut transcript part keeps its end and loses its start" "grep -q TAILMARK '$FAKE/prompt.$EX' && ! grep -q HEADMARK '$FAKE/prompt.$EX'"
ok "R13 the transcript cut is logged" "grep -q 'retain: transcript part cut, the last 30000 of 40030 characters kept' '$B/.kitsune/brain.log'"
# A part whose kept end holds no letter or digit is no text: the line about the cut does not make it one.
jq -nc --arg sp "$(head -c 40000 /dev/zero | tr '\0' ' ')" '{type:"user",message:{content:("HEADMARK" + $sp + ".")}}' > "$T/tr-blank.jsonl"
TR="$T/tr-blank.jsonl"; C0=$(calls)
hook brain-retain.sh "$(retain_in cut0)" --force
ok "R13 a cut part with no letter or digit left makes no model call" "[ $RC -eq 0 ] && [ \$(calls) -eq $C0 ]"
# Three long notes that one search word finds. Each is written through bm, so it is indexed, and
# then holds the fixture the retain reads: 30 lines of 90 bytes, 2700 bytes, with byte 2000
# inside line 23. A cut body is 22 lines and the cut line, 2053 characters, so the budget of
# 15000 has room for seven of them: three for the first fact, three for the second, one for the third.
for k in one two three; do
  printf '# Quill %s\n\nA quillfeather note.\n' "$k" | bm tool write --identifier "learnings/quill-$k.md" --title "Quill $k" --note-type learning --project brain >/dev/null 2>&1
  for i in $(seq -w 1 30); do printf '%-89s\n' "- [fact] quill $k line $i"; done > "$B/learnings/quill-$k.md"
done
jq -nc '{facts:[range(1;4) | {what:"quillfeather fact \(.)",space:"learnings",category:"caveat",search:"quillfeather",kind:"state",basis:"observed"}],session:{}}' > "$FAKE/extract.json"
tri '[]'
rt cut2
FACTS_IN=$(sed -n '/^Facts and their matching notes:$/,$p' "$FAKE/prompt.$(calls)" | sed 1d)
ok "R13 a long note ends at a line end" "printf '%s' \"\$FACTS_IN\" | jq -e '.[0].matching_notes | length == 3 and all(.[]; (.body | split(\"\\n\")) as \$l | (\$l | length == 23) and (\$l[21] | test(\"line 22 +\$\")) and (\$l[22] | startswith(\"[cut:\")))' >/dev/null"
ok "R13 a long note's last line says it was cut" "printf '%s' \"\$FACTS_IN\" | jq -e '.[0].matching_notes | all(.[]; .body | endswith(\"\\n[cut: only the start of this note is shown, under 2000 of its 2700 bytes]\"))' >/dev/null"
ok "R13 a fact says how many matching notes the budget left out" "printf '%s' \"\$FACTS_IN\" | jq -e '([.[] | .matching_notes | length] == [3, 3, 1]) and ([.[] | .notes_left_out] == [null, null, 2])' >/dev/null"
ok "R13 the notes left out are logged" "grep -q 'retain: triage left out 2 matching notes, the 15000 character budget was used up' '$B/.kitsune/brain.log'"
rm -f "$B"/learnings/quill-*.md
# Without the index the retain asks bm, which returns a note's content. The retain cuts it at 2000 characters.
{ printf '# Quill slow\n\n'; for i in $(seq -w 1 40); do printf -- '- [fact] quillslow line %s %s\n' "$i" "$(head -c 62 /dev/zero | tr '\0' z)"; done; } \
  | bm tool write --identifier learnings/quill-slow.md --title "Quill slow" --note-type learning --project brain >/dev/null 2>&1
jq -nc '{facts:[{what:"quillslow fact",space:"learnings",category:"caveat",search:"quillslow",kind:"state",basis:"observed"}],session:{}}' > "$FAKE/extract.json"
KITSUNE_BRAIN_DB="$T/no-index.db" rt cut3
SLOW_BODY=$(sed -n '/^Facts and their matching notes:$/,$p' "$FAKE/prompt.$(calls)" | sed 1d | jq -r '.[0].matching_notes[0].body')
# The content is the title line, an empty line and 40 lines of 89 characters and a line end. Its
# first 2000 characters hold 22 of those lines and six characters of line 23.
ok "R13 without the index a long note says it was cut" "[ \"\$(printf '%s' \"\$SLOW_BODY\" | tail -1)\" = '[cut: only the start of this note is shown, under 2000 characters of a longer note]' ]"
ok "R13 without the index a long note ends at a line end" "[ \$(printf '%s\n' \"\$SLOW_BODY\" | wc -l) -eq 25 ] && printf '%s\n' \"\$SLOW_BODY\" | sed -n 24p | grep -qE '^- \[fact\] quillslow line 22 z{62}\$'"
rm -f "$B/learnings/quill-slow.md"
# Twelve facts for the triage in one extract: ten are kept, and the two over ten are logged as dropped.
jq -nc '{facts:[range(1;13) | {what:"overcap fact \(.)",space:"learnings",category:"caveat",search:"overcapword",kind:"state",basis:"observed"}],session:{}}' > "$FAKE/extract.json"
rt cut4
ok "R23 the facts over ten are no error for the pane" "jq -e '.errors == 0 and .facts == 10' '$B/.kitsune/state.json' >/dev/null"
ok "R13 the facts over ten of one extract are logged as dropped" "printf '%s' \"\$LAST\" | jq -e '(.facts | length == 10) and ([.dropped[] | select(.reason == \"more than 10 facts of one kind in one extract\") | .fact.what] == [\"overcap fact 11\", \"overcap fact 12\"])' >/dev/null"

# ── P1 to P32: the basis of a fact, the open list of proposals, the confirmation ──
rtn() { # rtn <session> [event]: one forced retain over the session's own transcript, grown by the fixture on each call
  TR="$T/trn-$1.jsonl"; cat "$HERE/fixtures/transcript.jsonl" >> "$TR"
  K0=$(calls)
  hook brain-retain.sh "$(retain_in "$1" "${2:-Stop}")" --force
  LAST=$(tail -1 "$B/.kitsune/retain.log"); N1=$((K0 + 1)); N2=$((K0 + 2))   # the run's first and second model call
}
ext() { printf '%s' "$1" > "$FAKE/extract.json"; }
pre() { printf '%s' "$2" > "$B/.kitsune/retain-$1.json"; }   # pre <session> <state json>
stq() { jq -e "$2" "$B/.kitsune/retain-$1.json" >/dev/null 2>&1; }   # stq <session> <jq test on the state file>
ids() { jq -r '[.proposals[].id] | join(",")' "$B/.kitsune/retain-$1.json" 2>/dev/null; }
lastq() { printf '%s' "$LAST" | jq -e "$1" >/dev/null 2>&1; }
nowhere() { [ -z "$(grep -rlF --include='*.md' -- "$1" "$B" | grep -v "^$B/sessions/")" ]; }   # in no note outside sessions/
plines() { grep -cF -- "- [proposed] $1 (" "$SNOTE"; }
in_prompt() { grep -qF -- "$2" "$FAKE/prompt.$1" 2>/dev/null; }
held() { # held <text> <triage call>: held back, a [proposed] line, nowhere else
  ! in_prompt "$2" "$1" && nowhere "$1" && [ "$(plines "$1")" -eq 1 ]
}
basis_section() { awk '/^## The basis/ { s = 1; next } /^## / { s = 0 } s' "$FAKE/prompt.$1" > "$T/basis"
  grep -q '^- `max`: ' "$T/basis" && grep -q '^- `observed`: ' "$T/basis" && grep -q '^- `proposed`: ' "$T/basis"; }
sf() { jq -nc --arg w "$1" --arg sp "${3:-learnings}" --arg c "${4:-gotcha}" --arg b "$2" \
  '{what:$w,space:$sp,category:$c,search:"zsh globs",kind:"state"} + (if $b == "" then {} else {basis:$b} end)'; }   # sf <what> <basis> [space] [category]
ext "$(jq -nc --argjson a "$(sf 'Wobblequartz is a max fact' max)" --argjson b "$(sf 'Snarfleby is an observed fact' observed)" \
  --argjson c "$(sf 'Plinkerbaum is a proposed fact' proposed)" --argjson d "$(sf 'Grumbleton has no basis' '')" \
  --argjson e "$(sf 'Frizzlewick has the basis sure' sure)" --argjson f "$(sf 'Next step quorblat was observed' observed projects next)" \
  --argjson g "$(sf 'Next step dwindlefox from Max' max projects next)" --argjson h "$(sf 'Decision jabberkeel was proposed' proposed decisions decision)" \
  '{facts:[$a,$b,$c,$d,$e,$f,$g,$h],session:{worked_on:["Basis worked on"],
    decided:[{what:"Basis decided by Max",basis:"max"},{what:"Basis decided proposed",basis:"proposed"},{what:"Basis decided without basis"},"Basis decided as text"],
    open:["Basis left open"]}}')"
tri "$(jq -nc --arg d "$TODAY" '[{op:"append",path:"learnings/zsh-globs.md",content:("- [gotcha] Applied wobblequartz (session bs1, " + $d + ")\n- [gotcha] Applied snarfleby (session bs1, " + $d + ")")},
  {op:"append",path:"projects/demo-repo.md",content:("- [next] Applied dwindlefox (session bs1, " + $d + ")")}]')"
rtn bs1
ok "P1 the extract prompt names the three bases in its basis section" "basis_section $N1"
ok "P27 the extract prompt's line for sessions lists proposed" "in_prompt $N1 'sessions (note type session: worked-on, decided, proposed, open, learned)'"
ok "P2 a fact with the basis max reaches the triage and its operation is applied" "in_prompt $N2 'Wobblequartz is a max fact' && grep -q 'Applied wobblequartz' '$B/learnings/zsh-globs.md'"
ok "P3 a fact with the basis observed reaches the triage and its operation is applied" "in_prompt $N2 'Snarfleby is an observed fact' && grep -q 'Applied snarfleby' '$B/learnings/zsh-globs.md'"
ok "P4 a fact with the basis proposed is held back: no triage, no queue, no note outside sessions/" "held 'Plinkerbaum is a proposed fact' $N2 && stq bs1 '.pending == []'"
ok "P5 a fact with no basis is held back" "held 'Grumbleton has no basis' $N2"
ok "P5 a fact with the basis sure is held back" "held 'Frizzlewick has the basis sure' $N2"
ok "P6 a next fact with the basis observed is held back" "held 'Next step quorblat was observed' $N2"
ok "P7 a next fact with the basis max reaches the triage" "in_prompt $N2 'Next step dwindlefox from Max' && grep -q 'Applied dwindlefox' '$B/projects/demo-repo.md'"
ok "P8 a held-back fact for decisions/ gets its [proposed] line too" "[ \$(plines 'Decision jabberkeel was proposed') -eq 1 ] && ! grep -rqF 'jabberkeel' '$B/decisions'"
ok "P9 a decided entry with the basis max is written as [decided]" "[ \$(grep -cF -- '- [decided] Basis decided by Max (' '$SNOTE') -eq 1 ]"
ok "P10 decided entries with the basis proposed, with none, and as text are written as [proposed]" "[ \$(plines 'Basis decided proposed') -eq 1 ] && [ \$(plines 'Basis decided without basis') -eq 1 ] && [ \$(plines 'Basis decided as text') -eq 1 ] && ! grep -qF '[decided] Basis decided proposed' '$SNOTE' && ! grep -qF '[decided] Basis decided without' '$SNOTE' && ! grep -qF '[decided] Basis decided as text' '$SNOTE'"
ok "P11 worked_on and open are written as before" "grep -qF -- '- [worked-on] Basis worked on (session bs1, $TODAY)' '$SNOTE' && grep -qF -- '- [open] Basis left open (session bs1, $TODAY)' '$SNOTE'"
ext "$(jq -nc --argjson a "$(sf 'Lonely gribbet proposal' proposed)" '{facts:[$a],session:{}}')"
rtn bs2
ok "P12 an empty summary with one held-back fact still writes a block" "grep -q '^## [0-9:]* session bs2\$' '$SNOTE' && [ \$(plines 'Lonely gribbet proposal') -eq 1 ] && [ \$(calls) -eq $N1 ]"
pre bs3 "$(jq -nc '{offset:16,at:0,pending:[{what:"Queued snorkelvane fact",space:"learnings",category:"gotcha",search:"zsh globs",kind:"state"}]}')"
tri '[]'
rtn bs3
ok "P23 a queued fact without a basis reaches the triage" "in_prompt $N1 'Queued snorkelvane fact' && grep -q '^# Retain: triage' '$FAKE/prompt.$N1'"

# The open list over five runs of one session.
ext "$(jq -nc --argjson a "$(sf 'Glimmerpost should be confirmed' proposed)" --argjson b "$(sf 'Wobbleton should be rejected' proposed)" '{facts:[$a,$b],session:{}}')"
ext "$(jq -c '.facts[0].search = "glimmerpost"' "$FAKE/extract.json")"   # its own word, so the index finds its session note line
rtn op1
ok "P13 two held-back facts get the ids P1 and P2" "[ \"\$(ids op1)\" = P1,P2 ]"
ext "$(jq -nc --argjson a "$(sf 'Third proposal yarnspinner' proposed)" '{facts:[$a],confirmed:["P1"],rejected:["P2"],session:{}}')"
tri "$(jq -nc --arg d "$TODAY" '[{op:"append",path:"learnings/zsh-globs.md",content:("- [gotcha] Applied glimmerpost (session op1, " + $d + ")")}]')"
rtn op1; OP1_LOG=$LAST
ok "P15 the next extract gets the open proposals with their ids" "in_prompt $N1 'P1: Glimmerpost should be confirmed' && in_prompt $N1 'P2: Wobbleton should be rejected'"
ok "P16 a confirmed proposal reaches the triage, is applied and leaves the list" "in_prompt $N2 'Glimmerpost should be confirmed' && grep -q 'Applied glimmerpost' '$B/learnings/zsh-globs.md' && ! stq op1 'any(.proposals[]; .id == \"P1\")'"
ok "P17 a rejected proposal leaves the list and is written nowhere" "! stq op1 'any(.proposals[]; .id == \"P2\")' && ! in_prompt $N2 'Wobbleton should be rejected' && nowhere 'Wobbleton should be rejected'"
ok "P13 a held-back fact of a later run gets the next id, P3" "[ \"\$(ids op1)\" = P3 ]"
ok "P32 the triage of a confirmed proposal sees no sessions/ note, though one holds its [proposed] line" "unit brain_search_fast glimmerpost 3 | grep -q '\"sessions/' && [ \$(plines 'Glimmerpost should be confirmed') -eq 1 ] && ! in_prompt $N2 '\"path\": \"sessions/'"
ext '{"facts":[],"confirmed":["P99","x",7],"session":{}}'
rtn op1
ok "P18 ids not in the open list change nothing and are logged" "[ \"\$(ids op1)\" = P3 ] && lastq '[.dropped[] | select(.reason == \"id not in the open list\") | .id] == [\"P99\",\"x\",7]'"
ok "P18 ids not in the open list are no error in state.json" "jq -e '.errors == 0' '$B/.kitsune/state.json' >/dev/null"
ok "P20 a proposal the answer does not name stays in the list" "[ \"\$(ids op1)\" = P3 ] && stq op1 '.proposals[0].what == \"Third proposal yarnspinner\"'"
ext '{"facts":[],"confirmed":"P3","rejected":{"P3":true},"session":{}}'
rtn op1
ok "P18 confirmed and rejected that are not lists are ignored and logged" "[ \"\$(ids op1)\" = P3 ] && lastq '[.dropped[].reason] == [\"confirmed is not a list\",\"rejected is not a list\"]'"
ok "P18 confirmed and rejected that are not lists are no error in state.json" "jq -e '.errors == 0' '$B/.kitsune/state.json' >/dev/null"
ext '{"facts":[],"confirmed":["P3"],"rejected":["P3"],"session":{}}'
rtn op1
ok "P19 an id both confirmed and rejected counts as rejected" "[ \"\$(ids op1)\" = '' ] && [ \$(calls) -eq $N1 ] && nowhere 'Third proposal yarnspinner' && lastq '.rejected == [\"P3\"] and .confirmed == []'"

ext "$(jq -nc --argjson a "$(sf 'Repeated proposal frobnitz' proposed)" '{facts:[$a],session:{}}')"
rtn op2; rtn op2
ok "P31 the same text held back again is no second proposal and no second line" "[ \"\$(ids op2)\" = P1 ] && [ \$(plines 'Repeated proposal frobnitz') -eq 1 ]"

pre op3 "$(jq -nc '{offset:0,at:0,pending:[],next_proposal:21,
  proposals:[range(1;21) | {id:"P\(.)",what:"Old cap proposal \(.)",space:"learnings",category:"gotcha",search:"zsh globs",kind:"state",noted:true}]}')"
ext "$(jq -nc --argjson a "$(sf 'Cap new proposal one' proposed)" --argjson b "$(sf 'Cap new proposal two' proposed)" '{facts:[$a,$b],session:{}}')"
rtn op3
ok "P14 the open list holds 20, the two oldest are dropped and logged" "[ \"\$(ids op3)\" = P3,P4,P5,P6,P7,P8,P9,P10,P11,P12,P13,P14,P15,P16,P17,P18,P19,P20,P21,P22 ] && lastq '[.dropped[] | select(.reason == \"open list over 20 proposals, oldest dropped\") | .proposal.id] == [\"P1\",\"P2\"]'"
ok "P14 the cap of 20 is no error in state.json" "jq -e '.errors == 0' '$B/.kitsune/state.json' >/dev/null"

pre op4 '{"offset":0,"at":0,"pending":[],"next_proposal":2,"proposals":[{"id":"P1","what":"Confirmed in the crowd","space":"learnings","category":"gotcha","search":"zsh globs","kind":"state","noted":true}]}'
ext "$(jq -nc --argjson h1 "$(sf 'Crowd held one' proposed)" --argjson h2 "$(sf 'Crowd held two' proposed)" \
  '{facts:([range(1;12) | {what:"Crowd fact \(.) here",space:"learnings",category:"gotcha",search:"zsh globs",kind:"state",basis:"max"}] + [$h1,$h2]),confirmed:["P1"],session:{}}')"
tri '[]'
rtn op4
ok "P29 ten new facts and the confirmed one reach the triage, both held-back facts are written" "in_prompt $N2 'Crowd fact 10 here' && ! in_prompt $N2 'Crowd fact 11 here' && in_prompt $N2 'Confirmed in the crowd' && in_prompt $N2 '\"id\": \"F11\"' && ! in_prompt $N2 '\"id\": \"F12\"' && [ \$(plines 'Crowd held one') -eq 1 ] && [ \$(plines 'Crowd held two') -eq 1 ]"
pre op5 "$(jq -nc '{offset:0,at:0,next_proposal:2,pending:[range(1;31) | {what:"Queued crowd \(.)",space:"learnings",category:"gotcha",search:"zsh globs",kind:"state"}],
  proposals:[{id:"P1",what:"Confirmed into a full queue",space:"learnings",category:"gotcha",search:"zsh globs",kind:"state",noted:true}]}')"
ext '{"facts":[],"confirmed":["P1"],"session":{}}'
rtn op5 PreCompact
ok "P29 with 30 queued and one confirmed the queue holds 30 and the dropped one is logged" "stq op5 '(.pending | length) == 30 and .pending[29].what == \"Confirmed into a full queue\" and .pending[0].what == \"Queued crowd 2\"' && lastq '[.dropped[] | select(.reason == \"pending queue over 30 facts, oldest dropped\") | .fact.what] == [\"Queued crowd 1\"]'"
pre op6 '{"offset":0,"at":0,"pending":[],"next_proposal":2,"proposals":[{"id":"P1","what":"Decision proposal vexilla","space":"decisions","category":"decision","search":"brain local","kind":"state","noted":true}]}'
ext '{"facts":[],"confirmed":["P1"],"session":{}}'
rtn op6
ok "P30 a confirmed proposal for decisions/ is dropped and logged like a new fact for it" "[ \$(calls) -eq $N1 ] && [ \"\$(ids op6)\" = '' ] && lastq '[.dropped[] | select(.reason == \"fact for a space the retain may not write\") | .fact.what] == [\"Decision proposal vexilla\"]' && ! grep -rqF vexilla '$B/decisions'"

# P32: three session notes rank above the real note for the fact's words, and the real note still reaches the triage.
for i in 1 2 3; do
  printf '# Tarnwhistle log %s\n\nTarnwhistle tarnwhistle tarnwhistle tarnwhistle.\n' "$i" \
    | bm tool write --identifier "sessions/2026-10-0$i-p32.md" --title "Tarnwhistle log $i" --note-type session --project brain >/dev/null 2>&1
done
pnote people/p32-real.md "Real note" "$FILL Tarnwhistle once. $FILL"
ext "$(jq -nc --argjson a "$(sf 'Tarnwhistle fact for P32' max | jq -c '.search = "tarnwhistle"')" '{facts:[$a],session:{}}')"
tri '[]'
# Basic Memory's own search finds nothing here: it would otherwise bring the real note back after the index's three places went to session notes.
printf '#!/bin/bash\n[ "$1 $2" = "tool search" ] && { echo "{\\"results\\":[]}"; exit 0; }\nexec "%s" "$@"\n' "$REAL_BM" > "$T/nosearchbm"
chmod +x "$T/nosearchbm"
KITSUNE_BM="$T/nosearchbm" rtn p32
ok "P32 three session notes ahead of the real note leave the triage with the real note" "[ \"\$(unit brain_search_fast tarnwhistle 3 | jq -r '[.[].file_path | split(\"/\")[0]] | join(\",\")')\" = sessions,sessions,sessions ] && in_prompt $N2 '\"path\": \"people/p32-real.md\"' && ! in_prompt $N2 '\"path\": \"sessions/'"

# P31 against the list as it was read: a confirmed proposal's text held back in the same answer adds nothing.
ext "$(jq -nc --argjson a "$(sf 'Confirm and repeat zuffle' proposed)" '{facts:[$a],session:{}}')"
rtn rp1
ext "$(jq -nc --argjson a "$(sf 'Confirm and repeat zuffle' proposed)" '{facts:[$a],confirmed:["P1"],session:{}}')"
tri '[]'
rtn rp1
ok "P31 a text held back again while its proposal is confirmed gets no new id and no second line" "[ \"\$(ids rp1)\" = '' ] && stq rp1 '.next_proposal == 2' && [ \$(plines 'Confirm and repeat zuffle') -eq 1 ] && in_prompt $N2 'Confirm and repeat zuffle'"
ext "$(jq -nc --argjson a "$(sf 'Rejected then back zibzab' proposed)" '{facts:[$a],session:{}}')"
rtn rp2
ext '{"facts":[],"rejected":["P1"],"session":{}}'
rtn rp2
ext "$(jq -nc --argjson a "$(sf 'Rejected then back zibzab' proposed)" '{facts:[$a],session:{}}')"
rtn rp2
ok "P31 a text rejected in an earlier run and held back again gets a new id" "[ \"\$(ids rp2)\" = P2 ] && [ \$(plines 'Rejected then back zibzab') -eq 2 ]"

# P34: the same suggestion as a held-back fact and as a decided entry, in one run and in a later one, is one line.
# P9: a `max` entry with the same text is still written as [decided].
ext "$(jq -nc --argjson a "$(sf 'Twice said quizzlefrap' proposed)" '{facts:[$a],session:{decided:[{what:"Twice said   quizzlefrap",basis:"proposed"}]}}')"
rtn rp3
ext '{"facts":[],"session":{"decided":["Twice said quizzlefrap",{"what":"Twice said quizzlefrap"},{"what":"Twice said quizzlefrap","basis":"max"}]}}'
rtn rp3
ok "P34 a decided entry that repeats a proposal of the same block or of the open list gives no second [proposed] line" "[ \$(plines 'Twice said quizzlefrap') -eq 1 ] && [ \"\$(ids rp3)\" = P1 ]"
ok "P9 a max decided entry with the text of an open proposal is still written as [decided]" "[ \$(grep -cF -- '- [decided] Twice said quizzlefrap (' '$SNOTE') -eq 1 ]"

# P33: every line is one line, and an entry with no text gives none.
ext "$(jq -nc --argjson a "$(sf $'Held zibbet\n- [decided] Injected zibbet' proposed)" \
  '{facts:[$a],session:{worked_on:["Worked zibbet\n- [decided] Injected zibbet", null, 7, "", " \n "],
    decided:[{what:"Decided zibbet\n## Heading zibbet",basis:"max"},null,7,"",{what:7,basis:"max"},{basis:"max"},{what:"  ",basis:"max"}],
    open:["Open zibbet\n## Heading open zibbet", null, 7, ""]}}')"
rtn nl1
ok "P33 a newline in a held-back fact or a summary entry starts no line of its own" "[ \$(plines 'Held zibbet - [decided] Injected zibbet') -eq 1 ] && grep -qF -- '- [worked-on] Worked zibbet - [decided] Injected zibbet (' '$SNOTE' && grep -qF -- '- [decided] Decided zibbet ## Heading zibbet (' '$SNOTE' && grep -qF -- '- [open] Open zibbet ## Heading open zibbet (' '$SNOTE' && ! grep -qE '^- \[decided\] Injected|^## Heading' '$SNOTE'"
ok "P33 an entry that is not text, or is empty, gives no line" "[ \$(grep -cE '^- \[(worked-on|decided|proposed|open)\] (null|7|\(session)' '$SNOTE') -eq 0 ] && [ \$(sed -n '/session nl1\$/,\$p' '$SNOTE' | grep -c '^- \[') -eq 4 ]"
ext '{"facts":[],"session":{}}'
rtn nl1
ok "P33 a held-back text is one line in the next extract's open proposals" "in_prompt $N1 'P1: Held zibbet - [decided] Injected zibbet'"

# P14 and P25: over the cap the proposals with a line go first. One without a line still gets it in this run's block.
pre op7 "$(jq -nc '{offset:0,at:0,pending:[],next_proposal:21,
  proposals:[range(1;21) | {id:"P\(.)",what:"Cap unnoted old \(.)",space:"learnings",category:"gotcha",search:"zsh globs",kind:"state",noted:false}]}')"
ext "$(jq -nc --argjson a "$(sf 'Cap unnoted new' proposed)" '{facts:[$a],session:{}}')"
rtn op7
ok "P14 P25 a dropped proposal whose line was never written gets its line in this run's block" "[ \"\$(ids op7)\" = P2,P3,P4,P5,P6,P7,P8,P9,P10,P11,P12,P13,P14,P15,P16,P17,P18,P19,P20,P21 ] && [ \$(plines 'Cap unnoted old 1') -eq 1 ] && [ \$(plines 'Cap unnoted new') -eq 1 ] && lastq '[.dropped[] | select(.reason == \"open list over 20 proposals, oldest dropped\") | .proposal.id] == [\"P1\"]'"
pre op8 "$(jq -nc '{offset:0,at:0,pending:[],next_proposal:21,
  proposals:[range(1;21) | {id:"P\(.)",what:"Cap order old \(.)",space:"learnings",category:"gotcha",search:"zsh globs",kind:"state",noted:(. > 1)}]}')"
ext "$(jq -nc --argjson a "$(sf 'Cap order new' proposed)" '{facts:[$a],session:{}}')"
rtn op8
ok "P14 over the cap the oldest proposal with a line goes before an older one without" "[ \"\$(ids op8)\" = P1,P3,P4,P5,P6,P7,P8,P9,P10,P11,P12,P13,P14,P15,P16,P17,P18,P19,P20,P21 ] && [ \$(plines 'Cap order old 1') -eq 1 ] && [ \$(plines 'Cap order old 2') -eq 0 ]"

# The next id is a whole number above every id in the list.
pre ni1 '{"offset":0,"at":0,"pending":[],"next_proposal":3.5,"proposals":[{"id":"P3","what":"Existing three","space":"learnings","category":"gotcha","search":"zsh globs","kind":"state","noted":true}]}'
ext "$(jq -nc --argjson a "$(sf 'Id after a fraction' proposed)" '{facts:[$a],session:{}}')"
rtn ni1
ok "P13 a next_proposal of 3.5 above P3 gives P4" "[ \"\$(ids ni1)\" = P3,P4 ] && stq ni1 '.next_proposal == 5'"
pre ni2 '{"offset":0,"at":0,"pending":[],"next_proposal":2,"proposals":[{"id":"P3","what":"Existing three","space":"learnings","category":"gotcha","search":"zsh globs","kind":"state","noted":true}]}'
rtn ni2
ok "P13 a next_proposal of 2 below P3 gives P4" "[ \"\$(ids ni2)\" = P3,P4 ]"

# Before compaction, and failures.
ext "$(jq -nc --argjson a "$(sf 'Compaction proposal tindle' proposed)" '{facts:[$a],session:{}}')"
rtn pc1 PreCompact
ok "P21 before compaction a held-back fact gets its line and joins the open list, in one model call" "[ \$(calls) -eq $N1 ] && [ \$(plines 'Compaction proposal tindle') -eq 1 ] && [ \"\$(ids pc1)\" = P1 ] && stq pc1 '.pending == []'"
ext '{"facts":[],"confirmed":["P1"],"session":{}}'
rtn pc1 PreCompact
ok "P22 before compaction a confirmed proposal joins the queue" "stq pc1 '.pending == [{what:\"Compaction proposal tindle\",space:\"learnings\",category:\"gotcha\",search:\"zsh globs\",kind:\"state\"}] and .proposals == []'"
pre pc2 '{"offset":0,"at":0,"pending":[]}'
ext '{"facts":[],"session":{"worked_on":["The state file without a list"]}}'
rtn pc2
ok "P24 a state file without an open list is read as an empty one" "lastq '.errors == []' && stq pc2 '.proposals == [] and .next_proposal == 1'"
cat > "$T/nosessbm" <<EOF
#!/bin/bash
for a in "\$@"; do case \$a in sessions/*) echo 'the session note cannot be written'; exit 1 ;; esac; done
exec "$REAL_BM" "\$@"
EOF
chmod +x "$T/nosessbm"
ext "$(jq -nc --argjson a "$(sf 'Unwritten proposal quaffle' proposed)" '{facts:[$a],session:{}}')"
KITSUNE_BM="$T/nosessbm" rtn pc3
ok "P25 a failed session note keeps the proposal in the list with noted false and logs the error" "stq pc3 '.proposals == [{what:\"Unwritten proposal quaffle\",space:\"learnings\",category:\"gotcha\",search:\"zsh globs\",kind:\"state\",id:\"P1\",noted:false}]' && lastq 'any(.errors[]; startswith(\"session note: the session note cannot be written\"))' && [ \$(plines 'Unwritten proposal quaffle') -eq 0 ]"
ext '{"facts":[],"session":{}}'
rtn pc3
ok "P25 the next block that is written carries its line" "[ \$(plines 'Unwritten proposal quaffle') -eq 1 ] && stq pc3 '.proposals[0].noted == true'"
pre pc4 '{"offset":0,"at":0,"pending":[],"next_proposal":2,"proposals":[{"id":"P1","what":"Steady proposal mumblecrust","space":"learnings","category":"gotcha","search":"zsh globs","kind":"state","noted":true}]}'
STEADY=$(jq -c '{proposals,next_proposal}' "$B/.kitsune/retain-pc4.json")
: > "$FAKE/extract.json"
rtn pc4
ok "P28 with no answer from the model the open list is unchanged" "lastq 'any(.errors[]; . == \"extract: no answer from the model\")' && [ \"\$(jq -c '{proposals,next_proposal}' '$B/.kitsune/retain-pc4.json')\" = '$STEADY' ]"
ext '{"facts":"not a list","confirmed":["P1"],"session":{}}'
rtn pc4
ok "P28 with an answer of the wrong shape the open list is unchanged" "lastq 'any(.errors[]; startswith(\"extract: the answer is not the expected JSON\"))' && [ \"\$(jq -c '{proposals,next_proposal}' '$B/.kitsune/retain-pc4.json')\" = '$STEADY' ]"
LAST=$OP1_LOG
ok "P26 the log line lists the held-back facts and the confirmed and rejected ids" "lastq '([.proposed[].what] == [\"Third proposal yarnspinner\"]) and .confirmed == [\"P1\"] and .rejected == [\"P2\"]'"

# ── R31 to R37: the shape of a retain write ──
SHAPE="$B/learnings/shape-check.md"
L1='- [gotcha] Shape line one (session t, 2026-11-01)'
L2='- [fix] Shape line two (session t, 2026-11-01)'
printf '# Shape check\n\nLines for the shape checks.\n\n## Observations\n\n%s\n%s\n' "$L1" "$L2" \
  | bm tool write --identifier learnings/shape-check.md --title "Shape check" --note-type learning --project brain >/dev/null 2>&1
ext "$(jq -nc --argjson a "$(sf 'Shape check fact' observed)" '{facts:[$a],session:{}}')"
dropped_for() { lastq "[.dropped[] | select(.op.path | strings | startswith(\"learnings/\")) | .reason] == [\"$1\"]"; }   # a path with a line break after the note's name, or another file name in learnings/, counts too
pane_err() { jq -e '.errors == 1 and .ops == 0' "$B/.kitsune/state.json" >/dev/null; }
same_note() { [ "$(cat "$SHAPE")" = "$SHAPE_BEFORE" ]; }
shape() { SHAPE_BEFORE=$(cat "$SHAPE"); tri "$1"; rt "$2"; }   # shape <ops json> <session>
shape "$(jq -nc '[{op:"append",path:"learnings/shape-check.md",content:"- [gotcha] Good line ashgrove (session sh1, 2026-12-01)\n## Injected heading"}]')" sh1
ok "R32 R35 an append with a heading is not applied, logged and counted" "same_note && dropped_for 'append content is not observation lines' && pane_err"
shape "$(jq -nc --arg f "$L1"$'\n'"$L2" '[{op:"find_replace",path:"learnings/shape-check.md",find:$f,content:"- [gotcha] Two lines became one (session sh2, 2026-12-01)"}]')" sh2
ok "R33 R35 a find over two lines is not applied, logged and counted" "same_note && dropped_for 'find is not one observation line' && pane_err"
shape "$(jq -nc '[{op:"find_replace",path:"learnings/shape-check.md",find:"- [gotcha] Shape line one",content:"- [gotcha] Part replaced (session sh3, 2026-12-01)"}]')" sh3
ok "R33 R35 a find that is part of a line is not applied, logged and counted" "same_note && dropped_for 'find is not a line of the note' && pane_err"
shape "$(jq -nc --arg f "$L1" '[{op:"find_replace",path:"learnings/shape-check.md",find:$f,content:"- [gotcha] New one (session sh4, 2026-12-01)\n- [gotcha] New two (session sh4, 2026-12-01)"}]')" sh4
ok "R34 R35 a find_replace whose content has two lines is not applied, logged and counted" "same_note && dropped_for 'find_replace content is not one observation line' && pane_err"
shape "$(jq -nc '[{op:"append",path:"learnings/shape-check.md",content:"- [gotcha] Appended thistlecomb (session sh5, 2026-12-01)\n- [fix-2] Appended second (session sh5, 2026-12-01)\n"}]')" sh5
ok "R32 an append of observation lines is applied" "grep -qxF -- '- [gotcha] Appended thistlecomb (session sh5, 2026-12-01)' '$SHAPE' && grep -qxF -- '- [fix-2] Appended second (session sh5, 2026-12-01)' '$SHAPE' && lastq '.dropped == [] and .ops[0].result == \"ok\"'"
shape "$(jq -nc --arg f "$L1" '[{op:"find_replace",path:"learnings/shape-check.md",find:($f + "\n"),content:"- [gotcha] Shape line one replaced (session sh6, 2026-12-01)"}]')" sh6
ok "R33 R34 a find_replace of one whole line with one line is applied" "grep -qxF -- '- [gotcha] Shape line one replaced (session sh6, 2026-12-01)' '$SHAPE' && ! grep -qxF -- '$L1' '$SHAPE' && grep -qxF -- '$L2' '$SHAPE' && lastq '.dropped == [] and .ops[0].result == \"ok\"'"
shape "$(jq -nc --arg f "$L2" '[{op:"find_replace",path:"learnings/shape-check.md",find:$f,content:""}]')" sh7
ok "R34 a find_replace with empty content removes the line" "! grep -qF 'Shape line two' '$SHAPE' && lastq '.dropped == [] and .ops[0].result == \"ok\"'"
shape "$(jq -nc '[{op:"write",path:"learnings/shape-check.md",title:"Shape check",content:"# Shape check\n\n## Observations\n\n- [gotcha] Mixed good one (session sh8, 2026-12-01)\n- [How to] x\n- [fix] Mixed good two (session sh8, 2026-12-01)"}]')" sh8
ok "R37 a write to an existing note appends its observation lines and leaves out the others" "grep -qxF -- '- [gotcha] Mixed good one (session sh8, 2026-12-01)' '$SHAPE' && grep -qxF -- '- [fix] Mixed good two (session sh8, 2026-12-01)' '$SHAPE' && ! grep -qF '[How to]' '$SHAPE' && lastq '.dropped == [] and .ops[0].op == \"append\" and .ops[0].result == \"ok\"'"
shape "$(jq -nc '[{op:"append",path:"learnings/shape-check.md",content:"- [gotcha] Carriage fine (session sh9, 2026-12-01)\r## Injected heading"}]')" sh9
ok "R45 an append with a bare carriage return is not applied, logged with its reason and counted" "same_note && dropped_for 'append content is not observation lines' && pane_err"
shape "$(jq -nc '[{op:"find_replace",path:"learnings/shape-check.md",find:"- [gotcha] Appended thistlecomb (session sh5, 2026-12-01)",content:"- [gotcha] Fine (session sh10, 2026-12-01)\r## Injected heading"}]')" sh10
ok "R45 a find_replace whose content has a carriage return is not applied, logged with its reason and counted" "same_note && dropped_for 'find_replace content is not one observation line' && pane_err"
shape "$(jq -nc '[{op:"append",path:"learnings/shape-check.md",content:"\n- [gotcha] Blank first ploverwick (session sh11, 2026-12-01)\n\n- [fix] Blank second (session sh11, 2026-12-01)\n"}]')" sh11
ok "R32 an append with a leading newline and a blank line between two observation lines is applied" "grep -qxF -- '- [gotcha] Blank first ploverwick (session sh11, 2026-12-01)' '$SHAPE' && grep -qxF -- '- [fix] Blank second (session sh11, 2026-12-01)' '$SHAPE' && lastq '.dropped == [] and .ops[0].result == \"ok\"'"
shape "$(jq -nc '[{op:"write",path:"learnings/shape-check.md",title:"Shape check",content:"- [gotcha] Cr good (session sh12, 2026-12-01)\n- [gotcha] Cr bad (session sh12, 2026-12-01)\r## Injected heading\n- [fix] Cr good two (session sh12, 2026-12-01)"}]')" sh12
ok "R37 a write to an existing note leaves out a line with a carriage return and appends the others" "grep -qxF -- '- [gotcha] Cr good (session sh12, 2026-12-01)' '$SHAPE' && grep -qxF -- '- [fix] Cr good two (session sh12, 2026-12-01)' '$SHAPE' && ! grep -qF 'Cr bad' '$SHAPE' && ! grep -q 'Injected heading' '$SHAPE' && lastq '.dropped == [] and .ops[0].result == \"ok\"'"
# R31 names what may pass: any other character after the category makes the operation fail.
# The characters come from jq escapes: NEL U+0085, the line and paragraph separators, a tab, a vertical tab, a carriage return.
for c in 'u0085:NEL' 'u2028:a line separator' 'u2029:a paragraph separator' 't:a tab' 'u000b:a vertical tab' 'r:a carriage return'; do
  shape "$(jq -nc --arg c "${c%%:*}" '[{op:"append",path:"learnings/shape-check.md",content:("- [gotcha] Odd" + ("\"\\\($c)\"" | fromjson) + "## Injected heading (session sh13, 2026-12-01)")}]')" "sh13-${c%%:*}"
  ok "R31 R45 an append holding ${c#*:} is not applied, logged with its reason and counted" "same_note && dropped_for 'append content is not observation lines' && pane_err"
done
shape "$(jq -nc '[{op:"find_replace",path:"learnings/shape-check.md",find:"- [gotcha] Appended thistlecomb (session sh5, 2026-12-01)",content:"- [gotcha] Fine (session sh14, 2026-12-01) ## Injected heading"}]')" sh14
ok "R31 R45 a find_replace whose content holds a line separator is not applied, logged with its reason and counted" "same_note && dropped_for 'find_replace content is not one observation line' && pane_err"
shape "$(jq -nc '[{op:"write",path:"learnings/shape-check.md",title:"Shape check",content:"- [gotcha] Nel good (session sh15, 2026-12-01)\n- [gotcha] Nel bad\u0085## Injected heading (session sh15, 2026-12-01)\n- [fix] Nel good two (session sh15, 2026-12-01)"}]')" sh15
ok "R37 R45 a write to an existing note leaves out a line holding NEL and appends the others" "grep -qxF -- '- [gotcha] Nel good (session sh15, 2026-12-01)' '$SHAPE' && grep -qxF -- '- [fix] Nel good two (session sh15, 2026-12-01)' '$SHAPE' && ! grep -qF 'Nel bad' '$SHAPE' && lastq '.dropped == [] and .ops[0].result == \"ok\"'"
shape "$(jq -nc '[{op:"write",path:"learnings/shape-check.md",title:"Shape check",content:"- [gotcha] Nul good (session sh15b, 2026-12-01)\n- [gotcha] Nul\u0000 bad (session sh15b, 2026-12-01)\n- [fix] Nul good two (session sh15b, 2026-12-01)"}]')" sh15b
ok "R51 a write to an existing note leaves out a line holding U+0000 whole and appends the others" "grep -qxF -- '- [gotcha] Nul good (session sh15b, 2026-12-01)' '$SHAPE' && grep -qxF -- '- [fix] Nul good two (session sh15b, 2026-12-01)' '$SHAPE' && ! grep -qF 'bad (session sh15b' '$SHAPE' && lastq '.dropped == [] and .ops[0].op == \"append\" and .ops[0].result == \"ok\"'"
WIDE="- [tool] Grüße aus Köln 🦊 mit festem"$'\xc2\xa0'"Leerzeichen (session sh16, 2026-12-01)"   # a non-breaking space before Leerzeichen
shape "$(jq -nc --arg l "$WIDE" '[{op:"append",path:"learnings/shape-check.md",content:$l}]')" sh16
ok "R31 an append with umlauts, an emoji and a non-breaking space is applied" "grep -qxF -- '$WIDE' '$SHAPE' && lastq '.dropped == [] and .ops[0].result == \"ok\"'"
shape "$(jq -nc '[{op:"append",path:"learnings/shape-check.md",content:"- [gotcha] Spaced one (session sh17, 2026-12-01)\n  \n- [fix] Spaced two (session sh17, 2026-12-01)"}]')" sh17
ok "R32 an append with a line of spaces between two observation lines is applied" "grep -qxF -- '- [gotcha] Spaced one (session sh17, 2026-12-01)' '$SHAPE' && grep -qxF -- '- [fix] Spaced two (session sh17, 2026-12-01)' '$SHAPE' && lastq '.dropped == [] and .ops[0].result == \"ok\"'"
shape "$(jq -nc '[{op:"append",path:"learnings/shape-check.md",content:"- [gotcha] x\n- [gotcha] x y"}]')" sh18
shape "$(jq -nc '[{op:"find_replace",path:"learnings/shape-check.md",find:"- [gotcha] x",content:"- [gotcha] z"}]')" sh19
ok "R47 a find that is also the start of another line is not applied, logged and counted" "same_note && dropped_for 'find matches more than one line of the note' && lastq '[.ops[] | select(.result | startswith(\"error:\"))] == []' && pane_err"
shape "$(jq -nc '[{op:"find_replace",path:"learnings/shape-check.md",find:"- [gotcha] Spaced one (session sh17, 2026-12-01)",content:"- [state] new\n  "}]')" sh20
ok "R34 a find_replace whose content is one observation line and a line of spaces is applied, the line replaced exactly" "grep -qxF -- '- [state] new' '$SHAPE' && ! grep -qF 'Spaced one' '$SHAPE' && lastq '.dropped == [] and .ops[0].result == \"ok\"'"
# Content of only spaces or a tab is not the empty content that removes a line: brain notes have no undo.
shape "$(jq -nc '[{op:"find_replace",path:"learnings/shape-check.md",find:"- [state] new",content:"  "}]')" sh21
ok "R34 R35 a find_replace whose content is only spaces is not applied, logged and counted, the line stays" "same_note && grep -qxF -- '- [state] new' '$SHAPE' && dropped_for 'find_replace content is not one observation line' && pane_err"
shape "$(jq -nc '[{op:"find_replace",path:"learnings/shape-check.md",find:"- [state] new",content:"\t"}]')" sh22
ok "R34 R35 a find_replace whose content is only a tab is not applied, logged and counted, the line stays" "same_note && grep -qxF -- '- [state] new' '$SHAPE' && dropped_for 'find_replace content is not one observation line' && pane_err"
# R34, R48, R49: the type and the emptiness of content and find come from the JSON value.
# One row per case: <op>|<fields merged into the operation, as JSON>|<expected outcome>.
#   gone            the target line is removed, nothing dropped
#   line:<text>     the target line is replaced by exactly <text>, nothing dropped
#   added:<text>    <text> is a whole line of the note, nothing dropped
#   drop:<reason>   the note is unchanged and the last log line drops it with exactly <reason>
# A find_replace row gets the target as its find and a fresh valid line as its content, unless the
# row's fields replace them. The target is put back before each row that needs it.
TGT='- [state] Target quillmoor (session ty, 2026-12-01)'
NEWL='- [state] new typed'
TYPED_ROWS=$(cat <<'ROWS'
fr|{"content":null,"_drop":"content"}|drop:content is not text
fr|{"content":null}|drop:content is not text
fr|{"content":false}|drop:content is not text
fr|{"content":true}|drop:content is not text
fr|{"content":5}|drop:content is not text
fr|{"content":[]}|drop:content is not text
fr|{"content":{}}|drop:content is not text
fr|{"content":" "}|drop:find_replace content is not one observation line
fr|{"content":"\t"}|drop:find_replace content is not one observation line
fr|{"content":"\n"}|drop:find_replace content is not one observation line
fr|{"content":"\n\n"}|drop:find_replace content is not one observation line
fr|{"content":" \n "}|drop:find_replace content is not one observation line
fr|{"content":"- [state] new typed\n- [state] second typed"}|drop:find_replace content is not one observation line
fr|{"content":""}|gone
fr|{"content":"- [state] new typed"}|line:- [state] new typed
fr|{"content":"- [state] new typed\n"}|line:- [state] new typed
fr|{"content":"- [state] new typed\n  "}|line:- [state] new typed
fr|{"find":null,"_drop":"find"}|drop:find is not text
fr|{"find":null}|drop:find is not text
fr|{"find":5}|drop:find is not text
fr|{"find":"TARGET\n\n"}|drop:find is not one observation line
fr|{"find":"TARGET"}|line:- [state] new typed
fr|{"find":"TARGET\n"}|line:- [state] new typed
fr|{"find":true}|drop:find is not text
fr|{"find":false}|drop:find is not text
fr|{"find":[]}|drop:find is not text
fr|{"find":{}}|drop:find is not text
fr|{"find":""}|drop:find_replace without find
fr|{"op":"find_replace\nappend"}|drop:op or path holds a control character
fr|{"path":"learnings/shape-check.md\nlearnings/other.md"}|drop:op or path holds a control character
fr|{"content":"- [state] new\u0000 typed"}|drop:find_replace content is not one observation line
fr|{"find":"- [state] Target\u0000 quillmoor (session ty, 2026-12-01)"}|drop:find is not one observation line
ap|{"content":"- [state] Appended nul\u0000 marrowgate"}|drop:append content is not observation lines
ap|{"content":"- [state] Appended replacement\ufffd marrowgate"}|drop:append content is not observation lines
ap|{"content":null,"_drop":"content"}|drop:content is not text
ap|{"content":null}|drop:content is not text
ap|{"content":5}|drop:content is not text
ap|{"content":""}|drop:no content
ap|{"content":"- [state] Appended typed fernwhistle"}|added:- [state] Appended typed fernwhistle
ap|{"path":"learnings/..\\..\\x.md","content":"- [state] Backslash path brindlecot"}|drop:not a note path in a writable space
ap|{"path":"learnings/...md","content":"- [state] Dots name brindlecot"}|drop:not a note path in a writable space
ap|{"path":"learnings/shape-check.md","content":"- [state] Ordinary path tansywold"}|added:- [state] Ordinary path tansywold
ROWS
)
typed_op() { # typed_op <fr|ap> <fields>: the operation of one row
  jq -nc --arg k "$1" --argjson f "$2" --arg t "$TGT" --arg n "$NEWL" '
    (if $k == "fr" then {op:"find_replace",path:"learnings/shape-check.md",find:$t,content:$n} else {op:"append",path:"learnings/shape-check.md"} end)
    + ($f | del(._drop)) | if $f._drop then del(.[$f._drop]) else . end
    | if (.find | type) == "string" then .find |= sub("TARGET"; $t) else . end | [.]'
}
i=0
while IFS='|' read -r kind fields want; do
  i=$((i + 1))
  grep -qxF -- "$NEWL" "$SHAPE" && { tri "$(jq -nc --arg n "$NEWL" '[{op:"find_replace",path:"learnings/shape-check.md",find:$n,content:""}]')"; rt "ty-clear-$i"; }
  grep -qxF -- "$TGT" "$SHAPE" || { tri "$(jq -nc --arg t "$TGT" '[{op:"append",path:"learnings/shape-check.md",content:$t}]')"; rt "ty-seed-$i"; }
  shape "$(typed_op "$kind" "$fields")" "ty-$i"
  label="R34 R48 R49 $kind $fields"
  case $want in
    gone) ok "$label removes the line" "! grep -qxF -- '$TGT' '$SHAPE' && lastq '.dropped == [] and .ops[0].result == \"ok\"'" ;;
    line:*) ok "$label replaces the line with exactly '${want#line:}'" "grep -qxF -- '${want#line:}' '$SHAPE' && ! grep -qxF -- '$TGT' '$SHAPE' && lastq '.dropped == [] and .ops[0].result == \"ok\"'" ;;
    added:*) ok "$label appends '${want#added:}'" "grep -qxF -- '${want#added:}' '$SHAPE' && lastq '.dropped == [] and .ops[0].result == \"ok\"'" ;;
    drop:*) ok "$label is not applied, logged with '${want#drop:}' and counted" "same_note && dropped_for '${want#drop:}' && pane_err" ;;
  esac
done <<< "$TYPED_ROWS"

# ── R16 to R24: repeated corrections ──
RJ="$B/.kitsune/repeats.json"
PROFILE="$B/me/profile.md"
cf() { jq -nc --arg w "$1" --arg b "$2" --argjson c "$3" '{what:$w,space:"me",category:"tool",search:"ghostty terminal",kind:"state",basis:$b,correction:$c}'; }   # cf <what> <basis> <correction json>
one_fact() { ext "$(jq -nc --argjson a "$1" '{facts:[$a],session:{}}')"; }
triv() { jq -nc --argjson v "$1" '{verdicts:$v,ops:[]}' > "$FAKE/triage.json"; }   # triv <verdicts json>: verdicts, no operations
rn() { jq -r --arg p "${1:-me/profile.md}" '.[$p].n // 0' "$RJ" 2>/dev/null || echo 0; }
rep_profile='[{"fact":"F1","verdict":"repeats","path":"me/profile.md"}]'
rm -f "$RJ"
one_fact "$(cf 'Max said again that Ghostty is the terminal' max true)"; triv "$rep_profile"
PROFILE_BEFORE=$(cat "$PROFILE")
rtn rc1
ok "R17 the triage got me/profile.md for the corrected fact" "in_prompt $N2 '\"path\": \"me/profile.md\"' && in_prompt $N2 '\"correction\": true'"
ok "R17 a correction that repeats counts one for its note, with the day" "[ \"\$(rn)\" = 1 ] && jq -e --arg d '$TODAY' '.[\"me/profile.md\"].last == \$d' '$RJ' >/dev/null"
ok "R21 a repeat changes no note" "[ \"\$(cat '$PROFILE')\" = \"\$PROFILE_BEFORE\" ]"
ok "R22 the log line lists the notes that got a repeat" "lastq '.repeated == [\"me/profile.md\"]'"
rtn rc2
ok "R17 a second repeat counts two" "[ \"\$(rn)\" = 2 ]"
for v in changes unrelated ends; do
  triv "[{\"fact\":\"F1\",\"verdict\":\"$v\",\"path\":\"me/profile.md\"}]"; rtn "rc-$v"
  ok "R19 a correction with the verdict $v counts no repeat" "[ \"\$(rn)\" = 2 ] && lastq '.repeated == []'"
done
triv '[{"fact":"F1","verdict":"repeats","path":"me/profile.md"},{"fact":"F1","verdict":"repeats","path":"me/profile.md"}]'; rtn rc3
ok "R17 two repeats entries for one fact and note count one" "[ \"\$(rn)\" = 3 ]"
triv "$rep_profile"
one_fact "$(cf 'Ghostty is the terminal, without a mark' max false)"; rtn rc4
ok "R20 a fact without the mark that repeats counts nothing" "[ \"\$(rn)\" = 3 ] && lastq '.repeated == []'"
one_fact "$(cf 'Ghostty is the terminal, marked as text' max '"true"')"; rtn rc5
ok "R16 correction \"true\" as a string is no correction" "[ \"\$(rn)\" = 3 ] && in_prompt $N2 '\"correction\": false'"
one_fact "$(cf 'Ghostty is the terminal, as the work showed' observed true)"; rtn rc6
ok "R16 a correction with the basis observed is no correction" "[ \"\$(rn)\" = 3 ] && lastq '.repeated == []'"
one_fact "$(cf 'Max said again that Ghostty is the terminal' max true)"
triv '[{"fact":"F1","verdict":"repeats","path":"me/elsewhere.md"}]'; rtn rc7
ok "R18 a repeat for a note the triage was not given counts nothing and is logged" "[ \"\$(rn)\" = 3 ] && [ \"\$(rn me/elsewhere.md)\" = 0 ] && lastq '.repeated == [] and ([.dropped[] | select(.reason == \"repeat for a note the triage was not given\") | .path] == [\"me/elsewhere.md\"])'"
for v in '[{"fact":"F1","verdict":"repeats"}]' '[{"fact":"F1","verdict":"repeats","path":5}]'; do
  triv "$v"; rtn rc7b
  ok "R46 a repeats verdict without a text path counts nothing, is logged, and is no error for the pane" "[ \"\$(rn)\" = 3 ] && lastq '.repeated == [] and ([.dropped[] | .reason] == [\"repeats verdict without a note path\"])' && jq -e '.errors == 0' '$B/.kitsune/state.json' >/dev/null"
done
triv "$rep_profile"
echo '[]' > "$RJ"; rtn rc8
ok "R23 a repeats file that holds [] is read as empty" "jq -e 'type == \"object\" and .[\"me/profile.md\"].n == 1' '$RJ' >/dev/null"
echo '{"me/profile.md":{"n":"4","last":"2026-11-01"},"me/other.md":{"n":2,"last":"2026-11-02"}}' > "$RJ"; rtn rc9
ok "R23 an entry whose count is a string is ignored, the others are kept" "[ \"\$(rn)\" = 1 ] && [ \"\$(rn me/other.md)\" = 2 ]"
rm -f "$RJ"
rtn rc10 PreCompact
ok "R24 the PreCompact run counts nothing and queues the mark" "[ ! -e '$RJ' ] && stq rc10 '.pending[0].correction == true'"
ext '{"facts":[],"session":{}}'; rtn rc10
ok "R24 the next full run counts the queued correction" "[ \"\$(rn)\" = 1 ] && lastq '.repeated == [\"me/profile.md\"]'"
rm -f "$RJ"
ext "$(jq -nc --argjson a "$(cf 'Max said again that Ghostty is the terminal' max true)" --argjson b "$(cf 'Max said once more that the terminal is Ghostty' max true)" '{facts:[$a,$b],session:{}}')"
triv '[{"fact":"F1","verdict":"repeats","path":"me/profile.md"},{"fact":"F2","verdict":"repeats","path":"me/profile.md"}]'; rtn rc11
ok "R17 R22 two corrections that repeat one note count two, and the log lists the note twice" "[ \"\$(rn)\" = 2 ] && lastq '.repeated == [\"me/profile.md\",\"me/profile.md\"]'"

# ── R25 to R30: the order of the me/ notes in the brief ──
for n in alpha beta gamma; do note "me/$n.md" profile "$n" "The $n note."; done
touch -t 202001010000 "$PROFILE"; touch -t 202101010000 "$B/me/alpha.md"; touch -t 202201010000 "$B/me/beta.md"; touch -t 202301010000 "$B/me/gamma.md"
me_order() { KITSUNE_BM="$T/fakebm" hook brain-brief.sh "$IN_DEMO"; ORDER=$(printf '%s\n' "$CTX" | sed -n 's/^## me\/\([a-z]*\)\.md.*/\1/p' | paste -sd, -); }   # ORDER: the me/ notes of the brief, in order
rm -f "$RJ"
me_order
ok "R26 R29 without a repeats file the me/ notes come newest first" "[ \"\$ORDER\" = gamma,beta,alpha,profile ]"
note "me/x.md" profile "x" "The x note."; touch -t 201901010000 "$B/me/x.md"
jq -n '{"me/x.md\n": {n: 2, last: "2026-11-01"}}' > "$RJ"
me_order
ok "R30 a key that ends in a line break is no note path: no repeat heading" "printf '%s' \"\$CTX\" | grep -qxF '## me/x.md' && ! printf '%s' \"\$CTX\" | grep -q 'correction repeated'"
rm -f "$RJ" "$B/me/x.md"
echo '{"me/alpha.md":{"n":1,"last":"2026-11-01"},"me/profile.md":{"n":3,"last":"2026-10-01"}}' > "$RJ"
me_order
ok "R25 R26 the repeated notes come first, the most repeats first, then the rest newest first" "[ \"\$ORDER\" = profile,alpha,gamma,beta ]"
ok "R27 a repeated note shows its count and the day of the last repeat" "printf '%s' \"\$CTX\" | grep -qxF '## me/profile.md (correction repeated 3 times, last 2026-10-01)' && printf '%s' \"\$CTX\" | grep -qxF '## me/gamma.md'"
echo '{"me/profile.md":{"n":1,"last":"2026-10-01"},"me/alpha.md":{"n":2},"me/beta.md":{"n":3,"last":5}}' > "$RJ"
me_order
ok "R27 a count of 1 reads 1 time, a missing or non-text last day is left out of the heading" "printf '%s' \"\$CTX\" | grep -qxF '## me/profile.md (correction repeated 1 time, last 2026-10-01)' && printf '%s' \"\$CTX\" | grep -qxF '## me/alpha.md (correction repeated 2 times)' && printf '%s' \"\$CTX\" | grep -qxF '## me/beta.md (correction repeated 3 times)'"
echo '{"me/alpha.md":{"n":1.0,"last":"2026-11-01"},"me/beta.md":{"n":0.5,"last":"2026-11-02"},"me/gamma.md":{"n":2.7,"last":"2026-11-03"}}' > "$RJ"
me_order
ok "R54 R55 a count is the whole part of its number, and one below 1 is no count" "[ \"\$ORDER\" = gamma,alpha,beta,profile ] && printf '%s' \"\$CTX\" | grep -qxF '## me/alpha.md (correction repeated 1 time, last 2026-11-01)' && printf '%s' \"\$CTX\" | grep -qxF '## me/gamma.md (correction repeated 2 times, last 2026-11-03)' && printf '%s' \"\$CTX\" | grep -qxF '## me/beta.md'"
echo '{"me/alpha.md":{"n":2,"last":"2026-11-03"},"me/beta.md":{"n":2,"last":"2026-11-05"},"me/gamma.md":{"n":2,"last":"2026-11-01"}}' > "$RJ"
me_order
ok "R25 equal counts: the one repeated last first, in an order that is neither the key order nor its reverse" "[ \"\$ORDER\" = beta,alpha,gamma,profile ]"
echo '{"projects/demo-repo.md":{"n":9,"last":"2026-11-01"},"me/missing.md":{"n":5,"last":"2026-11-01"}}' > "$RJ"
me_order
ok "R30 a repeat outside me/ or for a missing note changes nothing" "[ \"\$ORDER\" = gamma,beta,alpha,profile ] && ! printf '%s' \"\$CTX\" | grep -q 'missing.md' && printf '%s' \"\$CTX\" | grep -qxF '## Project note: projects/demo-repo.md'"
for i in 1 2 3 4; do note "me/big-r$i.md" profile "Big r$i" "$(head -c 3000 /dev/zero | tr '\0' 'x')"; done
jq -nc '[range(1;5) | {key: "me/big-r\(.).md", value: {n: ., last: "2026-11-01"}}] | from_entries' > "$RJ"
me_order
ok "R28 repeated notes keep the budgets: 900 per note, 2,800 for me/, 8,000 in all" "framed \"\$CTX\" && [ \${#CTX} -le 8000 ] && [ \$(printf '%s' \"\$CTX\" | grep -oE 'x{10,}' | tr -d '\\n' | wc -c) -le 2800 ] && [ \$(printf '%s' \"\$CTX\" | grep -oE 'x{10,}' | awk 'length > m { m = length } END { print m + 0 }') -le 900 ] && printf '%s' \"\$CTX\" | grep -q '^## me/big-r4.md (correction repeated 4 times'"
rm -f "$B"/me/big-r*.md "$B"/me/alpha.md "$B"/me/beta.md "$B"/me/gamma.md "$RJ"

# ── R28: the import ──
IMP="$T/import"; cp -R "$HERE/fixtures/import" "$IMP"
STACK="$IMP/docs/shared-stack.md"; REPLIES="$IMP/memory/feedback-replies.md"
SRC_STACK=$STACK; SRC_REPLIES=$REPLIES   # the import names a source as C:/... on Windows
if [ -n "$WIN" ]; then SRC_STACK=$(cygpath -m "$STACK"); SRC_REPLIES=$(cygpath -m "$REPLIES"); fi
obs() { printf -- '- [%s] %s (import, %s)' "$1" "$2" "$TODAY"; }
jq -nc --arg a "$(obs where 'Postgres on db.ranger.example port 5432')" --arg b "$(obs command 'npm run deploy deploys to the shared box')" '{notes:[
  {path:"infrastructure/shared-box.md",title:"Shared box",type:"service",tags:["hetzner"],update:false,
   body:("# Shared box\n\nThe box the small apps share.\n\n## Observations\n\n" + $a)},
  {path:"projects/demo-repo.md",update:false,body:("# demo-repo\n\nHEADING-NOT-APPENDED\n\n## Observations\n\n" + $b)},
  {path:"sessions/2026-11-09-x.md",title:"x",body:"# x"},
  {path:"learnings/../me/x.md",title:"x",body:"# x"}]}' > "$FAKE/import-shared-stack.json"
jq -nc --arg a "$(obs decision 'Replies start with the verdict')" --arg b "$(obs preference 'Replies start with the verdict')" '{notes:[
  {path:"decisions/reply-style.md",title:"Reply style",type:"decision",tags:["writing"],body:("# Reply style\n\nHow replies are worded.\n\n## Observations\n\n" + $a)},
  {path:"me/replies.md",title:"Replies",type:"profile",tags:["writing"],body:("# Replies\n\nHow Max wants replies.\n\n## Observations\n\n" + $b)}]}' > "$FAKE/import-feedback-replies.json"
imp() { IOUT=$(bash "$SCRIPTS/brain-import.sh" "$@" 2>"$T/import.err"); IRC=$?; }
C0=$(calls); imp "$IMP" --decisions; N=$(calls)
ok "R28 import exits 0" "[ $IRC -eq 0 ]"
ok "R28 one model call per document, MEMORY.md and memory/README.md left out" "[ $N -eq $((C0 + 2)) ] && ! grep -l 'An index, not a document' '$FAKE'/prompt.* >/dev/null 2>&1"
P1=$(grep -l 'Source file: .*shared-stack.md' "$FAKE"/prompt.* | tail -1)
ok "R28 the import runs on sonnet with the marker" "N1=\${P1##*.}; grep -A1 -x -- --model \"$FAKE/argv.\$N1\" | grep -qx sonnet && grep -qx 'KITSUNE_INNER=1' \"$FAKE/env.\$N1\""
ok "R28 the model gets the templates" "grep -q '^# Template: infrastructure' '$P1' && grep -q '^# Template: decisions' '$P1' && ! grep -q '^# Template: sessions' '$P1'"
ok "R28 the model gets the existing notes, the date and the document" "grep -qx 'projects/demo-repo.md: demo-repo' '$P1' && grep -qx 'Date: $TODAY' '$P1' && grep -q 'db.ranger.example' '$P1' && grep -q '^# Import' '$P1'"
ok "R28 a new note is written with its type and source" "grep -q '^type: service' '$B/infrastructure/shared-box.md' && grep -qx 'source: $SRC_STACK' '$B/infrastructure/shared-box.md' && grep -q 'db.ranger.example port 5432' '$B/infrastructure/shared-box.md'"
ok "R28 decisions/ is written with --decisions" "grep -q '^type: decision' '$B/decisions/reply-style.md' && grep -qx 'source: $SRC_REPLIES' '$B/decisions/reply-style.md'"
ok "R28 an existing note gets only the observation lines appended" "grep -q 'npm run deploy deploys to the shared box' '$B/projects/demo-repo.md' && ! grep -q 'HEADING-NOT-APPENDED' '$B/projects/demo-repo.md' && grep -q 'Version one is in progress' '$B/projects/demo-repo.md'"
ok "R28 sessions/ and a path that leaves its space are refused and logged" "[ ! -e '$B/sessions/2026-11-09-x.md' ] && [ ! -e '$B/me/x.md' ] && grep -q 'refused sessions/2026-11-09-x.md' '$B/.kitsune/brain.log' && grep -q 'refused learnings/../me/x.md: path leaves its space' '$B/.kitsune/brain.log'"
ok "R28 one printed line per document" "printf '%s\n' \"\$IOUT\" | grep -qxF '$SRC_STACK: 1 notes written, 1 updated, 2 refused' && printf '%s\n' \"\$IOUT\" | grep -qxF '$SRC_REPLIES: 2 notes written, 0 updated'"
ok "R28 one log line per document" "[ \$(grep -c 'import $SRC_STACK: 1 notes written' '$B/.kitsune/brain.log') -eq 1 ]"
INFRA_N=$(find "$B/infrastructure" -name '*.md' | wc -l)
jq -nc --arg a "$(obs where 'Postgres on db.ranger.example port 6432')" '{notes:[{path:"infrastructure/shared-box.md",title:"Shared box",type:"service",tags:["hetzner"],update:true,
  body:("# Shared box\n\nUPDATE-BODY-NOT-WRITTEN\n\n## Observations\n\n" + $a)}]}' > "$FAKE/import-shared-stack.json"
jq -nc --arg b "$(obs preference 'No closing pleasantries')" '{notes:[{path:"me/replies.md",update:false,body:("## Observations\n\n" + $b)}]}' > "$FAKE/import-feedback-replies.json"
cp -R "$B" "$T/brain-before-dry"
imp "$IMP" --dry-run
ok "R28 a dry run writes nothing and says what it would do" "[ $IRC -eq 0 ] && diff -r -x .kitsune '$T/brain-before-dry' '$B' >/dev/null && printf '%s' \"\$IOUT\" | grep -q 'would append 1 lines to infrastructure/shared-box.md' && printf '%s' \"\$IOUT\" | grep -q 'would append 1 lines to me/replies.md'"
ok "R28 a dry run prints the lines it would write" "printf '%s\n' \"\$IOUT\" | grep -qxF -- \"    $(obs where 'Postgres on db.ranger.example port 6432')\" && printf '%s\n' \"\$IOUT\" | grep -qxF -- \"    $(obs preference 'No closing pleasantries')\""
imp "$IMP"
P2=$(grep -l 'Source file: .*shared-stack.md' "$FAKE"/prompt.* | tail -1)
ok "R28 the second run sees the first run's notes" "grep -qx 'infrastructure/shared-box.md: Shared box' '$P2'"
ok "R28 a second run with update true appends instead of duplicating or overwriting" "[ $IRC -eq 0 ] && [ \$(find '$B/infrastructure' -name '*.md' | wc -l) -eq $INFRA_N ] && grep -q 'port 6432' '$B/infrastructure/shared-box.md' && grep -q 'port 5432' '$B/infrastructure/shared-box.md' && ! grep -q UPDATE-BODY-NOT-WRITTEN '$B/infrastructure/shared-box.md' && grep -qx 'source: $SRC_STACK' '$B/infrastructure/shared-box.md'"
ok "R28 an append keeps the old observations" "grep -q 'Replies start with the verdict' '$B/me/replies.md' && grep -q 'No closing pleasantries' '$B/me/replies.md'"
ok "R28 the second run prints the updates" "printf '%s\n' \"\$IOUT\" | grep -qxF '$SRC_STACK: 0 notes written, 1 updated' && printf '%s\n' \"\$IOUT\" | grep -qxF '$SRC_REPLIES: 0 notes written, 1 updated'"
ok "R28 every document has a note that names it" "grep -rlx 'source: $SRC_STACK' '$B' >/dev/null && grep -rlx 'source: $SRC_REPLIES' '$B' >/dev/null"
jq -nc --arg a "$(obs fact 'Import above the relations')" '{notes:[{path:"learnings/related.md",update:false,body:("## Observations\n\n" + $a)}]}' > "$FAKE/import-feedback-replies.json"
echo '{"notes":[]}' > "$FAKE/import-shared-stack.json"
imp "$IMP"
ok "R28 an appended observation lands above the Relations section" "[ \$(grep -n 'Import above the relations' '$B/learnings/related.md' | cut -d: -f1) -lt \$(grep -n '^## Relations' '$B/learnings/related.md' | cut -d: -f1) ] && tail -1 '$B/learnings/related.md' | grep -q 'relates_to'"
{ head -c 25000 /dev/zero | tr '\0' 'a'; echo; echo TAILMARK; } > "$T/big.md"
echo '{"notes":[]}' > "$FAKE/import-big.json"
imp "$T/big.md"
ok "R28 a single file works, and a document over the old 20,000 characters is read whole" "[ $IRC -eq 0 ] && printf '%s\n' \"\$IOUT\" | grep -q 'big.md: 0 notes written, 0 updated\$' && grep -qx TAILMARK \"\$(ls -t '$FAKE'/prompt.* | head -1)\""
# 100000 letters and a line end: 100001 characters, one over the limit.
{ head -c 100000 /dev/zero | tr '\0' 'a'; echo; } > "$T/huge.md"
C0=$(calls); imp "$T/huge.md"
ok "R28 a document over the limit is refused with the reason, and no model is asked" "[ $IRC -eq 1 ] && [ \$(calls) -eq $C0 ] && printf '%s' \"\$IOUT\" | grep -q 'huge.md: nothing written, its 100001 characters are over the 100000 that one call reads whole' && grep -q 'huge.md: nothing written, its 100001 characters' '$B/.kitsune/brain.log'"
echo 'no json here' > "$FAKE/import-big.json"
imp "$T/big.md"
ok "R28 an answer without a JSON object writes nothing and fails" "[ $IRC -eq 1 ] && printf '%s' \"\$IOUT\" | grep -q 'nothing written, the answer holds no JSON object'"
# The fault of 2026-12-23: the answer ended normally, with one closing brace too many after a note's body.
printf '%s' '{"notes":[{"path":"learnings/brace-a.md","title":"A","body":"# A\n\n## Observations\n\n- [fact] One"}},{"path":"learnings/brace-b.md","title":"B","body":"# B"}]}' > "$FAKE/import-big.json"
imp "$T/big.md"
ok "R28 an answer with a stray brace writes nothing and names where the JSON breaks" "[ $IRC -eq 1 ] && [ ! -e '$B/learnings/brace-a.md' ] && printf '%s' \"\$IOUT\" | grep -qE 'nothing written, the answer is not valid JSON \(.*column [0-9]+\)'"
echo '{"notes":"none"}' > "$FAKE/import-big.json"
imp "$T/big.md"
ok "R28 an answer whose notes are no list writes nothing and fails" "[ $IRC -eq 1 ] && printf '%s' \"\$IOUT\" | grep -q 'nothing written, the answer has no list of notes'"
jq -nc --arg a "$(obs fact 'Typed fields')" '{notes:[
  {path:"learnings/typed.md",title:"Typed\nfields",tags:["one\ntwo",5,null],body:("# Typed\n\n## Observations\n\n" + $a)},
  {path:"learnings/body-object.md",title:"x",body:{text:"# x"}},
  {path:7,title:"x",body:"# x"},
  {path:"learnings/line.md\nprojects/demo-repo.md",title:"x",body:"# x"}]}' > "$FAKE/import-big.json"
NOTES_N=$(find "$B" -name '*.md' -not -path '*/.kitsune/*' | wc -l)
imp "$T/big.md"
ok "R28 a title with a line break is written on one line" "grep -qx 'title: Typed fields' '$B/learnings/typed.md'"
ok "R28 a note whose path or body is not text, or whose path holds a line break, is refused" "[ ! -e '$B/learnings/body-object.md' ] && [ ! -e '$B/learnings/line.md' ] && [ \$(find '$B' -name '*.md' -not -path '*/.kitsune/*' | wc -l) -eq $((NOTES_N + 1)) ] && printf '%s\n' \"\$IOUT\" | grep -q 'big.md: 1 notes written, 0 updated, 3 refused\$' && printf '%s\n' \"\$IOUT\" | grep -qxF '  refused learnings/body-object.md: its body is not text' && grep -q 'its path is not text' '$B/.kitsune/brain.log' && grep -q 'its path holds a control character' '$B/.kitsune/brain.log'"
# decisions/ is Max's: without --decisions the import writes no note there and adds to none.
jq -nc --arg a "$(obs decision 'An agent ruled this')" '{notes:[
  {path:"decisions/agent-ruling.md",title:"Agent ruling",type:"decision",tags:["x"],body:("# Agent ruling\n\n## Observations\n\n" + $a)},
  {path:"decisions/subscription.md",update:true,body:("## Observations\n\n" + $a)}]}' > "$FAKE/import-big.json"
imp "$T/big.md"
ok "R28 without --decisions a note under decisions/ is refused, new or existing" "[ $IRC -eq 0 ] && [ ! -e '$B/decisions/agent-ruling.md' ] && ! grep -q 'An agent ruled this' '$B/decisions/subscription.md' && printf '%s\n' \"\$IOUT\" | grep -q 'big.md: 0 notes written, 0 updated, 2 refused\$'"
ok "R28 the refusal says why, on the screen and in the log" "printf '%s\n' \"\$IOUT\" | grep -q '^  refused decisions/agent-ruling.md: decisions/ is Max' && grep -q 'refused decisions/agent-ruling.md: decisions/ is Max' '$B/.kitsune/brain.log'"
# No control character reaches a note: a body with one is refused, a title with one is left out.
jq -nc --arg a "$(obs fact 'A clean fact')" '{notes:[
  {path:"learnings/escape.md",title:"Escape",body:"# Escape\n\n## Observations\n\n- [fact] A cursor move \u001b[2K in a fact"},
  {path:"projects/demo-repo.md",update:true,body:"## Observations\n\n- [gotcha] A bell \u0007 in an appended line"},
  {path:"learnings/clean-title.md",title:"Bad \u001b[2K title",tags:["bad\u0007tag","good"],body:("# Clean\r\n\r\n## Observations\r\n\r\n" + $a + "\r\n\tkept tab")}]}' > "$FAKE/import-big.json"
imp "$T/big.md"
ok "R28 a note or an appended line with a control character in its body is refused" "[ $IRC -eq 0 ] && [ ! -e '$B/learnings/escape.md' ] && ! grep -q 'in an appended line' '$B/projects/demo-repo.md' && printf '%s\n' \"\$IOUT\" | grep -qxF '  refused learnings/escape.md: its body holds a control character' && printf '%s\n' \"\$IOUT\" | grep -q 'big.md: 1 notes written, 0 updated, 2 refused\$'"
ok "R28 a title and a tag with a control character are left out, line ends and tabs of a body stay" "grep -qx 'title: clean-title' '$B/learnings/clean-title.md' && grep -qx -- '- good' '$B/learnings/clean-title.md' && ! grep -q 'bad' '$B/learnings/clean-title.md' && grep -q 'A clean fact' '$B/learnings/clean-title.md' && grep -q \$'^\\tkept tab' '$B/learnings/clean-title.md' && ! grep -q \$'\\r' '$B/learnings/clean-title.md'"
ok "R28 --help prints the whole header and no code" "bash '$SCRIPTS/brain-import.sh' --help | grep -q -- '--apply <file>' && ! bash '$SCRIPTS/brain-import.sh' --help | grep -q '^source '"

# ── R28: the import of a shipped feature's spec folder (--shipped) ──
# The folder is in the repo demo-repo, and the test runs from another repo: the target is the
# project note of the documents' repo, never the one of the folder the command runs in.
FX="$DEMO/docs/specs/feat-x"; mkdir -p "$FX/evidence"
printf '# Spec\n\nR1 SPECMARK the export keeps the header row.\n' > "$FX/spec.md"
printf '# Plan\n\nStep 1 PLANMARK write the export.\n' > "$FX/plan.md"
printf '# Rulings\n\n| Date | Decision | Why | Cost if wrong |\n|---|---|---|---|\n| 2026-11-02 | RULINGMARK the export is a CSV file | Simple | Little |\n' > "$FX/rulings.md"
printf '# Intent\n\nINTENTMARK why the export exists.\n' > "$FX/intent.md"
echo 'EVIDENCEMARK 12 tests passed' > "$FX/evidence/run.md"
SRC_FX=$FX; [ -n "$WIN" ] && SRC_FX=$(cygpath -m "$FX")
PN="$B/projects/demo-repo.md"
HAVE=$(grep -m1 '^- \[what\] ' "$PN")
QUOTED='- [convention] The export keeps the header row, and "skill" stays in quotes'
{ echo "$QUOTED"
  echo '- [gotcha] A fact with a stray } brace still lands'
  echo '## projects/other-repo.md'
  echo '- [state] Version two shipped'
  echo '- [decision] Max decided nothing here'
  printf -- '- [gotcha] A bell \a in a fact\n'
  echo "$QUOTED (rulings, 2026-11-02)"
  echo "$HAVE"
  echo END; } > "$FAKE/import-shipped.txt"
cp -R "$B/decisions" "$T/decisions-before"
NOTES_N=$(find "$B" -name '*.md' -not -path '*/.kitsune/*' | wc -l)
C0=$(calls); imp "$FX" --shipped
PS=$(grep -l '^# Import a shipped feature' "$FAKE"/prompt.* | xargs ls -t | head -1)
ok "R28 shipped: one model call for the folder, on sonnet with the marker" "[ $IRC -eq 0 ] && [ \$(calls) -eq $((C0 + 1)) ] && NS=\${PS##*.} && grep -A1 -x -- --model \"$FAKE/argv.\$NS\" | grep -qx sonnet && grep -qx 'KITSUNE_INNER=1' \"$FAKE/env.\$NS\""
ok "R28 shipped: the model gets spec, plan and rulings, not the intent or the evidence" "grep -q SPECMARK '$PS' && grep -q PLANMARK '$PS' && grep -q RULINGMARK '$PS' && ! grep -q INTENTMARK '$PS' && ! grep -q EVIDENCEMARK '$PS'"
ok "R28 shipped: the model gets the target note's lines and its categories, not the list of notes" "grep -qx 'Project note: projects/demo-repo.md' '$PS' && grep -qxF -- \"\$HAVE\" '$PS' && grep -qx 'Categories you may use: what convention gotcha command person' '$PS' && ! grep -qx 'me/profile.md: Profile' '$PS'"
ok "R28 shipped: the prompt says what is history" "grep -q '^## What is history' '$PS'"
ok "R28 shipped: the lines land in the project note of the documents' repo, with the source and the date" "[ \$(grep -cxF -- \"\$QUOTED (feat-x, $TODAY)\" '$PN') -eq 1 ] && grep -qxF -- '- [gotcha] A fact with a stray } brace still lands (feat-x, $TODAY)' '$PN'"
ok "R28 shipped: a state line, a category the template does not have and text that is no observation are refused" "! grep -q 'Version two shipped' '$PN' && ! grep -q 'Max decided nothing here' '$PN' && ! grep -q 'other-repo' '$PN'"
ok "R28 shipped: a line with a control character is refused, and printed with the character escaped" "! grep -q 'A bell' '$PN' && printf '%s\n' \"\$IOUT\" | grep -qxF '  refused, holds a control character: - [gotcha] A bell \\x{7} in a fact' && ! printf '%s' \"\$IOUT\" | grep -q \$'\\a'"
ok "R28 shipped: a run that writes prints the lines it added" "printf '%s\n' \"\$IOUT\" | grep -qxF '  added to projects/demo-repo.md:' && printf '%s\n' \"\$IOUT\" | grep -qxF -- \"    \$QUOTED (feat-x, $TODAY)\""
ok "R28 shipped: a line the note already holds is not added again" "[ \$(grep -cxF -- \"\$HAVE\" '$PN') -eq 1 ] && [ \$(grep -c 'The export keeps the header row' '$PN') -eq 1 ]"
ok "R28 shipped: no other note is written, and decisions/ stays as it was" "[ \$(find '$B' -name '*.md' -not -path '*/.kitsune/*' | wc -l) -eq $NOTES_N ] && diff -r '$T/decisions-before' '$B/decisions' >/dev/null"
ok "R28 shipped: one summary line with the counts, on the screen and in the log" "printf '%s\n' \"\$IOUT\" | grep -qxF '$SRC_FX: 2 lines added to projects/demo-repo.md, 4 refused, 2 already in the note' && grep -q 'import $SRC_FX: 2 lines added to projects/demo-repo.md' '$B/.kitsune/brain.log'"
ok "R28 shipped: a refused line is printed with its reason" "printf '%s\n' \"\$IOUT\" | grep -qxF '  refused, has the category state, which this import does not write: - [state] Version two shipped'"
printf -- '- [convention] A fact from an answer that was cut\n- [gotcha] Half a li' > "$FAKE/import-shipped.txt"
imp "$FX" --shipped
ok "R28 shipped: an answer without its END line writes nothing and fails" "[ $IRC -eq 1 ] && ! grep -q 'an answer that was cut' '$PN' && printf '%s' \"\$IOUT\" | grep -q 'nothing written, the answer does not end with the line END'"
echo '{"notes":[{"path":"decisions/feat-x-ruling.md","title":"Ruling","body":"# Ruling\n\n## Observations\n\n- [decision] An agent ruled this (rulings, 2026-11-02)"}]}' > "$FAKE/import-shipped.txt"
imp "$FX" --shipped
ok "R28 shipped: an answer in the old JSON shape that names decisions/ writes nothing" "[ $IRC -eq 1 ] && [ ! -e '$B/decisions/feat-x-ruling.md' ] && diff -r '$T/decisions-before' '$B/decisions' >/dev/null"
printf -- '- [command] RULINGS-ONLY npm run export writes the CSV file\nEND\n' > "$FAKE/import-shipped.txt"
imp "$FX/rulings.md" --shipped
PS=$(grep -l '^# Import a shipped feature' "$FAKE"/prompt.* | xargs ls -t | head -1)
ok "R28 shipped: one document works, and its lines name it as their source" "[ $IRC -eq 0 ] && grep -q RULINGMARK '$PS' && ! grep -q SPECMARK '$PS' && grep -qxF -- '- [command] RULINGS-ONLY npm run export writes the CSV file (feat-x rulings, $TODAY)' '$PN'"
# A plan: the dry run saves its lines, a person cuts them, and --apply writes what is left.
printf -- '- [convention] Plan line one stays\n- [gotcha] Plan line two is cut by hand\nEND\n' > "$FAKE/import-shipped.txt"
rm -rf "$T/brain-before-plan"; cp -R "$B" "$T/brain-before-plan"
imp "$FX" --shipped --plan "$T/plan.lines"
ok "R28 shipped: a plan run writes nothing to the brain and prints its lines" "[ $IRC -eq 0 ] && diff -r -x .kitsune '$T/brain-before-plan' '$B' >/dev/null && printf '%s\n' \"\$IOUT\" | grep -qxF -- '    - [convention] Plan line one stays (feat-x, $TODAY)' && printf '%s\n' \"\$IOUT\" | grep -qxF '$SRC_FX: dry run, 2 lines for projects/demo-repo.md'"
ok "R28 shipped: the plan file holds the printed lines and nothing else" "[ \"\$(cat '$T/plan.lines')\" = \"\$(printf -- '- [convention] Plan line one stays (feat-x, %s)\n- [gotcha] Plan line two is cut by hand (feat-x, %s)' $TODAY $TODAY)\" ]"
imp "$FX" --shipped --dry-run
ok "R28 shipped: a dry run without a plan file writes nothing either" "[ $IRC -eq 0 ] && diff -r -x .kitsune '$T/brain-before-plan' '$B' >/dev/null && printf '%s\n' \"\$IOUT\" | grep -qxF '  would add to projects/demo-repo.md:'"
printf -- '- [convention] A second answer the apply never sees\nEND\n' > "$FAKE/import-shipped.txt"
grep -v 'cut by hand' "$T/plan.lines" > "$T/plan.cut"
printf -- '- [state] Sneaked into the plan (feat-x, 2026-11-02)\n- [decision] Also sneaked\n' >> "$T/plan.cut"
C0=$(calls); imp "$FX" --shipped --apply "$T/plan.cut"
ok "R28 shipped: --apply writes the plan's lines without a model call" "[ $IRC -eq 0 ] && [ \$(calls) -eq $C0 ] && grep -qxF -- '- [convention] Plan line one stays (feat-x, $TODAY)' '$PN' && ! grep -q 'cut by hand' '$PN' && ! grep -q 'never sees' '$PN'"
ok "R28 shipped: a line added to the plan by hand passes the same checks" "! grep -q 'Sneaked' '$PN' && ! grep -q 'Also sneaked' '$PN' && printf '%s\n' \"\$IOUT\" | grep -qxF '$SRC_FX: 1 lines added to projects/demo-repo.md, 2 refused'"
imp "$FX" --shipped --apply "$T/plan.cut"
ok "R28 shipped: a plan applied twice adds nothing the second time" "[ $IRC -eq 0 ] && [ \$(grep -c 'Plan line one stays' '$PN') -eq 1 ] && printf '%s\n' \"\$IOUT\" | grep -qxF '$SRC_FX: 0 lines added to projects/demo-repo.md, 2 refused, 1 already in the note'"
# 60000 and 40001 characters: together one over the limit.
mkdir -p "$DEMO/docs/specs/feat-big"
{ head -c 59999 /dev/zero | tr '\0' 'a'; echo; } > "$DEMO/docs/specs/feat-big/spec.md"
{ head -c 40000 /dev/zero | tr '\0' 'a'; echo; } > "$DEMO/docs/specs/feat-big/plan.md"
C0=$(calls); imp "$DEMO/docs/specs/feat-big" --shipped
ok "R28 shipped: documents that are together over the limit are refused, and no model is asked" "[ $IRC -eq 1 ] && [ \$(calls) -eq $C0 ] && printf '%s' \"\$IOUT\" | grep -q 'feat-big: nothing written, its 100001 characters are over the 100000 that one call reads whole'"
mkdir -p "$OTHER/docs/specs/feat-y"; echo '# Spec' > "$OTHER/docs/specs/feat-y/spec.md"
C0=$(calls); imp "$OTHER/docs/specs/feat-y" --shipped
ok "R28 shipped: a repo without a project note is refused, and no model is asked" "[ $IRC -eq 1 ] && [ \$(calls) -eq $C0 ] && printf '%s' \"\$IOUT\" | grep -q 'feat-y: nothing written, the brain has no project note for the repo other-repo'"
mkdir -p "$DEMO/docs/specs/feat-empty"; echo '# Intent' > "$DEMO/docs/specs/feat-empty/intent.md"
C0=$(calls); imp "$DEMO/docs/specs/feat-empty" --shipped
ok "R28 shipped: a folder without spec, plan or rulings is refused" "[ $IRC -eq 1 ] && [ \$(calls) -eq $C0 ] && printf '%s' \"\$IOUT\" | grep -q 'feat-empty: nothing written, the folder holds no spec.md, plan.md or rulings.md'"
# A folder named like a repo that has a project note, in no git repo: the name alone gives no target.
mkdir -p "$T/loose/demo-repo"; echo '# Spec' > "$T/loose/demo-repo/spec.md"
printf -- '- [convention] A line from a folder outside git\nEND\n' > "$FAKE/import-shipped.txt"
C0=$(calls); imp "$T/loose/demo-repo" --shipped
ok "R28 shipped: a folder in no git repo is refused, also when a note has its name" "[ $IRC -eq 1 ] && [ \$(calls) -eq $C0 ] && ! grep -q 'outside git' '$PN' && printf '%s' \"\$IOUT\" | grep -q 'demo-repo: nothing written, it is in no git repo'"
cp "$PN" "$T/demo-note.keep"
C0=$(calls); imp "$FX" --shipped --plan "$PN"
ok "R28 shipped: a plan file in the brain folder is refused, and the note it names stays as it was" "[ $IRC -eq 1 ] && [ \$(calls) -eq $C0 ] && cmp -s '$T/demo-note.keep' '$PN' && printf '%s' \"\$IOUT\" | grep -q 'would lie in the brain folder'"
C0=$(calls); imp "$FX" --shipped --plan "$T/no-such-folder/plan.lines"
ok "R28 shipped: a plan file that cannot be written is refused before the model is asked" "[ $IRC -eq 1 ] && [ \$(calls) -eq $C0 ] && printf '%s' \"\$IOUT\" | grep -q 'plan.lines cannot be written'"
# The shell and cp name a path in their own error text, unescaped: none of it reaches the person.
skip_win "R28 shipped: a plan file that cannot be read" "chmod does not take the read right away" || {
  cp "$T/plan.cut" "$T/plan.locked"; chmod 000 "$T/plan.locked"
  imp "$FX" --shipped --apply "$T/plan.locked"; chmod 600 "$T/plan.locked"
  ok "R28 shipped: a plan file that cannot be read fails with the script's own line and no tool's error" "[ $IRC -eq 1 ] && printf '%s' \"\$IOUT\" | grep -q 'feat-x: nothing written, the plan file could not be read' && [ ! -s '$T/import.err' ]"
  chmod 000 "$FX/rulings.md"; C0=$(calls)
  imp "$FX" --shipped --dry-run; chmod 644 "$FX/rulings.md"
  ok "R28 shipped: a document that cannot be read is named, and no model is asked" "[ $IRC -eq 1 ] && [ \$(calls) -eq $C0 ] && printf '%s' \"\$IOUT\" | grep -q 'feat-x: nothing written, rulings.md cannot be read' && [ ! -s '$T/import.err' ]"
}
C0=$(calls); RCS=""
imp "$FX" --shipped --decisions; RCS+="$IRC "
imp "$FX" --shipped --apply "$T/no-such-plan"; RCS+="$IRC "
imp "$FX" --shipped --apply "$T/plan.cut" --dry-run; RCS+="$IRC "
imp "$T/big.md" --plan "$T/plan.x"; RCS+="$IRC "
imp "$T/big.md" --apply "$T/plan.cut"; RCS+="$IRC "
imp "$T/big.md" --no-such-option; RCS+="$IRC"
ok "R28 options that do not go together are a usage error, and no model is asked" "[ \"\$RCS\" = '2 2 2 2 2 2' ] && [ \$(calls) -eq $C0 ] && grep -q '^usage: ' '$T/import.err'"
C0=$(calls); BASIC_MEMORY_CONFIG_DIR="$T/empty" imp "$IMP"
ok "R12 R28 the import refuses an unregistered brain and says so" "[ $IRC -eq 1 ] && [ \$(calls) -eq $C0 ] && grep -q 'not registered' '$T/import.err'"

# ── R25: the bootstrap's dry run changes nothing ──
mkdir -p "$T/bshome"
GS0=$(git -C "$ROOT" status --porcelain)
BS=$(HOME="$T/bshome" BASIC_MEMORY_CONFIG_DIR="$T/bshome/.basic-memory" bash "$ROOT/bootstrap/install.sh" --dry-run 2>&1); BRC=$?
ok "R25 the dry run exits 0" "[ $BRC -eq 0 ]"
for s in brew uv bm marketplace claude-config settings git brain; do
  ok "R25 the dry run prints the $s step" "printf '%s\n' \"\$BS\" | grep -q '^== $s: '"
done
ok "R25 the dry run would register the brain" "printf '%s' \"\$BS\" | grep -q 'would register $ROOT/brain as the brain project'"
# brew, code and claude keep their own caches under HOME even for a read, so the check is on what the steps write.
ok "R25 the dry run writes none of its targets, nor the repo" "[ ! -e '$T/bshome/.claude/settings.json' ] && [ ! -e '$T/bshome/.claude/CLAUDE.md' ] && [ ! -e '$T/bshome/.claude/rules' ] && [ ! -e '$T/bshome/.basic-memory' ] && [ ! -e '$T/bshome/basic-memory' ] && [ \"\$(git -C '$ROOT' status --porcelain)\" = \"\$GS0\" ]"
ok "R25 --only runs one step" "[ \"\$(HOME='$T/bshome' bash '$ROOT/bootstrap/install.sh' --dry-run --only git | grep -c '^== ')\" -ge 1 ] && ! HOME='$T/bshome' bash '$ROOT/bootstrap/install.sh' --dry-run --only git | grep -q '^== brain'"

# ── F9 to F11: the other callers of the index have no floor ──
# A learning that holds zorvex, one of five notes that do. With three words no note holds the
# floor would drop it: zorvex weighs ln((N + 1) / 6), each other word ln(N + 1). At N = 10 that is
# 0.606 of 3 x 2.398 + 0.606, a share of 0.078, at N = 60 2.319 of 3 x 4.111 + 2.319, 0.158.
printf '# Gotcha note\n\nZorvex shows up in this gotcha.\n' | bm tool write --identifier learnings/floor-gotcha.md --title "Gotcha note" --note-type learning --project brain >/dev/null 2>&1
FLOOR_E='kraddle wumpet frobian zorvex'
hook brain-prompt.sh "$(prompt_in fl9 "$FLOOR_E glorpish")"; FL_PROMPT=$OUT
hook brain-failure.sh "$(jq -nc --arg d "$DEMO" --arg e "$FLOOR_E" '{session_id:"fl9",cwd:$d,hook_event_name:"PostToolUseFailure",tool_name:"Bash",error:$e}')"
ok "F9 the recall on a failed command brings a note the prompt's floor drops" "[ -z \"\$FL_PROMPT\" ] && printf '%s' \"\$CTX\" | grep -qF '(learnings/floor-gotcha.md)'"
hook brain-subagent.sh "$(jq -nc --arg d "$DEMO" --arg p "$FLOOR_E" '{session_id:"fl10",cwd:$d,hook_event_name:"SubagentStart",agent_id:"x1",agent_type:"kitsune:builder",prompt:$p}')"
ok "F10 the subagent's brief brings a note the prompt's floor drops" "printf '%s' \"\$CTX\" | grep -qF '(learnings/floor-gotcha.md)'"
ext "$(jq -nc --arg q "$FLOOR_E" '{facts:[{what:"A fact about kraddle",space:"learnings",category:"gotcha",search:$q,kind:"state",basis:"max"}],session:{}}')"
tri '[]'
rtn fl11
ok "F11 the retain's search for matching notes has no floor" "grep -qE '\"path\": \"(people/(floor-|zorvex)|learnings/floor-gotcha)' '$FAKE/prompt.$N2'"

# ── R5: no brain script writes a note file by hand ──
ok "R5 no redirect into the brain folder in the brain scripts" "! grep -nE '>>?[[:space:]]*\"?\\\$\\{?BRAIN_DIR' '$SCRIPTS'/brain-*.sh '$SCRIPTS/_brain.sh'"
ok "R5 no ignore file inside the brain (Basic Memory would index nothing)" "[ ! -e '$ROOT/brain/.gitignore' ]"

# ── R12: with the marker set, or without bm, every hook exits 0 and prints nothing ──
C0=$(calls)
for h in $HOOKS; do
  KITSUNE_INNER=1 hook "$h" "$(all_in)" --force
  ok "R12 KITSUNE_INNER: $h exits 0 and prints nothing" "[ $RC -eq 0 ] && [ -z \"\$OUT\" ]"
done
ok "R12 KITSUNE_INNER: no model call" "[ \$(calls) -eq $C0 ]"
NOBM_PATH=$(printf '%s' "$PATH" | tr ':' '\n' | while IFS= read -r d; do [ -x "$d/bm" ] || printf '%s:' "$d"; done)
: > "$B/.kitsune/brain.log"
for h in $HOOKS; do
  HOME="$T/home" PATH="$NOBM_PATH" hook "$h" "$(all_in)" --force
  ok "R12 no bm: $h exits 0 and prints nothing" "[ $RC -eq 0 ] && [ -z \"\$OUT\" ]"
done
ok "R12 no bm: the log names the reason" "[ \$(grep -c 'bm not found' '$B/.kitsune/brain.log') -eq 5 ]"

# ── The wiring ──
HJ="$HERE/../hooks/hooks.json"
wired() { jq -e --arg e "$1" --arg m "$2" --arg s "$3" '.hooks[$e][] | select((.matcher // "") == $m) | .hooks[] | select(.command | endswith("/scripts/" + $s))' "$HJ" >/dev/null; }
ok "R7 brief wired on every session start"          "wired SessionStart 'startup|resume|clear|compact|fork' brain-brief.sh"
ok "R8 recall wired on every prompt"                "wired UserPromptSubmit '' brain-prompt.sh"
ok "R9 failure recall wired for Bash, Edit, Write"  "wired PostToolUseFailure 'Bash|Edit|Write|MultiEdit' brain-failure.sh"
ok "R10 subagent brief wired for kitsune: agents only" "wired SubagentStart '^kitsune:' brain-subagent.sh && [ \$(jq '.hooks.SubagentStart | length' '$HJ') -eq 1 ]"
ok "R13 retain wired async on Stop"                 "jq -e '.hooks.Stop[].hooks[] | select(.command | endswith(\"brain-retain.sh\")) | .async == true and .timeout == 900' '$HJ' >/dev/null"
ok "R13 retain wired in the foreground on PreCompact" "jq -e '.hooks.PreCompact[].hooks[] | select(.command | endswith(\"brain-retain.sh\")) | (.async | not) and .timeout == 70' '$HJ' >/dev/null"
for m in Bash 'Write|Edit|MultiEdit' 'mcp__plugin_kitsune_brain__.*'; do
  ok "R6 guard wired for $m" "wired PreToolUse '$m' brain-guard.sh"
done
ok "R24 the plugin ships the brain MCP server through the shim" "jq -e '.mcpServers.brain.args == [\"\${CLAUDE_PLUGIN_ROOT}/scripts/bm.sh\", \"mcp\", \"--project\", \"brain\"]' '$HERE/../.mcp.json' >/dev/null"
ok "R24 the shim refuses the MCP server before the brain is registered" "! BASIC_MEMORY_CONFIG_DIR='$T/empty' bash '$SCRIPTS/bm.sh' mcp --project brain 2>/dev/null"

# ── R12, R13: every hook ends under its hooks.json timeout when bm hangs ──
cat > "$T/slowbm" <<'EOF'
#!/bin/bash
sleep 30
EOF
chmod +x "$T/slowbm"
export KITSUNE_BRAIN_DB="$T/no-such.db"   # no fast index, so every search takes the bm fallback
tmo() { jq -r --arg e "$1" --arg s "$2" '[.hooks[$e][].hooks[] | select(.command | endswith("/scripts/" + $s)) | .timeout][0]' "$HJ"; }
timed() { # timed <label> <event> <script> <json> [args]: exits 0 in less than the hook's timeout
  local t0 t1 lim; lim=$(tmo "$2" "$3")
  t0=$(now_ms); KITSUNE_BM="$T/slowbm" hook "$3" "$4" "${@:5}"; t1=$(now_ms)
  ok "$1 exits 0 in $(( (t1 - t0) / 1000 )) s, under its ${lim} s timeout" "[ $RC -eq 0 ] && [ $(( t1 - t0 )) -lt $(( lim * 1000 )) ]"
}
timed "R12 prompt hook with a hanging bm" UserPromptSubmit brain-prompt.sh "$(prompt_in tm1 'why does the unknowable zebra quokka pipeline stall again')"
timed "R12 failure hook with a hanging bm" PostToolUseFailure brain-failure.sh "$(jq -nc --arg d "$DEMO" '{session_id:"tm2",cwd:$d,hook_event_name:"PostToolUseFailure",tool_name:"Bash",error:"zebra quokka pipeline stalled"}')"
timed "R12 subagent hook with a hanging bm" SubagentStart brain-subagent.sh "$(jq -nc --arg d "$DEMO" --arg t "$HERE/fixtures/transcript.jsonl" '{session_id:"tm3",cwd:$d,hook_event_name:"SubagentStart",agent_id:"x1",agent_type:"kitsune:builder",transcript_path:$t}')"
jq -nc '{facts:[],session:{worked_on:["Timing case"],decided:[],open:[]}}' > "$FAKE/extract.json"
timed "R13 PreCompact retain with a hanging bm" PreCompact brain-retain.sh "$(retain_in tm4 PreCompact)"
t0=$(now_ms); KITSUNE_BM="$T/slowbm" hook brain-prompt.sh "$(prompt_in tm5 'why does the unknowable zebra quokka pipeline stall again')"; t1=$(now_ms)
ok "R8 the recall with a hanging bm fallback exits 0 in $(( (t1 - t0) / 1000 )) s, under five" "[ $RC -eq 0 ] && [ $(( t1 - t0 )) -lt $(lim 5000 9000) ]"
unset KITSUNE_BRAIN_DB

echo "brain tests: $PASS passed, $FAIL failed${SKIPPED:+, $SKIPPED skipped}"
[ "$FAIL" -eq 0 ]
