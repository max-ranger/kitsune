#!/bin/bash
# The session replay against a transcript written by hand, whose every figure below was worked out
# on paper from the times in it. It also pins the transcript fields the script reads.
#   bash claude/plugins/kitsune/tests/session-replay.test.sh
REPLAY="$(cd "$(dirname "$0")/../scripts" && pwd)/session-replay.sh"
T=$(mktemp -d "${TMPDIR:-/tmp}/kitsune-replay.XXXXXX")
trap 'rm -rf "$T"' EXIT
PASS=0; FAIL=0
ok()  { PASS=$((PASS + 1)); }
bad() { FAIL=$((FAIL + 1)); printf 'FAIL  %s\n      got: %s\n' "$1" "$2"; }
# is <label> <want> <got>
is()  { if [ "$2" = "$3" ] ; then ok; else bad "$1 (want $2)" "$3"; fi; }

# The entries, in the order a session wrote them. Seconds after 10:00:00 and what the time before
# the entry counts as:
#      0    Max's prompt
#      4    thinking (m1)                          model 4
#      5    call 1, git status (m1 again)          model 1
#      5.1  call 1 starts                          tools 0.1    the call-to-start time, nobody asked
#      6.1  a task notification, call 1 still open  tools 1
#      7.1  result 1, allowed by config            tools 1
#     10.1  call 2, Edit (m2, with an advisor)     model 3
#     40.1  call 2 starts                          asked 30     Max answered after 30 s
#     41.1  result 2, allowed by Max               tools 1
#     43.1  call 3, git commit (m3)                model 2
#     43.6  result 3, denied by the review gate    tools 0.5
#     45.6  compaction, 1.5 s                      compaction 1.5, model 0.5
#     46.6  the compaction's summary               (not read)
#     48.6  call 4, commit and push (m4)           model 3
#     49.6  result 4, no decision recorded         tools 1
#     49.6  call 6, the agent's own question, answered at once: counted apart from the permission questions
#     51.6  answer, end of turn (m5)               model 2
#     51.7  stop hooks ran                         tools 0.1
#    351.7  a task notification                    idle before another prompt 300
#    353.7  answer, end of turn (m6)               model 2
#   2153.7  Max's prompt                           idle before Max 1800
#   2155.7  call 5, sleep (m7)                     model 2
#   2156.7  call 5 starts                          tools 1
#   5756.7  the session starts again               interrupted 3600
#   5760.7  Max's prompt                           idle before Max 4
#   5761.7  Max interrupts                         model 1
#   5771.7  Max's prompt                           idle before Max 10
#   5773.7  answer, end of turn (m8)               model 2
# model 22.5, tools 5.7, asked 30, compaction 1.5, idle before Max 1814, before another 300, interrupted 3600: 5773.7 in all.
u() { printf '{"input_tokens":%s,"output_tokens":%s,"cache_read_input_tokens":%s,"cache_creation_input_tokens":%s%s}' "$1" "$2" "$3" "$4" "${5:-}"; }
a() { printf '{"type":"assistant","timestamp":"%s","version":"2.1.358","isSidechain":%s,"message":{"id":"%s","stop_reason":"%s","content":[%s],"usage":%s}}\n' "$1" "${6:-false}" "$2" "$3" "$4" "$5"; }
use() { printf '{"type":"tool_use","id":"%s","name":"%s","input":%s}' "$1" "$2" "$3"; }
res() { printf '{"type":"user","timestamp":"%s","version":"2.1.358","isSidechain":false%s,"message":{"role":"user","content":[{"type":"tool_result","tool_use_id":"%s"%s}]}}\n' "$1" "$3" "$2" "$4"; }
prompt() { printf '{"type":"user","timestamp":"%s","version":"2.1.358","isSidechain":false%s,"message":{"role":"user","content":%s}}\n' "$1" "$2" "$3"; }
started() { printf '{"type":"call-started","timestamp":"%s","toolUseId":"%s","name":"Bash"}\n' "$1" "$2"; }
HUMAN=',"origin":{"kind":"human"}'
ADVISOR=',"iterations":[{"type":"message","input_tokens":2,"cache_read_input_tokens":900,"cache_creation_input_tokens":50},{"type":"advisor_message","input_tokens":5000,"cache_read_input_tokens":0,"cache_creation_input_tokens":0},{"type":"message","input_tokens":3,"cache_read_input_tokens":1100,"cache_creation_input_tokens":50}]'
{
  prompt 2027-01-01T10:00:00.000Z "$HUMAN" '"fix it"'
  a 2027-01-01T10:00:04.000Z m1 tool_use '{"type":"thinking","thinking":"x"}' "$(u 10 7 1000 90)"
  a 2027-01-01T10:00:05.000Z m1 tool_use "$(use toolu_1 Bash '{"command":"git status"}')" "$(u 10 7 1000 90)"
  # an agent's own entry and a note the engine wrote for the model are no part of the main conversation
  a 2027-01-01T10:00:05.050Z s1 tool_use "$(use toolu_9 Edit '{}')" "$(u 999 999 999999 999)" true
  prompt 2027-01-01T10:00:05.060Z ',"isMeta":true' '"a note for the model"'
  started 2027-01-01T10:00:05.100Z toolu_1
  prompt 2027-01-01T10:00:06.100Z ',"origin":{"kind":"task-notification"}' '"<task-notification>"'
  res 2027-01-01T10:00:07.100Z toolu_1 ',"permissionDecision":{"decision":"accept","source":"config"}' ',"content":"clean"'
  a 2027-01-01T10:00:10.100Z m2 tool_use "$(use toolu_2 Edit '{"file_path":"/r/a.ts"}')" "$(u 5 3 2000 100 "$ADVISOR")"
  started 2027-01-01T10:00:40.100Z toolu_2
  res 2027-01-01T10:00:41.100Z toolu_2 ',"permissionDecision":{"decision":"accept","source":"user_temporary","grantScope":"once"}' ',"content":"done"'
  a 2027-01-01T10:00:43.100Z m3 tool_use "$(use toolu_3 Bash '{"command":"git commit -m x"}')" "$(u 1 1 1000 0)"
  res 2027-01-01T10:00:43.600Z toolu_3 ',"permissionDecision":{"decision":"reject","source":"hook"}' ',"is_error":true,"content":"PreToolUse:Bash hook error: Review gate: 1 source file(s) staged"'
  printf '{"type":"system","subtype":"compact_boundary","timestamp":"2027-01-01T10:00:45.600Z","isSidechain":false,"compactMetadata":{"trigger":"auto","preTokens":3000,"postTokens":500,"durationMs":1500}}\n'
  prompt 2027-01-01T10:00:46.600Z ',"isCompactSummary":true' '"This session is being continued"'
  a 2027-01-01T10:00:48.600Z m4 tool_use "$(use toolu_4 Bash '{"command":"git commit -m x && git -C /r push origin feat/x"}')" "$(u 2 1 400 100)"
  res 2027-01-01T10:00:49.600Z toolu_4 '' ',"content":"pushed"'
  a 2027-01-01T10:00:49.600Z m4 tool_use "$(use toolu_6 AskUserQuestion '{}')" "$(u 2 1 400 100)"
  res 2027-01-01T10:00:49.600Z toolu_6 ',"permissionDecision":{"decision":"accept","source":"user_temporary"}' ',"content":"yes"'
  a 2027-01-01T10:00:51.600Z m5 end_turn '{"type":"text","text":"done"}' "$(u 1 20 600 0)"
  printf '{"type":"system","subtype":"stop_hook_summary","timestamp":"2027-01-01T10:00:51.700Z","hookCount":2}\n'
  prompt 2027-01-01T10:05:51.700Z ',"origin":{"kind":"task-notification"}' '"<task-notification>"'
  a 2027-01-01T10:05:53.700Z m6 end_turn '{"type":"text","text":"noted"}' "$(u 1 1 700 0)"
  prompt 2027-01-01T10:35:53.700Z "$HUMAN" '"wait a bit"'
  a 2027-01-01T10:35:55.700Z m7 tool_use "$(use toolu_5 Bash '{"command":"sleep 100"}')" "$(u 1 1 800 0)"
  started 2027-01-01T10:35:56.700Z toolu_5
  printf '{"type":"attachment","timestamp":"2027-01-01T11:35:56.700Z","attachment":{"type":"hook_success","hookEvent":"SessionStart","hookName":"SessionStart:resume"}}\n'
  prompt 2027-01-01T11:36:00.700Z "$HUMAN" '"go on"'
  prompt 2027-01-01T11:36:01.700Z '' '[{"type":"text","text":"[Request interrupted by user]"}]'
  prompt 2027-01-01T11:36:11.700Z "$HUMAN" '"go on now"'
  a 2027-01-01T11:36:13.700Z m8 end_turn '{"type":"text","text":"ok"}' "$(u 1 1 900 0)"
  # a session that is still writing ends in half a line
  printf '{"type":"assist'
} > "$T/one.jsonl"

