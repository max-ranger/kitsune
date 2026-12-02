# Spec: silent failures and repeats become visible

Status: approved
Intent: ./intent.md

## Requirements

### Run records

- R1 Every script the plugin's hook wiring names leaves a run record each time it starts, before it reads its input. The record is one file per script name in the kitsune state folder, and its modification time is the start.
- R2 The state folder is `~/.claude/kitsune`. `KITSUNE_STATE` names another folder.
- R3 Writing a run record starts no process when the folder exists.
- R4 Writing a run record prints nothing and never changes the script's output or exit code, also when the folder cannot be created or written.
- R5 Every hook command in the wiring names a script file that exists.
- R6 Every test suite that runs a hook script points `KITSUNE_STATE` at a folder of its own, so a test run never leaves a record in the real state folder.

### The warning at a session start

- R7 The project context hook counts each SessionStart event (a start, a resume, a clear or a compaction) as a session start in the state folder, with one append write, and keeps at least the newest 200. It cuts the file to its newest 200 only once it holds more than 400.
- R8 An event looks muted when the newest run record among the scripts wired to that event and to no other event is older than 7 days, and at least 5 session starts were counted after it. A session start here is every SessionStart event: a start, a resume, a clear or a compaction.
- R9 When none of those scripts has a run record, the first session start ever counted stands in for the last run in R8. It is kept in its own file in the state folder, written once and never rewritten while it holds a whole number. A file that is empty or holds anything else counts as missing and is seeded again.
- R43 An event that has no script wired to it alone is not judged.
- R44 The SessionStart event being counted, whether a start, a resume, a clear or a compaction, is itself one of the starts in R8.
- R10 For each event that looks muted, the project context hook adds one line to its message. The line names the event, the day of the last run or that there was none, and the number of SessionStart events since, labelled as session starts, resumes or compactions.
- R11 The events judged are SessionStart, UserPromptSubmit, PreToolUse and Stop.
- R12 PostToolUse, PostToolUseFailure, SubagentStart and PreCompact are never judged, because a week without them is normal.
- R13 The project context hook's own script is left out when SessionStart is judged.
- R14 With no event muted, the hook's message is the same as without this feature.
- R15 When the wiring file or the state folder cannot be read, the hook's message is the same as without this feature.
- R56 When `KITSUNE_INNER` is set, as in a nested model call, the project context hook counts no session start and writes no `first-start` file.
- R57 When `KITSUNE_INNER` is set, the project context hook adds no warning line, so its message is the same as without this feature.

### Repeated corrections

- R16 The extract may mark a fact as a correction: Max corrected the assistant, or repeated an instruction it had not followed. A fact counts as a correction only when its `correction` field is exactly `true` and its basis is `max`.
- R17 When the triage judges a correction as `repeats` and names the note that already says it, the retain counts one repeat for that note: the count and the day of the last repeat, in the brain's state folder. One fact counts at most one repeat per note in a run.
- R18 The named note counts only when it is one of the notes the retain gave the triage for that fact, compared exactly. Otherwise nothing is counted and the run's log says why.
- R19 A correction with the verdict `unrelated`, `changes` or `ends` counts no repeat.
- R20 A fact that is not a correction counts no repeat, whatever its verdict.
- R21 A repeat never adds or changes a line in a note.
- R22 The run's log line lists a note once for each repeat counted for it in that run, so a note two corrections repeated is listed twice.
- R23 A repeats file that is missing or not a JSON object is treated as empty. An entry whose count is not a number is ignored.
- R24 The short retain before a compaction counts nothing. The mark travels with the queued fact, and the next full run counts it.
- R46 A `repeats` verdict for a correction that has no `path`, or a `path` that is not text, counts no repeat. The run's log names it with the reason, and the pane's state does not count it as an error, because the model left something out and no write was refused.

### The brief

- R25 The brief lists the `me/` notes with a repeat count first, the highest count first, and among equal counts the one repeated last.
- R26 After those it lists the other `me/` notes, the one changed last first.
- R27 A note with a repeat count shows the count and the day of the last repeat in its heading.
- R54 A repeat count is the whole part of the number in the repeats file, so a count of `1.0` reads `1 time` and `2.7` reads `2 times`.
- R55 A number below 1 is no repeat count: the note is listed by R26 with a plain heading.
- R28 The budgets stay: 900 characters per note, 2,800 for the `me/` notes together, 8,000 for the brief.
- R29 Without a repeats file every `me/` note is listed by R26.
- R30 A repeat counted for a note outside `me/`, or for a note that is no longer there, changes nothing in the brief.

### Checked retain writes

