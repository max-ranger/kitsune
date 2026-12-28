# Spec: gstack's review texts in the first pass

Status: approved
Intent: ./intent.md

Max decided six things on 2026-12-27: readers are built and measured, the texts land as whole files with a names file, his rules decide what blocks while the pinned score rule holds as written, one agent reads one text, no row beyond the recommended ones is taken, and the four failures named in the intent.

Words used below. A **reader** is a reviewer agent that reads the change against one copied text. A **code file** is a changed file that a program runs or reads as code or configuration. Markdown, plain text, a file under `docs/`, a licence file, a lockfile, a generated file and a byte copy under a `references/` folder are no code files. **Changed lines** are the added and the deleted lines of the code files since the branch left the base, plus every line of a code file git does not track yet. A file that changed on the base alone is no part of the change, and a binary file adds no lines. A **path word** matches when it is part of a changed code file's path, compared without regard to case.

## Requirements

### The copies

- R1 The plugin's `references/gstack/` holds byte copies of ten files of gstack at commit `aedf1bd580711cb44749fab1b477ae25319d0e73`, each at upstream's path: `LICENSE`, `review/checklist.md`, and under `review/specialists/` the texts `testing.md`, `security.md`, `reliability.md`, `targeted.md`, `api-contract.md`, `data-migration.md`, `performance.md` and `cross-cutting.md`.
- R2 `references/gstack/manifest.txt` holds one line `source gstack`, one `commit` line with that commit, and one `blob` line with the git blob id for each of the ten files.
- R3 The manifest pins lines 22 to 67 of `ship/sections/review-army.md` by sha256.
- R4 The manifest pins lines 516 to 518 of `review/sections/full-workflow.md` by sha256.
- R5 Both pinned ranges stand unchanged in `references/gstack-names.md`, each between a line `<!-- gstack:begin <path> <lines> -->` and a line `<!-- gstack:end -->`.
- R6 `references/gstack/` holds no file and no folder the manifest does not need.

### The check and the copy

- R7 A manifest may hold one line `source <word>`, where the word starts with a lowercase letter and holds lowercase letters and digits only. A manifest without the line has the source `pstack`.
- R8 Both commands refuse a manifest with more than one `source` line before they read or write another file, and say so in one line.
- R9 Both commands refuse a `source` line whose word is not allowed before they read or write another file, and say so in one line.
- R10 For a source other than `pstack`, `copy` takes each path from the root of upstream's tree.
- R11 For the source `pstack`, `copy` takes each path from the folder `pstack/` of upstream's tree, as before.
- R12 For a source other than `pstack`, `check` reads a pinned range from the rule file it is given, between `<!-- <word>:begin <path> <lines> -->` and `<!-- <word>:end -->`, and passes when its lines have the pinned hash.
- R13 For a source other than `pstack`, a pinned range whose lines in the rule file differ from the pinned hash is a finding.
- R14 For a source other than `pstack`, a pinned range with no block in the rule file is a finding.
- R15 For a source other than `pstack`, a begin marker of that word in the rule file that no `sha256` line pins is a finding.
- R16 A marker of another source's word in the rule file is no finding and is not read as a block, also when that word ends in this source's word.
- R17 For a source other than `pstack`, `check` reads no principle index: a line inside a pinned block that has the form of an index entry is no finding.
- R18 For the source `pstack`, `check` behaves as before, the index entries included, except for the marker of a longer word that ends in `pstack`, which R16 no longer counts. The existing suite for pstack passes without a change to its cases.
- R19 `check` passes on the repo's own gstack copies with `references/gstack-names.md` as the rule file.
- R20 `check` on the repo's own pstack copies still passes.

### The names file