J=$(bash "$REPLAY" --json "$T/one.jsonl"); RC=$?
is "exit code for a readable transcript" 0 "$RC"
f() { printf '%s' "$J" | jq -r "$1"; }
r1() { printf '%s' "$J" | jq -r "$1 * 10 | round / 10"; }
is "model seconds" 22.5 "$(r1 .seconds.model)"
is "tool seconds, without the wait for Max's answer" 5.7 "$(r1 .seconds.tools)"
is "seconds Max took to answer a question" 30 "$(r1 .seconds.asked)"
is "compaction seconds" 1.5 "$(r1 .seconds.compaction)"
is "idle seconds before a prompt of Max's" 1814 "$(r1 .seconds.idleMax)"
is "idle seconds before another prompt" 300 "$(r1 .seconds.idleOther)"
is "seconds of a turn the session was closed in" 3600 "$(r1 .seconds.interrupted)"
is "seconds in all" 5773.7 "$(r1 .seconds.wall)"
is "the parts add up to the whole" 5773.7 "$(r1 '(.seconds | .model + .tools + .asked + .compaction + .idleMax + .idleOther + .interrupted)')"
is "prompts, the interrupted one's origin unknown to nobody" "4 2 0" "$(f '"\(.prompts.max) \(.prompts.other) \(.prompts.unknown)"')"
is "permission decisions" '{"accept by config":1,"accept by user_temporary":2,"not recorded":1,"reject by hook":1}' "$(f '.decisions | tojson' | jq -cS .)"
is "the agent's own question is no permission question" 1 "$(f .ownQuestions)"
is "questions Max answered" "1 1 30" "$(f '"\(.clicks.count) \(.clicks.timed) \(.clicks.waitSeconds | round)"')"
is "call-to-start time leaves out the call Max was asked about" '{"calls":1,"median":100,"p90":100}' "$(f '.startMs | tojson')"
is "the gate that denied a call" '{"Review gate":1}' "$(f '.denials | tojson')"
is "stop hook runs" 1 "$(f .stopHookRuns)"
is "compactions" '[{"trigger":"auto","pre":3000,"post":500,"ms":1500}]' "$(f '.compactions | tojson')"
is "model calls counted once each, the agent's left out" 8 "$(f .context.calls)"
is "peak context is the largest single call, not an entry's sum over its calls" 1153 "$(f .context.peak)"
is "tokens" '{"input":22,"output":35,"cacheRead":7400,"cacheWrite":290}' "$(f '.tokens | tojson')"
is "steps count only calls that succeeded" '{"edits":1,"commits":1,"pushes":1,"prs":0,"agents":0}' "$(f '.steps | tojson')"
is "versions" '["2.1.358"]' "$(f '.versions | tojson')"

