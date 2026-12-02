#!/bin/bash
# Loop guard: tool calls as Claude Code reports them to the hooks (PreToolUse runs
# `check`, PostToolUse and PostToolUseFailure run `record`), in a throwaway repo.
# Each line names the requirement it proves, by the number it had in the feature's spec.
# Needs bash + jq + git.
#   bash claude/plugins/kitsune/tests/loop-guard.test.sh
SCRIPTS="$(cd "$(dirname "$0")/../scripts" && pwd)"
HOOKS="$(cd "$(dirname "$0")/../hooks" && pwd)/hooks.json"
T=$(mktemp -d "${TMPDIR:-/tmp}/ranger-loop.XXXXXX")
export KITSUNE_STATE="$T/state"
trap 'rm -rf "$T"' EXIT
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
PASS=0; FAIL=0

R="$T/a repo"
git init -q -b main "$R"
M="$R/.git/ranger"
DIR=$R # the cwd the hook input reports

# guard <mode>: runs the script on stdin in $GCWD (default $T); a non-zero exit is
# noted in $T/bad-exit
guard() {
  local out rc
  out=$(cd "${GCWD:-$T}" && bash "$SCRIPTS/loop-guard.sh" "$1" 2>/dev/null); rc=$?
  [ "$rc" -eq 0 ] || echo "$1 exited $rc" >> "$T/bad-exit"
  printf '%s' "$out"
}
N=0
newid() { N=$((N + 1)); ID="toolu_$N"; }
# input <agent> <event> <tool> <input json>; an empty agent is a main session
input() {
  jq -nc --arg d "$DIR" --arg a "$1" --arg e "$2" --arg t "$3" --argjson i "$4" --arg id "$ID" \
    '{session_id:"test",transcript_path:"/x",cwd:$d,hook_event_name:$e,tool_name:$t,tool_input:$i,tool_use_id:$id}
     + (if $a == "" then {} else {agent_id:$a,agent_type:"kitsune:builder"} end)'
}
verdict() {
  [ -z "$1" ] && { echo allow; return; }
  printf '%s' "$1" | jq -e '.hookSpecificOutput.permissionDecision == "deny"' >/dev/null 2>&1 && echo deny || echo badjson
}
# the check of a new call: allow or deny; the full output is kept in $OUT
check() { newid; OUT=$(input "$1" PreToolUse "$2" "$3" | guard check); verdict "$OUT"; }
# the result of the call with the current id
post() { input "$1" PostToolUse "$2" "$3" | jq -c --argjson r "$4" '. + {tool_response:$r}' | guard record >/dev/null; }
postfail() { input "$1" PostToolUseFailure "$2" "$3" | jq -c --arg e "$4" '. + {error:$e,is_interrupt:false}' | guard record >/dev/null; }
# a result no check saw
record() { newid; post "$@"; }
fail() { newid; postfail "$@"; }
# a check, then the result of the same call
ran() { check "$1" "$2" "$3" >/dev/null; post "$@"; }
reset() { rm -rf "$M"; }

ok() { # ok <label> <want> <got>
  if [ "$2" = "$3" ]; then PASS=$((PASS + 1))
  else FAIL=$((FAIL + 1)); printf 'FAIL  %-60s want %-6s got %s\n' "$1" "$2" "$3"; fi
}

A='{"command":"npm test"}'
B='{"command":"git status"}'
C='{"file_path":"/x/spec.md"}'
RES='{"stdout":"1 failed","stderr":"","interrupted":false}'
OKR='{"stdout":"ok"}'

# ── R1, R4: a cycle of one ──
reset; for _ in 1 2 3; do ran a1 Bash "$A" "$RES"; done
ok "R1 the fourth same call is denied" deny "$(check a1 Bash "$A")"
ok "R4 another call is allowed while the history ends in a cycle" allow "$(check a1 Bash "$B")"
# the third same call: one other call first, so the history is long enough to compare
# three blocks and the first of them differs
reset; ran a1 Bash "$B" "$OKR"; for _ in 1 2; do ran a1 Bash "$A" "$RES"; done
ok "R1 the third same call is allowed" allow "$(check a1 Bash "$A")"

