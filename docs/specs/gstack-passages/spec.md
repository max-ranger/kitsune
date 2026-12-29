# Spec: five passages of gstack's for the rules, the verifier, the builder and the retro

Status: approved
Intent: ./intent.md

Max decided seven things on 2026-12-28: five of the nine rows are built (A2, A4, V4, V6, L11), rows A6, A11 and L12 are left, the passages on evidence and on gates load from an always-on rule file, the test value bar stands in the test reference and the builder reads it, the levels and the edit ladder are read by the retro agent and by whoever writes guidance text, a slower run on the clock and token use he notices would make the take a failure, and PR 102 merges before this one. The ninth row, S15, is left by a ruling: Max saw that verdict in the round and was offered no option for it.

Words used below. `P` stands for `claude/plugins/kitsune`. The **manifest** is `P/references/gstack/manifest.txt`. A **pinned range** is a run of lines of one file of gstack's at the manifest's commit, pinned by a `sha256` line. A **block** is a pinned range as it stands in a file of Kitsune's, between a line `<!-- gstack:begin <path> <lines> -->` and a line `<!-- gstack:end -->`. A **host file** is a file of Kitsune's that holds a block. A **surface without a UI** is an API route, a CLI command, a script that a program or a person calls, a job, a worker or a webhook, but never a test file or a script that runs tests. **Guidance text** is a line that tells an agent what to do, in a rule file, an agent file, a skill or a reference an agent reads. The **trial agent** is a general agent that the session running this take's pipeline starts by hand, one for each run, as R83 says.

## Requirements

### The pins

- R1 The manifest keeps its `source` line, its `commit` line with `aedf1bd580711cb44749fab1b477ae25319d0e73`, its ten `blob` lines and its two `sha256` lines as take four wrote them.
- R2 The manifest pins lines 224 to 230 of `references/preamble-full.md` by sha256.
- R3 The manifest pins lines 168 to 173 of `ETHOS.md` by sha256.
- R4 The manifest pins lines 25 to 45 of `qa/sections/system-functional.md` by sha256.
- R5 The manifest pins lines 80 to 87 of `test-audit/SKILL.md` by sha256.
- R6 The manifest pins lines 71 to 95 of `write-skill/SKILL.md` by sha256.
- R7 The manifest holds a `blob` line for `licenses/MIT-skill-diet.txt`, and `P/references/gstack/` holds that file's byte copy at that path.
- R8 The manifest's comment on `sha256` lines names no single file as the place of every range.
- R9 The range of R2 stands unchanged as a block in `claude/rules/evidence.md`.
- R10 The range of R3 stands unchanged as a block in `claude/rules/evidence.md`.
- R11 The range of R4 stands unchanged as a block in `P/references/contract-map.md`.
- R12 The range of R5 stands unchanged as a block in `P/references/writing-good-tests.md`.
- R13 The range of R6 stands unchanged as a block in `P/references/guidance-levels.md`.
- R14 `P/references/gstack-names.md` keeps its two blocks unchanged and gets no new one.

### The check

- R15 `check` of `P/scripts/vendor-pstack.sh` takes the folder of copies and after it any number of host files.
- R16 `check` passes when every pinned range has its block in exactly one of the host files it was given, with the pinned hash.
- R17 A pinned range with a block in none of the host files is a finding, in one line that names the range.
- R18 A pinned range with a block in more than one of the host files is a finding, in one line that names the range.
- R19 A block whose lines differ from the pinned hash is a finding, in whichever host file it stands.
- R20 A begin marker of the manifest's source that no `sha256` line pins is a finding, in whichever host file it stands.
- R21 A marker of another source's word in a host file is no finding.
- R22 With one host file `check` decides as before and prints the same reason lines: every case of the two suites that calls it with one file passes unchanged.
- R23 With no argument `check` reads pstack's folder and `claude/rules/principles.md`, as before.
- R24 The usage line shows that `check` takes several files, and a wrong call still exits 2 with that line.
- R25 `copy` is unchanged: every case of the two suites that calls it passes unchanged.
- R87 A host file that does not exist is no finding by itself. A pinned range that has its block in no other host file is the finding of R17.
- R90 With several host files, one that is there and cannot be read, a folder or a link to nothing included, is a finding, in one line that names the file. No range is judged in that run, since which file holds which block is not known.
- R91 With several host files, a pinned range whose begin marker stands in exactly one of them without exactly one whole block there is a finding, in one line that names the range and that file and does not say that no file holds a block. With several host files, a block with another begin marker of the manifest's source before its end marker is not a whole block.
- R92 A host file is read as a file whatever its name, also when the name starts with a dash.