- R21 `references/gstack-names.md` is Kitsune's own text apart from the two pinned blocks. It says that it holds wherever a copied text differs from it.
- R22 It says what holds here in place of each of these in the copied texts: gstack's programs, its scope values and its flags. Fix-First with its words `AUTO-FIX` and `ASK`. The severity words. The output formats, the finding format inside the pinned block included. A sentence that a finding needs concrete harm, or that a bounded bug may ship. A sentence that an optional note or a nit never causes an edit or another pass. A missing test filed as not blocking. The scope line of a specialist text and the order the specialists run in. The suppression that names gstack's shortcut marker. The classes of the targeted text.
- R89 The names file says that a sentence which leaves a kind of fault to another specialist or to a parallel reader does not hold: the reader reports the fault it sees.
- R90 The names file says that a suppression of a fault that the repo's Review section or a loaded rule counts does not hold: the reader reports the fault.
- R91 The names file says that a check against the commit history, the pull request's title or its body is skipped in the first pass, alone.
- R93 The names file says that the reader names the section of such a check under `No subject` only when no other check of the section has a subject.

### The reader part

- R23 The reviewer agent has a part `Part: reader`. Its description and the line that lists its parts name four parts.
- R24 The second line of a reader's brief is `Text: <path>`, the one copied text it reads. The brief of the targeted reader holds a line `Classes: <names>`.
- R25 A reader reads the names file and its text, both whole, before it reads the change.
- R26 A reader treats a sentence of the text that tells it to run a program, write a file, edit code, ask a person or print another format as not addressed to it.
- R27 A reader runs neither the code review skill nor the security review skill.
- R28 A reader decides `Blocking` or `Nit` by the Review section of the repo's `AGENTS.md` and the rules of the code part and the spec part, never by a severity word of the text.
- R29 A reader lowers no finding because the text calls it optional, advisory or informational.
- R30 A requirement without a test that a reader finds is `Blocking`.
- R31 Each finding quotes the line that shows it.
- R32 A finding about something that is missing quotes the requirement, or the changed line that needs what is missing, and says what is missing.
- R33 Each finding carries a confidence from 1 to 10 by the pinned score table.
- R34 A finding that scores 5 or more stands in the report's main list.
- R35 A finding that scores 3 or 4 stands under the heading `Appendix`.
- R36 A finding that scores 1 or 2 is not reported.
- R37 A section of the text that has no subject in the change is named under `No subject` and is no finding.
- R38 A fault that shows in a file the change left alone names the changed line that causes it.
- R39 A reader with no finding writes `no findings` in place of the main list.
- R40 The first line of a reader's report is `Reader: <name>`.
- R41 The last line of a reader's report is `blocking: N`, which counts the `Blocking` findings of the main list and none of the appendix.
- R73 A reader lists the real change as the code part does, the branch's commits, what is uncommitted and the files git does not track yet, and reads those diffs and the whole of each untracked file.
- R74 A reader goes through its text section by section against the lines the change wrote.
- R75 Each finding of a reader has the fields of every reviewer report, `Blocking` or `Nit`, file, line, what is wrong, the failure it causes and whether a fix is bounded, and names the section of the text it came from. The main list is ordered most severe first.
- R76 A sentence in a reader's report that a changed line is safe, handled or covered names the line or the test that shows it, as the second pinned range says.
- R77 A finding the reader cannot quote at all scores 4, the lower of the two scores the pinned block allows for it.
- R78 Where the first pinned block and the reader part differ, the reader part holds, and the names file says so.

### The first pass

