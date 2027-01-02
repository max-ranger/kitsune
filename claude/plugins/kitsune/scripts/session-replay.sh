#!/bin/bash
# Replays Claude Code session transcripts and says where the time of each went: the model, tools
# with their hooks, compaction, and the wait for Max. Reads only. Nothing in a session changes,
# and nothing runs while a session works.
#   bash scripts/session-replay.sh [--json] <transcript.jsonl>...
# A transcript is ~/.claude/projects/<project>/<session id>.jsonl. The agents of a session write
# files of their own, which are not read here: their time is inside the Agent call that ran them.
#
# The transcript is the engine's own file, not a documented format. Every figure comes from a
# field that was there in Claude Code 2.1.358, and one whose field is missing prints as
# `not recorded`, never as 0. tests/session-replay.test.sh pins the fields this script reads.
#
# How the time is split. The entries of the main conversation are put in time order, and the time
# between two of them goes to what the session was doing then:
#   model        after a prompt or the last open tool result, until the model's next entry
#   asked        from a call to its start, for a call Max was asked about: his answer to a
#                permission question or to a question the agent put to him (AskUserQuestion)
#   tools        while a tool call is open: its hooks and the call itself, an agent's whole run included.
#                `from a call to its start` is the part before the call runs (the PreToolUse hooks,
#                the permission check, a wait behind an earlier call), for calls nobody was asked about
#   compaction   the duration a compaction entry names, out of the time before it
#   idle         after the model ended its turn, until the next prompt. Max's own prompt and any
#                other (an app event, a finished background task, another session) are counted
#                apart, a prompt whose origin is not recorded with the others. Idle is elapsed time: it does not say Max was at the keyboard.
#   interrupted  a turn was under way when the session started again, so the process was gone
# Not told apart, because no entry was found that says so: whether a stop hook held the session.
#
# A session that was resumed or forked starts its file with copies of the entries it came from. Given both
# transcripts, such an entry counts in the file of the session that wrote it, so a sum over many transcripts
# counts each entry once. The time between the last copied entry and the first own one is then in no block.
# Given the later transcript alone, the copies count there.
#
# Each permission question Max answered names who asked, where the transcript says so: a hook with the start
# of its reason, or a rule of the app for the tool. Any other reads `not recorded`.
set -u
# jq and the shell can print a file name raw in their own errors: only this script's lines reach stderr.
exec 3>&2 2>/dev/null
JSON=""
[ "${1:-}" = --json ] && { JSON=1; shift; }
[ $# -gt 0 ] || { echo "usage: session-replay.sh [--json] <transcript.jsonl>..." >&3; exit 2; }
command -v jq >/dev/null 2>&1 || { echo "session-replay: jq is not installed" >&3; exit 2; }

# One small event per entry the split needs. A line that is no JSON (the last line of a session
# that is still writing) is skipped.
read -r -d '' EVENTS <<'JQ'
def tsn: (.[0:19] + "Z" | fromdateiso8601) + ((.[20:23] | tonumber? // 0) / 1000);
(fromjson? // empty)
| select(type == "object" and .isSidechain != true)
| (try (.timestamp | tsn) catch null) as $t
| select($t != null)
# A session that was resumed or forked starts its file with copies of the entries it came from, and each copy
# still names the session that wrote it. Where that session's transcript is read too, the copy is left out here.
| if (.sessionId? | type) == "string" and .sessionId != $own and ($given[.sessionId] // false) then {k: "z"}
  elif .type == "assistant" then
    {t: $t, k: "a", v: .version, id: .message.id, stop: .message.stop_reason,
     use: [.message.content[]? | select(.type? == "tool_use") | {id, name, cmd: ((.input.command? // "") | tostring | .[0:2000])}],
     u: (.message.usage? // null | if type == "object" then
           {i: .input_tokens, o: .output_tokens, cr: .cache_read_input_tokens, cw: .cache_creation_input_tokens,
            # One entry can hold several calls (an advisor's answer splits it): the context is that of the largest.
            ctx: ([(.iterations? // [] | .[] | select(.type? == "message")), .] | .[0:([length - 1, 1] | max)]
                  | map((.input_tokens // 0) + (.cache_read_input_tokens // 0) + (.cache_creation_input_tokens // 0)) | max)}
         else null end)}
  elif .type == "user" then
    .message.content as $c
    | if ($c | type) == "array" and any($c[]; .type? == "tool_result") then
        {t: $t, k: "r", v: .version,
         res: [$c[] | select(.type? == "tool_result")
               | {id: .tool_use_id, err: (.is_error == true),
                  text: (.content | if type == "array" then (.[0].text? // "") else (. // "") end | tostring | .[0:200])}],
         src: (.permissionDecision.source? // null), dec: (.permissionDecision.decision? // null),
         why: (.permissionDecision.reasonCode? // null)}
      elif .isMeta == true or .isCompactSummary == true then empty
      elif ($c | if type == "array" then (.[0].text? // "") else (. // "") end | tostring | startswith("[Request interrupted")) then
        {t: $t, k: "x"}
      else {t: $t, k: "p", v: .version, human: (if .origin.kind? then .origin.kind == "human" else null end)}
      end
  elif .type == "call-started" then {t: $t, k: "s", id: .toolUseId}
  elif .type == "system" and .subtype == "compact_boundary" then
    {t: $t, k: "c", trigger: (.compactMetadata.trigger? // null), pre: (.compactMetadata.preTokens? // null),
     post: (.compactMetadata.postTokens? // null), ms: (.compactMetadata.durationMs? // null)}
  elif .type == "system" and .subtype == "stop_hook_summary" then {t: $t, k: "h"}
  elif .type == "attachment" and .attachment.hookEvent? == "SessionStart"
       and ((.attachment.hookName? // "") | test("^SessionStart:(startup|resume)$")) then {t: $t, k: "b"}
  elif .type == "attachment" and .attachment.hookEvent? == "PreToolUse" and .attachment.type? == "hook_success" then
    # A hook that answered `ask` for a call: its name and the start of its reason.
    ((.attachment.stdout? // "") | tostring | (fromjson? // {}) | objects | .hookSpecificOutput? // {}) as $o
    | if ($o | type) == "object" and $o.permissionDecision? == "ask" then
        {t: $t, k: "q", id: (.attachment.toolUseID? // "" | tostring),
         by: ("\(.attachment.command? // "a hook" | tostring | .[0:40]): \($o.permissionDecisionReason? // "no reason given" | tostring | .[0:90])")}
      else empty end
  else empty end
JQ

# All events of one session, slurped: the split and the counts, as one object.
read -r -d '' SPLIT <<'JQ'
def iso: if . == null then null else (floor | todate) end;
def n: . // 0;
# `git commit`, `git -C <dir> push`: the subcommand after git's own options, as the command was written.
# The time a list of [from, to] spans covers, a stretch that several of them share counted once.
def covered: sort | reduce .[] as $i ({to: null, sum: 0};
  if .to == null or $i[0] >= .to then .sum += ($i[1] - $i[0]) | .to = $i[1]
  elif $i[1] > .to then .sum += ($i[1] - .to) | .to = $i[1] else . end) | .sum;
def ran($sub): test("(^|[;&|(\\s])git(\\s+-[Cc]\\s+\\S+)*\\s+" + $sub + "(\\s|$)");
(map(select(.k == "z")) | length) as $copies
| map(select(.k != "z")) | sort_by(.t)
| if length == 0 then {session: $session, events: 0, copies: $copies}
  else
    . as $all
    | reduce .[] as $e (
        {prev: $all[0].t, mode: "idle", pending: {}, useAt: {}, startAt: {}, call: {}, ok: {}, usage: {},
         s: {model: 0, tools: 0, asked: 0, compaction: 0, idleMax: 0, idleOther: 0, interrupted: 0},
         prompts: {max: 0, other: 0, unknown: 0}, decisions: {}, clicks: {count: 0, timed: 0, waitSeconds: 0}, ownQuestions: 0,
         denials: {}, stopHookRuns: 0, compactions: [], versions: {}, gaps: [], waits: [], askedBy: {}, causes: {}};
        if $e.k == "b" and .mode == "idle" then .
        else
          ($e.t - .prev) as $d
          | (if $e.k == "b" then "interrupted"
             elif .mode != "idle" then .mode
             elif $e.k == "h" then "tools"
             elif $e.k != "p" then "model"
             elif $e.human then "idleMax" else "idleOther" end) as $bucket
          | (if $e.k == "c" then ([($e.ms | n) / 1000, $d] | min) else 0 end) as $compacting
          | .s.compaction += $compacting
          | .s[$bucket] += ($d - $compacting)
          | .prev = $e.t
          | if $e.v then .versions[$e.v] = true else . end
          | if $e.k == "p" then
              # A prompt that arrives while a call is open (a task notification, a message typed in the turn) closes no call.
              .mode = (if (.pending | length) > 0 then "tools" else "model" end)
              | if $e.human then .prompts.max += 1 elif $e.human == false then .prompts.other += 1 else .prompts.unknown += 1 end
            elif $e.k == "x" or $e.k == "b" then .mode = "idle" | .pending = {}
            elif $e.k == "a" then
              reduce $e.use[] as $u (.; .pending[$u.id] = true | .useAt[$u.id] = $e.t | .call[$u.id] = {name: $u.name, cmd: $u.cmd})
              | (if $e.u and $e.id then .usage[$e.id] = $e.u else . end)
              | .mode = (if (.pending | length) > 0 then "tools" elif $e.stop == "end_turn" then "idle" else "model" end)
            elif $e.k == "s" then .startAt[$e.id] = $e.t
            elif $e.k == "r" then
              reduce $e.res[] as $r (.;
                del(.pending[$r.id]) | .ok[$r.id] = ($r.err | not)
                | .decisions[if $e.src then "\($e.dec // "decision not recorded") by \($e.src)" else "not recorded" end] += 1
                | if ($e.src // "" | startswith("user")) then
                    # A question the agent put to Max itself is no permission question.
                    (if .call[$r.id].name == "AskUserQuestion" then .ownQuestions += 1
                     else .clicks.count += 1
                       # Who asked: a hook that said so, a rule of the app for the tool, or nothing the transcript names.
                       | .causes[.askedBy[$r.id] // (if $e.why == "rule:mcpServerPolicy" then "a rule of the app for this tool" else "not recorded" end)] += 1
                     end)
                    | if .startAt[$r.id] and .useAt[$r.id] then
                        # Kept as a span of time: two questions open at once share their wait, so the spans are
                        # laid over each other at the end and never added up one by one.
                        (.call[$r.id].name != "AskUserQuestion") as $permission
                        | .waits += [[.useAt[$r.id], ([.startAt[$r.id], .useAt[$r.id]] | max), $permission]]
                        | (if $permission then .clicks.timed += 1 else . end)
                      else . end
                  elif .startAt[$r.id] and .useAt[$r.id] then .gaps += [[.startAt[$r.id] - .useAt[$r.id], 0] | max]
                  else . end
                | if $e.src == "hook" and $e.dec == "reject" then
                    .denials[$r.text | (capture("hook error: (?<g>[^:(]{1,40})").g? // "unnamed") | sub("\\s+$"; "")] += 1
                  else . end)
              | .mode = (if (.pending | length) > 0 then "tools" else "model" end)
            elif $e.k == "c" then .compactions += [{trigger: $e.trigger, pre: $e.pre, post: $e.post, ms: $e.ms}]
            elif $e.k == "h" then .stopHookRuns += 1
            elif $e.k == "q" then .askedBy[$e.id] = $e.by
            else . end
        end)
    | . as $r
    | [$r.call | to_entries[] | select($r.ok[.key] == true) | .value] as $done
    | [$r.usage[] | .ctx | n] as $context
    | ($r.gaps | sort) as $gaps
    # The answers were waited for while a call was open, so their time comes out of the tool time and no other.
    | ([($r.waits | covered), $r.s.tools] | min) as $asked
    | {session: $session, events: ($all | length), versions: ($r.versions | keys),
       from: ($all[0].t | iso), to: ($all[-1].t | iso),
       seconds: ($r.s + {asked: $asked, tools: ($r.s.tools - $asked), wall: ($all[-1].t - $all[0].t)}),
       prompts: $r.prompts, decisions: $r.decisions,
       clicks: ($r.clicks + {waitSeconds: ([$r.waits[] | select(.[2])] | covered)}), causes: $r.causes,
       ownQuestions: $r.ownQuestions, denials: $r.denials,
       stopHookRuns: $r.stopHookRuns, compactions: $r.compactions,
       startMs: (if ($gaps | length) == 0 then null
                 else $gaps | {calls: length, median: (.[length / 2 | floor] * 1000 | round), p90: (.[length * 0.9 | floor] * 1000 | round)} end),
       context: {calls: ($context | length), peak: ($context | max)},
       tokens: (if ($r.usage | length) == 0 then null
                else {input: ([$r.usage[].i | n] | add), output: ([$r.usage[].o | n] | add),
                      cacheRead: ([$r.usage[].cr | n] | add), cacheWrite: ([$r.usage[].cw | n] | add)} end),
       steps: {edits: ([$done[] | select(.name | IN("Edit", "Write", "MultiEdit", "NotebookEdit"))] | length),
               commits: ([$done[] | select(.name == "Bash" and (.cmd | ran("commit")))] | length),
               pushes: ([$done[] | select(.name == "Bash" and (.cmd | ran("push")))] | length),
               prs: ([$done[] | select(.name == "Bash" and (.cmd | test("(^|[;&|(\\s])gh\\s+pr\\s+create(\\s|$)")))] | length),
               agents: ([$done[] | select(.name | IN("Agent", "Task"))] | length)}}
  end
JQ

# The objects of every session, slurped: one block of text each, and a sum when there are several.
read -r -d '' TEXT <<'JQ'
# Text from a transcript or a file name, with every control character escaped.
def shown: tostring | tojson | .[1:-1] | gsub("[\\x{80}-\\x{9f}]"; "?");
def hms: if . == null then "not recorded"
  else (. + 0.5 | floor) as $s
  | if $s >= 3600 then "\($s / 3600 | floor)h \(($s % 3600) / 60 | floor)m"
    elif $s >= 60 then "\($s / 60 | floor)m \($s % 60)s" else "\($s)s" end end;
def num: if . == null then "not recorded" else tostring end;
def row($label; $value): "  \($label + " " * 34 | .[0:34])\($value)";
def times:
  row("in all"; .wall | hms), row("waiting on the model"; .model | hms),
  row("tools, their hooks, their agents"; .tools | hms), row("Max's answers to questions"; .asked | hms),
  row("compacting"; .compaction | hms), row("idle before a prompt of Max's"; .idleMax | hms),
  row("idle before another prompt"; .idleOther | hms), row("closed or restarted in a turn"; .interrupted | hms);
def clicks: "\(.count) answered by Max" + (if .count == 0 then ""
  else ", \(.timed) of them timed at \(.waitSeconds | hms) in all" + (if .count > .timed then ", \(.count - .timed) not timed" else "" end) end);
# Who asked each permission question, the most frequent first: one row each.
def asked_by: to_entries | sort_by(-.value, .key)[] | row("  asked by"; "\(.value)  \(.key | shown)");
def block:
  if .events == 0 then "session \(.session | shown)\n  " + (if (.copies // 0) > 0
      then "only copies of entries from another transcript of this run: counted there"
      else "no entry this script reads: nothing recorded" end)
  else
    "session \(.session | shown)",
    row("Claude Code"; .versions | if length == 0 then "not recorded" else map(shown) | join(", ") end),
    row("from, to"; "\(.from), \(.to)"),
    (.seconds | times),
    row("compactions"; (.compactions | length | tostring) + " completed"
      + (.compactions | if length == 0 then ""
         else ": " + (group_by(.trigger) | map("\(length) \(.[0].trigger // "trigger not recorded" | shown)") | join(", "))
           + ", largest from \(max_by(.pre // 0) | "\(.pre | num) to \(.post | num)") tokens" end)),
    row("prompts"; .prompts | "\(.max) of Max's, \(.other) others, \(.unknown) of an origin not recorded"),
    row("permission decisions"; .decisions | if length == 0 then "not recorded" else to_entries | map("\(.value) \(.key | shown)") | join(", ") end),
    row("permission questions"; .clicks | clicks),
    (.causes // {} | asked_by),
    row("questions the agent asked Max"; .ownQuestions | tostring),
    row("from a call to its start"; .startMs | if . == null then "not recorded"
      else "median \(.median) ms, 9 in 10 within \(.p90) ms, over \(.calls) calls nobody was asked about" end),
    row("calls a hook denied"; .denials | if length == 0 then "0" else to_entries | map("\(.value) \(.key | shown)") | join(", ") end),
    row("stop hook runs"; .stopHookRuns | tostring),
    row("context per model call"; if .context.calls == 0 then "not recorded" else "peak \(.context.peak) tokens over \(.context.calls) calls" end),
    row("tokens, agents left out"; .tokens | if . == null then "not recorded" else "input \(.input), output \(.output), cache read \(.cacheRead), cache write \(.cacheWrite)" end),
    row("steps that ran"; .steps | "\(.edits) edits, \(.commits) commits, \(.pushes) pushes, \(.prs) pull requests opened, \(.agents) agents")
  end;
def total:
  map(select(.events > 0)) as $s
  | "all \($s | length) sessions with entries",
    ({wall: 0, model: 0, tools: 0, asked: 0, compaction: 0, idleMax: 0, idleOther: 0, interrupted: 0}
     | with_entries(.key as $k | .value = ([$s[].seconds[$k]] | add // 0)) | times),
    row("compactions"; "\([$s[].compactions | length] | add // 0) completed"),
    row("prompts"; "\([$s[].prompts.max] | add // 0) of Max's, \([$s[].prompts.other] | add // 0) others, \([$s[].prompts.unknown] | add // 0) of an origin not recorded"),
    row("permission questions"; {count: ([$s[].clicks.count] | add // 0), timed: ([$s[].clicks.timed] | add // 0), waitSeconds: ([$s[].clicks.waitSeconds] | add // 0)} | clicks),
    (reduce ($s[].causes // {} | to_entries[]) as $c ({}; .[$c.key] += $c.value) | asked_by),
    row("questions the agent asked Max"; [$s[].ownQuestions] | add // 0 | tostring),
    row("calls a hook denied"; [$s[].denials | add // 0] | add // 0 | tostring),
    row("stop hook runs"; [$s[].stopHookRuns] | add // 0 | tostring);
(.[] | block, ""), (if length > 1 then total else empty end)
JQ

rc=0
OUT=""
# The sessions whose transcripts are read in this run, by name: an entry one of them wrote counts in its own file only.
# A transcript that cannot be read is not among them, so its entries still count where a copy stands.
GIVEN=$(for file in "$@"; do [ -r "$file" ] && [ ! -d "$file" ] || continue; name=${file##*/}; printf '%s\0' "${name%.jsonl}"; done \
  | jq -Rsc 'split("\u0000") | map(select(. != "") | {(.): true}) | add // {}') || GIVEN='{}'
for file in "$@"; do
  if [ ! -r "$file" ] || [ -d "$file" ]; then
    printf 'session-replay: cannot read %s\n' "$(printf '%s' "$file" | jq -Rrs 'tojson | .[1:-1] | gsub("[\\x{80}-\\x{9f}]"; "?")')" >&3
    rc=1
    continue
  fi
  name=${file##*/}
  if one=$(set -o pipefail; jq -cR --arg own "${name%.jsonl}" --argjson given "$GIVEN" "$EVENTS" "$file" | jq -cs --arg session "${name%.jsonl}" "$SPLIT"); then
    OUT="$OUT$one
"
  else
    printf 'session-replay: could not replay %s\n' "$(printf '%s' "$file" | jq -Rrs 'tojson | .[1:-1] | gsub("[\\x{80}-\\x{9f}]"; "?")')" >&3
    rc=1
  fi
done
[ -n "$OUT" ] || exit "$rc"
if [ -n "$JSON" ]; then printf '%s' "$OUT"; else printf '%s' "$OUT" | jq -rs "$TEXT" || rc=1; fi
exit "$rc"
