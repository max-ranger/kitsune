# Plan: the pipeline starts one send-back by itself

Status: approved
Spec: ./spec.md

`P` is `claude/plugins/kitsune`. The names (first run, own send-back, comment send-back, decision finding, open at the ship, item, the section, the section script) are the spec's.

## Fixed words

Code, tests and text agree on these. Do not vary them.

| What | The words |
|---|---|
| The line of a first run's shipper brief | `Own send-back follows: yes` and `Own send-back follows: no` |
| The line of the own send-back's shipper brief | `This is the own send-back` |
| The key in the run state file | `ownSendBack`, the value `true`, or the key absent |
| The words in the pane and the band | `own send-back` |
| The section's heading | `## Open findings` |
| The two marker lines of the section | `<!-- open-findings:start -->` and `<!-- open-findings:end -->` |
| The line of the shipper's brief when nothing was changed | `No round changed a file` |
| The script's reason when it refuses a text | `pr-open-findings: the text of PR <n> has a section without a clean pair of marker lines, nothing changed` |
| The section's text with nothing open | `None.` |
| The section script's lines on stdout | `pr-open-findings: PR <n>, section replaced`, `pr-open-findings: PR <n>, section added`, `pr-open-findings: PR <n>, section unchanged` |
| Its usage line on stderr | `usage: pr-open-findings.sh <pr number> <section file>` |
| The new section of the pipeline skill | `## The own send-back` |

## Files to change

- `P/scripts/pr-open-findings.sh`, new: the section script (R62 to R71, R96, R113).
- `P/tests/own-send-back.test.sh`, new: the section script against a stub `gh`, and the wiring checks.
- `test.sh` and `AGENTS.md`: the new test file is run and listed (R94).
- `P/agents/shipper.md`: the section of a first run, a decision finding as an action item, the own send-back's commit and reply, and an own send-back with no file changed.
- `P/skills/pipeline/SKILL.md`: the description, the state key, the brief line, the rewrite of the section, the new section, the rules and the report.
- `P/references/catalogue.md`: written anew by `bash P/scripts/catalogue.sh`, never by hand.
- `P/types/index.d.ts`, `P/hooks/register.tsx`, `P/hooks/kitsune.test.tsx`: the key reaches a run, and the title rows draw the words.
- `README.md`, `P/README.md`: the records (R89 to R93).
- `P/.claude-plugin/plugin.json`: version 4.16.0 (R95).

## Sentences that must stay as they are

Two wiring suites quote sentences word for word: `P/tests/vendor-gstack.test.sh` and `P/tests/vendor-pstack.test.sh`. A quoted sentence is never reworded. A new sentence goes after it.

- In `P/skills/pipeline/SKILL.md` at `e7d8ed2` they quote parts of lines 29, 30, 34, 48, 55, 78, 83, 101 and 109, and the rows of the readers table, lines 38 to 46. Lines 4, 13, 19, 32, 64, 85 to 94, 99 and 107 are quoted by no suite.
- In `README.md` the gstack suite quotes sentences of lines 39, 98, 99, 102 and 155. In line 98 it is the words on the one full pass by two reviewers, the verifier and the readers. In line 99 it is parts of the entries for the reviewer, the builder, the verifier and the retro. The shipper's entry in line 99 is not quoted.
- In `AGENTS.md` it quotes the command line of its own suite and two sentences of the gotchas. In `test.sh` it quotes its own `run` line.
- `P/agents/shipper.md` and `P/README.md` are quoted by no suite.

Run both suites after every step that touches the pipeline skill, `README.md`, `AGENTS.md` or `test.sh`.

## Order

1. **The section script and its tests.**
   - Requirements: R62 to R71, R94, R96, R113.
   - Consumes: nothing.
   - Produces: `bash P/scripts/pr-open-findings.sh <pr number> <section file>`, with the exit codes 0, 1 and 2 and the lines of the table above.
   - The script reads the text with `gh pr view <n> --json body --template '{{.body}}'` straight into a file in a folder `mktemp -d` made under `$TMPDIR`. It never takes the text through `$(...)`, which drops line breaks at the end. `--jq .body` would add a line break at every run, so it is not used. The template form was tried on pull request 104: it prints the text as GitHub stores it, which ends in one line break.
   - The script counts the lines that are exactly the start marker, exactly the end marker and exactly `## Open findings`, each with or without a CR at its end. With one start marker, one end marker and the start before the end, the lines from the start marker through the end marker are replaced. With none of the three, the new block and one empty line go above the first line of the text. Anything else is refused with exit 1 and the reason line of the table, and no edit is made. The heading is no anchor.
   - The new block is the start marker line, the heading, an empty line, the file's text, an empty line and the end marker line, each line ending in LF. A file whose text does not end in a line break gets one.
   - The new text goes to a second file. When `cmp -s` finds both files equal, no edit is made. Otherwise `gh pr edit <n> --body-file <new file>` writes it. The real `gh pr edit` prints the pull request's URL on stdout, so the script sends that stdout to `/dev/null`: its own line is the only one on stdout (R71).
   - `gh`'s stderr passes through. The script's own reason lines are `pr-open-findings: could not read the text of PR <n>`, `pr-open-findings: could not write the text of PR <n>` and the one for a refused text in the table above.
   - A section file with a line that is exactly the start marker or the end marker, with or without a CR at its end, is a wrong call (R113). `grep` checks it, reads the file from stdin so that no file name is taken as an option, and only its "no such line" lets the call go on.
   - The arguments are checked before any call of `gh`. The folder `mktemp -d` made is removed on every exit.
   - Start it as the other scripts start: `#!/bin/bash`, a comment block that says what it does, how to call it and what its exit codes mean, then `set -u`. It passes `shellcheck -S warning`.
   - The test file starts as `P/tests/cleanup-containers.test.sh` does: a stub on `PATH`, a `check` helper, counts at the end and exit 1 on a failure. The stub `gh` appends its arguments to a calls file. For `pr view` it prints a text file byte for byte, or fails when a marker file exists. For `pr edit` it copies the file after `--body-file` to a file the test reads and prints `https://github.com/o/r/pull/7` on stdout, or fails when another marker file exists. One check compares the logged view call with `pr view 7 --json body --template {{.body}}`, and one the edit call with `pr edit 7 --body-file` and its file. The case for R71 compares the script's whole stdout with the one expected line.
   - Add `run bash $P/tests/own-send-back.test.sh` to `test.sh` after the tree-snapshot line, and a line for it to the Commands block of `AGENTS.md` in the same place, with a comment that says what it covers. Both get a wiring check in the new test file.