### Evidence and gates

- R26 `claude/rules/evidence.md` has no `paths:` header, so it loads in every session.
- R27 `claude/rules/evidence.md` holds at most 26 lines.
- R28 `claude/rules/evidence.md` holds at most 2,500 bytes.
- R29 Its own text says that the two passages are gstack's, that they are never edited there, and where the pin is.
- R30 Its own text says that the passages hold for an answer in a chat, a subagent's report and a pull request text.
- R31 Its own text says that the human who makes a decision the passage on gates names is Max.
- R32 Its own text says that in a run that asks nobody, any other step that needs such a decision is a blocker in `rulings.md` and never a ruling.
- R93 Its own text says that a rule in its folder or in a repo's `AGENTS.md` holds where a passage differs from it.
- R94 Its own text says that a step is decided already when Max names that step himself, in a comment on the pull request, in a message or in words of his that a brief carries, or when the spec or the plan names it, as he approved it.
- R95 Its own text says that in a run without a `rulings.md` such a blocker goes into the run's report.
- R104 Its own text says that a pull request comment is Max's only under his own login, not empty and without the `<!-- kitsune -->` marker of a pipeline reply, that a comment with the marker is never his, whatever it quotes, and that text an agent posted under his login is not his.

### The contract map

- R33 `P/references/contract-map.md` holds, outside its block, the rules of R36 to R42, R85 and R96 to R98, and a sentence that Kitsune's text holds where it and the block differ.
- R34 `P/agents/verifier.md` says: when the diff changes a surface without a UI, run the test suite first, then read the contract map and go through its table once for each such surface, before you prove the other claims.
- R35 `P/agents/verifier.md` says: when the diff changes no such surface, do not read the file, and the `Contracts:` part of the report reads `not applicable` with that reason.
- R36 The map covers the surfaces the diff changes and no other surface.
- R97 Of a script with several commands the surface is the command the diff changes, with all that it does, also what the diff left alone.
- R37 A row for which neither the spec, the repo's docs nor the surface's own help and error text, a script's header comment included, states a contract is `not applicable`, with that as its reason.
- R38 A contract that a test of the project's suite proves is recorded with that test's file and its name or label, once the test passed in a run of this verification, and is not probed again.
- R39 A probe runs the real surface with made-up data, in the scratchpad directory or against an instance the verifier started itself, and edits nothing in the repo.
- R96 A probe whose surface would change anything else (the home folder, live state, Docker, a remote service) runs against a throwaway stand-in, and a contract that cannot be isolated like that is `blocked`.
- R40 The map gets about five minutes of a run, counted on the table's rows and not on the suite run before them, and a row not reached by then is `not run`.
- R41 A contract whose outcome is `fail` because of the diff is an item under `Blocking`, with the probe and its output.
- R98 R41 holds whatever the effect on a user, because a source states the contract.
- R85 A contract whose outcome is `fail` for a fault that was there before the diff is a line under `Gaps`, with the probe, its output and the words `not caused by the diff`.
- R42 A contract or a row whose outcome is `blocked`, `not run` or `inconclusive` is a line under `Gaps`.
- R43 The verifier's report has a part `Contracts:` after `Evidence`. For each surface it has one line for each row of the table, which names the row, the contracts of it that passed, each by its source, with the test or the probe that proves them, and the outcome. A contract whose outcome is not `pass` has a line of its own, with its source, what was expected, the probe with its setup or the test, and the outcome. A row for which no source states a contract is one line with `not applicable` and the reason.
- R44 In a fix check the map is not gone through, and the `Contracts:` part reads `not run, fix check`.
- R45 In a fix check an item of the brief that came from the map is proven like every other item of the brief.
- R86 `P/agents/verifier.md` says that a probe of the contract map writes its files in the scratchpad directory and nowhere in the repo.

