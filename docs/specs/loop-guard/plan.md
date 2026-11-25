# Implementation Plan: A loop guard for subagents

Status: approved
Spec: ./spec.md

## Overview

One new hook script with two modes, wired for every tool on three events, and one new test file. The check mode denies a subagent's call when its history ends in a cycle. The record mode adds each completed call to the history. Nothing else in the plugin changes behaviour.

## Architecture Decisions

- One script, `claude/plugins/kitsune/scripts/loop-guard.sh`, called as `loop-guard.sh check` on PreToolUse and `loop-guard.sh record` on PostToolUse and PostToolUseFailure. `track-tests.sh start` is the precedent for a mode argument.
- The first thing either mode does after reading stdin is leave when the input holds no agent id. Do it with a shell pattern match on the raw input, before sourcing a helper or starting jq. An empty agent id counts as none.
- Markers come from `scripts/_markers.sh`: `mk_init "$INPUT"` sets `MK_DIR` to `<absolute git dir>/ranger`, and it is empty outside a repo. Do not use `mk_write` for the history: it adds fields and replaces the file instead of appending.
- Hashes come from `git hash-object --stdin`. No `shasum` or `sha256sum`, which differ between macOS and Git Bash on Windows.
- The call hash is over the tool name, a newline, and `tool_input` printed by `jq -S -c`. The check computes it and, when it allows, writes it to `$MK_DIR/loop-call-<tool_use_id>` (the id reduced to `[A-Za-z0-9_-]`). `track-tests.sh start` and its `test-start-<id>` note are the precedent. The record reads and removes that note, and computes the hash from its own `tool_input` only when the note is missing. When that fails too, the call gets a hash of its own from the tool call id, so the completed call still enters the history (R39).
- The result hash is over `tool_response` printed by `jq -S -c` on PostToolUse, after the keys `durationMs` and `totalDurationMs` are deleted at every depth (`walk`, R28). No other key is deleted (R38). On PostToolUseFailure the hash is over the `error` as a JSON string (`jq -c`, so every character is kept and escaped), with an error that is empty or only whitespace replaced by a fixed marker. The text is hashed as it is: nothing in it is replaced or removed (R8).
- The record leaves without writing when `error` starts with the guard's own reason. Give the reason a fixed opening, `Loop guard:`, and match on that.
- No pass over the result text. An earlier build replaced durations, clock times and dates with a fixed word, and four reviews each found a value it read as a time by mistake. The call hash drops the input's `description` for `Bash` only. `blob_hash` prints nothing for empty input. The record checks each jq step by its exit status apart from its output: empty error text is recorded as the hash of a fixed marker (R35), and a result the guard could not read is recorded as a hash of the tool call id, so it is unique to its call (R36). A report of a call that succeeded with no `tool_response` field counts as such a result, and a `tool_response` of `null` is a result like any other. `TaskOutput` is recorded but never denied (R37).
- The history file is `$MK_DIR/loop-<agent id>.hist`, the agent id reduced to `[A-Za-z0-9_-]`. Append-only, one line per completed call, newest last: the call hash and the result hash separated by one space, written with one `printf ... >>`. The record never reads the file, so two records at once lose nothing. The file is not cut. R20 removes it a day after the agent's last call.
- Cycle detection is one awk program over the last nine lines (`tail -n 9`): for a length of one, then two, then three, the last three blocks of that length are equal as text. The call to deny is the one whose hash equals the call hash of the line that many places from the end. If any of those nine lines is not two hex hashes of 40 or of 64 digits each (a repo with SHA-256 object ids prints 64), the check empties the file and allows (R23).
- A deny is `{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"..."}}` on stdout, then `exit 0`. Never `exit 2`: it discards the JSON.

## Hook input, as documented and as measured

- Every hook input has `session_id`, `transcript_path`, `cwd`, `hook_event_name`. A call from a subagent also has `agent_id` and `agent_type`. Measured on a Bash PreToolUse from a subagent.
- PreToolUse adds `tool_name`, `tool_input`, `tool_use_id`.
- PostToolUse adds `tool_name`, `tool_input`, `tool_use_id`, `tool_response`.
- PostToolUseFailure adds `tool_name`, `tool_input`, `tool_use_id`, `error` (a string, for Bash it starts with `Exit code N`), `is_interrupt`.
- A Bash command that exits non-zero fires PostToolUseFailure, not PostToolUse.
- A matcher of `"*"`, `""` or no matcher matches every tool. The existing entries in `hooks/hooks.json` show which spelling this plugin uses for an event without a matcher.
- Hooks that match one event run in parallel.

## Task List

### Phase 1: The cycle of one

## Task 1: Record a call and deny the fourth same one