2. **The shipper.**
   - Requirements: R17, R28, R29, R31 to R38, R41 to R44, R97, R101, R103, R112, R119, R144, R161, R162, R173.
   - Consumes: the lines `Own send-back follows: yes`, `Own send-back follows: no`, `This is the own send-back` and `No round changed a file`.
   - Produces: the sentences the wiring checks of this step pin.
   - **The paragraph that starts "Send-back mode"**: new sentences at its end. With the line `No round changed a file` in the brief, make no commit and push nothing, say in the reply that no file was changed, and write the rest of the reply as it stands (R29). When `git status --porcelain` prints anything in that case, stop and report it, and commit nothing (R103). The orchestrator decides that no file was changed, never the shipper: a clean tree is also what a shipper leaves that committed and was lost. The brief then holds no verify report, and the "Not verified" list says that no check ran (R112). After the sentence on the reply with its marker line: write the reply's file outside the repo, in the session scratchpad or the temp folder, never in the working tree (R119).
   - **A new paragraph for the own send-back**, right after it. It holds when the brief has the line `This is the own send-back`. The commit subject is `fix(<scope>): <what the fix changed, in a few words>`, as in `fix(pipeline): the reply names what stopped the run`, and never a list of finding numbers (R31). The reply's first line says that the pipeline started this send-back by itself for the findings the pull request named as open. With no comment of Max's in the brief it says that Max asked for none of it (R32). With comments in the brief it says how many of his comments it took up, in place of those words (R33). A comment that asks for no change is answered in the reply and counts among them (R17). The section `Open findings` follows that first line (R34). A finding the brief marks as settled by a comment of Max's is named in the reply with that comment, and not under `Open findings` (R18). No sentence of the reply asks Max whether the pipeline should fix a finding (R38).
   - **The paragraph that starts "Open findings, in both modes"**:
     - The section of a first run starts with the start marker line and ends with the end marker line, both written out (R97). A reply has no marker lines.
     - The sentence that a comment on the PR starts the next fix no longer ends the section in every case. In a first run it depends on the brief's line. With `Own send-back follows: yes` the section ends with one sentence that the pipeline starts one send-back by itself for the findings above that wait on no decision of Max's, and that this section then says what is still open (R41). With `Own send-back follows: no`, and with a brief that has no such line, it ends with the sentence on the comment (R42, R43). In a reply the sentence on the comment stands whenever a finding is open (R36).
     - A finding the brief marks as a decision finding is named as an action item, in the section of a first run and in the reply of an own send-back: the call, the pipeline's pick, what it changes for Max, the evidence and the risk, as the brief gives them (R35, R44). A finding the brief gives as an action item is written as the brief gives it, in every reply (R101).
     - The sentence "In send-back mode the reply starts with the same section." gets the words that in an own send-back the section comes after the reply's first line (R34).
     - The last sentence, on a brief that lists none, keeps its rule for the body of a first run's PR and for a reply (R37), and gets one sentence after it: the section that the pipeline rewrites at the top of the PR text after a send-back is none of the shipper's work. What the brief says on a PR text that was not read, on carried findings that are not known, on the next comment or on what a comment asked for and was not done, stands in the reply as given, also when nothing is open (R144, R173). So does each answer to a comment that the brief gives (R162), and the paragraph on send-back mode asks for that answer in the reply (R161).