- R42 The first pass starts the chosen readers in the same message as the code part, the spec part and the verifier, each as the reviewer agent with the first line `Part: reader`.
- R43 No reader runs when the change holds no code file.
- R44 The readers `checklist` and `reliability` are chosen when the change holds a code file.
- R45 `testing` is chosen at 50 or more changed lines.
- R46 `security` is chosen when a path word of its list matches or a changed code file is a shell script.
- R47 `targeted` is chosen when a path word of one of its four classes matches, and its brief names the classes that matched.
- R48 `api-contract` is chosen when a path word of its list matches.
- R49 `data-migration` is chosen when a path word of its list matches or a changed code file ends in `.sql`.
- R50 `performance` is chosen when a path word of its list matches.
- R51 `cross-cutting` is chosen above 200 changed lines.
- R52 At most five readers run in one pass. When more are chosen, the first five in the table's order run.
- R94 Every text the readers table names is a file the manifest pins under `review/`, and every such file has a row in the table.
- R53 No reader runs in a fix check.
- R54 No reader runs in a send-back.
- R55 A finding of a reader's main list goes through the pipeline's table as a reviewer's finding does.
- R56 A finding of an appendix is never an item of a fix round and never an open finding of the pull request.
- R57 When two reports of a pass name the same fault, the same cause in the same file, the fix brief holds it once and names both reports.
- R84 An item joined from two reports is `Blocking` when one of them says so.
- R58 An item of a fix brief that came from a reader names that reader.
- R59 A reader whose report lacks `blocking: N` is started once more with the same brief.
- R60 A reader whose report lacks the line a second time does not stop the run. Nothing of its report is an item, and the pull request's "Not verified" list names it.
- R61 A report of the code part, the spec part, the fix part or the verifier that lacks its contract line a second time still stops the run.
- R62 The `Checked` section has a line for the readers: each reader that ran with the count of its main-list findings, the count of appendix findings, each chosen reader the cap left out, and each reader that did not report.
- R63 In a first pass without a reader the line says that none ran and why.
- R79 The orchestrator picks the readers from the files changed since the branch left the base and the files git does not track yet, without the feature's spec folder. It reads no diff for the pick.
- R95 The first command of the pick compares against the base branch as origin has it.
- R96 When the first command of the pick fails against origin's base branch, it is run once more against the local base branch, and only a failure of that run is a failed command.
- R80 Markdown, plain text, a file under `docs/`, a licence file, a lockfile, a generated file and a byte copy under a `references/` folder are no code files for the pick.
- R81 A binary file adds no changed lines, and a code file git does not track yet adds every line it has.
- R82 A path word matches whatever its case.
- R83 The readers of a pass run at the same time, and none gets another's findings.
- R85 A reader that ends with no report at all is treated as one whose report lacks the line: one repeat, then the run goes on without it.
- R87 When `git diff --numstat` or `git ls-files` of the pick fails or is denied, the pass goes on without readers, and the readers line of `Checked` is `- Readers: none, <the command> failed.`
- R88 A line count that fails for one file adds no lines for that file.

### The records

- R64 The notice file has a section for gstack's byte copies: the source, the commit, the licence with its copyright line, the ten files, the two ranges, the names file as Kitsune's own text, the credit gstack's own notice gives to tstack, and each part that was left with its reason. The notice's line on ideas taken from gstack points at that section.
- R65 That section states the removal rule, counted per reader: after three runs in which a reader ran, it is unwired when no fix round closed a finding of its own.
- R66 That section says how a re-sync is done.
- R67 The README says that the first pass runs readers, that the reviewer has four parts, and that `references/gstack/` holds the copies, and its credits name gstack with its licence and its pin.
- R68 The model routing table has a row for a reader: `opus` at `high`.
- R69 The committed catalogue matches the reviewer's new description.
- R70 `AGENTS.md` names the new suite among the commands and names gstack's copies in its line about vendored text.
- R71 The plugin's version is `4.14.1`.
- R72 `test.sh` runs the new suite.
- R86 The pull request text names the one run of the readers on this take's own change: which readers ran and what each report showed.
- R92 The notice file's section on gstack says that the pin is the commit the take was read at, which files upstream changed after it, that a later commit still holds all ten files, and that the later versions were not read.

## Design

**Copies and pin.** The ten files sit under `references/gstack/` at upstream's paths, with their own `manifest.txt`. The manifest's `source gstack` line tells the vendoring script that this is not pstack: paths are read from the root of upstream's tree, markers carry the word `gstack`, and no principle index is read. The script keeps its name. pstack's manifest, its copies and its suite are not touched.