TEXT=$(bash "$REPLAY" "$T/one.jsonl")
has() { case $TEXT in *"$2"*) ok ;; *) bad "$1" "$TEXT" ;; esac; }
has "text: the model row" "  waiting on the model              23s"
has "text: the idle row" "  idle before a prompt of Max's     30m 14s"
has "text: the interrupted row" "  closed or restarted in a turn     1h 0m"
has "text: the question row" "1 answered by Max, 1 of them timed at 30s in all"
has "text: the compaction row" "1 completed: 1 auto, largest from 3000 to 500 tokens"
case $TEXT in *"all "*" sessions"*) bad "one transcript prints no sum" "$TEXT" ;; *) ok ;; esac

# Two questions open at once: the time both waited counts once, and no earlier tool time is taken for it.
#    0  Max's prompt
#    1  call A, a long test run (m1)              model 1
#   31  result A, allowed by config               tools 30
#   32  calls B and C in one answer (m2)          model 1
#   42  B starts, Max answered it after 10 s      asked 10
#   43  result B, while C still waits             asked 1
#   47  C starts, Max answered it after 15 s      asked 4      15 s in all, not 10 + 15
#   48  result C                                  tools 1
#   49  answer, end of turn (m3)                  model 1
MAX=',"permissionDecision":{"decision":"accept","source":"user_temporary"}'
{
  prompt 2027-01-01T10:00:00.000Z "$HUMAN" '"run it"'
  a 2027-01-01T10:00:01.000Z m1 tool_use "$(use toolu_a Bash '{"command":"npm test"}')" "$(u 1 1 100 0)"
  res 2027-01-01T10:00:31.000Z toolu_a ',"permissionDecision":{"decision":"accept","source":"config"}' ',"content":"ok"'
  a 2027-01-01T10:00:32.000Z m2 tool_use "$(use toolu_b Bash '{"command":"gh pr view"}')" "$(u 1 1 200 0)"
  a 2027-01-01T10:00:32.000Z m2 tool_use "$(use toolu_c Bash '{"command":"gh pr checks"}')" "$(u 1 1 200 0)"
  started 2027-01-01T10:00:42.000Z toolu_b
  res 2027-01-01T10:00:43.000Z toolu_b "$MAX" ',"content":"ok"'
  started 2027-01-01T10:00:47.000Z toolu_c
  res 2027-01-01T10:00:48.000Z toolu_c "$MAX" ',"content":"ok"'
  a 2027-01-01T10:00:49.000Z m3 end_turn '{"type":"text","text":"done"}' "$(u 1 1 300 0)"
} > "$T/overlap.jsonl"
J=$(bash "$REPLAY" --json "$T/overlap.jsonl")
is "two waits that overlap count once" 15 "$(r1 .seconds.asked)"
is "the tool time before the questions stays tool time" 31 "$(r1 .seconds.tools)"
is "model seconds next to two questions" 3 "$(r1 .seconds.model)"
is "the parts still add up" 49 "$(r1 '(.seconds | .model + .tools + .asked + .compaction + .idleMax + .idleOther + .interrupted)')"
is "both questions are counted and timed, their time once" "2 2 15" "$(f '"\(.clicks.count) \(.clicks.timed) \(.clicks.waitSeconds | round)"')"