3. **The pipeline skill.**
   - Requirements: R1 to R30, R33 to R35, R39, R40, R44 to R61, R72 to R79, R87, R88, R98 to R102, R104 to R112, R114 to R118, R120 to R143, R145 to R160, R163, R164, R166 to R172, R174 to R184.
   - Consumes: the fixed words, the script as `bash ${CLAUDE_PLUGIN_ROOT}/scripts/pr-open-findings.sh <PR number> <file>`.
   - Produces: the section `## The own send-back`, the sentences the wiring checks pin, and the catalogue row.
   - Before the first edit read `P/references/guidance-levels.md` and `P/references/writing-for-baseline-delta.md`, as the builder's own file says for guidance text.
   - **Description** (line 4): one sentence after "and ends in a published PR or a report.": a first run that ships with findings named as open then starts one send-back by itself for those that wait on no decision of Max's. The description stays under `description: >-` on one line of its own. Then run `bash P/scripts/catalogue.sh`.
   - **Item 5 of "Before the first stage"** (line 19): the list of keys gets `"ownSendBack"`. One sentence says that the key is `true` only in the state of an own send-back, and that it stays in the file after that run ended, until a comment send-back or a new first run writes the file (R73). The definition of `briefThrough` gets one clause: a first run that goes on to an own send-back sets it to the time the PR was created (R20).
   - **Stage 5, Ship** (line 32): one sentence that in a first run with open findings the brief also has the line `Own send-back follows: yes` or `Own send-back follows: no`, as the section on the own send-back decides it, and that the brief marks each decision finding and gives its parts (R40, R44).
   - **The `Checked` paragraph** (line 83): after its last sentence, one sentence that the `Checked` section of an own send-back also says that the pipeline started this send-back by itself (R39). A fix round is checked when both agents of its fix check reported with their contract lines. Each checked round has one `Fix check` line, and each other fix round has a line that names it as not checked (R120), with the reason that it changed no file when it got no fix check because its snapshot ids are equal (R122). A send-back has no `Reviewed once` line (R123). A first run keeps it when its first pass is complete, which means that the code part, the spec part and the verifier each reported with their contract lines, whether or not every reader did (R124). A first run whose first pass is not complete has no such line and says in that place that the first pass was not complete (R126). An own send-back that ended before item 6 wrote its state has no `Checked` section of its own, and the final report carries the first run's section alone (R127). A send-back says that it checked its own fix rounds when it ran one and each was checked, that it checked only those with a `Fix check` line when some were and some were not (R121), and that it checked no fix round when none was (R125). When no round of an own send-back changed a file, also when no shipper started, the section says that no round changed a file and that nothing was checked, in place of those words and of every line on a fix round (R111).
   - **Send-back, the paragraph before step 1** (line 87): after the sentence on `stages`, `started` and `fixRounds`, one sentence that a comment send-back writes the file without `ownSendBack` and removes one that is there (R74).
   - **Send-back, step 2** (line 90), new sentences at its end, for a comment send-back, and its brief is the comments that are items (R145): before its first fix round it runs one `gh api graphql` command that checks who wrote the PR text, and only exit 0 with the one line `true` passes (R131 to R136). A call that exits with another code than 0 is run once more (R150). One that exits 0 or that a gate denies is not (R151, R152). The skill has the command on one line, in the form that was tried. Only then does it read the section, with `gh pr view <n> --json body --jq .body`, the lines between the two marker lines. The findings those lines name are the carried findings, and the sentences that name no finding are none (R98). A text without a section has none. A carried finding is no item unless a comment of the brief asks for its fix (R99). When the check did not pass, there is no carried finding, no agent of the run reads the section, and every brief says so (R137). Each comment that asks for a change is an item, also one that only points at the change, wherever what it points at is written, with no list of places (R145, R174), and whoever wrote it, also someone outside the repository (R183). The one exception is a comment that another person wrote on this pull request. Step 1 keeps it from the run, by a sentence that stays as it is (R184). Two parts of an ask are left out: what the run could take only from PR text that it did not read (R175), and what a comment points at and the run finds nowhere (R176). The findings under a heading `## Open findings` without a clean pair of marker lines count as text the run did not read, and every other part of the text stays read (R182). One that asks for no change is no item (R169), and the shipper's brief gives the reply's answer to each comment that is no item (R148). An ask for the fix of the open findings, or of one of them, takes in the carried findings and what an earlier reply, `rulings.md` or the comment's own words name of them, and nothing else (R177), also when no carried finding is known (R141). What is left out is not done, and the shipper's brief says so for the reply and the report says it too (R178). A comment of whose ask nothing is left is no item (R181). With no item no fix round runs, the run goes to its ship with the line `No round changed a file` (R146), and the check and the read still run (R147). An own send-back runs no such check (R143). The read of the text is run once more after an exit code other than 0 that no gate caused (R163, R164). With no fix round in a comment send-back, the other stages stay `todo` (R159).
   - **Send-back, step 1**: one sentence that with no fix round `briefThrough` is written before the ship (R158).
   - **Send-back, the paragraph on stops**: a comment send-back whose shipper stopped on a changed file still replies, holds what the shipper's brief gave for the reply, names no uncommitted fix and sets `stage` to `stopped` (R154 to R157). The reply that the run writes itself on the other three stops of a comment send-back holds the answers and the sentences that steps 2 and 4 have a reply give in the state of the run (R179, R180).
   - **Send-back, step 4** (line 92), new sentences at its end, for every send-back that ships: after the shipper has reported, rewrite the section `Open findings` at the top of the PR text. Write its text with the Write tool to a file in the session scratchpad and run `bash ${CLAUDE_PLUGIN_ROOT}/scripts/pr-open-findings.sh <PR number> <file>` (R45), which replaces the block between the marker lines and nothing else. The text is `None.` when nothing is open (R46). Otherwise it is one line per open finding as the reply names them, and the sentence that a comment on the PR starts the next fix (R47). After a comment send-back it has no sentence on an own send-back (R49). A comment send-back with no item ships with no commit and no push (R149), and the final report of a run whose check did not pass never says that the PR names none (R153). Neither does that of a run that does not know the carried findings, and it says so (R171, R172). After the line `false`, and with a section that was read and has no clean pair of marker lines, every reply and the report say that a comment starts the next fix when it names the change in its own words, with the reason (R166, R170). After a failed read, with something of a comment's ask not done as step 2 says, they say that a new comment starts it (R167), and no other case gets either sentence (R168). A PR text without the section gets one, also when it then holds `None.` (R50), unless the rewrite is left out. In a comment send-back a carried finding is still open at the ship but for the two exceptions of R100. The open findings of the brief and of the section are the carried ones still open, as the section named them, and what its own checks left open, and an action item is written as it stands (R101). Carried findings that are not known, because the text could not be read or has no clean pair of marker lines, mean no rewrite, and the reply and the report say so (R102). When the check of step 2 did not pass, a comment send-back leaves the rewrite out too, also when the text has no section (R138). Its open findings are then what its own checks left open, and the reply and the report say that the run did not read the text for open findings and did not rewrite a section, and that the text may name findings the reply does not (R142), with one reason for `false` (R139) and one for any other end of the command (R140). The sentence with the counts goes after a comment send-back (R49), a comment settles a finding as item 7 says (R100), and the carried findings are in the brief also when the table ships with nothing open (R114). A script that is denied or exits with another code than 0 undoes nothing: the push and the reply stay, and the report names the denial, or the code and what the script printed (R52).
   - **The new section `## The own send-back`**, between the Send-back section and "Rules that hold the whole run". It says, in this order:
     1. What it is: a first run that ships with a finding open goes on, in the same turn, with one send-back for it, and asks Max nothing. One, and no send-back starts another, also when it ends with findings open (R1, R4, R5).
     2. Who may start it: read the run state file. Only a run whose first stage entry is `build` and whose file has no `ownSendBack` may (R13). A run that shipped with nothing open, or stopped with no PR, starts none (R2, R3).
     3. Before the ship: sort the open findings. A decision finding is one of the three cases of R6, word for word as the spec lists them, the example included. It is no item (R7). With at least one finding that is no decision finding the shipper's brief gets `Own send-back follows: yes`, else `Own send-back follows: no`, and then no send-back starts (R8, R40). The brief marks each decision finding and gives the call, the pipeline's pick, what it changes for Max, the evidence and the risk (R44).
     4. After the shipper's report: write `stage` as `done`, `pr` and `prNumber`, as for any shipped run.
     5. The checks, in this order (R9 to R12, R15, R20). The first is one call: `gh pr view <n> --json state,createdAt --jq '.state, .createdAt'`. A call that fails is run once more, here and at every later read of the state. Two failures, a first line that is not `OPEN` or a second line that is no time end the own send-back with nothing written to the PR. With `OPEN` and the time, `briefThrough` is written, set to that time, and nothing else in the file changes. Then `git status --porcelain` prints nothing, the fetch, the fast-forward and the count of the Send-back section pass, and the repo and the login of step 1 are read. The fetch, each of these `gh` calls and each read of the comments in item 6 is run once more when it fails, before it counts as failed (R118). A check that fails ends the own send-back before it began: go to item 12. `stage`, `started` and `stages` stay as the ship left them, and `stage` is not `stopped`, because the first run shipped. The Send-back section's line that `/kitsune:pipeline <feature>` runs the send-back once `gh` answers is not said here, because a send-back by hand takes comments only.
     6. The comments, then the state (R14, R17, R19, R21, R72, R108): take the time, then read Max's comments as step 1 says. A read that fails ends the own send-back before it began. Only then write the send-back's state, with `ownSendBack` set to `true` and `started` set to the time taken before the read. `briefThrough` is raised to the newest comment time when a comment was found and kept when none was. No comment found does not end this run. Once the brief is known, one line in chat: the PR's URL, the count of open findings, and for how many of them the own send-back runs (R75).
     7. The brief (R16 to R18, R22, R104, R106). Each comment that asks for a change is a `Blocking` item. One that asks for no change is no item: the reply answers it, and it counts in the reply's first line. Every finding open at the ship that is no decision finding is an item, with `Blocking` or `Nit`, its file, its line and its report. Where a comment speaks against a finding, the comment holds: the finding is no item and is not open afterwards, and the reply names it with that comment. The sentence says when a comment speaks against a finding, with the spec's example. A decision finding whose decision a comment makes is an item through that comment. The brief of the first fix round is the items: step 2's words on the comments as the whole brief hold for a comment send-back. With no item left no fix round runs, and the run goes to its ship with the line `No round changed a file` in the shipper's brief.
     8. The rounds: the bound of any run (R23). Every fix round is narrow, the first one included, in the words stage 3 uses for a narrow round (R24). Each fix check runs as step 3 of the Send-back section says (R25). A round whose two snapshot ids are equal changed no file: no fix check, no further round, the ship (R30), or the stop when the fix check before it said `COMMANDS: fail` (R107). A round without ids counts as one that changed a file.
     9. Before every start of the shipper, also the one after a review-gate deny: read the PR's state again, in two tries. Not `OPEN`, or not readable: push nothing, write nothing to the PR, set `stage` to `stopped`. The report says which state it has or that it could not be read, that the section still announces the own send-back, and, when a round changed a file, that the checked fix sits uncommitted, that the mod's cleanup and retro wait for a clean tree, and that Max commits and pushes the fix by hand or discards it (R26, R27, R59, R60).
     10. The ship: the shipper in send-back mode with the line `This is the own send-back` in its brief, the items, each comment of Max's that was read and how many there were, each finding a comment settled with that comment, the open findings as they are now with each decision finding marked and given as item 3 says, the verify report of each fix check and the `Checked` section (R28). With no fix check, the open findings are every item, a comment that asks for a change included (R110). After a nit round, a `Blocking` item that the second fix check left open is one of them too (R128). When no round changed a file, the brief also has the line `No round changed a file` (R29), holds no verify report and says so (R112).
     11. After the shipper's report: rewrite the section as step 4 of the Send-back section says. After the own send-back its text ends, after `None.` too, with one more sentence that holds three counts: the findings open at the ship, how many of them the own send-back took up, and how many of those it closed. When a comment settled a finding, a fourth count says how many (R48).
     12. An end without a ship (R53 to R61, R105, R129, R130). The item lists its ends: a failed check of item 5 after its first call or a failed read of the comments, a stop the Send-back section has after a fix round or the stop of item 8, a shipper that reports no push though a round changed a file, and a shipper that stopped on a changed file though its brief has the line `No round changed a file`. A PR that is not `OPEN`, or whose state could not be read, is none of them: nothing is written, and the report says that the section still announces the own send-back. When the section announced the own send-back, the PR gets one reply and one rewrite of the section, by the script call of step 4, and both only while the PR's state is `OPEN`. An end before a fix round rests on the read of item 5. One after a fix round, or after the shipper was started, reads the state again, in two tries. The reply goes through `gh pr comment <n> --body-file <file>`, names the reason and has the marker as its last line. Its text is written to a file in the session scratchpad, never in the repo (R115). Before the state was written it says that the pipeline had announced one send-back by itself and that it did not start, after it that the pipeline had started this send-back by itself and that it ended without a ship. Where the Send-back section already replies on that stop, that reply is this one, with those words added, and no second reply follows. When `git status --porcelain` prints nothing at that stop, the reply leaves out that section's words on an uncommitted fix (R130). For a rejected push it names the fix as a local commit origin lacks. The section's text is the findings open at the ship as the first run named them, because the pushed code still has them, one sentence with the reason, and one sentence that says what has to hold before a comment on the PR starts the next fix. That is a clean tree after an end that left files changed or a tree that was not clean, branches that agree after a failed fetch or fast-forward or a local commit origin lacks, as a rejected push leaves one, and a `gh` that answers after a repo, a login or comments that could not be read. When none of these applies, nothing has to hold, and the sentence says that a comment on the PR starts the next fix (R129). An end after the state was written sets `stage` to `stopped` (R109). An end after comments were read sets `briefThrough` back to the time the PR was created, and the reply and the report name each such comment as taken up and not shipped. A reply or a rewrite that is denied or fails is named in the report.
   - **Rules that hold the whole run** (line 99): after the sentence "An open finding is never a reason to stop and wait for Max.", two sentences: a first run then goes on with the own send-back for the findings that wait on no decision of Max's, one and no more, and no send-back starts another.
   - **The report** (line 107), new sentences at its end: a comment send-back that shipped with no fix round because no comment was an item says that no verify run ran (R160). A first run that starts the own send-back writes its one line in chat when that send-back starts and its report once, after the own send-back ended (R76). That report also names what was open at the ship, that the pipeline started one send-back by itself, how many findings it took up and closed, and what is open now. It carries the `Checked` section and the stage reports of both runs, the first run's first (R77). When findings were open and no own send-back started, or it ended without a ship, it names the reason (R78). No sentence of the report asks Max whether the pipeline should fix a finding. A decision finding is an action item with the pipeline's pick (R79), written as that action item and not again among the blockers when a fix round recorded it as a blocker (R116). The report also names how many findings a comment settled (R117).

