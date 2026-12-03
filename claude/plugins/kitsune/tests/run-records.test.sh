#!/bin/bash
# Tests for the run records (_ran.sh, sourced by every wired script) and the warning
# project-context.sh adds at a session start when a hook event looks muted. Every run
# points KITSUNE_STATE at a temp folder, so the real ~/.claude/kitsune is never written.
# Needs bash, jq, perl and git.
#   bash claude/plugins/kitsune/tests/run-records.test.sh
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
SCRIPTS="$(cd "$HERE/../scripts" && pwd)"
HJ="$(cd "$HERE/../hooks" && pwd)/hooks.json"
T=$(mktemp -d "${TMPDIR:-/tmp}/kitsune-ran.XXXXXX")
T=$(cd "$T" && pwd -P)
trap 'chmod -R u+w "$T" 2>/dev/null; rm -rf "$T"' EXIT
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
export KITSUNE_STATE="$T/state"
unset KITSUNE_HOOKS_JSON
PASS=0; FAIL=0
ok() { if eval "$2"; then PASS=$((PASS + 1)); else FAIL=$((FAIL + 1)); echo "FAIL  $1"; fi; }
BASH_BIN=$(command -v bash)
# bounded <secs> <in file> <out file> <command...>: runs the command in its own process group,
# RC is its exit code, 124 when the whole group was killed after <secs>. A hang fails a case
# and never the suite (macOS has no timeout command).
bounded() {
  local s=$1 i=$2 o=$3 pid n=0; shift 3
  perl -e 'setpgrp(0, 0); exec @ARGV' "$@" < "$i" > "$o" 2>/dev/null &
  pid=$!
  while kill -0 "$pid" 2>/dev/null; do
    if [ "$n" -ge $((s * 10)) ]; then kill -9 -- "-$pid" 2>/dev/null; wait "$pid" 2>/dev/null; RC=124; return; fi
    sleep 0.1; n=$((n + 1))
  done
  wait "$pid"; RC=$?
}

# A stub hook script: sources the helper, prints one line and exits 7.
mkdir -p "$T/stub"
STUB="$T/stub/stub-hook.sh"
printf '#!/bin/bash\nsource "%s/_ran.sh" 2>/dev/null\necho out\nexit 7\n' "$SCRIPTS" > "$STUB"

# ── R1, R2: sourcing the helper leaves a record named after the script ──
OUT=$(KITSUNE_STATE="$T/s1" bash "$STUB" 2>&1); RC=$?
ok "R1 the record is ran/<script name> in KITSUNE_STATE" "[ -f '$T/s1/ran/stub-hook.sh' ]"
ok "R1 the script's own output and exit code are kept" "[ '$OUT' = out ] && [ $RC -eq 7 ]"
mkdir -p "$T/h"
(unset KITSUNE_STATE; HOME="$T/h" bash "$STUB" >/dev/null 2>&1)
ok "R2 without KITSUNE_STATE the record goes to ~/.claude/kitsune" "[ -f '$T/h/.claude/kitsune/ran/stub-hook.sh' ]"
touch -t 202001010000 "$T/s1/ran/stub-hook.sh"
KITSUNE_STATE="$T/s1" bash "$STUB" >/dev/null 2>&1
ok "R1 a second run moves the record's time to the start" "[ \$(perl -e 'print +(stat shift)[9]' '$T/s1/ran/stub-hook.sh') -gt \$(( \$(date +%s) - 60 )) ]"

# ── R4: an unwritable state folder changes nothing ──
mkdir -p "$T/ro" "$T/rw/ran"; chmod 500 "$T/ro" "$T/rw/ran"
OUT=$(KITSUNE_STATE="$T/ro/state" bash "$STUB" 2>&1); RC=$?
ok "R4 a state folder that cannot be created: no text, same exit code" "[ '$OUT' = out ] && [ $RC -eq 7 ]"
OUT=$(KITSUNE_STATE="$T/rw" bash "$STUB" 2>&1); RC=$?
ok "R4 a ran/ folder that cannot be written: no text, same exit code" "[ '$OUT' = out ] && [ $RC -eq 7 ] && [ ! -e '$T/rw/ran/stub-hook.sh' ]"

