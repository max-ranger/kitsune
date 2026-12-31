# Spec: the pipeline starts one send-back by itself

Status: approved
Intent: ./intent.md

## Names

- **First run:** a pipeline run that builds a feature and opens its pull request.
- **Send-back:** a pipeline run on a branch whose pull request is open, as the pipeline skill's Send-back section describes it.
- **Own send-back:** the one send-back a first run starts by itself.
- **Comment send-back:** a send-back that a comment of Max's or a request by hand starts.
- **Decision finding:** an open finding whose fix needs a decision only Max makes (R6).
- **Open at the ship:** the findings the first run's pull request text named as open when it was published.
- **Item:** one entry of the own send-back's brief. It is a finding open at the ship that is no decision finding and that no comment of Max's speaks against, or it is a comment of Max's that asks for a change.
- **The section:** the section `Open findings` at the top of a pull request text. The pipeline writes it as a block between two marker lines, `<!-- open-findings:start -->` and `<!-- open-findings:end -->`.
- **Carried finding:** a finding the section names when a comment send-back reads it (R98).
- **Settled finding:** a finding a comment of Max's speaks against (R18).
- **The section script:** the new script that rewrites the section.

## Requirements

### When the own send-back starts

- R1 A first run that ships a pull request with at least one open finding that is no decision finding starts the own send-back in the same turn, after the shipper has reported, and asks Max nothing, unless one of R9 to R13 or R108 ends it.
- R2 A first run that ships with no open finding starts no send-back. Its pull request text, its run state file and its report are as before this change.
- R3 A run that stops with no pull request starts no send-back.
- R4 The own send-back starts no further send-back, also when it ends with findings open.
- R5 A comment send-back starts no further send-back, also when it ends with findings open.
- R6 An open finding is a decision finding in three cases. Closing it needs a step that `rules/evidence.md` reserves for Max by name: deleting or skipping a test, a golden file made anew over output the finding calls wrong, a wider timeout, a suppression, a commit with `--no-verify`. Or closing it would reverse what the spec, the plan or `rulings.md` records as a decision of Max's, as a finding does that asks to hold the pull request back where he decided that it opens. Or a fix round of the run recorded it as a blocker.
- R7 A decision finding is no item.
- R8 A first run whose open findings are all decision findings starts no send-back.
- R9 The own send-back starts only when `git status --porcelain` prints nothing after the ship.
- R10 The own send-back starts only when the pull request's state is `OPEN` after the ship.
- R11 A state that could not be read in two tries counts as not `OPEN`, at every place where the own send-back reads it.
- R12 The stops the Send-back section has before a fix round hold for the own send-back: a fetch or a fast-forward that fails, a local commit origin lacks, and a `gh` login that cannot be read each end it.
- R118 In the own send-back the fetch, each `gh` call that reads the state, the repo or the login, and each read of Max's comments is run once more when it fails, before it counts as failed.
- R108 A read of Max's comments that fails ends the own send-back before its state is written.
- R13 A run decides from its run state file whether it may start the own send-back. Only a run whose first stage entry is `build` and whose file has no `ownSendBack` may.
- R14 The own send-back writes its state only after the checks of R9, R10 and R12 passed and after it read Max's comments. `started` is the time taken right before that read.
- R15 An own send-back that ends before its state is written leaves `stage`, `started` and `stages` as the ship of the first run left them.

### What its brief holds

- R16 The brief of the own send-back holds every finding that is an item, with `Blocking` or `Nit`, its file, its line and the report it came from.
- R17 The own send-back reads Max's comments as step 1 of the Send-back section says, and each comment found that asks for a change is a `Blocking` item of the same brief. A comment that asks for no change is no item: the reply answers it, and it counts among the comments the reply's first line names.
- R18 Where a comment of Max's speaks against a finding, the comment holds: that finding is no item and is not open afterwards, and the reply names it with the comment that settled it. A comment speaks against a finding when doing what both say is not possible, as with a finding that asks for a new name and a comment that says the name stays.
- R104 A decision finding whose decision a comment of Max's makes is an item through that comment, and it is not open afterwards when the fix check closed it.
- R19 With no comment found the own send-back still runs.
- R106 With no item left no fix round runs. The own send-back goes to its ship as one whose rounds changed no file (R29).
- R20 The own send-back writes `briefThrough`, set to the time the pull request was created, as soon as it has read the state `OPEN` and that time, before its other checks. So the brief of a later send-back reads every comment no brief took, also after an end before the own send-back began.
- R21 With a comment found it raises `briefThrough` to the newest comment time when it writes its state.
- R22 The brief of the own send-back's first fix round is the items. The Send-back section's words on the comments as the whole brief hold for a comment send-back.

