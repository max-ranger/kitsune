# Spec: one full pass, one fix, a check of the fix

Status: approved
Intent: ./intent.md

## Requirements

### The first pass

- R1 After the build, the pipeline starts three agents at the same time on the same working tree: a reviewer for the code part, a reviewer for the spec part, and the verifier. It waits for all three reports before the next stage.
- R2 The code part runs the code review and the security review on the whole change, the limits pass, and the spacing pass when the change touches UI files.
- R3 The spec part checks every requirement against the change, the plan against what was built, behaviour nobody asked for, and the docs.
- R4 The spec part lists every requirement without a test that proves it in its one report.
- R5 A first pass with no blocking finding, no nit that a fix round takes, and a verdict that ships goes to ship with no fix round. A verdict that ships is `pass`, or `partial` with nothing under `Blocking`.

### The fix rounds

- R6 Otherwise one fix round takes every blocking finding of both reviewers, every nit that a fix round takes by the rule in `rules/git.md`, and every item the verifier lists under `Blocking`.
- R7 What the verifier lists under `Gaps` is in no fix brief. It stays the "Not verified" list of the PR.
- R8 The pipeline records the state of the working tree before each fix round and after it, as two ids that can be compared.
- R9 A run has at most two fix rounds. A send-back is a run of its own with its own two, and the round that takes the owner's comments is its first.

### The fix check

- R10 After a fix round, the pipeline starts two agents at the same time: a reviewer for the fix part and the verifier with a fix-check brief.
- R11 The fix reviewer reports for every item of the fix brief whether it is closed or open, with the file and line that show it.
- R12 The fix reviewer reads the lines that differ between the two ids and reports each fault in them as `Blocking` or `Nit`.
- R13 In a first run the fix reviewer runs neither the code review skill nor the security review skill.
- R46 In a send-back the fix reviewer runs the code review skill once per fix check, with the files that differ between the two ids as its target.
- R14 The fix reviewer's last line is `blocking: N`, where N counts the open blocking items and the new blocking findings.
- R15 The verifier's fix check runs the project's full test, lint and type-check commands, proves again each item of the fix brief that a run can prove, and reports in the shape of a full verify.
- R52 The verifier's fix check boots the app and walks the spec's acceptance path again, as a full verify does, and writes the evidence anew.
- R53 Each item of a fix brief and each open finding carries `Blocking` or `Nit`, and its file and line where its report gives them.
- R54 An item that comes from the verifier and a comment of the owner in a send-back are `Blocking`.
- R16 A fix check with no open item, no new blocking finding, no new nit that a fix round takes, and a verdict that ships goes to ship.
- R17 A fix check that leaves something open, with a fix round left, starts the second fix round. Its brief holds exactly the open items, the new findings and the verifier's `Blocking` items.
- R18 The second fix round is followed by a second fix check.

### The end of a run

- R19 After the second fix check, when the verifier's commands line says `pass` and findings are still open, the PR is opened. Its text starts with a section `Open findings` that names each one with file, line and what is wrong.
- R20 After a fix check with nothing open, the PR text has no `Open findings` section.
- R21 After the second fix check, when the verifier's commands line says `fail`, the run stops with no PR and reports which command failed.
- R22 What ships is the state the last verifier run saw. No file changes between that run and the ship.
- R55 When the ship's commit is refused because a commit landed after the code review, the review runs once more: the code part in a first run, the last fix check in a send-back. Its report decides what follows as the report of any pass does, and the `Checked` section says that the code part ran twice.
- R23 The final report and the PR text carry a section `Checked`. It says what each part of the first pass covered, what each fix check covered with its two ids, and that lines outside the fix rounds were reviewed once.

### Send-back

- R24 A send-back has no first pass. It runs a fix round with the owner's comments, then a fix check, then a second fix round and fix check when something is open, then the ship.
- R25 A send-back that ends with open findings and a commands line that says `pass` replies on the PR, and the reply starts by naming each open finding.
- R26 A send-back that ends with a commands line that says `fail` pushes nothing and replies on the PR with what stopped it.

### The contract lines

- R27 Each agent of a pass that returns no contract line is started once more with the same brief, on its own, while the other reports of that pass are kept. A second report without the line stops the run with no PR. The repeat is not a fix round.
- R47 Every verifier report has a line `COMMANDS: pass` or `COMMANDS: fail`, followed by the first command that failed, right under its verdict line. It says whether the project's test, lint and type-check commands all passed.
- R48 A verifier report without the commands line is a report without its contract line.
- R51 A command that could not run in the verifier's environment is not a fail. The line then says `pass, not run:` with the command's name, and the report's `Gaps` say why. It counts as `pass` for what follows a pass.

### The run state

- R49 During a first pass and a fix check the run state holds a `review` entry and a `verify` entry that both say `running` and carry the same start time. Each gets `done` and its end time when its own agents have reported. The `stage` field says `review` while a reviewer of the pass still works, and `verify` once only the verifier does.

### The test table

- R28 A build brief ends with a table in the plan under the heading `Tests per requirement`: one row per requirement number of the spec, with the test file and test name that proves it.
- R29 A requirement that the spec's acceptance proves by a step and not by a test has that step in its row.
- R30 A requirement with neither a test nor an acceptance step gets its test written before the builder reports.
- R31 A fix brief brings the table in step with what the fix changed.
- R32 The spec part of the first pass checks every row. A row whose test does not exist, or does not exercise the requirement, is a blocking finding.

