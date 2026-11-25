# Spec: A loop guard for subagents

Status: approved
Intent: ./intent.md

## Requirements

Words used below. A call is a tool name with its input, and two calls are the same when both are equal. A result is what the tool returned, or the error text of a call that failed. A completed call is a call together with its result. An agent's history is its completed calls, in the order their results arrived. A cycle of length one, two or three is a block of that many completed calls that the history ends in three times in a row, with the same calls and the same results each time. The next call of a cycle is the first call of its block.

### What is denied

- R1 A call from a subagent is denied when its history ends in a cycle of length one and the call is the next call of that cycle.
- R2 A call from a subagent is denied when its history ends in a cycle of length two and the call is the next call of that cycle.
- R3 A call from a subagent is denied when its history ends in a cycle of length three and the call is the next call of that cycle.
- R37 A call to the tool `TaskOutput`, a blocking wait on a background task, is never denied, however often it repeats. It is recorded like any other call, so it ends a cycle of other calls.
- R4 A call that is not the next call of a cycle is allowed, also while the history ends in a cycle.
- R5 A call with no agent id, which is a call from a main session, is allowed however often it repeats.
- R6 A call with no agent id leaves no state behind.

### What counts as the same result

- R33 Two `Bash` calls that differ only in the description the agent gives for them are the same call. For any other tool the description is part of the call, since for a tool of an MCP server it can be the content.
- R7 Three same calls in a row whose results differ are not a cycle, and the fourth is allowed.
- R8 Two results are the same only when their text is equal, character for character. The exceptions are R28, for the two fields it names, and R35, for error text that is empty or only whitespace. The guard does not read the text for times.
- R9 Two results that differ only in a duration, a clock time or a date in their text are different results, on a success and on a failure alike.
- R10 Two results that differ in any number in their text are different results. A size such as `120M` against `300M` is one of them.
- R28 Two results that differ only in `durationMs` or `totalDurationMs`, the two fields in which the engine reports how long a call took, are the same result, at any depth of the response.
- R38 Any other field counts, also one whose name contains the word duration or spells one of the two in another case. Two results that differ only in such a field are different results.
- R11 A call that failed enters the history with its error text as the result, so three same failures in a row are a cycle.
- R35 A call that failed with error text that is empty or only whitespace (or none) enters the history with a fixed marker as its result. It ends a cycle of other calls, and three same such failures in a row are a cycle.
- R36 A result the guard cannot read, because a step that reads it fails or because the report of a call that succeeded holds no `tool_response` field, enters the history as a result that belongs to that call alone. It ends a cycle and never equals another result. A result that is `null` is a result like any other.
- R39 A completed call whose call the guard cannot read enters the history as a call that belongs to it alone. It ends a cycle and is never the next call of one.

### How a cycle ends

- R12 A completed call that breaks the repetition ends the cycle, and the call that was denied is allowed again.
- R13 A denied call does not enter the history, so the same call stays denied until another call completes.
- R29 A failure report whose text starts with the guard's own deny is not recorded. If the engine reports a denied call as a failure, the deny must not end the cycle it answers.
- R14 Each agent has its own history. The same calls made by two agents never add up.
- R15 The guard looks at the last nine completed calls of an agent and at nothing older. Two calls recorded at the same moment both enter the history.

### One call, checked and recorded

- R30 The record of a result is matched to the check of the same tool call by the call's id. A call whose input is reported differently before and after it ran is still one call.
- R31 A record with no earlier check for its id is still recorded, with the call taken from the record's own input.

### What the agent is told

- R16 The deny reason names the loop guard and the tool, and says that the same call, or the same round of calls, came back with the same result three times in a row.
- R17 The deny reason names the ways forward: change the call, change something first, or record a blocker and go on to the next step.
- R18 The deny reason says that an agent waiting for something to change should wait inside one command with a bound, and not repeat the call.

### State and safety

- R19 The state holds hashes only. No tool input and no result text is written anywhere.
- R20 The state of an agent that made no call for more than a day is removed the next time the guard writes.
- R32 The note of a check whose call never reported a result is removed after a day.
- R21 In a folder that is not in a git repository the guard allows and prints nothing.
- R22 On input that is not JSON the guard allows and prints nothing.
- R23 When any of the last nine lines of an agent's history is not two hex hashes of 40 or of 64 digits each, the guard allows and starts that agent's history again (the file is emptied).
- R24 Every path of the guard exits 0, and a deny is one JSON object on stdout.

### Wiring

- R25 The guard checks every tool call before it runs, whatever the tool.
- R26 The guard records every tool call that succeeded, whatever the tool.
- R27 The guard records every tool call that failed, whatever the tool.

## Design

One script with two modes, the way the test tracker has a start mode. The check mode runs before a tool call and is the only one that can deny. The record mode runs after a call, on success and on failure, and adds the completed call to the agent's history.

Both modes leave at once when the hook input carries no agent id, before any other program is started. That is the whole cost in a main session.