4. **The mod.**
   - Requirements: R80 to R86.
   - Consumes: the key `ownSendBack` of the run state file.
   - Produces: `ownSendBack` on `Run` in `P/types/index.d.ts`, and the words in the title rows.
   - Before the first edit read `P/references/pstack/skills/typescript-best-practices/SKILL.md` and `references/patterns.md` in its folder.
   - `PipelineFile` in `P/hooks/register.tsx` and `Run` in `P/types/index.d.ts` get the optional field. In `sync`, the run built from the file has the field when the file's value is `true` and lacks it otherwise, so it follows the file at every sync.
   - The words are one constant. They stand first in the `meta` list of the band's title row and in both `meta` lists of the run card's title row, the one of a live run and the one of an ended run.
   - Nothing else in the mod changes. `MAX_SEND_BACKS`, `watchOne` and the sentence it submits stay as they are. `MAX_SEND_BACKS` has no comment today. It gets one above it: it counts the send-backs the mod submits for a comment, and a send-back a run starts itself is none of them.
   - Tests in `P/hooks/kitsune.test.tsx`, placed after the test "after three send-backs a comment gets a toast and no run, and the merge is still seen" for the first two and after "a live send-back draws four steps in the band" for the others. The first two follow this order, which a throwaway test before the build used: `setup`, then `start`, then `$.turn.start` for the main turn, then a `kitsune:shipper` Agent call, then the file at `done` with `prNumber` 7. Do not use the helper that starts a session after that point: `session.start` sets the mod to idle, and the mod would then submit inside the turn.
     - One test for R80, R81 and R82. Inside the main turn the file changes to a new `started` at 12:00, `fix` as its first entry, `ownSendBack: true` and a `briefThrough` of 11:25, and a `kitsune:builder` Agent call follows. A comment of Max's from 12:01 arrives. After two minutes nothing was submitted. The file says `done`, the turn completes, and after two minutes one send-back sentence was submitted. Two more comments start two more. A fourth comment gets the toast on three send-backs and no run.
     - One test for R83. The same start, with a `briefThrough` of 12:01 in the own send-back's file and the same comment from 12:01. The turn completes, and after four minutes nothing was submitted.
     - One test for R84 and R85: a live run whose file has `ownSendBack: true` shows `own send-back` in the card's title row on the terminal and on the desktop, and in the band's title row. The same run ended (`stage` is `done`) shows the words in the card's title row too.
     - One test for R86: the same files without the key show no such words in any of those rows.
   - The throwaway test ran on a copy of the mod at `e7d8ed2`, with the count 0 during the own send-back and 1 after the comment's send-back. So the first test passes on `main`'s mod code: it pins what must not happen, and it fails when a later change counts the own send-back.
   - Run `claude plugin test P` and `claude plugin validate P`. Then run both on the desktop app's own engine, with the line `AGENTS.md` gives, written into a script in the session scratchpad.

5. **The records.**
   - Requirements: R89 to R93, R95, and the README sentences on R146 and R149.
   - Consumes: the built text of steps 2 to 4.
   - Produces: nothing a later step needs.
   - `README.md`: in the `pipeline` part of the Skills sentence (line 98), after the sentence that a finding still open after the last check is named at the top of the PR, one sentence that a first run then starts one send-back by itself for the findings that wait on no decision of Max's (R89). In the shipper's entry of the Agents sentence (line 99), the words that the reply of an own send-back starts with who started it (R90). In the paragraph that starts "Unattended:", one sentence with the fact of R89, placed where the paragraph says what happens after the ship. In the Mod paragraph, the words `own send-back` where it lists what the run card shows (R93) and where it lists what the band shows. Every edit adds words and rewords no quoted sentence.
   - `P/README.md`: in the bullet on the watcher, "at most three per PR" gets the clause that only send-backs a comment started count, and one sentence that a send-back the run starts itself is none of them (R91). In the bullet on the run card, the title row of a run whose send-back the pipeline started itself has the words `own send-back` (R92).
   - `P/.claude-plugin/plugin.json`: `4.16.0` (R95). No test pins the number.
   - The wiring checks for R89 to R93 go into the new test file.