# ── R3: no process starts when the folder exists ──
# PATH holds only stand-ins, each of which leaves a marker when it is started.
mkdir -p "$T/fakebin" "$T/marks"
for c in mkdir touch date basename dirname cat stat; do
  printf '#!%s\n: > "%s/%s"\n' "$BASH_BIN" "$T/marks" "$c" > "$T/fakebin/$c"; chmod +x "$T/fakebin/$c"
done
mkdir -p "$T/s3/ran"
(KITSUNE_STATE="$T/s3" PATH="$T/fakebin" "$BASH_BIN" "$STUB" >/dev/null 2>&1)
ok "R3 with ran/ present no process starts" "[ -z \"\$(ls -A '$T/marks')\" ] && [ -f '$T/s3/ran/stub-hook.sh' ]"
(KITSUNE_STATE="$T/s3b" PATH="$T/fakebin" "$BASH_BIN" "$STUB" >/dev/null 2>&1)
ok "R3 with ran/ missing only mkdir starts" "[ \"\$(ls -A '$T/marks')\" = mkdir ]"

# ── R59: a record path that is not a plain file gets no write ──
mkdir -p "$T/p1/ran" "$T/p2/ran"; mkfifo "$T/p1/ran/stub-hook.sh"
bounded 5 /dev/null "$T/p1.out" env KITSUNE_STATE="$T/p1" bash "$STUB"
ok "R59 a named pipe as the record: the hook returns at once with its output and exit code" "[ $RC -eq 7 ] && [ \"\$(cat '$T/p1.out')\" = out ] && [ -p '$T/p1/ran/stub-hook.sh' ]"
echo keep > "$T/p2.target"; ln -s "$T/p2.target" "$T/p2/ran/stub-hook.sh"
bounded 5 /dev/null "$T/p2.out" env KITSUNE_STATE="$T/p2" bash "$STUB"
ok "R59 a symbolic link as the record: its target is unchanged" "[ $RC -eq 7 ] && [ \"\$(cat '$T/p2.target')\" = keep ] && [ -L '$T/p2/ran/stub-hook.sh' ]"
ln -s "$T/p2.none" "$T/p2/ran/dangling.sh"; cp "$STUB" "$T/stub/dangling.sh"
bounded 5 /dev/null "$T/p3.out" env KITSUNE_STATE="$T/p2" bash "$T/stub/dangling.sh"
ok "R59 a dangling link as the record: nothing is created at its target" "[ $RC -eq 7 ] && [ ! -e '$T/p2.none' ]"

# ── R5, R1: the real wiring names scripts that exist, and each sources the helper ──
WIRED=$(jq -r '.hooks[][].hooks[].command' "$HJ" | sed -nE 's#.*/scripts/([^ "]+\.sh).*#\1#p' | sort -u)
N_CMD=$(jq '[.hooks[][].hooks[]] | length' "$HJ")
N_SH=$(jq -r '.hooks[][].hooks[].command' "$HJ" | grep -cE '/scripts/[^ "]+\.sh')
ok "R5 every hook command names a script under scripts/ ($N_SH of $N_CMD)" "[ '$N_SH' -eq '$N_CMD' ] && [ '$N_CMD' -gt 0 ]"
for s in $WIRED; do
  ok "R5 $s exists" "[ -f '$SCRIPTS/$s' ]"
  ok "R1 $s sources the helper as its first command" "[ \"\$(grep -vE '^[[:space:]]*(#|\$)' '$SCRIPTS/$s' | head -1)\" = 'source \"\${BASH_SOURCE[0]%/*}/_ran.sh\" 2>/dev/null' ]"
done
printf '{"tool_input":{"command":"ls"},"cwd":"%s"}' "$T" | KITSUNE_STATE="$T/s5" bash "$SCRIPTS/security-gate.sh" >/dev/null 2>&1
ok "R1 a gate run with synthetic input leaves its record" "[ -f '$T/s5/ran/security-gate.sh' ]"