**Description:** Create the script with both modes and the test file with its helpers. After three same calls with the same result, the fourth is denied. A call with no agent id is ignored.

**Acceptance criteria:**
- [ ] R1: three `record` runs of the same call and result, then `check` of that call prints a deny
- [ ] R4: after those three, `check` of a different call prints nothing
- [ ] R5 and R6: the same four inputs without `agent_id` print nothing and create no file in the markers folder
- [ ] R7: three same calls with three different results, then `check` prints nothing
- [ ] R11: three `record` runs with `hook_event_name` PostToolUseFailure and the same `error`, then `check` prints a deny
- [ ] R13: `check` twice in a row both deny, and the history file is unchanged between them
- [ ] R30: a check and a record with the same `tool_use_id` but a different `tool_input` in the record, three times, then a check of the first input denies
- [ ] R31: three records with ids no check ever saw, then a check denies
- [ ] R24: every run exits 0, and a deny parses with `jq -e '.hookSpecificOutput.permissionDecision == "deny"'`

**Verification:**
- [ ] `bash claude/plugins/kitsune/tests/loop-guard.test.sh`
- [ ] `shellcheck -S warning claude/plugins/kitsune/scripts/loop-guard.sh`

**Consumes:** `_markers.sh` (`mk_init`, `MK_DIR`, `_j`).
**Produces:** `loop-guard.sh check|record`, the history file shape above, and in the test file the helpers `check <agent> <tool> <input json>`, `record <agent> <tool> <input json> <response json>`, `fail <agent> <tool> <input json> <error text>`, each returning `allow` or `deny` for a check the way `stop()` does in `tests/verify-gate.test.sh`. Every helper sets a `tool_use_id`. A `ran` helper does a check and a record with one id, as `ran()` does there.

**Dependencies:** None

**Files likely touched:**
- `claude/plugins/kitsune/scripts/loop-guard.sh` (new)
- `claude/plugins/kitsune/tests/loop-guard.test.sh` (new, set up like `tests/verify-gate.test.sh`: a temp folder, a git repo in it, `GIT_CONFIG_GLOBAL=/dev/null`, a pass and fail counter, one `ok` line per requirement with its number in the name)

**Estimated scope:** Small

### Phase 2: Longer cycles and their end

## Task 2: Cycles of two and three, and what ends them

**Acceptance criteria:**
- [ ] R2: the pair A, B recorded three times, then `check` A denies and `check` B allows
- [ ] R3: the triple A, B, C recorded three times, then `check` A denies
- [ ] R2, the other case: the pair recorded three times where one round has a different result for B, then `check` A allows
- [ ] R12: after a deny, one `record` of a different call, then `check` of the denied call allows
- [ ] R29: after a deny, a failure record of the same call whose `error` is the deny's own reason, then `check` still denies
- [ ] R14: agent one records the call twice and agent two once, then `check` for either allows
- [ ] R15: after twelve records the history file holds twelve lines. A line of another shape ten lines back is not read, nine lines back it is. Two records started together gain two lines, twenty times
- [ ] R12 with parallel records: A, A, then A and X at once, then `check` A allows in either order, ten times

**Verification:** as Task 1.

**Consumes:** the helpers of Task 1.
**Dependencies:** Task 1

**Estimated scope:** Small

## Task 3: What counts as the same result

**Acceptance criteria:**
- [ ] R8: three equal result texts make a cycle, on a success and on a failure, also when the text holds a time, a newline and a colour code
- [ ] R9: results `1 failed in 1.2s`, `1 failed in 3.4s`, `1 failed in 0.9s` do not make a cycle, and neither do results that differ only in `12:01:07` against `12:03:44`, or only in `2026-11-24` against `2026-11-25`, on a success and on a failure
- [ ] R10, sizes: results `120M`, `300M`, `120M` do not make a cycle
- [ ] R33 and the fix rounds: a quoted `Loop guard:` mid-text, differing descriptions, a jq wrapper that fails only for the result step, an empty error text, and four `TaskOutput` calls
- [ ] R23: a history of 64-digit hashes is read like one of 40-digit hashes
- [ ] R39: with a jq that fails for the call, three records give three lines with three different call hashes, and such a record after a cycle of A lets A through again
- [ ] R36, no result field: three result reports without `tool_response` do not make a cycle, three with `null` do
- [ ] R38: responses that differ only in `duration`, in `durationSeconds` one level down, or in `DurationMs` do not make a cycle
- [ ] R28: responses `{"durationMs":12,"result":"x"}`, `{"durationMs":40,"result":"x"}` and `{"durationMs":7,"result":"x"}` make a cycle, also with the field one level down. Responses that differ in `result` do not
- [ ] R10: results `3 of 10 done`, `4 of 10 done`, `5 of 10 done` do not make a cycle, and neither do `1 failed` and `2 failed`