### Its rounds

- R23 The own send-back has the bound of any run: two fix rounds and one more for nits alone, each with its fix check.
- R24 Every fix round of the own send-back is narrow, the first one included.
- R25 A fix check of the own send-back runs as in any send-back: the reviewer's brief has `Send-back` as its second line, and no reader runs.
- R107 When the fix check before a round that changed no file said `COMMANDS: fail`, the own send-back stops and does not ship.

### Its ship

- R26 Before every start of the shipper in the own send-back, also the start after a review-gate deny, the run reads the pull request's state again. When it is not `OPEN` the run pushes nothing and writes nothing to the pull request.
- R27 In that case the final report names the state, or says that it could not be read. When a round changed a file, it also says that the checked fix sits uncommitted in the checkout, that the mod's cleanup and retro wait for a clean tree, and that Max commits and pushes the fix by hand or discards it.
- R28 The shipper ships the own send-back in send-back mode: one more commit, pushed to the same branch, and a reply comment that ends with the marker.
- R119 In every send-back the shipper writes the file of its reply outside the repo, in the session scratchpad or the temp folder, never in the working tree.
- R29 When no round of the own send-back changed a file, the shipper's brief has the line `No round changed a file`. The shipper then makes no commit and no push, and its reply says that no file was changed.
- R110 When no fix check ran, the own send-back names every item as open, a comment of Max's that asks for a change included, with what it asked for.
- R128 After a nit round, a `Blocking` item that the second fix check left open is still open at the ship of the own send-back.
- R112 With the line `No round changed a file` the shipper's brief holds no verify report and says so, and the reply's "Not verified" list says that no check ran in this send-back because no round changed a file.
- R103 With that line in the brief and a changed file in the tree, the shipper stops, reports it and commits nothing.
- R30 In the own send-back a fix round whose two snapshot ids are equal changed no file, so it gets no fix check and no further round follows, and the run goes to its ship, unless R107 holds. A round without ids counts as one that changed a file.
- R31 The subject of the own send-back's commit says in a few words what the fix changed, as in `fix(pipeline): the reply names what stopped the run`. It is never a list of finding numbers.
- R32 When the brief held no comment of Max's, the reply starts with one line that says the pipeline started this send-back by itself for the findings the pull request named as open, and that Max asked for none of it.
- R33 When the brief held comments of Max's, that first line says the same about who started it, and says how many comments of his it took up in place of the words that he asked for none of it. A comment that asks for no change counts too.
- R34 After that first line the reply names every finding still open under `Open findings`, each with `Blocking` or `Nit`, its file, its line and what is wrong.
- R35 In the reply of the own send-back a decision finding is named as an action item: the call, the pipeline's pick, what it changes for Max, the evidence and the risk.
- R36 With a finding open the reply has one sentence that a comment on the pull request starts the next fix.
- R37 With nothing open the reply has no `Open findings` section.
- R38 No sentence of the reply asks Max whether the pipeline should fix a finding.
- R39 The `Checked` section of the own send-back says that the pipeline started this send-back by itself and that the run checked its own fix rounds and nothing else, except as R111, R121, R125 and R127 say.
- R111 When no round of an own send-back changed a file, also when no round ran, and whether or not a shipper started, the `Checked` section says that no round changed a file and that nothing was checked. Those words stand in place of the words on what the run checked, and the section then has no `Fix check` line and no line on a round that was not checked. All of this holds unless R127 does.
- R120 In every run a fix round is checked when both agents of its fix check reported with their contract lines, whatever `COMMANDS:` said. The `Checked` section has one `Fix check` line for each checked round. It names each other fix round as not checked, in place of such a line, with no complete fix check as the reason, except as R122 says and unless R111 holds.
- R121 A send-back that checked some of its fix rounds and not others says in its `Checked` section that the only fix rounds it checked are those with a `Fix check` line, in place of the words that it checked its own fix rounds, unless R111 holds.
- R122 A fix round that got no fix check because its two snapshot ids are equal is named as not checked because it changed no file, unless R111 holds.
- R123 The `Checked` section of a send-back has no `Reviewed once` line. The words on what the send-back checked stand in its place.
- R124 The `Checked` section of a first run whose first pass is complete keeps the `Reviewed once` line, also in a run that stopped later. The first pass is complete when the code part, the spec part and the verifier each reported with their contract lines, whether or not every reader did.
- R125 A send-back that checked no fix round, also one that ran none, says in its `Checked` section that it checked no fix round, unless R111 or R127 holds.
- R126 The `Checked` section of a first run whose first pass is not complete, also one that ended before its first pass began, has no `Reviewed once` line and says in that place that the first pass was not complete.
- R127 An own send-back that ends before its state is written has no `Checked` section of its own, and the final report carries the first run's section alone.