A call is hashed once, in the check, from the tool name and the input with its keys sorted, without the description of a `Bash` call. The check leaves that hash in a note named after the tool call's id, the way the test tracker notes a start, and the record picks it up and removes it. A check that denies leaves no note. A result is hashed from the tool's response, or from the error text, after the fields `durationMs` and `totalDurationMs` are dropped. Every other field and the text itself are hashed as they are. An earlier design replaced times in the text by a fixed word, and it read a size, an id and a line and column as times, each of them a deny for real work. The hash comes from git, which every gate already needs, so no new program is required and the result is the same on macOS and Windows.

The history of an agent is one file in the markers folder of the repo the session works in, named after the agent id reduced to letters, digits, dashes and underscores. It is append-only: the record adds one line per completed call with one short `printf ... >>`, and never reads the file. An append of one short line is one write, so two records at the same moment both keep their line. The file is not cut. Its size is bounded by the agent's run, and R20 removes it a day after the agent's last call. The markers folder is per worktree and is never committed.

The check reads the last nine lines of the history and looks for a cycle of length one, then two, then three. Nothing else in the history matters, so an edit, a read or any other call between two repeats means there is no cycle.

A call that another gate denies is not the guard's business. If the engine reports such a deny as a failure, it counts like any failed call, so an agent that retries a refused commit three times is told to stop.

No log of its own. During a pipeline run the mod already appends every denial to the run log and shows the last ones in the pane.

```text
<hash of the call> <hash of the result>
<hash of the call> <hash of the result>
```

## Constraint mapping

| Constraint (from intent) | How the design satisfies it |
|---|---|
| Never denies in a main session | R5 and R6: no agent id means no check and no state |
| A deny must not stop real work | A cycle needs three exact repeats in a row with the same results (R1 to R4, R7 to R10). Any other completed call ends it (R12). The reason names the way forward (R16 to R18) |
| No model call, no noticeable latency | Shell, jq and git only. A main session pays one process start per event and nothing more |
| No chore for Max | No queue, no switch, no log to read. State removes itself (R20) |
| Allows on every error of its own | R21 to R24 |

## Out of scope

- Main sessions.
- The builder's rule that three failed attempts end a step, where the attempts have edits between them. It stays prose in the agent file.
- A reminder that warns before the deny.
- A switch that turns the guard off.
- A log of its own, and anything in the pane beyond what the mod already shows for a denial.
- Changes to the agent files, except the verifier's wait for a booting app (step 6), which names a bounded loop inside one command.

## Areas of concern

- An agent that polls is denied on its fourth identical poll with an unchanged result. The shipper and the verifier are the agents that wait. R18 tells them what to do instead. The reviewer should read both agent files for a wait that this would break.
- An agent can end a cycle with any other call and then repeat. The guard stops mechanical repetition, not an agent that works around it.
- An agent can issue tool calls in parallel. Two record runs then append to the same file. No update is lost, and the order of two results that arrive together is the order they were written.
- A stuck call whose output carries a time is not caught: most failing test runs print how long they took, so their results never repeat. A miss that never denies anything. Max chose it on 2026-11-25 over a rule that reads the text for times.
- A `TaskOutput` call that does not block is exempt from the deny like one that does. A miss that never denies anything.
- The order between the record of one call and the check of the next is not documented and could not be confirmed. If a record lands late, the check sees a shorter history. Usually that allows. In one case it denies a call that ran: A, A, A, then X whose record lands late, and the next A is denied although X ran. Accepted.
- The hash length comes from the folder the hook process runs in, not from the repo the session works in. A session that works across a SHA-1 and a SHA-256 repo can write a line with one hash of each length, and R23 then empties the history. A miss, never a deny.
- The check and the record each take their repo from their own input's working folder. A call whose folder changes between the two leaves its note in one repo and its history line in the other. The note goes after a day. A miss, never a deny.
- A large tool result is hashed whole, so the record's cost grows with the size of the output.
- Result shapes were read from session transcripts, not from hook input: a web fetch carries `durationMs`, an agent call carries `totalDurationMs` and ids that differ on every call, a command carries no timing field. Search tools were not in the sample. A tool whose result holds some other value that changes on every call, a timing field under another name included, is never seen as repeating. That is a miss, not a deny.
- The agent id is documented as a field of every hook input, and it was measured on a call before it runs. It was not measured on the inputs after a call. If it is missing there, the guard records nothing and never denies. See Acceptance.

## Open questions

None.

## Acceptance

The seam is the guard's script, fed the hook input Claude Code sends, in a throwaway git repository. That is the seam every other gate is proven at. One test file covers R1 to R24, R28 to R33 and R35 to R39, each with the requirement's number in the test's name: a deny path and an allow path for R1 to R4, a set of equal results that makes a cycle for R8, sets that must not count as the same for R7, R9, R10 and R38, and both for R28. R34 is removed and its number is not used again.

R25 to R27 are proven by reading the hook wiring in the same test file, and by `claude plugin validate` for the plugin and for the marketplace.

`bash test.sh` is green, and `shellcheck -S warning` is clean for the new script.

Not proven by the build: that a real subagent's hook inputs after a call carry the agent id. A nested model call in a test must switch the plugin's hooks off, so the test cannot see them. The first pipeline run after the merge proves it: a state file for the builder appears in the markers folder of the repo it built in.