**Verification:** as Task 1.

**Dependencies:** Task 1

**Estimated scope:** Small

### Checkpoint: Core
- [ ] The test file is green and shellcheck is clean

### Phase 3: Reason, state, errors

## Task 4: The reason and what the state holds

**Acceptance criteria:**
- [ ] R16: the reason holds `Loop guard`, the tool name, and the words `three times`
- [ ] R17: the reason names changing the call, changing something first, and recording a blocker
- [ ] R18: the reason says to wait inside one command with a bound
- [ ] R19: after records whose input holds the word `hunter2` and whose response holds `s3cret-out`, neither word is in any file under the markers folder
- [ ] R32: a `loop-call-*` note with a modification time 25 hours back is gone after the next check or record, and one 23 hours back is kept
- [ ] R20: a history file with a modification time 25 hours back is gone after the next `record` by another agent, and one 23 hours back is kept. Set the time with `touch -t`, which works on macOS and in Git Bash

**Dependencies:** Task 1

**Estimated scope:** Small

## Task 5: Allow on its own errors

**Acceptance criteria:**
- [ ] R21: with `cwd` set to a temp folder that is not a repo, three records and a check print nothing and exit 0
- [ ] R22: stdin `not json` with either mode prints nothing and exits 0. The agent id check must not let the literal text `"agent_id"` inside broken input crash a later step
- [ ] R23: a history file holding `{}`, then one holding `garbage`, then three records and a check: the check denies, so the history started again (the check emptied the file)

**Dependencies:** Task 1

**Estimated scope:** Small

### Phase 4: Wiring and docs

## Task 6: Wire it and document it

**Acceptance criteria:**
- [ ] R25: `hooks/hooks.json` has a PreToolUse entry that matches every tool and runs `loop-guard.sh check`, timeout 5
- [ ] R26: a PostToolUse entry that matches every tool and runs `loop-guard.sh record`, timeout 5
- [ ] R27: a PostToolUseFailure entry that matches every tool and runs `loop-guard.sh record`, timeout 5
- [ ] The test file asserts all three with `jq` over `hooks/hooks.json`
- [ ] `test.sh` runs the new test file, next to the verify gate's
- [ ] `AGENTS.md` lists the new test command under Commands
- [ ] The hook table in the root `README.md` has a row for the guard: its events, and one sentence on what it denies
- [ ] The plugin version in `.claude-plugin/plugin.json` goes up by one minor step, as the last feature commits did

**Verification:**
- [ ] `bash test.sh`
- [ ] `claude plugin validate claude/plugins/kitsune` and `claude plugin validate .`

**Dependencies:** Tasks 1 to 5

**Files likely touched:**
- `claude/plugins/kitsune/hooks/hooks.json`
- `test.sh`, `AGENTS.md`, `README.md`
- `claude/plugins/kitsune/.claude-plugin/plugin.json`

**Estimated scope:** Medium

### Checkpoint: Complete
- [ ] `bash test.sh` green
- [ ] Every requirement R1 to R39 has a test line that names it (R34 is removed)

## Review Focus

- **A wait that the guard would break.** Read `agents/shipper.md` and `agents/verifier.md`: where either tells the agent to repeat a status call, R18's advice must be something that agent can follow. A person would lose a pipeline run to a deny at the last stage.
- **A result that never repeats.** Output with a random id, a temp path or a port makes each result different, so the guard never fires. That is a miss, not a defect, but it must not be reported as coverage.
- **The early exit.** A main session must not start jq or git. Check the script's first lines, not only the test's output.
- **The exit code on every path.** A `set -e`, a failing `mv` or a missing `jq` must not turn into a non-zero exit, which the engine could read as a block without a reason.
- **Secrets in state.** Only hashes are written. No `set -x`, no debug file, no input echoed to stderr.

## Risks and Mitigations

| Risk | Impact | Mitigation |
|---|---|---|
| The guard denies a legitimate repeat in an unattended run | High | A cycle needs exact repetition with the same results, and any other call ends it. The reason tells the agent how to go on |
| `agent_id` is missing on the inputs after a call | Medium | The guard then never denies. The spec's Acceptance names how the first real run shows it |
| The branch in flight for the pane also changes `plugin.json` and `README.md` | Low | A merge conflict on the version line and one table. Whichever PR merges second rebases |
| A tool's result holds a value that changes on every call | Low | The guard never fires for that tool. The engine's two timing fields are dropped. A time in the text is a miss, named in the spec |
| Two record runs race on one file | Low | The record only appends one short line, so no update is lost. Two results that arrive together are in the order they were written |
| The history file grows with the run | Low | One line of 82 bytes per call. R20 removes it a day after the agent's last call |

## Open Questions

None.