### The pull request text at the ship of a first run

- R40 The orchestrator tells the shipper of a first run with open findings whether the own send-back follows, with one line of its brief: `Own send-back follows: yes` or `Own send-back follows: no`.
- R41 With `Own send-back follows: yes` the last sentence of the section is that the pipeline starts one send-back by itself for the findings above that wait on no decision of Max's, and that the section then says what is still open. It stands in place of the sentence that a comment starts the next fix.
- R42 With `Own send-back follows: no` the section keeps the sentence that a comment on the pull request starts the next fix.
- R43 A brief without that line counts as `Own send-back follows: no`.
- R44 In the section of a first run a decision finding is named as an action item, as R35 gives it. The brief marks each decision finding and gives the five parts, and the shipper writes them as given.
- R97 The shipper of a first run writes the section as the block: the start marker line, the heading, an empty line, the text, an empty line, the end marker line.

### The section after a send-back

- R45 After every send-back that ships, the own send-back and a comment send-back alike, except in the cases of R102 and R138, the run rewrites the section with the section script, after the shipper has reported its reply.
- R46 The rewritten section holds `None.` when nothing is open.
- R47 With a finding open it holds one line per open finding, as the reply names them, and the sentence that a comment on the pull request starts the next fix.
- R48 After the own send-back it also holds, after `None.` too, one sentence with three counts: the findings open at the ship, how many of them the own send-back took up, and how many of those it closed. When a comment of Max's settled a finding, the sentence has a fourth count: how many he settled.
- R49 After a comment send-back it holds no sentence on the own send-back, the sentence with the counts of R48 included.
- R50 A pull request text that had no section gets one after a send-back that ships, also when the section then holds `None.`, except in the case of R138.
- R98 Before its first fix round a comment send-back whose check of R131 passed reads the section of the pull request text. The findings between its marker lines are the carried findings. A sentence of the section that names no finding is none, and a text without a section has none.
- R99 A carried finding is no item of the brief unless a comment of the brief asks for its fix.
- R100 At the ship of a comment send-back a carried finding is still open, except one that a comment asked to fix and the fix check closed, and one that a comment of Max's settled. A comment settles a finding when it speaks against it (R18).
- R101 The open findings of a comment send-back, in the shipper's brief and in the section, are the carried findings still open, as the section named them, and what its own checks left open. A finding given as an action item is written as it stands, in the reply too.
- R114 The carried findings still open are in the shipper's brief also when the table ships with nothing open.
- R102 When the text could not be read, or its section has no clean pair of marker lines, the comment send-back leaves the rewrite out, and its reply and its report say so.
- R131 Before a comment send-back reads the section, it runs one command that checks who wrote the pull request text. The check passes only when the command exits 0 and prints the one line `true`, and only then does the run read the section.
- R132 The command prints `true` for a pull request opened under Max's login whose text was never edited, or was edited only under that login with every edit read.
- R133 It prints `false` when one edit is under another login, also when the last edit is under Max's login again.
- R134 It prints `false` when the pull request was not opened under Max's login.
- R135 It prints `false` when the text has more than 100 edits, because the command reads 100.
- R136 It prints `false` when an edit has no editor that GitHub still names.
- R137 When the check did not pass, the comment send-back has no carried finding, no agent of the run reads the section, and every brief of the run says both that no section was read and that no agent reads one.
- R138 When the check did not pass, the comment send-back leaves the rewrite out, also when the text has no section.
- R139 After exit 0 and the one line `false`, the reply and the report say that the run did not read the text for open findings and did not rewrite a section, because the check did not show that the pull request was opened under Max's login and that every edit of its text is under it.
- R140 After any other end of the command, a denied call included, they say that the run did not read the text for open findings and did not rewrite a section, because the read of who edited the text failed.
- R141 When a comment send-back knows of no carried finding, whatever the reason, a comment's ask for the fix of the open findings, or of one of them, takes in only what an earlier reply, the feature's `rulings.md` or the comment's own words name of them. What of that ask none of the three names is not done, and the reply and the report say so.
- R142 When the check did not pass, the open findings of the comment send-back are what its own checks left open. The reply names them, and the reply and the report say that the text may name findings the reply does not.
- R143 An own send-back reads no section, so it runs no such check.
- R144 The shipper writes into the reply what its brief says on a pull request text that was not read, or on what a comment asked for and was not done, also when nothing is open.
- R173 It also writes there what its brief says on carried findings that are not known or on the next comment, also when nothing is open.
- R161 A send-back's reply holds each answer to a comment that the shipper's brief gives.
- R162 Such an answer stands in the reply also when nothing is open, also one that speaks of open findings.
- R145 In a comment send-back each comment that asks for a change is an item, also one that only points at the change, wherever what it points at is written. Two parts of an ask are left out, by R175 and R176.
- R174 No list of places bounds where the run looks for what a comment points at. It is an item also when it is written outside the repo and the pull request, as in an issue or in the output of a check.
- R183 What a comment points at is an item whoever wrote it, also someone outside the repository, with the one exception of R184. Max decided this on 2026-12-31.
- R184 The exception is a comment that another person wrote on this pull request. The run never reads such a comment, so what a comment of Max's points at in it is left out as found nowhere (R176). Max decided this on 2026-12-31.
- R175 The first part left out is what the run could take only from pull request text that it did not read. The run does not read that text after a check that did not pass or a read of the text that failed, and of a section without a clean pair of marker lines it knows no finding.
- R182 The findings under a heading `## Open findings` that stands without a clean pair of marker lines count as text the run did not read. Every other part of that text stays read.
- R176 The second part left out is what a comment points at and the run finds nowhere.
- R177 An ask for the fix of the open findings, or of one of them, takes in the carried findings and what an earlier reply, the feature's `rulings.md` or the comment's own words name of them, and nothing else. So a blocker that `rulings.md` holds is an item in every state, also when it is an open finding too.
- R178 What R141, R175 and R176 leave out of a comment's ask is not done. The shipper's brief says so for the reply, also when the comment is an item through another part of its ask, and the report says it too.
- R181 A comment of whose ask nothing is left is no item.
- R169 In a comment send-back a comment that asks for no change is no item.
- R146 When a comment send-back is left with no item, no fix round runs, and it goes to its ship with the line `No round changed a file` in the shipper's brief.
- R147 A comment send-back with no fix round runs the check of R131 all the same, and reads the section when the check passes.
- R148 The shipper's brief gives the reply's answer to each comment that is no item.
- R149 A comment send-back with no item ships with no commit and no push, and its brief says that no check ran, in place of the verify reports.
- R150 A call of the check that exits with a code other than 0 is run once more, and the answer of that second call counts.
- R151 A call of the check that exits 0 is not run again, whatever it prints.
- R152 A call of the check that a permission gate denies is not run again.
- R153 After a check that did not pass, the final report does not say that the pull request names no open finding. It names what the run's own checks left open and has the sentence of R139 or R140.
- R171 After a read of the text that failed, the final report does not say that the pull request names no open finding. It names what the run's own checks left open and says that the carried findings are not known.
- R172 The same two sentences hold when the section has no clean pair of marker lines.
- R154 When the shipper of a comment send-back stops on a changed file though its brief has the line `No round changed a file`, the run replies on the pull request with the marker. The reply says what stopped it, that a file in the checkout is changed and that the next send-back starts only once the tree is clean.
- R155 That reply holds each answer and each sentence that the shipper's brief gave for the reply.
- R156 That reply says nothing of an uncommitted fix.
- R157 The run of R154 sets `stage` to `stopped`.
- R158 A comment send-back with no fix round writes `briefThrough` before its ship.
- R159 In the run state of a comment send-back with no fix round, `fix`, `review` and `verify` stay in `stages` with `todo`, `ship` goes from `running` to `done` as in any run, and `fixRounds` stays 0.
- R160 The final report of a comment send-back that shipped with no fix round because no comment was an item says that no verify run ran in this run, and that this is why.
- R163 A read of the pull request text that exits with a code other than 0 is run once more, and the answer of that second call counts.
- R164 A read that exits 0 or that a permission gate denies is not run again.
- R166 After exit 0 and the one line `false` of R131, every reply and the report of the run say that a comment starts the next fix when it names the change in its own words, since this run and each later one do not read the text.
- R170 When the text was read and its section has no clean pair of marker lines, every reply and the report say the same on the next comment, with the reason that neither this run nor a later one knows which findings the section names as long as those lines are not put right.
- R167 After a failed read of who edited the text or of the text, and with something of a comment's ask not done by R141, R175 or R176, they say that a new comment starts the next fix.
- R168 A comment send-back gets the sentence of R166, R167 or R170 in no other case.
- R179 When a comment send-back stops on `COMMANDS: fail`, on a report that came twice without its contract line or on a rejected push, the reply that the run writes itself also holds each answer to a comment that is no item, what was not done (R178) and each sentence of R102, R139, R140, R142, R166, R167 and R170 that applies to the run.
- R180 With a check that passed and a section that names findings or none, or a text without a section, that reply holds none of the sentences of R102, R139, R140, R142, R166, R167 and R170.
- R51 An own send-back that ships without a commit (R29) still gets its reply and the rewrite.
- R52 A rewrite that is denied or fails undoes nothing: the push and the reply stay, and the final report names the failure.