# ── R6: every test file that runs a hook script points KITSUNE_STATE at its own folder ──
for f in "$HERE"/*.test.sh; do
  runs=""
  for s in $WIRED; do grep -qF "$s" "$f" && runs=1; done
  grep -qE 'SCRIPTS/\$1|SCRIPTS/\$1\.sh' "$f" && runs=1
  [ -n "$runs" ] || continue
  ok "R6 ${f##*/} sets KITSUNE_STATE to its temp folder" "grep -qE '^export KITSUNE_STATE=\"\\\$T/' '$f'"
done

# ── R7 to R15, R43, R44: the warning at a session start ──
NOW=$(date +%s)
DAY=86400
mkdir -p "$T/norepo" "$T/base"
# The hook without this feature, for "the same message as without it" (R14, R15): the
# script with its run record and its warning block cut out.
cp "$SCRIPTS/_markers.sh" "$T/base/"
grep -v '_ran\.sh' "$SCRIPTS/project-context.sh" | sed '/^# A muted hook event/,/^done <<< "\$MUTED"/d' > "$T/base/project-context.sh"
BASE=$(printf '{"cwd":"%s"}' "$T/norepo" | bash "$T/base/project-context.sh" 2>/dev/null | jq -r '.hookSpecificOutput.additionalContext')
ok "R14 the message without the feature is known" "[ -n \"\$BASE\" ] && ! grep -q 'kitsune has' <<< \"\$BASE\""

stamp() { perl -e '@l = localtime(shift); printf "%04d%02d%02d%02d%02d.%02d", $l[5] + 1900, $l[4] + 1, @l[3, 2, 1, 0]' "$1"; }
day() { perl -e '@l = localtime(shift); printf "%04d-%02d-%02d", $l[5] + 1900, $l[4] + 1, $l[3]' "$1"; }
rec() { mkdir -p "$1/ran"; : > "$1/ran/$2"; touch -t "$(stamp $((NOW - $3 * DAY)))" "$1/ran/$2"; }   # rec <state> <script> <days ago>
starts() { local s=$1; shift; mkdir -p "$s"; for d in "$@"; do echo $((NOW - d * DAY)); done >> "$s/starts"; }   # starts <state> <days ago>...
# wire <file> <Event:script>...: a fixture wiring file in the shape of hooks/hooks.json
wire() {
  local f=$1; shift
  printf '%s\n' "$@" | jq -R 'split(":")' | jq -s '{hooks: (group_by(.[0]) | map({key: .[0][0], value: [{hooks: map({type: "command", command: ("bash \"${CLAUDE_PLUGIN_ROOT}\"/scripts/" + .[1])})}]}) | from_entries)}' > "$f"
}
W="$T/wiring.json"
wire "$W" SessionStart:project-context.sh SessionStart:brain-brief.sh UserPromptSubmit:brain-prompt.sh \
  PreToolUse:security-gate.sh PreToolUse:loop-guard.sh PostToolUse:format-on-save.sh PostToolUse:loop-guard.sh \
  Stop:verify-gate.sh Stop:brain-retain.sh PreCompact:brain-retain.sh
fresh() { for s in brain-brief.sh brain-prompt.sh security-gate.sh loop-guard.sh format-on-save.sh verify-gate.sh brain-retain.sh; do rec "$1" "$s" 0; done; }
ctxrun() { # ctxrun <state> [wiring]: CTX is the hook's message
  CTX=$(printf '{"cwd":"%s"}' "$T/norepo" | KITSUNE_STATE="$1" KITSUNE_HOOKS_JSON="${2:-$W}" bash "$SCRIPTS/project-context.sh" 2>/dev/null | jq -r '.hookSpecificOutput.additionalContext')
}
has() { grep -qF -- "$1" <<< "$CTX"; }
C=0; case_dir() { C=$((C + 1)); S="$T/c$C"; mkdir -p "$S"; }