- R31 An observation line is one line of the form `- [category] text`, where the category is lowercase letters, digits and hyphens and starts with a letter. After the category the line holds only letters, marks, numbers, punctuation, symbols and spaces, and the text starts with one that is not a space. The text must be valid UTF-8, else it has no observation lines. A U+FFFD replacement character counts as a sign of text that was not valid UTF-8, so a line holding it is not an observation line.
- R32 An `append` is applied only when every non-empty line of its content is an observation line. Lines that are empty or hold only ASCII whitespace are removed first.
- R33 A `find_replace` is applied only when its `find` is exactly one observation line and that line is a whole line of the note.
- R34 A `find_replace` is applied only when its `content` is text. Only the empty text removes the line. Any other content must hold exactly one observation line once the lines that are empty or hold only ASCII whitespace are removed, so a content of only blank or ASCII whitespace lines is refused.
- R35 An operation that fails R32, R33, R34, R45, R47, R48, R49, R50, R52 or R58 is not applied. The run's log names it with the reason, and the pane's state counts it as an error.
- R36 A `write` of a new note is checked as before this feature.
- R37 A `write` to a note that exists still becomes an `append` of its observation lines.
- R45 An `append` or a `find_replace` whose `content` or `find` holds any character R31 does not name is not applied, by R32 to R34, with their reasons. The run's log names it and the pane's state counts it as an error. A `write` to a note that exists leaves out each line with such a character and still appends the others.
- R47 A `find_replace` is applied only when its `find` is contained in exactly one line of the note. Otherwise the run's log names it with the reason `find matches more than one line of the note`, and the pane's state counts it as an error.
- R48 A `find_replace` whose `content` or `find` is not text is refused. A missing value, `null`, `true`, `false`, a number, a list and an object are not text. The run's log names it with the reason `content is not text` or `find is not text`.
- R49 An `append` whose `content` is not text is refused, with the reason `content is not text` in the run's log. A `write` keeps its own handling.
- R50 An `append` or a `find_replace` whose `content` or `find` holds U+0000 is not applied, by R32 to R34, with their reasons. The run's log names it and the pane's state counts it as an error.
- R51 A `write` to a note that exists leaves out a line holding U+0000 and still appends the others. The line is left out whole, never appended with the U+0000 removed.
- R52 An operation whose `op` or `path` holds a control character, a format character, an unassigned, private-use or surrogate character, a line or paragraph separator or U+FFFD is not applied. The run's log names it with the reason `op or path holds a control character`, and the pane's state counts it as an error.
- R53 Whether an operation passes R31 to R34, R45 and R47 to R52 is decided on the decoded JSON value of the operation, before any part of it is put into a shell variable. A value the shell would change (a U+0000 dropped, a trailing line feed cut) is judged as the JSON holds it.
- R58 An `append`, a `find_replace` or a `write` is applied only when its `path` is a writable space, one slash, and a file name made of lowercase letters, digits, hyphens and underscores followed by `.md`. Any other path is not applied. A file name with another character, a backslash among them, or a file name of only dots gets the reason `not a note path in a writable space` in the run's log, and the pane's state counts it as an error.

### Files that are not plain files

- R59 A run record path that exists and is not a plain file (a named pipe, a symbolic link, a dangling link, a folder, a device) gets no write. The script's output and exit code are the same as with a plain file there.
- R60 When `starts` or `first-start` in the state folder exists and is not a plain file, the project context hook returns at once, its message is the same as without this feature, and the file is left in place.
- R61 A repeats file that exists and is not a plain file is treated as missing by the brief: it returns at once and lists the `me/` notes by R26.
- R62 A repeats file that exists and is not a plain file makes the retain return at once, count no repeat, log an empty `repeated` list and leave the file in place.

### Text

- R38 The retro's report names each case where the evidence asks for something a rule already says: the rule file and the quoted evidence. Such a case opens no PR and does not count toward the three changes.
- R39 The consolidate pass does not settle a contradiction between two observations by itself. It shows Max both lines with their notes, marks the newer one as its recommendation, and applies what he picks.
- R40 The consolidate pass handles duplicates and observations in the wrong note as before this feature.
- R41 The brain skill's status names up to five notes with the most repeats, or says there are none.
- R42 The template of the `me` space says what the brief carries: the notes Max had to repeat, then the newest, up to the budget.

## Design

Run records. One shared helper, sourced by every wired script as its first step, writes the script's own name as a file under `ran/` in the state folder. It uses shell builtins only. The record is keyed by script, because a script does not know which event started it without parsing its input.

The warning. The project context hook is the one hook that runs at every session start on every machine, with or without the brain. It reads the wiring, groups the scripts by event, drops every script wired to more than one event, and compares the newest record per event with the counted starts. A script wired to several events would make a muted event look alive, so only scripts that belong to one event speak for it. A single script that is missing is caught before a merge by the test for R5, so the warning only has to catch a whole event going quiet. A script that runs and silently does nothing is out of reach of a run record.

Repeats. The retain already asks the triage for a verdict per fact and already gives it the candidate notes. The count binds to those two things: the fact's own mark from the extract, and a path the retain supplied itself. The counter is a JSON object in the brain's state folder:

```json
{"me/short-answers.md": {"n": 3, "last": "2026-12-01"}}
```

It is state, not knowledge. Losing it puts the brief back to newest first.

Checked writes. The check names what may pass and drops everything else. It runs in `jq` on the decoded JSON value, because the shell drops U+0000 and cuts trailing line feeds, and a check on the shell's copy judged a different text than the one the answer held. `find` must be a whole line of the note, so a `find_replace` removes or replaces exactly one observation.

The mod and the hook wiring are unchanged.