### An own send-back that ends without a ship

- R53 When the section announced the own send-back and it ends without a ship while the pull request is `OPEN`, the run rewrites the section itself, with the section script. That covers a tree that is not clean (R9), each stop of R12, a read of the comments that failed (R108), each stop the Send-back section has after a fix round, the stop of R107, a shipper that reports no push though a round changed a file, and a shipper that stopped on a changed file (R103). The exception is a first call of R10 that printed `OPEN` and no time: then nothing is written to the pull request.
- R54 The section then holds the findings open at the ship as the first run named them, because the pushed code still has them, and one sentence with the reason.
- R55 It also holds one sentence that says what has to hold before a comment on the pull request starts the next fix: a clean tree after an end that left files changed or a tree that was not clean, branches that agree after a failed fetch or fast-forward or a local commit origin lacks, and a `gh` that answers after a repo, a login or comments that could not be read, unless R129 holds.
- R129 When no case of R55 applies, nothing has to hold first, and that sentence says that a comment on the pull request starts the next fix.
- R56 In the case of R53 one reply on the pull request names the reason and ends with the marker. For an end before the state was written it says that the pipeline had announced one send-back by itself and that it did not start. For an end after it, that the pipeline had started this send-back by itself and that it ended without a ship.
- R115 The text of that reply is written to a file in the session scratchpad, never in the repo.
- R57 Where the Send-back section already replies on a stop, that reply is the one of R56 and no second reply follows. For a rejected push it names the fix as a local commit origin lacks and says that the branches have to agree, in place of that section's words on an uncommitted fix.
- R130 When `git status --porcelain` prints nothing at a stop on which the Send-back section replies, that reply leaves out the section's words on an uncommitted fix.
- R58 An own send-back that ends before a fix round rests on the read of its first check. One that ends after a fix round, or after the shipper was started, reads the pull request's state again before it writes the reply or the section.
- R59 When the pull request is not `OPEN` (R10, R11, R26, R58) the run writes neither the reply nor the section.
- R60 When the pull request is not `OPEN` or its state could not be read, the final report says that the section still announces the own send-back.
- R61 When the reply or the rewrite of R53 to R56 is denied or fails, the final report says so.
- R109 An own send-back that ends without a ship after its state was written sets `stage` to `stopped`.
- R105 An own send-back that ends without a ship after it read comments sets `briefThrough` back to the time the pull request was created. The reply, where one is written, and the final report name each such comment as taken up and not shipped.