# ── R5, R6: a main session ──
reset; for _ in 1 2 3 4 5; do ran "" Bash "$A" "$RES"; done
ok "R5 a call with no agent id is allowed however often" allow "$(check "" Bash "$A")"
ok "R6 a call with no agent id leaves no state" 0 "$(find "$M" -type f 2>/dev/null | wc -l | tr -d ' ')"
reset; newid
got=$(input "" PreToolUse Bash "$A" | jq -c '. + {agent_id:""}' | guard check)
ok "R5 an empty agent id counts as none" "allow 0" "$(verdict "$got") $(find "$M" -type f 2>/dev/null | wc -l | tr -d ' ')"

# ── R7: same calls, different results ──
reset; for n in 1 2 3; do ran a1 Bash "$A" "{\"stdout\":\"$n failed\"}"; done
ok "R7 three same calls with different results, the fourth is allowed" allow "$(check a1 Bash "$A")"

# ── R11: a failed call enters the history with its error text ──
reset; for _ in 1 2 3; do check a1 Bash "$A" >/dev/null; postfail a1 Bash "$A" "Exit code 1
1 failed"; done
ok "R11 three same failures, the fourth is denied" deny "$(check a1 Bash "$A")"
reset; for n in 1 2 3; do check a1 Bash "$A" >/dev/null; postfail a1 Bash "$A" "Exit code $n"; done
ok "R11 three failures with different errors, the fourth is allowed" allow "$(check a1 Bash "$A")"

# ── R13: a denied call does not enter the history ──
reset; for _ in 1 2 3; do ran a1 Bash "$A" "$RES"; done
before=$(cat "$M/loop-a1.hist")
first=$(check a1 Bash "$A"); second=$(check a1 Bash "$A")
ok "R13 the same call stays denied" "deny deny" "$first $second"
ok "R13 the history is unchanged by a deny" "$before" "$(cat "$M/loop-a1.hist")"

# ── R30: the record finds its call by the tool call's id ──
reset; for _ in 1 2 3; do
  check a1 Bash "$A" >/dev/null; post a1 Bash '{"command":"npm test","description":"run"}' "$RES"
done
ok "R30 a call reported with another input after it ran is still one call" deny "$(check a1 Bash "$A")"
ok "R30 the record removes the check's note" 0 "$(find "$M" -name 'loop-call-*' | wc -l | tr -d ' ')"

# ── R31: a record with no check before it ──
reset; for _ in 1 2 3; do record a1 Bash "$A" "$RES"; done
ok "R31 records no check saw still count" deny "$(check a1 Bash "$A")"

# ── R24: the deny's shape ──
reset; for _ in 1 2 3; do ran a1 Bash "$A" "$RES"; done; check a1 Bash "$A" >/dev/null
ok "R24 a deny is one JSON object" 1 "$(printf '%s' "$OUT" | jq -c . | wc -l | tr -d ' ')"