## Constraint mapping

| Constraint (from intent) | How the design satisfies it |
|---|---|
| No warning when nothing is wrong | Only events that fire in every working session are judged (R11, R12). A warning needs 7 days and 5 counted starts (R8), and a fresh install counts from its first start (R9). Scripts wired to several events speak for none (R8). Test runs never write real records (R6). |
| No slower hooks | The record is a builtin write, no process (R3). The check runs once per session start, not per tool call. |
| No noise in the brain | A repeat is a counter in the state folder and never a note line (R17, R21). |
| No longer brief | The warning is in the project context message and only when an event is muted (R10, R14). The brief keeps its budgets (R28). |
| Hooks exit 0 on every path | R4, R15, R23, R59 to R62. |
| A model's answer is type-checked | R16, R18, R23, R31 to R34, R45, R47 to R53, R58. |
| Notes are written only through `bm` | The feature adds no note write. The checks run before the existing `bm` calls. |
| Brain content never enters git | The repeats file and the run records live outside git. Tests use a throwaway brain. |

## Out of scope

- Native git hooks for the secret scan and the push check. A feature of its own.
- A phrase table for corrections. The retain's extract covers it.
- A filter for instruction-shaped facts. The retain reads no tool results.
- An interval and declared effects for playbooks. No playbook runs on a schedule today.
- A warning for a single dead script, or for a script that runs and does nothing.
- A decay of repeat counts.
- Any change to the mod or the pane.

## Areas of concern

- The triage may copy `find` loosely. An operation whose `find` is not a whole line of the note worked before as a substring replace and is dropped now. The drop is logged and counted, so the pane shows it. If drops appear in real runs, the triage prompt is the place to fix it, not the check.
- A repeat count only rises. A note Max repeated once keeps its place ahead of newer notes. Max accepted this cost.
- A week of sessions without one Bash or edit call would make PreToolUse look muted. This does not match how the machine is used, and the line says how many starts it counted.
- How many `repeats` verdicts are corrections is unknown until the mark exists.
- The run records are per script name. Two scripts with the same file name in different folders would share one record. The plugin has one scripts folder.

## Open questions

None.

## Acceptance

Every requirement is proven at the hook script seam: a script is run with synthetic input against a throwaway state folder and a throwaway brain, and its output and files are read.

- R1 to R4, R7 to R15, R43, R44, R56 and R57: a new suite for the run records and the warning. It runs wired scripts with `KITSUNE_STATE` set and reads `ran/`. It runs the project context hook against a fixture wiring file and records with set modification times, one case per requirement: muted, not muted by age, not muted by starts, no record at all, an unjudged event, a script wired to two events, the hook's own script, an event with no script of its own, an unreadable wiring file, an unwritable state folder, and a state that would warn run with `KITSUNE_INNER=1`. R3 is proven by running the helper with a `PATH` that holds only stand-ins for the usual commands, each of which leaves a marker when it is started, and reading that no marker was left.
- R59, R60: the same suite, with a named pipe, a symbolic link and a dangling link as the record, and a named pipe as `starts`, as `first-start` and a link as `starts`. Each run is bounded, so a hang fails its case and not the suite.
- R61, R62: the brain suite, with a named pipe as the repeats file, each run bounded.
- R5: the same suite checks every command in the real wiring file.
- R6: the same suite checks that every test file sets `KITSUNE_STATE`.
- R16 to R24, R31 to R37, R45 to R53, R58: the brain suite, with the fake `claude` answering the extract and the triage. One case per requirement, read from the repeats file, the notes, the retain log and the pane's state. For R31 and R45: an `append` holding NEL (U+0085), one holding U+2028, one holding U+2029, one holding a tab, one holding a vertical tab and one holding a carriage return, a `find_replace` whose content holds U+2028 or a carriage return, and a `write` to an existing note with one line holding NEL or a carriage return, each dropped with its reason or left out. One `append` with umlauts, an emoji and a non-breaking space passes. For R32: an `append` with a line of spaces between two observation lines appends both. For R47: a note with `- [gotcha] x` and `- [gotcha] x y` and the `find` `- [gotcha] x`. For R48: a `find` of `null`, a number, `true`, `false`, a list, an object, and one missing, each refused, and the empty `find`, refused as `find_replace without find`. For R50 and R53: U+0000 in a `find_replace` content, in an `append` content, and in a `find` that would be a line of the note once the U+0000 is removed, each dropped with its reason. For R51: a `write` to an existing note with one line holding U+0000, that line left out and the others appended. For R52: a line break in `op` and one in `path`, each dropped with its reason. For R31: an `append` holding U+FFFD, dropped. For R22: two corrections that repeat one note, listed twice. For R58: a path with a backslash and a file name of only dots, each dropped, and an ordinary path that passes.
- R25 to R30, R54, R55: the brain suite, running the brief against notes with set modification times and a written repeats file.
- R38 to R42: the changed text is read by the reviewer against `references/writing-for-baseline-delta.md`. R42 is also checked by the brain suite's schema validation, which still passes.
- The whole of `bash test.sh` passes, and `claude plugin validate` passes for the plugin and the marketplace on both engines.