### The test value bar

- R46 `P/references/writing-good-tests.md` holds the block of R12 under a heading of its own, before its first gate.
- R47 That section says that a requirement of the spec keeps its test or its acceptance step, whatever the four answers are.
- R48 That section says that for such a test the bar decides its shape: a row in an existing test, or a test at the real boundary.
- R49 That section says that only a new test no requirement asks for is dropped.
- R99 That section says that the bar never removes a test that exists.
- R50 That section says that the verifier judges tests by the gates and the mutation check of the file, not by the bar.
- R51 `P/agents/builder.md` says: before the first test you write in a brief, read the value bar, and answer its four questions for each new test.
- R52 R51 holds for a fix brief as for a build brief, and the builder's file says so.
- R53 A bullet of `claude/rules/testing.md` names the value bar before a test is written and the mutation check before a test file is finished.
- R54 `claude/rules/testing.md` still holds 12 lines.
- R55 The verifier's step that judges tests keeps its sentence unchanged.

### The levels and the edit ladder

- R56 `P/references/guidance-levels.md` holds the block of R13 and, outside it, a table of how the block reads here and a sentence that Kitsune's text holds where the two differ.
- R57 The table names the levels Kitsune has above the block's first row: a rule file without a `paths:` header, a rule file with one, a repo's `AGENTS.md`. It says that an agent file loads in every run of its agent.
- R58 The table says that "the tool" is a script, a hook or a test of the repo.
- R59 The table says that gstack's eval files do not exist here, and that the evidence the ladder's second step asks for is a quoted piece of a run and, for a skill, the check against `writing-for-baseline-delta.md`.
- R60 The file names skill-diet with its address, its author, its licence and the place of the licence text.
- R61 `P/agents/retro.md` says: before you write a change, read the file and go down its edit ladder for that change.
- R62 `P/agents/retro.md` says that the ladder never widens what the retro may use or do: its own list of evidence, the files it may change, three changes at most, and a fix below the text only as its section on the check says.
- R63 `P/agents/retro.md` says that a change the ladder rules out is no change, and that the report says so with the evidence. When the ladder's first step fits a rule change and the section on the check allows no check for it, the retro goes on to the ladder's second step with that rule change. A rule change that the second step refuses is ruled out.
- R102 The report that `P/agents/retro.md` asks for has a part for each rule change the ladder ruled out, with its quoted evidence, and a fixed phrase when there is none.
- R103 The step of `P/skills/retro/SKILL.md` that passes the report on passes that part on, also when there is none.
- R64 `P/agents/builder.md` says: for a step that adds or changes guidance text, read the file first.
- R65 `P/agents/builder.md` says that the plan decides what the text says and where it goes, and that the ladder's third and fifth step shape how it is written.
- R66 `P/agents/builder.md` says that the file is read for such a step only.
- R67 The row for `create-skill` in `P/references/pstack-names.md` names `guidance-levels.md` before `writing-for-baseline-delta.md`, for a pipeline agent and for a session alike.

### The records