# ── R2, R3: cycles of two and three ──
reset; for _ in 1 2 3; do ran a1 Bash "$A" "$RES"; ran a1 Bash "$B" "$OKR"; done
ok "R2 a pair three times, its first call is denied" deny "$(check a1 Bash "$A")"
ok "R2 a pair three times, its second call is allowed" allow "$(check a1 Bash "$B")"
reset; for n in 1 2 3; do ran a1 Bash "$A" "$RES"; ran a1 Bash "$B" "{\"stdout\":\"ok $n\"}"; done
ok "R2 a pair whose second result changes is no cycle" allow "$(check a1 Bash "$A")"
reset; for _ in 1 2 3; do ran a1 Bash "$A" "$RES"; ran a1 Bash "$B" "$OKR"; ran a1 Read "$C" '{"content":"x"}'; done
ok "R3 a triple three times, its first call is denied" deny "$(check a1 Bash "$A")"
ok "R3 a triple three times, its second call is allowed" allow "$(check a1 Bash "$B")"
reset; for _ in 1 2; do ran a1 Bash "$A" "$RES"; ran a1 Bash "$B" "$OKR"; ran a1 Read "$C" '{"content":"x"}'; done
ok "R3 a triple twice is no cycle" allow "$(check a1 Bash "$A")"
# twice, with enough other calls before to fill the history: the first block differs
reset; for n in p q; do ran a1 Bash "{\"command\":\"echo $n\"}" "$OKR"; done
for _ in 1 2; do ran a1 Bash "$A" "$RES"; ran a1 Bash "$B" "$OKR"; done
ok "R2 a pair twice after other calls is no cycle" allow "$(check a1 Bash "$A")"
reset; for n in p q r; do ran a1 Bash "{\"command\":\"echo $n\"}" "$OKR"; done
for _ in 1 2; do ran a1 Bash "$A" "$RES"; ran a1 Bash "$B" "$OKR"; ran a1 Read "$C" '{"content":"x"}'; done
ok "R3 a triple twice after other calls is no cycle" allow "$(check a1 Bash "$A")"

# ── R12: another completed call ends the cycle ──
reset; for _ in 1 2 3; do ran a1 Bash "$A" "$RES"; done
check a1 Bash "$A" >/dev/null; ran a1 Edit "$C" '{"ok":true}'
ok "R12 after another call, the denied call is allowed again" allow "$(check a1 Bash "$A")"

# ── R29: the guard's own deny reported as a failure ──
reset; for _ in 1 2 3; do ran a1 Bash "$A" "$RES"; done
check a1 Bash "$A" >/dev/null
reason=$(printf '%s' "$OUT" | jq -r '.hookSpecificOutput.permissionDecisionReason')
postfail a1 Bash "$A" "$reason"
ok "R29 a failure that carries the deny does not end the cycle" deny "$(check a1 Bash "$A")"

# ── R14: each agent has its own history ──
reset; ran a1 Bash "$A" "$RES"; ran a1 Bash "$A" "$RES"; ran a2 Bash "$A" "$RES"
ok "R14 two agents never add up, agent one" allow "$(check a1 Bash "$A")"
ok "R14 two agents never add up, agent two" allow "$(check a2 Bash "$A")"

# ── R15: the last nine completed calls, nothing older ──
reset; for n in 1 2 3 4 5 6 7 8 9 10 11 12; do ran a1 Bash "{\"command\":\"echo $n\"}" "$OKR"; done
ok "R15 the file is not cut to nine" 12 "$(wc -l < "$M/loop-a1.hist" | tr -d ' ')"
# window <other calls>: a line of another shape, records of that many other calls and of
# the same call three times (no check between, so nothing reads the file early), then a
# check of the call
window() {
  reset; mkdir -p "$M"; echo garbage > "$M/loop-a1.hist"; local n
  for n in $(seq "$1"); do record a1 Bash "{\"command\":\"echo $n\"}" "$OKR"; done
  for n in 1 2 3; do record a1 Bash "$A" "$RES"; done
  check a1 Bash "$A"
}
ok "R15 a line ten calls back is not read" deny "$(window 6)"
ok "R15 a line nine calls back is read" allow "$(window 5)"

# ── R12, R15: two calls recorded at the same moment ──
# both <input 1> <input 2>: records for agent one of two calls, each with its own id,
# started together in the background
both() {
  newid; local i1=$ID; newid; local i2=$ID
  ( ID=$i1; post a1 Bash "$1" "$RES" ) & ( ID=$i2; post a1 Bash "$2" "$OKR" ) & wait
}
lines() { cat "$M/loop-a1.hist" 2>/dev/null | wc -l | tr -d ' '; }
reset; bad=""
for n in $(seq 20); do
  before=$(lines); both "{\"command\":\"echo a$n\"}" "{\"command\":\"echo b$n\"}"
  [ "$(( $(lines) - ${before:-0} ))" -eq 2 ] || bad="$bad run $n: $before to $(lines);"