**Names file.** `references/gstack-names.md` is the one place that says how a copied text reads here. It is Kitsune's own text and holds the two pinned ranges between marker lines, so the suite compares them with upstream's bytes. Every reader reads it first. Where it and a copied text differ, it holds.

**What the pinned ranges are.** Lines 22 to 67 of `ship/sections/review-army.md` are the score table, the rule to quote the line before a finding is written, and the list of false positives that rule catches. Lines 13 to 20 of that file, which say a bounded bug may ship, are not taken. Lines 516 to 518 of `review/sections/full-workflow.md` are one paragraph: a claim that something is safe names the line that proves it.

**Reader part.** One more part of the reviewer agent. A reader owns its report form, so the pipeline reads it by the same last line as every reviewer report. The score rule holds as written upstream: 5 or more is shown, 3 or 4 goes to an appendix, 1 or 2 is not reported. The appendix is counted and never fixed.

**Selection.** The pipeline skill holds one table: the reader, its text, and when it is chosen. The orchestrator lists the changed files and counts the changed lines with git, then reads the table top to bottom. It picks. It does not review.

| Reader | Chosen when |
|---|---|
| `checklist` | the change holds a code file |
| `reliability` | the change holds a code file |
| `testing` | 50 or more changed lines |
| `security` | a path word `auth`, `token`, `session`, `secret`, `permission`, `guard`, `policy`, `webhook` or `hook` matches, or a changed code file is a shell script |
| `targeted` | a path word of a class matches. `money`: `payment`, `billing`, `invoice`, `price`, `spend`. `gate`: `gate`, `guard`, `check`, `threshold`, `lint`. `auth`: `auth`, `login`, `session`, `permission`. `secret`: `secret`, `token`, `credential`, `redact` |
| `api-contract` | a path word `route`, `controller`, `handler`, `endpoint`, `openapi` or `graphql` matches |
| `data-migration` | a path word `migration`, `migrate` or `schema` matches, or a changed code file ends in `.sql` |
| `performance` | a path word `query`, `cache`, `pool`, `worker`, `queue`, `store`, `repository` or `search` matches |
| `cross-cutting` | more than 200 changed lines |

**Cost bound.** Five readers a pass at most. A reader runs on the reviewer file's model and effort. Readers run at the same time as the verifier, which took 17, 20 and 30 minutes in the three sorted runs, against about 1.5 minutes for a reader in the trial.

**The measure, written before the build.** For the sorting of the next runs:

- Per run and per reader: the findings it reported that no other first-pass agent reported, `Blocking` and `Nit` apart, and how many of those a fix round closed.
- Per run: the readers' working minutes and tokens next to those of the other review agents, and whether a reader's report came in after the verifier's.
- Per run: later findings in lines of the first build. The three sorted runs hold 5, 1 and 0, and only the first of them wrote code that runs.
- The cost side: fix-round items that came from a reader, and later findings in lines that the fix of a reader's item wrote.
- The removal rule, counted per reader: after three runs in which that reader ran, it is unwired when no fix round closed a finding of its own. A reader the cap left out of a run has not run in it. After three runs in which any reader ran, every reader is unwired and the copies go when the readers together reported nothing that a fix round closed and that no other agent of the first pass had.
- Where the numbers come from: the sorting reads them from the run's session transcript, which holds each agent's brief, report, time and tokens, and from the run's final report, as it did for the three sorted runs. The pipeline records nothing new for it beyond the `Checked` line and the reader named in each fix item.

**This take's own run.** The plugin loads from the main checkout, so the pipeline that builds this take has a first pass without readers. The session that runs it starts the chosen readers by hand in that first pass, as general agents that read the built reviewer file. Their findings go through the table like any other. That run is the proof that the part works, and it is one run.

## Constraint mapping