- R68 The notice's section on gstack's byte copies names the five new ranges and the host file of each.
- R69 That section names the copy of skill-diet's licence and credits skill-diet (Nico Bailon, MIT) at the commit gstack names.
- R70 That section names each part that was left, with its reason: lines 175 to 180 of `ETHOS.md`, row A6 (lines 275 to 283 of `references/preamble-full.md`), row A11 (`model-overlays/fable-5.md` and `model-overlays/claude.md`), row S15 (lines 261 to 318 of `plan-eng-review/sections/review-sections.md`), the report template of row V4 (`qa/templates/functional-report-template.md`), lines 89 to 94 of `test-audit/SKILL.md`, the audit in lines 58 to 79 and 95 to 232 of that file, lines 12 to 38 of `write-skill/references/diet.md`, and both sources of row L12 (lines 87 to 95 of `complexity-killer/SKILL.md`, lines 3 and 22 to 24 of `docs/cut-skills.md`).
- R71 That section says what upstream's commit of 2026-12-28 holds of this take: the file of the contract map is deleted there, the four other ranges and the licence file are unchanged, and no later version was taken.
- R89 That section names Kitsune's own text of this take: everything outside the marker lines of the four files that got a block, and the sentences in the verifier's, the builder's and the retro's file that send an agent to them.
- R72 The re-sync steps of that section speak of every pinned range and name the five host files in the command of the last step.
- R100 That section's removal rule says what stays when a reader's copy goes: the manifest and the two licence copies, each while a pinned range needs it.
- R73 The README names `evidence.md` among the always-on rule files.
- R74 The README's paragraph on `references/` names the two new reference files, the block in `writing-good-tests.md` and the licence copy.
- R75 The README's credit line for gstack names the new blocks and skill-diet.
- R101 The README's paragraph on the agents names the value bar and the levels with the edit ladder for the builder, the contract map and the `Contracts:` part for the verifier, and the edit ladder for the retro.
- R76 `AGENTS.md` says in the comment of the gstack suite's command that the suite covers the check with several host files and the wiring of the passages.
- R88 `AGENTS.md` says in its bullet on vendored text that gstack's pinned ranges stand in host files, which the notice names.
- R77 The plugin's version is `4.15.0`.
- R78 `docs/specs/gstack-review/` is not changed by this take.
- R79 The committed catalogue still matches the skills and the agents.
- R80 The pull request says for each of the nine rows of the take whether it was taken, where it loads and what loads it, or why it was left.
- R81 The pull request names the step that makes the rule files live: `bash bootstrap/install.sh --only claude-config` from the main checkout, by Max.
- R82 The pull request gives the lines and the bytes of `claude/rules/evidence.md`.
- R83 The trial agent runs on the verifier's model and effort, in the first pass and again next to the check of a later fix round that changed `P/agents/verifier.md` or `P/references/contract-map.md`, the last such round always. Each run reads those two files as they then stand and goes through the map for the surface this take changes.
- R84 The pull request says what each run of the trial agent showed, with its minutes and its tokens, and which text it read.

## Design

Five ranges are pinned in the manifest take four wrote, at the same commit. Each stands as a block in the file its reader already opens or always has:

| Row | Range | Host file | Who reads it, and when |
|---|---|---|---|
| A2 | `references/preamble-full.md` 224-230 | `claude/rules/evidence.md` | Every session and every plugin agent, always |
| A4 | `ETHOS.md` 168-173 | `claude/rules/evidence.md` | Every session and every plugin agent, always |
| V4 | `qa/sections/system-functional.md` 25-45 | `P/references/contract-map.md` | The verifier, when the diff changes a surface without a UI |
| V6 | `test-audit/SKILL.md` 80-87 | `P/references/writing-good-tests.md` | The builder before its first test of a brief, and a session the testing rule sends there |
| L11 | `write-skill/SKILL.md` 71-95 | `P/references/guidance-levels.md` | The retro before a change, the builder on a step that changes guidance text, a session through the names file |

Take four's check reads one file for the blocks of a manifest. Blocks now stand in five files, so `check` takes several. A range must have its block in exactly one of them. `gstack-names.md` gets no new block, because every reader of the first pass reads it whole.

A probe showed that the always-on rule files are in the context of a plugin agent without a tool call. So one rule file reaches the sessions and the agents, and no agent file repeats it.

Each host file but the rule file says in Kitsune's own words what in its block does not hold here. The rule file says who the human is, what he decided already, which pull request comments are his, that a rule holds where a passage differs from it, and that a run that asks nobody records a blocker where the passage on gates asks for a human's decision. Without that last sentence the pipeline's rule that a stage takes the recommended answer and records a ruling would let a builder rule on skipping a test.

The engine removes HTML comments from a rule file before it reaches a session, so a reader of `evidence.md` does not see the marker lines. Its own text therefore speaks of the passage under each heading.

## Constraint mapping