done
ok "R15 two records at once both append a line, twenty times" "" "$bad"
# A, A, then A and X recorded at once, then a check of A, ten times. Whichever lands
# last, the file holds four lines and the check allows. X last: A A A X, X ends the
# cycle (R12). A last: A A X A, no cycle. A deny would mean X's line was lost.
X='{"command":"echo x"}'
bad=""
for n in $(seq 10); do
  reset; ran a1 Bash "$A" "$RES"; ran a1 Bash "$A" "$RES"; both "$A" "$X"
  a=$(head -n 1 "$M/loop-a1.hist")
  order=$(awk -v a="$a" '{ printf "%s", ($0 == a ? "A" : "X") }' "$M/loop-a1.hist")
  v=$(check a1 Bash "$A")
  case "$order $v" in "AAAX allow"|"AAXA allow") ;; *) bad="$bad run $n: $order $v;" ;; esac
done
ok "R12 A, A, then A and X at once: four lines, the next A allowed" "" "$bad"

# ── R8, R9, R10, R28: what counts as the same result ──
# same <label> <want> <result 1> <result 2> <result 3>: three runs of one call, the
# results given as stdout text, then a check of the call
same() {
  reset; local r
  for r in "$3" "$4" "$5"; do ran a1 Bash "$A" "$(jq -nc --arg o "$r" '{stdout:$o}')"; done
  ok "$1" "$2" "$(check a1 Bash "$A")"
}
# equal text is a cycle, whatever it holds
same "R8 equal texts with a time, a newline and a colour code" deny \
  $'1 failed in 1.2s at 12:01:07\n\033[31mx\033[0m' $'1 failed in 1.2s at 12:01:07\n\033[31mx\033[0m' $'1 failed in 1.2s at 12:01:07\n\033[31mx\033[0m'
same "R8 a colour code is part of the text" allow $'\033[31mx\033[0m' 'x'          $'\033[31mx\033[0m'
same "R9 a duration"                      allow "1 failed in 1.2s"   "1 failed in 3.4s"   "1 failed in 0.9s"
same "R9 a clock time"                    allow "at 12:01:07 failed" "at 12:03:44 failed" "at 12:05:00 failed"
same "R9 a date"                          allow "2026-11-24 x"       "2026-11-25 x"       "2026-11-26 x"
same "R10 a counter that moves"           allow "3 of 10 done"      "4 of 10 done"       "5 of 10 done"
same "R10 a count of failures"            allow "1 failed"          "2 failed"           "1 failed"
same "R10 a size"                         allow "120M"              "300M"               "120M"
same "R10 a line and column"              allow "a.ts:12:30 error"  "a.ts:14:31 error"   "a.ts:12:30 error"
# the failure path compares the error text the same way
failsame() {
  reset; local r
  for r in "$3" "$4" "$5"; do fail a1 Bash "$A" "$r"; done
  ok "$1" "$2" "$(check a1 Bash "$A")"
}
failsame "R8 failure: equal texts with a time, a newline and a colour code" deny \
  $'x 1.2s\n\033[2m12:01:07\033[0m' $'x 1.2s\n\033[2m12:01:07\033[0m' $'x 1.2s\n\033[2m12:01:07\033[0m'