6. **The whole suite.** `bash test.sh` exits 0. `bash P/scripts/catalogue.sh --check` passes. `shellcheck -S warning` is clean for the new script.
   - Requirements: none of its own. It proves that steps 1 to 5 hold together.

## What the session does itself

Two checks of the spec's Acceptance are no step of the builder and no stage of the pipeline. The session that runs the pipeline does them and names the results in the final report.

- **Next to the first pass:** a fresh agent gets the built pipeline skill and the built shipper's file, and the eleven cases of the spec's Acceptance. A case it gets wrong is an item of the first fix round.
- **After the ship:** `gh pr view <n> --json state --jq .state` on this feature's own pull request, which must print `OPEN`. Then the section script on that pull request with a section file, a second call with another text, a read of the text, the first text put back with `gh pr edit <n> --body-file <file>`, and a compare of the text read back with the first text, byte for byte. The shipper of `main` writes no marker lines, so a section it wrote is refused first, and the session then puts the marker lines around it before it goes on.

## Tests

| Requirement | Test |
|---|---|
| R62 to R71, R96, R113 | `P/tests/own-send-back.test.sh`, the script part: at least one case per requirement against the stub `gh`. R64 and R62 add a block and then replace it, and compare the rest of the text. R66 uses a text with CR LF line ends and compares every line outside the block with `cmp`. R70 reads the calls file and finds it empty. R71 compares the whole stdout with one line while the stub prints a URL |
| R1 to R30, R33 to R35, R39, R40, R44 to R61, R72 to R79, R98 to R102, R104 to R112, R114 to R118, R120 to R131, R137 to R143, R145 to R160, R163, R164, R166 to R172, R174 to R184 | The same file, the wiring part: the sentence that carries the requirement stands in `P/skills/pipeline/SKILL.md`. One check per sentence |
| R17, R18, R28, R29, R31 to R38, R41 to R45, R97, R101, R103, R112, R119, R144, R161, R162, R173 | The wiring part, in `P/agents/shipper.md` |
| R132 to R136 | The same file: the filter is taken from the skill's command and run with `jq` on made-up answers, and the printed value is compared with a literal |
| R87, R88 | `P/tests/catalogue.test.sh` and `bash P/scripts/catalogue.sh --check`, both unchanged. A wiring check that the description holds the new sentence |
| R89 to R94 | The wiring part, in `README.md`, `P/README.md`, `AGENTS.md` and `test.sh` |
| R80 to R86 | `P/hooks/kitsune.test.tsx`, the four tests of step 4, on both engines |
| R95 | No test. The verify run reads the version line |

A wiring check proves that a sentence is there. It does not prove that an agent follows it. The spec's Acceptance names what stands in for that: the fresh agent with eleven cases and the live run of the section script, both under "What the session does itself". R2 rests on the four things the Acceptance lists for it.

Before the test file is finished, run the mutation check of `P/references/writing-good-tests.md` on the script part: each of these changes to the script must fail a case. The heading is the anchor again. The block ends at the end of the text only. A heading without marker lines is not refused. The order of the markers is not checked. Two markers of one kind pass. The CR is not stripped before the compare. The arguments are checked after `gh` is called. The file's mode is not checked. The edit runs when both files are equal. A failed step between the read and the edit is ignored. The stdout of `gh pr edit` is let through. The read is `gh pr view 999`, has no number, or uses `--jq .body` in place of the template. A section file with a marker line is accepted. The marker check takes the file's name as an argument. The marker check matches inside a line. A failed `cat` of the section file is ignored in the block, or a failed block is ignored in the new text.

## Review focus

- **A sentence that covers more than one kind of run.** Each new sentence must be true for a first run, the own send-back and a comment send-back, or name the one it is about. The paragraph "Open findings, in both modes" of the shipper is where old sentences stop being true in every case.
- **The top of the pull request after each end.** Go through every way the own send-back can end: shipped, shipped with no file changed, not started for a tree that is not clean, stopped before its state was written, stopped after a fix round, a shipper that pushed nothing, the pull request merged or closed meanwhile, a state that could not be read. In each, does the section say what is true, and is nothing written to a pull request that is not open.
- **A comment at each moment.** Go through a comment of Max's posted before the ship's checks, between the time taken and the read, during a fix round, before an end without a ship, and after the reply. Each is read by exactly one brief, and none is lost.
- **Texts the script was not shown.** A text with no line break at its end, an empty text, a marker line twice, one marker without the other, a heading of the same words outside the block, a section file with empty lines at its end.
- **The title rows at 80 columns.** The two words come first in the row's details. A long feature name must still leave the row readable, and no pinned string of an older test may change.
- **The quoted sentences.** Both wiring suites still pass, so no quoted line of the pipeline skill, `README.md` or `AGENTS.md` lost a sentence.

## Risks

- **A command an agent is told to run that fails in a state the text leads to.** The Send-back section's git commands were tried in five states after a ship, see `rulings.md`. `gh pr view <n> --json state --jq .state` printed `MERGED` for a merged pull request, and `gh pr view <n> --json state,createdAt --jq '.state, .createdAt'` printed the state and one UTC time on two lines. No pull request of the repo is open or closed without a merge today, so `OPEN` is tried on this feature's own pull request after the ship, together with the live run of the section script. The text asks only whether the state is `OPEN`.
- **The script's path.** The skill names it as `${CLAUDE_PLUGIN_ROOT}/scripts/pr-open-findings.sh`, which is outside a worktree session's folder. The tree snapshot script of the main checkout, called the same way from a worktree session, ran and printed an id. A session that is refused the call names the denial in its report, and the reply then stands alone.
- **`gh pr edit` on stdout.** That it prints the URL is known from its use, not from a run in this work. The script silences that stdout either way, the stub prints a URL, and the live run after the ship shows the real output.
- **Two engines.** A test can pass on the terminal CLI's engine and fail on the desktop app's. Step 4 runs both.
- **The version line.** Another session may take 4.16.0 first. Then the pull request that merges second moves to the next free number.
- **Text from outside in a fix brief.** A comment of Max's that points at text someone else wrote is built, by his decision of 2026-12-31 (R183). The text reaches a builder as it stands when the run reads it. No check names an author from outside. A comment that another person wrote on this pull request stays unread (R184).
- **The description.** A colon and a space inside it broke strict YAML once. It stays a folded scalar, and the catalogue suite reads it strictly.

## Tests per requirement

A label of the test file starts with the numbers of the requirements it proves, so `grep -n "R53" P/tests/own-send-back.test.sh` finds the sentences behind a row. The name in quotes says which text the check reads.