### The section script

- R62 Called with a pull request number and a file that holds the section's text, on a text with one start marker line and one end marker line after it, it replaces the lines from the start marker through the end marker with the new block: the start marker line, `## Open findings`, an empty line, the file's text, an empty line, the end marker line.
- R63 A block at the end of the text is replaced whole, also when its last line has no line break.
- R64 A text with no marker line and no line `## Open findings` gets the new block and one empty line above its first line.
- R96 Any other text (one marker without the other, two of one kind, the end before the start, a line `## Open findings` with no marker lines) is refused: it exits 1, prints a reason on stderr and makes no edit.
- R65 A line `## Open findings` outside the block stays as it is.
- R66 It finds the marker lines and the heading in a text whose lines end in CR LF as well, and it leaves every line outside the block as it was, byte for byte.
- R67 When the new text equals the old it makes no edit and exits 0.
- R68 When `gh` cannot read the text, or a step between the read and the edit fails, it exits 1, prints a reason on stderr and makes no edit.
- R69 When the edit fails it exits 1 and prints a reason on stderr.
- R70 A wrong call exits 2 with a usage line and calls `gh` not once. A wrong call is one without exactly two arguments, with a number that is not all digits, or with a file that is missing, empty or not readable. R113 names one more.
- R113 A section file with a line that is exactly one of the two marker lines, with or without a CR at its end, is a wrong call too: exit 2, the usage line and no call of `gh`.
- R71 On success it prints exactly one line on stdout, which says whether the section was replaced, added or left unchanged. What `gh` prints on stdout does not reach the script's stdout.