failsame "R9 failure: a duration"         allow $'x\n1.2s'     $'x\n3.4s'     $'x\n0.9s'
failsame "R9 failure: a clock time"       allow "12:01:07 x"    "12:03:44 x"    "12:05:00 x"
failsame "R9 failure: a date"             allow "2026-11-24 x"  "2026-11-25 x"  "2026-11-26 x"
# an error that differs only in a trailing newline is another error
reset; fail a1 Bash "$A" "x"; fail a1 Bash "$A" $'x\n'; fail a1 Bash "$A" "x"
ok "R8 failure: a trailing newline is part of the text" allow "$(check a1 Bash "$A")"
# a response field named for a duration, at the top and one level down
resp() { reset; local r; for r in "$3" "$4" "$5"; do ran a1 WebFetch "$C" "$r"; done; ok "$1" "$2" "$(check a1 WebFetch "$C")"; }
resp "R28 a duration field"               deny '{"durationMs":12,"result":"x"}' '{"durationMs":40,"result":"x"}' '{"durationMs":7,"result":"x"}'
resp "R28 a duration field one level down" deny '{"r":{"totalDurationMs":12},"result":"x"}' '{"r":{"totalDurationMs":40},"result":"x"}' '{"r":{"totalDurationMs":7},"result":"x"}'
resp "R28 a duration field in a list of objects" deny '{"items":[{"durationMs":12,"v":1},{"totalDurationMs":3}],"result":"x"}' '{"items":[{"durationMs":40,"v":1},{"totalDurationMs":9}],"result":"x"}' '{"items":[{"durationMs":7,"v":1},{"totalDurationMs":1}],"result":"x"}'
resp "R28 a changed result beside it"     allow '{"durationMs":12,"result":"x"}' '{"durationMs":12,"result":"y"}' '{"durationMs":12,"result":"x"}'
resp "R38 a content field named duration counts" allow '{"duration":12,"result":"x"}' '{"duration":40,"result":"x"}' '{"duration":7,"result":"x"}'
resp "R38 a field whose name only contains the word counts" allow '{"job":{"durationSeconds":12},"result":"x"}' '{"job":{"durationSeconds":40},"result":"x"}' '{"job":{"durationSeconds":7},"result":"x"}'
resp "R38 the same field in another case counts" allow '{"DurationMs":12,"result":"x"}' '{"DurationMs":40,"result":"x"}' '{"DurationMs":7,"result":"x"}'

# ── R16, R17, R18: the deny reason ──
reset; for _ in 1 2 3; do ran a1 Bash "$A" "$RES"; done; check a1 Bash "$A" >/dev/null
reason=$(printf '%s' "$OUT" | jq -r '.hookSpecificOutput.permissionDecisionReason')
has() { case $reason in *"$2"*) ok "$1" yes yes ;; *) ok "$1" yes "no: $reason" ;; esac; }
has "R16 the reason names the loop guard"            "Loop guard"
has "R16 the reason names the tool"                  "Bash"
has "R16 the reason says three times in a row"       "three times in a row"
has "R16 the reason says the same call or round"     "The same call, or the same round of calls,"
has "R17 the reason says to change the call"         "Change the call"
has "R17 the reason says to change something first"  "change something first"
has "R17 the reason says to record a blocker"        "record a blocker"
has "R18 the reason says to wait inside one command" "wait inside one command with a bound"

# ── R19: hashes only ──
reset; for _ in 1 2 3; do
  check a1 Bash '{"command":"login hunter2"}' >/dev/null
  post a1 Bash '{"command":"login hunter2"}' '{"stdout":"s3cret-out"}'
  check a1 Bash '{"command":"login hunter2 again"}' >/dev/null # a note left open
done
fail a1 Bash '{"command":"hunter2"}' "s3cret-out"
ok "R19 no input or result text in the state" "" "$(grep -rlE 'hunter2|s3cret-out' "$M" 2>/dev/null)"