# A transcript without the fields says so. It never prints a 0 for what it does not know.
printf '{"type":"user","timestamp":"2027-01-01T10:00:00.000Z","origin":{"kind":"human"},"message":{"content":"hello"}}\n' > "$T/bare.jsonl"
printf '{"type":"assistant","timestamp":"2027-01-01T10:00:02.000Z","message":{"content":[{"type":"text","text":"hi"}]}}\n' >> "$T/bare.jsonl"
TEXT=$(bash "$REPLAY" "$T/bare.jsonl")
has "no usage: context not recorded" "  context per model call            not recorded"
has "no usage: tokens not recorded" "  tokens, agents left out           not recorded"
has "no call: call-to-start not recorded" "  from a call to its start          not recorded"
has "no decision: not recorded" "  permission decisions              not recorded"
has "no version: not recorded" "  Claude Code                       not recorded"
printf '{"type":"user","timestamp":"2027-01-01T10:00:03.000Z","message":{"content":"and now"}}\n' >> "$T/bare.jsonl"
TEXT=$(bash "$REPLAY" "$T/bare.jsonl")
has "a prompt without an origin is not counted as another's" "1 of Max's, 0 others, 1 of an origin not recorded"
: > "$T/empty.jsonl"
TEXT=$(bash "$REPLAY" "$T/empty.jsonl"); is "exit code for an empty transcript" 0 $?
has "an empty transcript" "nothing recorded"