case_dir; fresh "$S"; starts "$S" 9 8 7 6 5 4
ctxrun "$S"
ok "R14 nothing muted: the message is the one without the feature" "[ \"\$CTX\" = \"\$BASE\" ]"
ok "R7 the start is counted" "[ \$(wc -l < '$S/starts') -eq 7 ] && [ \$(tail -1 '$S/starts') -ge $NOW ]"

case_dir; starts "$S" 9 8 7 6 5 4 3 2 1 0; ctxrun "$S"
ok "R7 a file of 10 lines ends with 11" "[ \$(wc -l < '$S/starts') -eq 11 ] && [ \$(tail -1 '$S/starts') -ge $NOW ]"

case_dir; for i in $(seq 1 400); do echo $((NOW - DAY + i)); done > "$S/starts"; ctxrun "$S"   # 400 lines plus this start is 401, past the limit
ok "R7 a file that passes 400 lines is cut to its newest 200, this start last" "[ \$(wc -l < '$S/starts') -eq 200 ] && [ \$(head -1 '$S/starts') -eq $((NOW - DAY + 202)) ] && [ \$(tail -1 '$S/starts') -ge $NOW ]"

case_dir; for i in $(seq 1 399); do echo $((NOW - DAY + i)); done > "$S/starts"; ctxrun "$S"   # 399 lines plus this start is 400, at the limit
ok "R7 a file of 399 lines holds 400 after the start, not cut" "[ \$(wc -l < '$S/starts') -eq 400 ]"

case_dir; for _ in $(seq 1 250); do echo $((NOW - DAY)); done > "$S/starts"; ctxrun "$S"
ok "R7 a file of 250 lines is not cut" "[ \$(wc -l < '$S/starts') -eq 251 ]"

case_dir; fresh "$S"; rm "$S/ran/security-gate.sh" "$S/ran/loop-guard.sh"; echo $((NOW - 8 * DAY)) > "$S/first-start"
for _ in $(seq 1 250); do echo $((NOW - DAY)); done > "$S/starts"; ctxrun "$S"
ok "R9 no record, a first start 8 days old, 250 recent starts: muted" "has 'No PreToolUse hook of kitsune has ever left a run record (251 session starts, resumes or compactions since)'"
ok "R9 the first-start file is not rewritten" "[ \"\$(cat '$S/first-start')\" = $((NOW - 8 * DAY)) ]"

case_dir; ctxrun "$S"
ok "R9 a missing first-start file is written once, with the oldest counted start" "[ \"\$(cat '$S/first-start')\" -ge $NOW ]"
ctxrun "$S"
ok "R9 a second start leaves it as it was" "[ \$(wc -l < '$S/first-start') -eq 1 ] && [ \"\$(cat '$S/first-start')\" -le \"\$(head -1 '$S/starts')\" ]"

case_dir; : > "$S/first-start"; ctxrun "$S"
ok "R9 an empty first-start file is seeded again" "[ \"\$(cat '$S/first-start')\" -ge $NOW ]"
case_dir; echo abc > "$S/first-start"; ctxrun "$S"
ok "R9 a first-start file that is not a number is seeded again" "[ \"\$(cat '$S/first-start')\" -ge $NOW ]"

case_dir; fresh "$S"; rec "$S" security-gate.sh 8; starts "$S" 9 7 6 5 4
ctxrun "$S"
ok "R8 R10 PreToolUse 8 days quiet with 5 starts since is muted, with its day and count" "has 'No PreToolUse hook of kitsune has run since $(day $((NOW - 8 * DAY))) (5 session starts, resumes or compactions since)'"
ok "R10 one line per muted event, only that one" "[ \$(grep -o 'hook of kitsune' <<< \"\$CTX\" | wc -l) -eq 1 ]"

case_dir; fresh "$S"; rec "$S" security-gate.sh 8; starts "$S" 9 7 6 5
ctxrun "$S"
ok "R8 8 days quiet with 4 starts since is not muted" "! has 'No PreToolUse' && [ \"\$CTX\" = \"\$BASE\" ]"