# ── R32, R20: state older than a day goes, state younger than a day stays ──
# 25 hours is gone and 23 hours stays: neither an hour nor two days is the limit
ago() { date -v-"$1"H +%Y%m%d%H%M 2>/dev/null || date -d "$1 hours ago" +%Y%m%d%H%M; }
exists() { [ -e "$1" ] && echo yes || echo no; }
reset; ran a1 Bash "$A" "$RES"; ran a2 Bash "$A" "$RES"
check a1 Bash "$B" >/dev/null; n1=$ID; check a2 Bash "$B" >/dev/null; n2=$ID
touch -t "$(ago 25)" "$M/loop-call-$n1"; touch -t "$(ago 23)" "$M/loop-call-$n2"
check a3 Bash "$A" >/dev/null
ok "R32 a check's note 25 hours old is gone after the next check" no "$(exists "$M/loop-call-$n1")"
ok "R32 a check's note 23 hours old stays" yes "$(exists "$M/loop-call-$n2")"
touch -t "$(ago 25)" "$M/loop-a1.hist"; touch -t "$(ago 23)" "$M/loop-a2.hist"
record a3 Bash "$A" "$RES"
ok "R20 an agent idle for 25 hours loses its history at the next record" no "$(exists "$M/loop-a1.hist")"
ok "R20 an agent idle for 23 hours keeps its history" yes "$(exists "$M/loop-a2.hist")"
ok "R20 the recording agent keeps its history" yes "$(exists "$M/loop-a3.hist")"

# ── R21: a folder outside any repo ──
mkdir -p "$T/plain"; DIR="$T/plain"
for _ in 1 2 3; do ran a1 Bash "$A" "$RES"; done
got=$(check a1 Bash "$A")
ok "R21 outside a repo the guard allows" allow "$got"
ok "R21 outside a repo the guard prints nothing" "" "$OUT"
DIR=$R

# ── R22: input that is not JSON ──
for mode in check record; do
  for text in 'not json' '{"agent_id":"a1", broken'; do
    got=$(printf '%s' "$text" | guard "$mode")
    ok "R22 $mode on '$text' prints nothing" "" "$got"
  done
done

# ── R23: a state file of another shape ──
reset; mkdir -p "$M"; echo '{}' > "$M/loop-a1.hist"
ok "R23 a history of {} is allowed" allow "$(check a1 Bash "$A")"
echo 'garbage' > "$M/loop-a1.hist"
ok "R23 a history of garbage is allowed" allow "$(check a1 Bash "$A")"
for _ in 1 2 3; do ran a1 Bash "$A" "$RES"; done
ok "R23 the history started again" deny "$(check a1 Bash "$A")"
# a repo with SHA-256 object ids: git prints hashes of 64 digits
S="$T/sha256 repo"; git init -q -b main --object-format=sha256 "$S"
DIR=$S GCWD=$S M="$S/.git/ranger"
reset; for _ in 1 2 3; do ran a1 Bash "$A" "$RES"; done
ok "R23 a history of 64-digit hashes holds 64-digit lines" 129 "$(head -n 1 "$M/loop-a1.hist" | tr -d '\n' | wc -c | tr -d ' ')"
ok "R23 a history of 64-digit hashes that ends in a cycle is denied" deny "$(check a1 Bash "$A")"
DIR=$R GCWD="" M="$R/.git/ranger"
# badline <line>: three same calls, then <line> written before them; the check
# allows and the file is emptied
h40=$(printf '%040d' 0); h41=$(printf '%041d' 0); h64=$(printf '%064d' 0)
badline() {
  reset; for _ in 1 2 3; do ran a1 Bash "$A" "$RES"; done
  { printf '%s\n' "$1"; cat "$M/loop-a1.hist"; } > "$T/hist" && mv "$T/hist" "$M/loop-a1.hist"
  printf '%s %s' "$(check a1 Bash "$A")" "$(wc -c < "$M/loop-a1.hist" | tr -d ' ')"
}
ok "R23 a line of a 40-digit and a 64-digit hash empties the file" "allow 0" "$(badline "$h40 $h64")"
ok "R23 a line with a 41-digit hash empties the file" "allow 0" "$(badline "$h41 $h40")"