| Constraint (from intent) | How the design satisfies it |
|---|---|
| Max merges | Nothing in the change merges. The run ends at a published pull request |
| No judge from another vendor, no second model | A reader is the reviewer agent on its own model. gstack's second-model reviewer is not taken |
| gstack's programs stay out | Nine text files and a licence are copied. The names file says that no program of gstack's runs |
| A requirement without a test blocks, no finding is lowered | R28 to R30. The names file names each sentence of the texts that says otherwise. The ranges that carry the opposite rule are not taken |
| Upstream wording is exact | Blob ids and sha256 pins, checked by the suite. The copy script writes the files |
| A pull request closes its own nits | A reader's bounded nit is a fix item like any other |
| No attribution line | Nothing in the change adds one |
| The clone is untrusted | The copy script reads git objects from it and runs nothing of it |
| More fix items without more real faults | The quote rule, the score rule with its appendix, one item for a fault two reports share, and the removal rule |
| Slower on the clock | Readers run beside the verifier. A reader that misses its line twice does not stop the run |
| A rule of gstack's wins | The names file holds over the texts, and `Blocking` or `Nit` never comes from them |
| Token use Max notices | No reader without a code file, a table over paths, five readers at most, none in a fix check or a send-back |

## Out of scope

- Take-list row R4 and the ranges of the take list's group 4, row 9: the four gates before a finding blocks, `docs/review-policy.md`, and lines 196 to 215 of `review/sections/review-army.md`.
- Take-list rows R8 and R9, which `main` already holds as pstack copies. Take-list row R11, which is closed.
- Take-list rows left after reading, each with its reason in the notice file: R2, the text of R6, R10, R14, R15 and R17, and the specialist texts `maintainability`, `simplification`, `state-machines` and `testing-reliability`.
- Any gstack program or helper, and any judge from another vendor.
- The nine rows of the fifth take: A2, A4, A6, A11, S15, V4, V6, L11 and L12.
- A change to the mod. More reviewer agents in a pass need none.
- A reader in a session outside the pipeline.
- A rule file that indexes gstack's texts for every session.

## Areas of concern

- The path words are crude. A file whose path says nothing gets only the two readers that always run. The removal rule and the next sorting show whether the table needs other words.
- The checklist is written for Rails, SQL and Python services. In the trial 11 of its categories had no subject in a shell diff. A reader names those under `No subject` and reports nothing for them.
- The texts are long and a reader reads the whole change. A reader's tokens are the cost Max named, and the cap is the bound.
- A reader report that carries the text's own format in place of Kitsune's would miss its last line. In the trial all four readers kept the form.

## Open questions

None.

## Acceptance

Each requirement is proven at the highest seam that reaches it.

- R1 to R6, R19 and R20: the new suite runs the vendoring script's `check` on the repo's own files and compares the manifest's lines with the pins written out in the suite.
- R7 to R18: the new suite calls the script's two commands on a small upstream repository and target it builds itself, and reads the exit code, the one reason line and the files written. R18 is also the existing pstack suite, which passes with no case changed.
- R21 to R63, R73 to R85, R87 to R91 and R93 to R96: the texts an agent reads. The new suite checks that the file each requirement names holds its sentence, the way the pstack suite checks wired text. For R94 it compares the texts in the readers table with the files the manifest pins under `review/`. No test can run a model, so these checks prove that the instruction is there, not that an agent follows it.
- R23 to R41 and R73 to R78, as behaviour, once: the session that runs this take's pipeline starts the readers the table picks for this take's own change and checks each report for the first line, the quoted lines, the confidence numbers and the last line. The pull request names that run and what it showed, which is R86.
- R64 to R72 and R92: the new suite for the notice, the README, the routing table, `AGENTS.md` and `test.sh`, `scripts/catalogue.sh --check` for the catalogue, and a `grep` of `plugin.json` for the version.
- The whole: `bash test.sh` is green on the shipped commit.