### The snapshot

- R33 The snapshot command prints one id for the working tree as it is, untracked files included and ignored files left out.
- R34 It changes neither the index, nor HEAD, nor any file of the working tree.
- R35 Two snapshots of an unchanged tree print the same id.
- R36 `git diff` between two ids shows a file that was changed, a file that was added and a file that was deleted in between.
- R37 Outside a git repository the command prints a reason on stderr, prints no id and exits non-zero.
- R50 When the snapshot command is denied or fails, the fix check runs without ids: the fix reviewer reads the files the fix round's report lists as changed, and the `Checked` section says that the ids are missing.

### The pane

- R38 The pane shows the limit of fix rounds as 2 in each place that shows it: the run card's title row, the stage bar, the band above the prompt and the tile of a finished run.
- R39 An agent that starts while two stage entries run is recorded under the running entry of its own kind: a verifier under `verify`, a reviewer under `review`, a builder under `build` or `fix`, a shipper under `ship`.
- R40 An agent that starts while no entry of its own kind runs is recorded under the first running entry, as before.
- R41 An agent's tokens are booked to the stage of the entry the agent was recorded under.
- R42 The tokens of an agent with no recorded entry are booked to the first running stage, as before.
- R43 A run's time counts a stretch in which two entries ran at the same time once.
- R44 The split of a finished run still shows each part's own time, so its parts can add up to more than the run's time.
- R45 A run whose entries do not overlap shows the same times as before.

## Design

The stages of a run become: build, first pass, then up to two times fix and fix check, then ship.

```
build
first pass:  reviewer (code) | reviewer (spec) | verifier      all at once
fix 1        snapshot before, builder, snapshot after
fix check 1: reviewer (fix)  | verifier (fix check)            both at once
fix 2        only when fix check 1 left something open
fix check 2
ship         with "Open findings" on top when fix check 2 left something open and the commands pass
```

The state file keeps its stage names. A first pass writes a `review` entry and a `verify` entry that run at the same time, and so does a fix check. The pane learns to book an agent to the entry of its kind and to count shared time once.

The reviewer stays one agent file with three parts. The brief names the part. A brief that names none is the whole review, as a session outside the pipeline uses it.

The snapshot is a small script that stages the working tree into a throwaway index under the git folder and prints the tree id. `git stash create` leaves out untracked files, and a feature's new files are untracked until the ship.

The review gate needs no change. It accepts a commit against the HEAD the code review ran on. In a first run no commit lands before the ship, so the first pass's code review still counts at the ship. In a send-back HEAD is the commit that was shipped, so the fix reviewer runs the code review there (R46). What is uncommitted in a send-back is the fix alone, and the target keeps the review on its files.

## Constraint mapping

| Constraint (from intent) | How the design satisfies it |
|---|---|
| A real bug reaches a PR | Two reviewers and the verifier look at the whole change at once, where one reviewer did before. The fix check reads every line a fix wrote. The cost that stays is named: a fault of the first build that only a later full review would find |
| A run waits for Max | No stop for an open finding. The one stop left before a PR is a failing test, lint or type-check command after the second fix check |
| Nits and gaps left open | Both fix rounds take every nit a fix round takes. Only what survives the second fix check is open, and the PR names it on top |
| Max cannot see what was checked | The `Checked` section in the report and the PR |
| A verifier run before the ship | Every fix check has a verifier run of the full commands and a new boot of the app (R52), and nothing changes after it |
| Only green heads are pushed | R21 and R26. R51 names the one case that is pushed without a run of a command: the command could not run at all, and the PR says so |

## Out of scope

- gstack's reader prompts for the first pass, and a third reviewer.
- A script that checks tests against requirement numbers.
- What counts as blocking. Docs misses and untested requirements still block.
- The review sections in other repos' `AGENTS.md`.
- The retro, the mod's send-back start and its cleanup after a merge.

## Areas of concern

- Three agents share one working tree. The verifier writes evidence files while the reviewers read. Handling: the reviewers are told that files under the feature's evidence folder are the verifier's, not the change.
- The engine may hand back the three reports at different times. Handling: the skill says to wait for all of them, and R27 covers a missing line per agent.
- A session isolated in a worktree may refuse to run the snapshot script, since it sits outside the worktree. Handling: R50. The round goes on, the fix reviewer reads the files the builder lists, and the `Checked` section says so. Whether it is refused is not known until the first run.
- A first-build fault that only a second full review would find now reaches the PR. Handling: named in the PR's `Checked` section. Measured on the next three runs.
- No run has used the new stages. The first pipeline run after the merge is the proof.

## Open questions

- [ ] None that blocks the build.

## Acceptance

- R33 to R37: `bash claude/plugins/kitsune/tests/tree-snapshot.test.sh`, against throwaway repos.
- R38 to R45: `claude plugin test claude/plugins/kitsune` on the terminal CLI and on the desktop app's own engine.
- R1 to R32 and R46 to R55 are text in the pipeline skill and four agent files. No test in this repo runs a pipeline. They are proven by a read of each requirement against those files in the review of this change, and by the first pipeline run after the merge, sorted with the run digest.
- `bash test.sh` passes, with the new suite in it.