# ── R29: the phrase quoted mid-text is an ordinary failure ──
reset; for _ in 1 2 3; do fail a1 Bash "$A" "grep found: Loop guard: in the docs"; done
ok "R29 a quoted phrase mid-text is recorded and denied" deny "$(check a1 Bash "$A")"

# ── R33: the description is not part of the call ──
reset; for d in one two three; do ran a1 Bash "{\"command\":\"npm test\",\"description\":\"$d\"}" "$RES"; done
ok "R33 three descriptions, the fourth call is denied" deny "$(check a1 Bash '{"command":"npm test","description":"four"}')"
ok "R33 another command is not the same call" allow "$(check a1 Bash '{"command":"npm run lint","description":"one"}')"
reset; for d in one two three; do ran a1 mcp__x__post "{\"to\":\"x\",\"description\":\"$d\"}" "$OKR"; done
ok "R33 another tool's description is part of its call" allow "$(check a1 mcp__x__post '{"to":"x","description":"four"}')"

# ── R36, R35: a result that cannot be read, an error with no text ──
# mkjq <pattern>: a jq on PATH that fails when its arguments contain the pattern
mkjq() {
  mkdir -p "$T/stub-jq"
  printf '#!/bin/sh\ncase "$*" in *%s*) exit 1 ;; esac\nexec "%s" "$@"\n' "$1" "$(command -v jq)" > "$T/stub-jq/jq"
  chmod +x "$T/stub-jq/jq"
}
# with_stub <mode>: the script on stdin, the stub first on PATH, a non-zero exit noted
with_stub() { (cd "$T" && PATH="$T/stub-jq:$PATH" bash "$SCRIPTS/loop-guard.sh" "$1" 2>/dev/null) || echo "stub $1 exited $?" >> "$T/bad-exit"; }
# three identical results whose reading step fails each time are never a cycle
unreadable3() { # unreadable3 <label> <pattern> <ok|fail>
  reset; mkjq "$2"; local n
  for n in 1 2 3; do
    newid; input a1 PreToolUse Bash "$A" | with_stub check >/dev/null
    if [ "$3" = fail ]; then
      input a1 PostToolUseFailure Bash "$A" | jq -c '. + {error:"Exit code 1",is_interrupt:false}' | with_stub record >/dev/null
    else
      input a1 PostToolUse Bash "$A" | jq -c --argjson r "$RES" '. + {tool_response:$r}' | with_stub record >/dev/null
    fi
  done
  newid; OUT=$(input a1 PreToolUse Bash "$A" | with_stub check)
  ok "$1" allow "$(verdict "$OUT")"
  ok "$1: the history has the three calls" 3 "$(wc -l < "$M/loop-a1.hist" 2>/dev/null | tr -d ' ')"
}
unreadable3 "R36 the result step fails, three identical results" tool_response ok
unreadable3 "R36 the error step fails, three identical errors" .error fail
# the call cannot be read: each record is a call of its own, nothing is denied
reset; mkjq tool_name
for _ in 1 2 3; do newid; input a1 PostToolUse Bash "$A" | jq -c --argjson r "$RES" '. + {tool_response:$r}' | with_stub record >/dev/null; done
newid; OUT=$(input a1 PreToolUse Bash "$A" | with_stub check)
ok "R24 a check that cannot read its call allows" allow "$(verdict "$OUT")"
ok "R39 the call step fails: the history has the three calls, each its own" "3 3" "$(wc -l < "$M/loop-a1.hist" 2>/dev/null | tr -d ' ') $(cut -d' ' -f1 "$M/loop-a1.hist" 2>/dev/null | sort -u | wc -l | tr -d ' ')"
# a completed call whose call cannot be read still ends the cycle before it
reset; for _ in 1 2 3; do ran a1 Bash "$A" "$RES"; done
mkjq tool_name; newid
input a1 PostToolUse Bash "$B" | jq -c --argjson r "$OKR" '. + {tool_response:$r}' | with_stub record >/dev/null
ok "R39 an unreadable call ends the cycle before it" allow "$(check a1 Bash "$A")"
# a result report with no result field: three of them are never a cycle
reset; for _ in 1 2 3; do check a1 Bash "$A" >/dev/null; input a1 PostToolUse Bash "$A" | guard record >/dev/null; done
ok "R36 three reports without a result field, the check allows" allow "$(check a1 Bash "$A")"
ok "R36 reports without a result field: the history has the three calls" 3 "$(wc -l < "$M/loop-a1.hist" 2>/dev/null | tr -d ' ')"
# a result that is null is a result like any other
reset; for _ in 1 2 3; do ran a1 Bash "$A" null; done
ok "R36 a null result is readable, so three of them make a cycle" deny "$(check a1 Bash "$A")"
# an unreadable result ends a cycle
reset; for _ in 1 2 3; do ran a1 Bash "$A" "$RES"; done
mkjq tool_response; newid
input a1 PostToolUse Bash "$B" | jq -c --argjson r "$OKR" '. + {tool_response:$r}' | with_stub record >/dev/null
ok "R36 an unreadable result ends the cycle before it" allow "$(check a1 Bash "$A")"
# an error with no text
reset; for _ in 1 2 3; do ran a1 Bash "$A" "$RES"; done
fail a1 Bash "$B" ""
ok "R35 a failure with empty error text ends the cycle before it" allow "$(check a1 Bash "$A")"
reset; for _ in 1 2 3; do fail a1 Bash "$A" ""; done
ok "R35 three failures with empty error text are a cycle" deny "$(check a1 Bash "$A")"
reset; for e in " " $'\n' $'\t \n'; do fail a1 Bash "$A" "$e"; done
ok "R35 three failures with whitespace-only error text are a cycle" deny "$(check a1 Bash "$A")"
reset; for _ in 1 2 3; do fail a1 Bash "$A" ""; done; fail a1 Bash "$A" "Exit code 1"
ok "R35 empty error text is not the same as another error" allow "$(check a1 Bash "$A")"