# A forked session: its file starts with copies of the entries it came from, each still naming the session
# that wrote it. Given both transcripts, each entry counts once, in the order they are given or the other,
# and each permission question names who asked.
#   first.jsonl, seconds after 11:00:00
#      0    Max's prompt
#      2    call X, git reset (m1)                        model 2
#      2.5  the security gate asked about call X          a call is open from 2 to 13: 11 s
#     12    call X starts, Max answered after 10 s        asked 10, of those 11 s
#     13    result X, allowed by Max                      tools 1, the rest
#     15    answer, end of turn (m2)                      model 2
#   fork.jsonl: the six entries above again, then
#    100    Max's prompt                                  idle before Max 85, when the fork is read alone
#    103    call Y, a new session (m3)                    model 3
#    108    call Y starts, Max answered after 5 s         asked 5
#    109    result Y, allowed by Max, the app's rule      tools 1
#    110    answer, end of turn (m4)                      model 1
# Read together: model 4 and 4, asked 10 and 5, tools 1 and 1. The fork's block starts at its first own entry.
FIRST=',"sessionId":"first"'; FORK=',"sessionId":"fork"'
ASK='{\"hookSpecificOutput\":{\"hookEventName\":\"PreToolUse\",\"permissionDecision\":\"ask\",\"permissionDecisionReason\":\"DANGER: reset\\rhard. Confirm?\"}}\n'
{
  prompt 2027-01-01T11:00:00.000Z "$HUMAN$FIRST" '"undo it"'
  printf '{"type":"assistant","timestamp":"2027-01-01T11:00:02.000Z","sessionId":"first","isSidechain":false,"message":{"id":"m1","stop_reason":"tool_use","content":[%s],"usage":%s}}\n' "$(use toolu_x Bash '{"command":"git reset --hard"}')" "$(u 1 1 100 0)"
  printf '{"type":"attachment","timestamp":"2027-01-01T11:00:02.500Z","sessionId":"first","attachment":{"type":"hook_success","hookEvent":"PreToolUse","hookName":"PreToolUse:Bash","command":"SecurityGate","toolUseID":"toolu_x","stdout":"%s"}}\n' "$ASK"
  printf '{"type":"call-started","timestamp":"2027-01-01T11:00:12.000Z","sessionId":"first","toolUseId":"toolu_x","name":"Bash"}\n'
  res 2027-01-01T11:00:13.000Z toolu_x "$MAX$FIRST" ',"content":"ok"'
  printf '{"type":"assistant","timestamp":"2027-01-01T11:00:15.000Z","sessionId":"first","isSidechain":false,"message":{"id":"m2","stop_reason":"end_turn","content":[{"type":"text","text":"done"}],"usage":%s}}\n' "$(u 1 1 200 0)"
} > "$T/first.jsonl"
{
  cat "$T/first.jsonl"
  prompt 2027-01-01T11:01:40.000Z "$HUMAN$FORK" '"and the rest in a session of its own"'
  printf '{"type":"assistant","timestamp":"2027-01-01T11:01:43.000Z","sessionId":"fork","isSidechain":false,"message":{"id":"m3","stop_reason":"tool_use","content":[%s],"usage":%s}}\n' "$(use toolu_y mcp__ccd_session__start_session '{"title":"the rest"}')" "$(u 1 1 300 0)"
  printf '{"type":"call-started","timestamp":"2027-01-01T11:01:48.000Z","sessionId":"fork","toolUseId":"toolu_y","name":"mcp__ccd_session__start_session"}\n'
  res 2027-01-01T11:01:49.000Z toolu_y ',"permissionDecision":{"decision":"accept","source":"user_temporary","reasonCode":"rule:mcpServerPolicy"}'"$FORK" ',"content":"started"'
  printf '{"type":"assistant","timestamp":"2027-01-01T11:01:50.000Z","sessionId":"fork","isSidechain":false,"message":{"id":"m4","stop_reason":"end_turn","content":[{"type":"text","text":"started"}],"usage":%s}}\n' "$(u 1 1 400 0)"
} > "$T/fork.jsonl"
J=$(bash "$REPLAY" --json "$T/fork.jsonl")
is "the fork read alone holds the whole conversation" "8 85" "$(f '"\(.seconds.model | round) \(.seconds.idleMax | round)"')"
is "the fork read alone counts both questions" 2 "$(f .clicks.count)"
J=$(bash "$REPLAY" --json "$T/first.jsonl" "$T/fork.jsonl")
f2() { printf '%s' "$J" | jq -rs "$1"; }
is "read together, the first transcript's times" "4 10 1" "$(f2 '.[0].seconds | "\(.model | round) \(.asked | round) \(.tools | round)"')"
is "read together, the fork counts only its own entries" "4 5 1 0" "$(f2 '.[1].seconds | "\(.model | round) \(.asked | round) \(.tools | round) \(.idleMax | round)"')"
is "the fork's block starts at its first own entry" "2027-01-01T11:01:40Z" "$(f2 '.[1].from')"
is "each question is counted once" "1 1" "$(f2 '"\(.[0].clicks.count) \(.[1].clicks.count)"')"
is "tokens of a copied model call are counted once" "2 2" "$(f2 '"\(.[0].tokens.input) \(.[1].tokens.input)"')"
is "a hook that asked is named with its reason" '{"SecurityGate: DANGER: reset\rhard. Confirm?":1}' "$(f2 '.[0].causes | tojson')"
is "a question the app's own rule asked" '{"a rule of the app for this tool":1}' "$(f2 '.[1].causes | tojson')"
TEXT=$(bash "$REPLAY" "$T/first.jsonl" "$T/fork.jsonl")
has "text: who asked, a control character in the reason escaped" '    asked by                        1  SecurityGate: DANGER: reset\rhard. Confirm?'
# The sum alone, which is the text after its heading: the fork's own block would match these rows too.
TEXT=${TEXT##*all 2 sessions with entries}
has "the sum counts the model time once" "  waiting on the model              8s"
has "the sum counts the questions once" "2 answered by Max, 2 of them timed at 15s in all"
has "the sum names who asked, a hook" '    asked by                        1  SecurityGate: DANGER: reset\rhard. Confirm?'
has "the sum names who asked, the app's rule" "    asked by                        1  a rule of the app for this tool"
J=$(bash "$REPLAY" --json "$T/fork.jsonl" "$T/first.jsonl")
is "the fork given first: the same times for each session" "fork 4 5 1, first 4 10 1" \
  "$(f2 'map("\(.session) \(.seconds | "\(.model | round) \(.asked | round) \(.tools | round)")") | join(", ")')"
cp "$T/first.jsonl" "$T/copy.jsonl"
TEXT=$(bash "$REPLAY" "$T/first.jsonl" "$T/copy.jsonl")
has "a transcript of copies alone says so" "session copy
  only copies of entries from another transcript of this run: counted there"
has "a transcript of copies alone is no session with entries in the sum" "all 1 sessions with entries"
mkdir "$T/away"; cp "$T/fork.jsonl" "$T/away/fork.jsonl"
J=$(bash "$REPLAY" --json "$T/away/first.jsonl" "$T/away/fork.jsonl" 2>/dev/null)
is "a source that cannot be read: its copies still count in the fork" "8 2" "$(f '"\(.seconds.model | round) \(.clicks.count)"')"
J=$(bash "$REPLAY" --json "$T/one.jsonl")
is "a question nothing in the transcript explains" '{"not recorded":1}' "$(f '.causes | tojson')"

# Several transcripts: each its block, then the sum. One that cannot be read fails the run and the rest still print.
TEXT=$(bash "$REPLAY" "$T/one.jsonl" "$T/bare.jsonl" "$T/empty.jsonl" 2>/dev/null); is "exit code for three readable transcripts" 0 $?
has "the sum names the sessions with entries" "all 2 sessions with entries"
# 22.5 s and the bare transcript's 3 s
has "the sum adds the model time" "  waiting on the model              26s"
CR=$(printf '\r')
TEXT=$(bash "$REPLAY" "$T/gone${CR}x.jsonl" "$T/one.jsonl" 2>"$T/err"); is "exit code when one transcript is missing" 1 $?
has "the readable transcript still prints" "session one"
is "a control character in a file name is escaped" "session-replay: cannot read $T/gone\\rx.jsonl" "$(cat "$T/err")"
printf 'x\r\n' > "$T/name.jsonl"; mv "$T/name.jsonl" "$T/na${CR}me.jsonl"
TEXT=$(bash "$REPLAY" "$T/na${CR}me.jsonl"); has "a control character in a session name is escaped" 'session na\rme'
NEL=$(printf '\302\205'); printf 'x\n' > "$T/n${NEL}l.jsonl"
TEXT=$(bash "$REPLAY" "$T/n${NEL}l.jsonl"); has "a control character above 0x7f in a session name is shown as ?" 'session n?l'
bash "$REPLAY" >/dev/null 2>&1; is "exit code without a transcript" 2 $?

echo "session-replay: $PASS passed, $FAIL failed"
[ "$FAIL" = 0 ]