| Max's line | Where the spec holds it |
|---|---|
| A slower run on the clock is a failure | R35, R36, R38, R40, R44: the map runs only for a surface without a UI, cites a test where one exists, has five minutes and is skipped in a fix check. R85: an old fault starts no fix round. R83 and R84 measure it |
| Token use he notices is a failure | R27, R28: the one always-on file has a bound. R54: the testing rule does not grow. R14: no reader of the first pass reads a line more. The three other texts are read only at the moment R34, R51, R61 and R64 name |
| Exact wording | R9 to R13 and R16 to R20: every range is a block that the check compares by hash |
| A requirement without a test blocks | R47 to R49 and R99: the bar never drops a requirement's test |
| No program of gstack's | R59: its eval files are named as absent. No helper is copied |
| A gate is his decision | R31, R32 |
| Text that lets a bounded bug ship stays out | No range holds such a sentence. Row S15, which does, is left (R70) |
| The pin stays | R1 |

## Out of scope

- Rows A6, A11, S15 and L12, and the parts of rows A4, V4, V6 and L11 that R70 names.
- A move of the pin to a later upstream commit.
- A change to `gstack-names.md`, to the readers, to the pipeline skill or to the reviewer's file.
- A new report field for the builder, and a new review pass in `AGENTS.md`.
- A measurement of whether an agent follows the new texts. The next runs show it, in the verifier's minutes and in the items a fix round gets.
- `docs/specs/gstack-review/`. Another session removed that folder from `main` after its feature shipped.
- The live copies under `~/.claude`. Max runs the installer after the merge.

## Areas of concern

- The contract map makes the longest agent of a pass do more. The five minutes, the rule to cite a test and the skip in a fix check bound it, and nothing proves the bound before a run on a repo with an API.
- In this repo every hook script is a surface without a UI, so the map applies to most of Kitsune's own changes. The suites prove most rows, and the verifier then cites them.
- A plugin agent in this run loads its file from the main checkout. So this run's builder, verifier and retro do not have the new sentences, and only the trial of R83 runs one of them.
- A rule file's block is invisible as a block to its reader. A later edit of the file's own paragraph must keep saying which text is upstream's.

## Open questions

None.

## Acceptance

Each requirement is proven at the highest seam that reaches it.

- R1 to R14: the gstack suite runs the vendoring script's `check` on the repo's own files with the five host files, compares the manifest's lines with the pins written out in the suite, and counts the blocks of each host file.
- R15 to R25, R87 and R90 to R92: the gstack suite calls `check` on the small upstream repository and target it builds itself, with one host file and with several, and reads the exit code and the one reason line. R22, R23 and R25 are also the cases of both suites that exist today, which pass unchanged but for the one wrong call that is no wrong call any more.
- R26 to R53, R55 to R67, R85, R86, R93 to R99 and R102 to R104: the texts an agent reads. The gstack suite checks that the file each requirement names holds its sentence, and for R27 and R28 it counts lines and bytes. No test can run a model, so these checks prove that the instruction is there, not that an agent follows it.
- R54: `wc -l claude/rules/testing.md` prints 12.
- R34 to R45, R85, R86 and R96 to R98, as behaviour: the trial agent that runs next to the check of the last fix round that changed `P/agents/verifier.md` or `P/references/contract-map.md` reads those files and reports a `Contracts:` part for this take's change. The session checks that part for one line for each row of the table and one for each contract that is not `pass`, each with its outcome.
- R68 to R76, R88, R89, R100 and R101: the gstack suite for the notice, the README and `AGENTS.md`.
- R77: `grep -F '"version": "4.15.0"' claude/plugins/kitsune/.claude-plugin/plugin.json` prints one line.
- R78: `git diff --stat --merge-base refs/remotes/origin/main -- docs/specs/gstack-review` prints nothing.
- R79: `bash claude/plugins/kitsune/scripts/catalogue.sh --check`.
- R80 to R82 and R84: a read of the pull request's text. The session that runs the pipeline puts their content into the shipper's brief, as the plan's section The pull request and the trial says.
- R83: the report of each run of the trial agent, kept with the run's stage reports. The run in the first pass read the text as the build wrote it.
- The whole: `bash test.sh` is green on the shipped commit.