# ── R37: a blocking wait on a background task is never denied ──
TI='{"task_id":"bg1","block":true}'
four() { # four <tool>: the verdicts of four identical calls with one result
  reset; local v="" n
  for n in 1 2 3 4; do v="$v$(check a1 "$1" "$TI") "; post a1 "$1" "$TI" "$RES"; done
  printf '%s' "$v"
}
ok "R37 four identical TaskOutput calls are all allowed" "allow allow allow allow " "$(four TaskOutput)"
ok "R37 the same four calls of another tool deny the fourth" "allow allow allow deny " "$(four WebFetch)"
reset; for _ in 1 2 3; do ran a1 Bash "$A" "$RES"; done
ran a1 TaskOutput "$TI" '{"retrieval_status":"timeout"}'
ok "R37 a TaskOutput call is recorded, so it ends a cycle of other calls" allow "$(check a1 Bash "$A")"

# ── R25, R26, R27: the wiring ──
wired() { jq -r --arg e "$1" --arg c "loop-guard.sh $2" '
  [.hooks[$e][]? | select((.matcher // "") | IN("", "*"))
   | .hooks[] | select(.command | endswith($c)) | .timeout] | first // "none"' "$HOOKS"; }
ok "R25 PreToolUse runs the check for every tool"         5 "$(wired PreToolUse check)"
ok "R26 PostToolUse runs the record for every tool"       5 "$(wired PostToolUse record)"
ok "R27 PostToolUseFailure runs the record for every tool" 5 "$(wired PostToolUseFailure record)"

ok "R24 every run exited 0" "" "$(cat "$T/bad-exit" 2>/dev/null)"
echo "$PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