| Requirement | Test file | Test name or acceptance step |
|---|---|---|
| R1 | `P/tests/own-send-back.test.sh` | the checks R1 in: "pipeline, own send-back", "pipeline, the rules". With it the fresh agent's cases in the spec's Acceptance |
| R2 | `P/tests/own-send-back.test.sh` | the checks R2 in: "shipper, open findings", "pipeline, own send-back". With it the test for R86 and the fresh agent's case in the spec's Acceptance |
| R3 | `P/tests/own-send-back.test.sh` | the checks R3 in: "pipeline, own send-back" |
| R4 | `P/tests/own-send-back.test.sh` | the checks R4 in: "pipeline, own send-back", "pipeline, the rules" |
| R5 | `P/tests/own-send-back.test.sh` | the checks R5 in: "pipeline, own send-back", "pipeline, the rules" |
| R6 | `P/tests/own-send-back.test.sh` | the checks R6 in: "pipeline, own send-back" |
| R7 | `P/tests/own-send-back.test.sh` | the checks R7 in: "pipeline, own send-back" |
| R8 | `P/tests/own-send-back.test.sh` | the checks R8 in: "pipeline, own send-back" |
| R9 | `P/tests/own-send-back.test.sh` | the checks R9 in: "pipeline, own send-back" |
| R10 | `P/tests/own-send-back.test.sh` | the checks R10 in: "pipeline, own send-back" |
| R11 | `P/tests/own-send-back.test.sh` | the checks R11 in: "pipeline, own send-back" |
| R12 | `P/tests/own-send-back.test.sh` | the checks R12 in: "pipeline, own send-back" |
| R13 | `P/tests/own-send-back.test.sh` | the checks R13 in: "pipeline, own send-back" |
| R14 | `P/tests/own-send-back.test.sh` | the checks R14 in: "pipeline, own send-back" |
| R15 | `P/tests/own-send-back.test.sh` | the checks R15 in: "pipeline, own send-back", the state written after the shipper's report among them |
| R16 | `P/tests/own-send-back.test.sh` | the checks R16 in: "pipeline, own send-back" |
| R17 | `P/tests/own-send-back.test.sh` | the checks R17 in: "shipper, own send-back", "pipeline, own send-back" |
| R18 | `P/tests/own-send-back.test.sh` | the checks R18 in: "shipper, own send-back", "pipeline, own send-back" |
| R19 | `P/tests/own-send-back.test.sh` | the checks R19 in: "pipeline, own send-back" |
| R20 | `P/tests/own-send-back.test.sh` | the checks R20 in: "pipeline, the run state", "pipeline, own send-back" |
| R21 | `P/tests/own-send-back.test.sh` | the checks R21 in: "pipeline, own send-back" |
| R22 | `P/tests/own-send-back.test.sh` | the checks R22 in: "pipeline, own send-back" |
| R23 | `P/tests/own-send-back.test.sh` | the checks R23 in: "pipeline, own send-back" |
| R24 | `P/tests/own-send-back.test.sh` | the checks R24 in: "pipeline, own send-back" |
| R25 | `P/tests/own-send-back.test.sh` | the checks R25 in: "pipeline, own send-back" |
| R26 | `P/tests/own-send-back.test.sh` | the checks R26 in: "pipeline, own send-back" |
| R27 | `P/tests/own-send-back.test.sh` | the checks R27 in: "pipeline, own send-back" |
| R28 | `P/tests/own-send-back.test.sh` | the checks R28 in: "shipper, send-back mode", "shipper, own send-back", "pipeline, own send-back" |
| R29 | `P/tests/own-send-back.test.sh` | the checks R29 in: "shipper, send-back mode", "pipeline, own send-back" |
| R30 | `P/tests/own-send-back.test.sh` | the checks R30 in: "pipeline, own send-back" |
| R31 | `P/tests/own-send-back.test.sh` | the checks R31 in: "shipper, own send-back" |
| R32 | `P/tests/own-send-back.test.sh` | the checks R32 in: "shipper, own send-back" |
| R33 | `P/tests/own-send-back.test.sh` | the checks R33 in: "shipper, own send-back", "pipeline, own send-back" |
| R34 | `P/tests/own-send-back.test.sh` | the checks R34 in: "shipper, open findings", "pipeline, own send-back" |
| R35 | `P/tests/own-send-back.test.sh` | the checks R35 in: "shipper, open findings", "pipeline, own send-back" |
| R36 | `P/tests/own-send-back.test.sh` | the checks R36 in: "shipper, open findings" |
| R37 | `P/tests/own-send-back.test.sh` | the checks R37 in: "shipper, open findings" |
| R38 | `P/tests/own-send-back.test.sh` | the checks R38 in: "shipper, own send-back" |
| R39 | `P/tests/own-send-back.test.sh` | the checks R39 in: "pipeline, Checked", "pipeline, own send-back" |
| R40 | `P/tests/own-send-back.test.sh` | the checks R40 in: "pipeline, the ship", "pipeline, own send-back" |
| R41 | `P/tests/own-send-back.test.sh` | the checks R41 in: "shipper, open findings" |
| R42 | `P/tests/own-send-back.test.sh` | the checks R42 in: "shipper, open findings" |
| R43 | `P/tests/own-send-back.test.sh` | the checks R43 in: "shipper, open findings" |
| R44 | `P/tests/own-send-back.test.sh` | the checks R44 in: "shipper, open findings", "pipeline, the ship", "pipeline, own send-back" |
| R45 | `P/tests/own-send-back.test.sh` | the checks R45 in: "shipper, open findings", "pipeline, a send-back's ship", "pipeline, own send-back" |
| R46 | `P/tests/own-send-back.test.sh` | the checks R46 in: "pipeline, a send-back's ship" |
| R47 | `P/tests/own-send-back.test.sh` | the checks R47 in: "pipeline, a send-back's ship" |
| R48 | `P/tests/own-send-back.test.sh` | the checks R48 in: "pipeline, own send-back" |
| R49 | `P/tests/own-send-back.test.sh` | the checks R49 in: "pipeline, a send-back's ship" |
| R50 | `P/tests/own-send-back.test.sh` | the checks R50 in: "pipeline, a send-back's ship" |
| R51 | `P/tests/own-send-back.test.sh` | the checks R51 in: "pipeline, own send-back" |
| R52 | `P/tests/own-send-back.test.sh` | the checks R52 in: "pipeline, a send-back's ship" |
| R53 | `P/tests/own-send-back.test.sh` | the checks R53 in: "pipeline, own send-back" |
| R54 | `P/tests/own-send-back.test.sh` | the checks R54 in: "pipeline, own send-back" |
| R55 | `P/tests/own-send-back.test.sh` | the checks R55 in: "pipeline, own send-back" |
| R56 | `P/tests/own-send-back.test.sh` | the checks R56 in: "pipeline, own send-back" |
| R57 | `P/tests/own-send-back.test.sh` | the checks R57 in: "pipeline, own send-back" |
| R58 | `P/tests/own-send-back.test.sh` | the checks R58 in: "pipeline, own send-back" |
| R59 | `P/tests/own-send-back.test.sh` | the checks R59 in: "pipeline, own send-back" |
| R60 | `P/tests/own-send-back.test.sh` | the checks R60 in: "pipeline, own send-back" |
| R61 | `P/tests/own-send-back.test.sh` | the checks R61 in: "pipeline, own send-back" |
| R62 | `P/tests/own-send-back.test.sh` | the cases R62: a block in the middle, an empty one on the first line, one added and then replaced above other text, the arguments of both calls of `gh`. The check R62 in: "pipeline, a send-back's ship" |
| R63 | `P/tests/own-send-back.test.sh` | the cases R63: a block at the end with and without a last line break, and one with no text |
| R64 | `P/tests/own-send-back.test.sh` | the cases R64: a text without marker lines and heading, an empty text, a text that starts with a paragraph, a text without a heading |
| R65 | `P/tests/own-send-back.test.sh` | the case R65: the same heading above the block and below it |
| R66 | `P/tests/own-send-back.test.sh` | the cases R66: a text with CR LF, compared byte for byte |
| R67 | `P/tests/own-send-back.test.sh` | the case R67 |
| R68 | `P/tests/own-send-back.test.sh` | the cases R68: the exit code, the edits, stdout and stderr, a failing `awk`, `head` or `tail` between the read and the edit, and a section file that cannot be read for the block |
| R69 | `P/tests/own-send-back.test.sh` | the cases R69: the exit code, stdout and stderr |
| R70 | `P/tests/own-send-back.test.sh` | the cases R70: each kind of wrong call with its exit code, its usage line and no call of `gh` |
| R71 | `P/tests/own-send-back.test.sh` | the cases R71: the whole stdout when replaced, added and unchanged |
| R72 | `P/tests/own-send-back.test.sh` | the checks R72 in: "pipeline, the run state", "pipeline, own send-back" |
| R73 | `P/tests/own-send-back.test.sh` | the checks R73 in: "pipeline, the run state" |
| R74 | `P/tests/own-send-back.test.sh` | the checks R74 in: "pipeline, a send-back's state" |
| R75 | `P/tests/own-send-back.test.sh` | the checks R75 in: "pipeline, own send-back" |
| R76 | `P/tests/own-send-back.test.sh` | the checks R76 in: "pipeline, the report" |
| R77 | `P/tests/own-send-back.test.sh` | the checks R77 in: "pipeline, the report" |
| R78 | `P/tests/own-send-back.test.sh` | the checks R78 in: "pipeline, the report" |
| R79 | `P/tests/own-send-back.test.sh` | the checks R79 in: "pipeline, the report" |
| R80 | `P/hooks/kitsune.test.tsx` | "a send-back the run starts itself submits nothing in its turn and does not count: three comments after it still start one each, the fourth none" |
| R81 | `P/hooks/kitsune.test.tsx` | "a send-back the run starts itself submits nothing in its turn and does not count: three comments after it still start one each, the fourth none", the check inside the turn |
| R82 | `P/hooks/kitsune.test.tsx` | "a send-back the run starts itself submits nothing in its turn and does not count: three comments after it still start one each, the fourth none", the first submit after the turn |
| R83 | `P/hooks/kitsune.test.tsx` | "a comment the brief of the run's own send-back read starts no send-back after it" |
| R84 | `P/hooks/kitsune.test.tsx` | "a send-back the run started itself says own send-back in the title row of the band and of the card, live and ended", the card on the terminal and on the desktop |
| R85 | `P/hooks/kitsune.test.tsx`, `P/tests/own-send-back.test.sh` | "a send-back the run started itself says own send-back in the title row of the band and of the card, live and ended", the band, and the check R85 in: "README, the band" |
| R86 | `P/hooks/kitsune.test.tsx` | "a run whose file has no ownSendBack does not say own send-back, also when the file had it before" |
| R87 | `P/tests/own-send-back.test.sh` | the checks R87 in: "pipeline, the description", and the strict frontmatter read of `P/tests/catalogue.test.sh` |
| R88 | `P/tests/own-send-back.test.sh`, `P/tests/catalogue.test.sh` | the case R88, and `bash P/scripts/catalogue.sh --check` |
| R89 | `P/tests/own-send-back.test.sh` | the checks R89 in: "README, the pipeline skill", "README, unattended work" |
| R90 | `P/tests/own-send-back.test.sh` | the checks R90 in: "README, the shipper" |
| R91 | `P/tests/own-send-back.test.sh` | the checks R91 in: "plugin README, the watcher" |
| R92 | `P/tests/own-send-back.test.sh` | the checks R92 in: "plugin README, the run card" |
| R93 | `P/tests/own-send-back.test.sh` | the checks R93 in: "README, the run card" |
| R94 | `P/tests/own-send-back.test.sh` | the checks R94 in: "test.sh", "AGENTS.md" |
| R95 | none | Acceptance step: the verify run reads the version line of `P/.claude-plugin/plugin.json` |
| R96 | `P/tests/own-send-back.test.sh` | the cases R96: each kind of text that is refused, with its exit code, no edit and the reason |
| R97 | `P/tests/own-send-back.test.sh` | the checks R97 in: "shipper, open findings" |
| R98 | `P/tests/own-send-back.test.sh` | the checks R98 in: "pipeline, a send-back's fix round" |
| R99 | `P/tests/own-send-back.test.sh` | the checks R99 in: "pipeline, a send-back's fix round" |
| R100 | `P/tests/own-send-back.test.sh` | the checks R100 in: "pipeline, a send-back's ship" |
| R101 | `P/tests/own-send-back.test.sh` | the checks R101 in: "shipper, open findings", "pipeline, a send-back's ship", the shipper's sentence on a send-back whose PR text still names a finding among them |
| R102 | `P/tests/own-send-back.test.sh` | the checks R102 in: "pipeline, a send-back's ship" |
| R103 | `P/tests/own-send-back.test.sh` | the checks R103 in: "shipper, send-back mode", "pipeline, own send-back" |
| R104 | `P/tests/own-send-back.test.sh` | the checks R104 in: "pipeline, own send-back" |
| R105 | `P/tests/own-send-back.test.sh` | the checks R105 in: "pipeline, own send-back" |
| R106 | `P/tests/own-send-back.test.sh` | the checks R106 in: "pipeline, own send-back" |
| R107 | `P/tests/own-send-back.test.sh` | the checks R107 in: "pipeline, own send-back" |
| R108 | `P/tests/own-send-back.test.sh` | the checks R108 in: "pipeline, own send-back" |
| R109 | `P/tests/own-send-back.test.sh` | the checks R109 in: "pipeline, own send-back" |
| R110 | `P/tests/own-send-back.test.sh` | the checks R110 in: "pipeline, own send-back" |
| R111 | `P/tests/own-send-back.test.sh` | the checks R111 in: "pipeline, Checked" |
| R112 | `P/tests/own-send-back.test.sh` | the checks R112 in: "shipper, send-back mode", "pipeline, own send-back" |
| R113 | `P/tests/own-send-back.test.sh` | the cases R113: each of the two marker lines, with and without a CR, and a file named `-v` with a marker line, each with the exit code, the usage line and no call of `gh`. A line that only quotes a marker is accepted and edited |
| R114 | `P/tests/own-send-back.test.sh` | the checks R114 in: "pipeline, a send-back's ship" |
| R115 | `P/tests/own-send-back.test.sh` | the checks R115 in: "pipeline, own send-back" |
| R116 | `P/tests/own-send-back.test.sh` | the checks R116 in: "pipeline, the report" |
| R117 | `P/tests/own-send-back.test.sh` | the checks R117 in: "pipeline, the report" |
| R118 | `P/tests/own-send-back.test.sh` | the checks R118 in: "pipeline, own send-back" |
| R119 | `P/tests/own-send-back.test.sh` | the checks R119 in: "shipper, send-back mode" |
| R120 | `P/tests/own-send-back.test.sh` | the checks R120 in: "pipeline, Checked" |
| R121 | `P/tests/own-send-back.test.sh` | the checks R121 in: "pipeline, Checked" |
| R122 | `P/tests/own-send-back.test.sh` | the checks R122 in: "pipeline, Checked" |
| R123 | `P/tests/own-send-back.test.sh` | the checks R123 in: "pipeline, Checked" |
| R124 | `P/tests/own-send-back.test.sh` | the checks R124 in: "pipeline, Checked", "pipeline, the Checked template" |
| R125 | `P/tests/own-send-back.test.sh` | the checks R125 in: "pipeline, Checked" |
| R126 | `P/tests/own-send-back.test.sh` | the checks R126 in: "pipeline, Checked" |
| R127 | `P/tests/own-send-back.test.sh` | the checks R127 in: "pipeline, Checked" |
| R128 | `P/tests/own-send-back.test.sh` | the checks R128 in: "pipeline, own send-back" |
| R129 | `P/tests/own-send-back.test.sh` | the checks R129 in: "pipeline, own send-back" |
| R130 | `P/tests/own-send-back.test.sh` | the checks R130 in: "pipeline, own send-back" |
| R131 | `P/tests/own-send-back.test.sh` | the checks R131 in: "pipeline, a send-back's fix round" |
| R132 | `P/tests/own-send-back.test.sh` | the filter cases R132: never edited, every edit under the login, 100 edits all read |
| R133 | `P/tests/own-send-back.test.sh` | the filter cases R133: one edit under another login with the newest under the login again, and a login that differs only in case |
| R134 | `P/tests/own-send-back.test.sh` | the filter cases R134: opened under another login, with and without edits, and by an account GitHub no longer names |
| R135 | `P/tests/own-send-back.test.sh` | the filter case R135: 101 edits, 100 read |
| R136 | `P/tests/own-send-back.test.sh` | the filter case R136: an edit without an editor |
| R137 | `P/tests/own-send-back.test.sh` | the checks R137 in: "pipeline, a send-back's fix round" |
| R138 | `P/tests/own-send-back.test.sh` | the checks R138 in: "pipeline, a send-back's ship" |
| R139 | `P/tests/own-send-back.test.sh` | the checks R139 in: "pipeline, a send-back's ship" |
| R140 | `P/tests/own-send-back.test.sh` | the checks R140 in: "pipeline, a send-back's ship" |
| R141 | `P/tests/own-send-back.test.sh` | the checks R141 in: "pipeline, a send-back's fix round" |
| R142 | `P/tests/own-send-back.test.sh` | the checks R142 in: "pipeline, a send-back's ship" |
| R143 | `P/tests/own-send-back.test.sh` | the checks R143 in: "pipeline, a send-back's fix round" |
| R144 | `P/tests/own-send-back.test.sh` | the checks R144 in: "shipper, open findings" |
| R145 | `P/tests/own-send-back.test.sh` | the checks R145 in: "pipeline, a send-back's fix round" |
| R146 | `P/tests/own-send-back.test.sh` | the checks R146 in: "pipeline, a send-back's fix round", "README, unattended work" |
| R147 | `P/tests/own-send-back.test.sh` | the checks R147 in: "pipeline, a send-back's fix round" |
| R148 | `P/tests/own-send-back.test.sh` | the checks R148 in: "pipeline, a send-back's fix round" |
| R149 | `P/tests/own-send-back.test.sh` | the checks R149 in: "pipeline, a send-back's ship", "README, the shipper" |
| R150 | `P/tests/own-send-back.test.sh` | the checks R150 in: "pipeline, a send-back's fix round" |
| R151 | `P/tests/own-send-back.test.sh` | the checks R151 in: "pipeline, a send-back's fix round" |
| R152 | `P/tests/own-send-back.test.sh` | the checks R152 in: "pipeline, a send-back's fix round" |
| R153 | `P/tests/own-send-back.test.sh` | the checks R153 in: "pipeline, the report" |
| R154 | `P/tests/own-send-back.test.sh` | the checks R154 in: "pipeline, a send-back's stop" |
| R155 | `P/tests/own-send-back.test.sh` | the checks R155 in: "pipeline, a send-back's stop" |
| R156 | `P/tests/own-send-back.test.sh` | the checks R156 in: "pipeline, a send-back's stop" |
| R157 | `P/tests/own-send-back.test.sh` | the checks R157 in: "pipeline, a send-back's stop" |
| R158 | `P/tests/own-send-back.test.sh` | the checks R158 in: "pipeline, a send-back's brief" |
| R159 | `P/tests/own-send-back.test.sh` | the checks R159 in: "pipeline, a send-back's fix round" |
| R160 | `P/tests/own-send-back.test.sh` | the checks R160 in: "pipeline, the report" |
| R161 | `P/tests/own-send-back.test.sh` | the checks R161 in: "shipper, send-back mode" |
| R162 | `P/tests/own-send-back.test.sh` | the checks R162 in: "shipper, open findings" |
| R163 | `P/tests/own-send-back.test.sh` | the checks R163 in: "pipeline, a send-back's fix round" |
| R164 | `P/tests/own-send-back.test.sh` | the checks R164 in: "pipeline, a send-back's fix round" |
| R166 | `P/tests/own-send-back.test.sh` | the checks R166 in: "pipeline, a send-back's ship" |
| R167 | `P/tests/own-send-back.test.sh` | the checks R167 in: "pipeline, a send-back's ship" |
| R168 | `P/tests/own-send-back.test.sh` | the checks R168 in: "pipeline, a send-back's ship" |
| R169 | `P/tests/own-send-back.test.sh` | the checks R169 in: "pipeline, a send-back's fix round" |
| R170 | `P/tests/own-send-back.test.sh` | the checks R170 in: "pipeline, a send-back's ship" |
| R171 | `P/tests/own-send-back.test.sh` | the checks R171 in: "pipeline, the report" |
| R172 | `P/tests/own-send-back.test.sh` | the checks R172 in: "pipeline, the report" |
| R173 | `P/tests/own-send-back.test.sh` | the checks R173 in: "shipper, open findings" |
| R174 | `P/tests/own-send-back.test.sh` | the checks R174 in: "pipeline, a send-back's fix round" |
| R175 | `P/tests/own-send-back.test.sh` | the checks R175 in: "pipeline, a send-back's fix round" |
| R176 | `P/tests/own-send-back.test.sh` | the checks R176 in: "pipeline, a send-back's fix round" |
| R177 | `P/tests/own-send-back.test.sh` | the checks R177 in: "pipeline, a send-back's fix round" |
| R178 | `P/tests/own-send-back.test.sh` | the checks R178 in: "pipeline, a send-back's fix round" |
| R179 | `P/tests/own-send-back.test.sh` | the checks R179 in: "pipeline, a send-back's stop" |
| R180 | `P/tests/own-send-back.test.sh` | the checks R180 in: "pipeline, a send-back's stop" |
| R181 | `P/tests/own-send-back.test.sh` | the checks R181 in: "pipeline, a send-back's fix round" |
| R182 | `P/tests/own-send-back.test.sh` | the checks R182 in: "pipeline, a send-back's fix round" |
| R183 | `P/tests/own-send-back.test.sh` | no check of its own: the check R145,R174 in "pipeline, a send-back's fix round", on the sentence that ends "wherever what it points at is written" |
| R184 | `P/tests/own-send-back.test.sh` | the checks R184 in: "pipeline, a send-back's brief" |