case_dir; fresh "$S"; rec "$S" security-gate.sh 6; starts "$S" 9 5 5 4 4 3 3 2 2
ctxrun "$S"
ok "R8 6 days quiet with 9 starts since is not muted" "! has 'No PreToolUse'"

case_dir; fresh "$S"; rm "$S/ran/security-gate.sh" "$S/ran/loop-guard.sh"; starts "$S" 8 7 6 5 4
ctxrun "$S"
ok "R9 R44 no record, first start 8 days ago, 4 later plus this one: muted" "has 'No PreToolUse hook of kitsune has ever left a run record (5 session starts, resumes or compactions since)'"

case_dir; fresh "$S"; rm "$S/ran/security-gate.sh" "$S/ran/loop-guard.sh"; starts "$S" 8 7 6 5
ctxrun "$S"
ok "R9 R44 no record, first start 8 days ago, 3 later plus this one: not muted" "! has 'No PreToolUse'"

case_dir; ctxrun "$S"
ok "R9 no record and the first start today: not muted" "[ \"\$CTX\" = \"\$BASE\" ]"

case_dir; fresh "$S"; rec "$S" format-on-save.sh 30; starts "$S" 31 20 10 9 8 7 6
ctxrun "$S"
ok "R12 a muted PostToolUse gives no line" "! has 'No PostToolUse' && [ \"\$CTX\" = \"\$BASE\" ]"

case_dir; fresh "$S"; rec "$S" security-gate.sh 8; starts "$S" 9 7 6 5 4
ctxrun "$S"
ok "R8 a fresh script wired to two events does not keep its event alive" "[ -f '$S/ran/loop-guard.sh' ] && has 'No PreToolUse hook of kitsune has run since'"
W3="$T/wiring3.json"   # shared-gate.sh sorts under PreToolUse first, so taking its first event would keep PreToolUse alive
wire "$W3" SessionStart:project-context.sh SessionStart:brain-brief.sh UserPromptSubmit:brain-prompt.sh \
  PreToolUse:security-gate.sh PreToolUse:shared-gate.sh Stop:verify-gate.sh Stop:shared-gate.sh
case_dir; fresh "$S"; rec "$S" shared-gate.sh 0; rec "$S" security-gate.sh 8; starts "$S" 9 7 6 5 4
ctxrun "$S" "$W3"
ok "R8 a fresh script wired to PreToolUse and Stop speaks for neither" "has 'No PreToolUse hook of kitsune has run since' && ! has 'No Stop'"

case_dir; fresh "$S"; rec "$S" brain-brief.sh 8; starts "$S" 9 7 6 5 4
ctxrun "$S"
ok "R13 R10 the hook's own fresh record does not speak for SessionStart, and the line says no other SessionStart hook" "has 'No other SessionStart hook of kitsune has run since $(day $((NOW - 8 * DAY)))'"

W4="$T/wiring4.json"   # an entry without a command (a prompt entry) next to a muted event's script
jq '.hooks.PreToolUse[0].hooks += [{type: "prompt", prompt: "x"}]' "$W" > "$W4"
case_dir; fresh "$S"; rec "$S" security-gate.sh 8; starts "$S" 9 7 6 5 4
ctxrun "$S" "$W4"
ok "R8 a hook entry without a string command is skipped, the muted event is still judged" "has 'No PreToolUse hook of kitsune has run since'"

W2="$T/wiring2.json"
wire "$W2" SessionStart:project-context.sh SessionStart:brain-brief.sh UserPromptSubmit:brain-retain.sh \
  PreToolUse:security-gate.sh Stop:verify-gate.sh Stop:brain-retain.sh
case_dir; fresh "$S"; rec "$S" brain-retain.sh 30; starts "$S" 31 7 6 5 4 3
ctxrun "$S" "$W2"
ok "R43 an event with no script of its own is not judged" "! has 'No UserPromptSubmit' && ! has 'No Stop'"