### The run state file and the report

- R72 When the own send-back starts, the run writes the send-back's state to the run state file with `ownSendBack` set to `true`.
- R73 The key stays in the file after the own send-back ended.
- R74 A comment send-back writes the run state file without `ownSendBack` and removes one that is there.
- R75 Once the own send-back's state is written and its brief is known, the run writes one line in chat: the pull request's URL, the count of open findings, and for how many of them the own send-back runs.
- R76 The final report comes once, after the own send-back ended. It names what was open at the ship, that the pipeline started one send-back by itself, how many findings that send-back took up and closed, and what is open now.
- R77 It carries the `Checked` section and the stage reports of both runs, the first run's before the own send-back's, except as R127 says.
- R78 When findings were open and no own send-back started, or it ended without a ship, the final report names the reason.
- R79 No sentence of the final report asks Max whether the pipeline should fix a finding. A decision finding is written there as an action item with the pipeline's pick.
- R116 A decision finding that a fix round recorded as a blocker is written in the final report as that action item, and not again among the blockers.
- R117 When a comment of Max's settled a finding, the final report also names how many he settled.

### The mod

- R80 A send-back a run starts itself adds nothing to the mod's count of send-backs for the pull request: after it, three comment send-backs still start.
- R81 While the turn of the own send-back runs, the mod submits nothing.
- R82 A comment of Max's that is newer than the own send-back's `started` and its `briefThrough` starts one comment send-back after that turn ended.
- R83 A comment the own send-back's brief read, which is not newer than its `briefThrough`, starts none.
- R84 The pane's run card shows the words `own send-back` in the title row of a run whose run state file has `ownSendBack` set to `true`, while the run is live and after it ended.
- R85 The band above the prompt shows the same words for such a run.
- R86 A run whose file lacks the field shows no such words, in the card and in the band.

### Records

- R87 The pipeline skill's description names the own send-back and stays one folded YAML scalar.
- R88 The catalogue row of the pipeline skill equals that description.
- R89 The root README's sentences on the pipeline skill and on unattended work say that a first run with open findings starts one send-back by itself.
- R90 The root README's sentence on the shipper says that the reply of an own send-back starts with who started it.
- R91 The plugin README's sentence on the watcher says that the limit of three counts comment send-backs only.
- R92 The plugin README's sentence on the run card names the words `own send-back`.
- R93 The root README's sentence on the run card names the words `own send-back`.
- R94 The full suite runs the new test file, and `AGENTS.md` lists it under Commands.
- R95 The plugin version is 4.16.0.

## Design

The run itself starts the own send-back, in the turn that shipped. It is no new kind of run: it follows the Send-back section, with the differences the requirements name. The mod starts nothing new and submits no new sentence.

The order in a first run with open findings:

1. Before the ship the orchestrator sorts the open findings into items and decision findings, and puts `Own send-back follows: yes` or `Own send-back follows: no` into the shipper's brief.
2. The shipper opens the pull request. Its section names every open finding and says which of the two holds.
3. The orchestrator writes the run state as for any shipped run.
4. It reads the pull request's state and the time it was created in one call, and writes that time to `briefThrough`. Then it checks the tree, runs the fetch, the fast-forward and the count of the Send-back section, and reads the `gh` login. A check that fails ends the own send-back here, with `stage`, `started` and `stages` left as they are.
5. It takes the time and reads Max's comments. A read that fails ends the own send-back here too.
6. It writes the send-back's state with `ownSendBack`, with `started` set to the time from before the read, and with `briefThrough` raised when it found a comment. The brief is the items. One line in chat follows.
7. Narrow fix rounds follow, each with its check.
8. Before each start of the shipper it reads the pull request's state again. The shipper then commits, pushes and replies, and the orchestrator rewrites the section.
9. The final report follows, once.

Two signals carry what must not rest on the order of events. The field `ownSendBack` in the run state file says that the send-back the file describes is the own one, and a run reads the file before it starts one. The first line of the reply says the same to Max.

The order of steps 4 to 6 follows from how the mod finds a new comment: it looks at comments newer than the later one of the run's `started` and the file's `briefThrough`. A throwaway test before the build showed that a comment older than a send-back's new `started` never starts a run. So the new `started` is written only once the comments were read, and it is the time from before that read. A comment from before it is in the brief. A comment between the two is in the brief as well and is not newer than `briefThrough`, so it starts nothing. A comment after the read is newer than both, so the mod starts a comment send-back for it after the turn, and that send-back's brief reads it. When the own send-back ends before step 6, the file still holds the first run's `started`, so the mod sees every comment from after the ship, and `briefThrough` holds the time the pull request was created, so the next brief reads every comment, whatever reply the end left.

The section script is the one new program. It reads the pull request text through `gh`, replaces the block between the two marker lines and writes the text back through `gh`. It never guesses where a section ends: a text whose section has no clean pair of marker lines is refused. Only the orchestrator calls it, after a send-back that shipped and after an own send-back that ended without a ship, so the top of a pull request is rewritten the same way in every case. The shipper has no Write tool and no path to the plugin's scripts, and the orchestrator has both.

The mod reads the new field from the run state file and draws two words. Its limit and its watch stay as they are: the same throwaway test showed that a send-back the run starts in the same turn leaves the count at 0 and the watch on.

## Constraint mapping

| Constraint (from intent) | How the design satisfies it |
|---|---|
| The pull request still opens at the limit and names what is open | The ship of the first run is unchanged but for the section's two marker lines, one sentence of it and the form of a decision finding (R40 to R44, R97). The own send-back starts after the shipper has reported (R1) |
| Each run keeps its bound | R23 |
| A pull request closes its own nits, and no ruling leaves one open by choice | Every open finding that is no decision finding and that no comment of Max's speaks against is an item (R1, R7, R16, R18, R104) |
| Nobody but Max merges, and no message leaves in his name beyond the pipeline's own | The reply carries the marker (R28, R56). The section is the pipeline's own text, and the script changes nothing else (R62 to R66, R96) |
| The pipeline's own finding is never Max's word | Decision findings are no items and are named as action items (R6, R7, R35, R44). A comment of his outranks a finding (R18) |
| It does not end with a question | No sentence of the reply or the report asks whether the pipeline should fix a finding (R38, R79). A decision finding and a blocker still reach Max as an action item with the pipeline's pick, as the report's own rule has it today |
| Max can tell whose send-back it is | R32, R33, R39, R41, R48, R56, R75, R76, R84, R85 |
| No hours on findings that were not right | The bound stays (R23), every round is narrow (R24), decision findings are left out (R7). The change does not judge whether a finding is right, see Out of scope |
| It does not push to a pull request Max has merged or closed | R10, R11, R26, R58, R59 |

## Out of scope

- What a fix check may raise, and whether a finding is right. Another session is judging the later findings of the five runs. Nothing of that is in this change.
- A second own send-back, and one after a comment send-back.
- An own send-back that a turn was interrupted before it could start. Nothing picks it up later: Max's comment starts a comment send-back, as today. A send-back by hand takes comments only, so it does not pick the findings up either.
- What a comment send-back does when its pull request is merged or closed while it runs. That stays as it is today.
- A new sentence or a new start by the mod.
- The feature skill's text.
- The brain's project note, which the retro writes after the merge, and the decision note, which Max approves first.