case_dir; fresh "$S"; rec "$S" security-gate.sh 8; rec "$S" verify-gate.sh 8; rec "$S" brain-prompt.sh 8; rec "$S" brain-brief.sh 8; starts "$S" 9 7 6 5 4
ctxrun "$S"
ok "R11 all four judged events can be muted at once" "has 'No other SessionStart' && has 'No UserPromptSubmit' && has 'No PreToolUse' && has 'No Stop'"

case_dir; fresh "$S"; rec "$S" security-gate.sh 8; starts "$S" 9 7 6 5 4
CTX=$(printf '{"cwd":"%s"}' "$T/norepo" | KITSUNE_INNER=1 KITSUNE_STATE="$S" KITSUNE_HOOKS_JSON="$W" bash "$SCRIPTS/project-context.sh" 2>/dev/null | jq -r '.hookSpecificOutput.additionalContext')
ok "R56 a nested model call counts no start and writes no first-start" "[ \$(wc -l < '$S/starts') -eq 5 ] && [ ! -e '$S/first-start' ]"
ok "R57 a nested model call adds no warning: the message without the feature" "! has 'kitsune has' && [ \"\$CTX\" = \"\$BASE\" ]"
ctxrun "$S"
ok "R56 R57 the same state outside a nested call counts the start and warns" "[ \$(wc -l < '$S/starts') -eq 6 ] && has 'No PreToolUse hook of kitsune has run since'"

: > "$T/unreadable.json"; chmod 000 "$T/unreadable.json"
case_dir; fresh "$S"; rec "$S" security-gate.sh 8; starts "$S" 9 7 6 5 4
ctxrun "$S" "$T/unreadable.json"
ok "R15 an unreadable wiring file: the message without the feature" "[ \"\$CTX\" = \"\$BASE\" ]"
ctxrun "$S" "$T/no-such.json"
ok "R15 a missing wiring file: the message without the feature" "[ \"\$CTX\" = \"\$BASE\" ]"

case_dir; fresh "$S"; rec "$S" security-gate.sh 8; starts "$S" 9 7 6 5 4; chmod 400 "$S/starts"; chmod 500 "$S"
ctxrun "$S"
ok "R15 an unwritable state folder: the message without the feature" "[ \"\$CTX\" = \"\$BASE\" ]"
chmod 700 "$S"

# ── R60: a starts or first-start that is not a plain file adds nothing ──
printf '{"cwd":"%s"}' "$T/norepo" > "$T/ctx.in"
bctx() { # bctx <state>: the hook, bounded, CTX its message
  bounded 5 "$T/ctx.in" "$T/ctx.out" env KITSUNE_STATE="$1" KITSUNE_HOOKS_JSON="$W" bash "$SCRIPTS/project-context.sh"
  CTX=$(jq -r '.hookSpecificOutput.additionalContext' "$T/ctx.out" 2>/dev/null)
}
case_dir; fresh "$S"; rec "$S" security-gate.sh 8; mkfifo "$S/starts"; bctx "$S"
ok "R60 a named pipe as starts: the hook returns at once, the message without the feature" "[ $RC -eq 0 ] && [ \"\$CTX\" = \"\$BASE\" ] && [ -p '$S/starts' ]"
case_dir; fresh "$S"; rec "$S" security-gate.sh 8; starts "$S" 9 7 6 5 4; mkfifo "$S/first-start"; bctx "$S"
ok "R60 a named pipe as first-start, PreToolUse otherwise muted: the message without the feature" "[ $RC -eq 0 ] && [ \"\$CTX\" = \"\$BASE\" ] && [ -p '$S/first-start' ]"
case_dir; fresh "$S"; rec "$S" security-gate.sh 8; starts "$S" 9 7 6 5 4; mv "$S/starts" "$S/starts.real"; ln -s "$S/starts.real" "$S/starts"; bctx "$S"
ok "R60 a symbolic link as starts: its target is unchanged, the message without the feature" "[ $RC -eq 0 ] && [ \"\$CTX\" = \"\$BASE\" ] && [ \$(wc -l < '$S/starts.real') -eq 5 ]"

echo "run-records tests: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