## Areas of concern

- **The seconds between the last state check and the push.** Max can merge in them. Then the push lands on the branch and not in the merged pull request. The check of R26 runs right before the ship stage, so the window is the time the shipper takes. The Send-back section's rule for a rejected push holds as it stands.
- **New findings from its own fix rounds.** In the five sorted runs 63 of 94 later findings came from a fix round. Every round of the own send-back is narrow and the bound stays, and what is open after it is named. The change does not make a fix round write fewer faults.
- **Proof of the skill's text.** No pipeline run on `main` can start an own send-back before this change is merged. The text is proven by wiring checks, by a fresh agent that reads the built text and says what the orchestrator does in each case, and by the trials of the git and `gh` commands. The first live own send-back is the first run after the merge that ships with findings open.
- **One long turn.** The own send-back adds up to three rounds to the turn, about 45 minutes each in the runs measured.
- **The sentence that a comment starts the next fix.** After the third comment send-back the mod starts none and shows a toast. The sentence is today's wording and says nothing of that limit. This change leaves it so.
- **Text that someone else wrote.** A comment of Max's can point at an issue, another pull request or a page that another person wrote, also a person outside the repository. That text reaches a builder as it stands when the run reads it, with edits made after his comment and with hidden text. Max decided on 2026-12-31 that it is built (R183). A comment that another person wrote on this pull request is the exception: the run never reads it (R184). Read on the text of `main`, two models left such an issue out, with step 1 of the send-back section as their reason.
- **A section written without the marker lines.** The script refuses it, and the report names it. That holds for a pull request a pipeline from before this change opened with findings named as open.

## Open questions

None.

## Acceptance

- **The new test file** proves R62 to R71, R96 and R113 by running the section script against a stub `gh` that serves a text, records the edit and prints a URL on stdout as the real `gh pr edit` does. It proves each text requirement (R1 to R61, R72 to R79, R87, R89 to R94, R97 to R112, R114 to R131, R137 to R164, R166 to R184) by a check that the sentence which carries it stands in the pipeline skill, the shipper's file, a README, `AGENTS.md` or `test.sh`. It proves R132 to R136 by taking the filter of the command from the pipeline skill and running it with `jq` on made-up answers.
- **The mod's tests**, on the terminal CLI's engine and on the desktop app's, prove R80 to R86.
- **The catalogue check** and the strict frontmatter read of the catalogue suite prove R87 and R88.
- **R2** rests on four things together: the mod test for R86, the check that the pipeline skill says a run with nothing open starts none, the shipper's sentence on a brief that lists no finding, which stays, and the fresh agent's case below.
- **R95** is proven by reading the version line in the verify run. No test pins the number, because the next change moves it.
- **A fresh agent** gets the built pipeline skill and the built shipper's file and says, with the sentence it rests on, what the orchestrator does in eleven cases: a first run with two items, a first run with nothing open, a first run whose open findings are all decision findings, a comment send-back that ends with findings open, a tree that is not clean after the ship, a comment of Max's that speaks against an item, a pull request merged while the own send-back ran, a `gh` login that cannot be read after the ship, no comment found and then a comment of Max's during a fix round, rounds that changed no file, and a state that cannot be read before the ship stage. The session runs it next to the first pass. A case it gets wrong is an item of the fix round.
- **A live run of the section script** on this feature's own pull request, after the ship: `gh pr view <n> --json state --jq .state` prints `OPEN`, the script adds the section, a second call with another text replaces it, the text is read back, and then the first text is put back and compared byte for byte. The shipper of `main` opens this pull request, so a section it wrote has no marker lines. In that case the script has to refuse the text first, and the session then puts the two marker lines around the section and goes on with the replace. The session runs it and names the result in the final report.
- **The commands** were tried before the build. The git commands of the Send-back section ran in throwaway repos in five states after a ship. `gh pr view <n> --json state,createdAt --jq '.state, .createdAt'` printed the state and one UTC time, each on its own line, for a merged pull request of this repo. The command of R131 was tried against the real `gh` in seven states before its sentence was written. `rulings.md` holds the results.
