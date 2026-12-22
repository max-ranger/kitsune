# Implementation Plan: one full pass, one fix, a check of the fix

Status: approved
Spec: ./spec.md

## Overview

The pipeline skill gets new stages: a first pass by three agents at once, up to two fix rounds, and a fix check after each that looks at the fix alone. A small script gives the fix check the exact lines a fix changed. The pane learns that two stage entries can run at the same time. This change is built in the shaping session, in a worktree, without builder, reviewer or verifier agents, because the pipeline's own loop is what it replaces.

## Architecture Decisions

- Stage names in the state file stay `build`, `review`, `fix`, `verify`, `ship`. A first pass and a fix check each write a `review` entry and a `verify` entry that run at the same time. No new name, so older run records still read.
- One reviewer agent file with three parts, named by the brief. The shared rules (edit nothing, the report's shape, the contract line) stay in one place.
- The test table lives in the plan, not in a report. It survives from the builder to the reviewer without the orchestrator copying it, and it ships with the PR.
- The snapshot stages the tree into a throwaway index and prints the tree id. Nothing is committed before the ship, so a commit-based comparison has nothing to compare.
- The pane books an agent by its kind and counts shared time once. Nothing else in the pane changes.

## Task List

### Phase 1: code with tests

## Task 1: the snapshot script

**Description:** `scripts/tree-snapshot.sh` prints the tree id of the working tree, untracked files included, ignored files left out, through an index file it creates under `<git dir>/ranger/` and removes on exit.

**Requirements:** R33, R34, R35, R36, R37

**Consumes:** nothing.
**Produces:** `bash <plugin root>/scripts/tree-snapshot.sh`, run in the repo, prints one 40-character id on stdout. Exit 0 on success. Outside a repo: a reason on stderr, no stdout, exit 1.

**Acceptance criteria:**
- [ ] Each of R33 to R37 has a test in `tests/tree-snapshot.test.sh` that fails without the behaviour.
- [ ] `shellcheck -S warning` is clean for the script and the test.

**Verification:**
- [ ] `bash claude/plugins/kitsune/tests/tree-snapshot.test.sh`

**Files likely touched:** `claude/plugins/kitsune/scripts/tree-snapshot.sh`, `claude/plugins/kitsune/tests/tree-snapshot.test.sh`, `test.sh`, `AGENTS.md` (the commands list and the shellcheck line already cover `scripts/*.sh`).

## Task 2: the pane

**Description:** Three changes in `hooks/register.tsx`. The limit shown is 2. An agent is recorded under the running entry of its kind, and its tokens go to that entry's stage. A run's time counts overlapping entries once.

**Requirements:** R38, R39, R40, R41, R42, R43, R44, R45

**Consumes:** the state file as the pipeline skill writes it in task 6: two entries with `status: running` during a first pass and a fix check.
**Produces:** nothing a later task reads.

**Acceptance criteria:**
- [ ] The tests that show `fix N/3` and `the limit is 3` show 2.
- [ ] Each of R39 to R44 has a test in `hooks/kitsune.test.tsx` that fails without it. R45 is the older time tests, which stay as they are.

**Verification:**
- [ ] `claude plugin test claude/plugins/kitsune` and `claude plugin validate claude/plugins/kitsune` on the terminal CLI.
- [ ] The same two on the desktop app's own engine.

**Files likely touched:** `claude/plugins/kitsune/hooks/register.tsx`, `claude/plugins/kitsune/hooks/kitsune.test.tsx`.

### Checkpoint: code
- [ ] `tree-snapshot.test.sh` and the mod tests pass on both engines.

### Phase 2: the agents and the skill

## Task 3: the builder's test table

**Description:** `agents/builder.md` gets the table step before the docs check, for a build brief and a fix brief.

**Requirements:** R28, R29, R30, R31

**Produces:** the heading `Tests per requirement` in the feature's `plan.md`, columns requirement, test file, test name or acceptance step.

## Task 4: the reviewer's three parts

**Description:** `agents/reviewer.md` names the parts `code`, `spec` and `fix`, what each does and what each leaves alone.

**Requirements:** R2, R3, R4, R11, R12, R13, R14, R32, R46

**Consumes:** the table heading from task 3. A fix brief with two ids from task 1.
**Produces:** the brief's first line `Part: code`, `Part: spec` or `Part: fix`, and the second line `Send-back` for a fix part in a send-back. The last line `blocking: N` in every part.

## Task 5: the verifier's fix check

**Description:** `agents/verifier.md` gets the brief that starts with `Fix check`, and every report gets the commands line.

**Requirements:** R15, R47, R51, R52

**Produces:** the line `COMMANDS: pass` or `COMMANDS: fail <command>` under `VERDICT:` in every report, a fix check included.

## Task 6: the pipeline skill

**Description:** `skills/pipeline/SKILL.md`: the stages, the send-back, the rules that hold the whole run and the report.

**Requirements:** R1, R5, R6, R7, R8, R9, R10, R16, R17, R18, R19, R21, R22, R23, R24, R26, R27, R48, R49, R50, R51, R53, R54, R55

**Consumes:** the part names from task 4, the `Fix check` brief and the commands line from task 5, the snapshot command from task 1.

## Task 7: the shipper

**Description:** `agents/shipper.md`: the `Open findings` section on top of the PR text or the send-back reply, and the `Checked` section.

**Requirements:** R19, R20, R23, R25

### Phase 3: docs and the full run

## Task 8: docs and version

**Description:** `references/model-routing.md` (the two reviewers, the fix reviewer, the verifier's fix check), both READMEs, `references/NOTICE.md` (where the design came from, and the line that names three fix rounds), `plugin.json` to 4.9.0, the catalogue check.

**Requirements:** none. These files describe what tasks 1 to 7 built.

## Task 9: the full run

**Verification:**
- [ ] `bash test.sh`
- [ ] The mod tests and both validates on the desktop app's own engine.
- [ ] `/code-review` on the diff, each spec requirement R1 to R32 read against the files.

## Tests per requirement

R1 to R32 and R46 to R55 are sentences in the pipeline skill and the agent files. No test in this repo runs a pipeline, so each is proven by the acceptance step the spec names: a read of the requirement against the sentence that carries it, and the first pipeline run after the merge.

| Requirement | Test file | Test name or acceptance step |
|---|---|---|
| R1 | none | Acceptance step: read against `claude/plugins/kitsune/skills/pipeline/SKILL.md`, the paragraph on a pass and stage 2 |
| R2 | none | Acceptance step: read against `claude/plugins/kitsune/agents/reviewer.md`, `Part: code` |
| R3 | none | Acceptance step: read against `claude/plugins/kitsune/agents/reviewer.md`, `Part: spec` |
| R4 | none | Acceptance step: read against `claude/plugins/kitsune/agents/reviewer.md`, `Part: spec`, the test table paragraph |
| R5 | none | Acceptance step: read against `claude/plugins/kitsune/skills/pipeline/SKILL.md`, the table, row "Nothing open" |
| R6 | none | Acceptance step: read against `claude/plugins/kitsune/skills/pipeline/SKILL.md`, "What a pass leaves open" and stage 3 |
| R7 | none | Acceptance step: read against `claude/plugins/kitsune/skills/pipeline/SKILL.md`, the sentence on the verifier's `Gaps` |
| R8 | none | Acceptance step: read against `claude/plugins/kitsune/skills/pipeline/SKILL.md`, stage 3, the snapshot before and after the round |
| R9 | none | Acceptance step: read against `claude/plugins/kitsune/skills/pipeline/SKILL.md`, the table's second row, the rule on two fix rounds, send-back item 2 |
| R10 | none | Acceptance step: read against `claude/plugins/kitsune/skills/pipeline/SKILL.md`, stage 4 |
| R11 | none | Acceptance step: read against `claude/plugins/kitsune/agents/reviewer.md`, `Part: fix`, step 3 |
| R12 | none | Acceptance step: read against `claude/plugins/kitsune/agents/reviewer.md`, `Part: fix`, steps 1 and 4 |
| R13 | none | Acceptance step: read against `claude/plugins/kitsune/agents/reviewer.md`, `Part: fix`, step 2, the brief without `Send-back` |
| R14 | none | Acceptance step: read against `claude/plugins/kitsune/agents/reviewer.md`, `Part: fix`, the report paragraph |
| R15 | none | Acceptance step: read against `claude/plugins/kitsune/agents/verifier.md`, the `Fix check` paragraph |
| R16 | none | Acceptance step: read against `claude/plugins/kitsune/skills/pipeline/SKILL.md`, the table, row "Nothing open", after a fix check |
| R17 | none | Acceptance step: read against `claude/plugins/kitsune/skills/pipeline/SKILL.md`, stage 3, "what the pass left open as the whole brief" |
| R18 | none | Acceptance step: read against `claude/plugins/kitsune/skills/pipeline/SKILL.md`, the table's second row, "A fix round, then its fix check" |
| R19 | none | Acceptance step: read against `claude/plugins/kitsune/skills/pipeline/SKILL.md`, the table's third row, and `claude/plugins/kitsune/agents/shipper.md`, the open findings paragraph |
| R20 | none | Acceptance step: read against `claude/plugins/kitsune/agents/shipper.md`, the open findings paragraph, last sentence |
| R21 | none | Acceptance step: read against `claude/plugins/kitsune/skills/pipeline/SKILL.md`, the table's fourth row |
| R22 | none | Acceptance step: read against `claude/plugins/kitsune/skills/pipeline/SKILL.md`, the paragraph under the table |
| R23 | none | Acceptance step: read against `claude/plugins/kitsune/skills/pipeline/SKILL.md`, the `Checked` block and the report, and `claude/plugins/kitsune/agents/shipper.md`, step 4 |
| R24 | none | Acceptance step: read against `claude/plugins/kitsune/skills/pipeline/SKILL.md`, send-back items 2 to 4 |
| R25 | none | Acceptance step: read against `claude/plugins/kitsune/agents/shipper.md`, the open findings paragraph, the send-back sentence |
| R26 | none | Acceptance step: read against `claude/plugins/kitsune/skills/pipeline/SKILL.md`, the paragraph under the send-back steps |
| R27 | none | Acceptance step: read against `claude/plugins/kitsune/skills/pipeline/SKILL.md`, the rule on contract lines |
| R28 | none | Acceptance step: read against `claude/plugins/kitsune/agents/builder.md`, the tests per requirement paragraph |
| R29 | none | Acceptance step: read against `claude/plugins/kitsune/agents/builder.md`, the tests per requirement paragraph, the acceptance step sentence |
| R30 | none | Acceptance step: read against `claude/plugins/kitsune/agents/builder.md`, the tests per requirement paragraph, "gets its test now" |
| R31 | none | Acceptance step: read against `claude/plugins/kitsune/agents/builder.md`, the tests per requirement paragraph, the fix brief sentence |
| R32 | none | Acceptance step: read against `claude/plugins/kitsune/agents/reviewer.md`, `Part: spec`, the test table paragraph |
| R33 | `claude/plugins/kitsune/tests/tree-snapshot.test.sh` | the checks labelled `untracked:` |
| R34 | `claude/plugins/kitsune/tests/tree-snapshot.test.sh` | the checks labelled `untouched:` and `worktree: the main checkout is as before` |
| R35 | `claude/plugins/kitsune/tests/tree-snapshot.test.sh` | `unchanged: the same id twice` and `changed: another id` |
| R36 | `claude/plugins/kitsune/tests/tree-snapshot.test.sh` | the checks labelled `diff:` |
| R37 | `claude/plugins/kitsune/tests/tree-snapshot.test.sh` | the checks labelled `no repo:` |
| R38 | `claude/plugins/kitsune/hooks/kitsune.test.tsx` | `a finished run's tiles show its time, tokens, agents and fix rounds`, `an active run's title row has the feature with emphasis`, `row one holds the tokens once the record counts some, fix n/2 after a fix round`, `the stage bar shows the five steps, fix rounds fill review` (test names start with these words) |
| R39 | `claude/plugins/kitsune/hooks/kitsune.test.tsx` | `an agent that starts while two entries run goes under the entry of its kind` |
| R40 | `claude/plugins/kitsune/hooks/kitsune.test.tsx` | `an agent with no running entry of its kind goes under the first running entry` |
| R41 | `claude/plugins/kitsune/hooks/kitsune.test.tsx` | `an agent's tokens go to the stage it was recorded under` |
| R42 | `claude/plugins/kitsune/hooks/kitsune.test.tsx` | `the tokens of an agent with no entry go to the first running stage` |
| R43 | `claude/plugins/kitsune/hooks/kitsune.test.tsx` | `a run's time counts entries that ran side by side once, and the split keeps each part's own time` and `a live run whose review and verify run side by side counts their shared time once in its title` |
| R44 | `claude/plugins/kitsune/hooks/kitsune.test.tsx` | `a run's time counts entries that ran side by side once, and the split keeps each part's own time`, the legend and the split widths |
| R45 | `claude/plugins/kitsune/hooks/kitsune.test.tsx` | `a finished run shows its totals and where the time went instead of the stage bar` and `a send-back adds its pass to the first one` (test names start with these words), unchanged by this feature apart from the limit |
| R46 | none | Acceptance step: read against `claude/plugins/kitsune/agents/reviewer.md`, `Part: fix`, step 2, and `claude/plugins/kitsune/skills/pipeline/SKILL.md`, send-back item 3 |
| R47 | none | Acceptance step: read against `claude/plugins/kitsune/agents/verifier.md`, the report block and the `COMMANDS:` paragraph |
| R48 | none | Acceptance step: read against `claude/plugins/kitsune/skills/pipeline/SKILL.md`, the rule on contract lines |
| R49 | none | Acceptance step: read against `claude/plugins/kitsune/skills/pipeline/SKILL.md`, the paragraph on a pass, and stage 4 for the entries of a fix round |
| R50 | none | Acceptance step: read against `claude/plugins/kitsune/skills/pipeline/SKILL.md`, stage 3, last sentence, and the `Checked` paragraph. `claude/plugins/kitsune/agents/reviewer.md`, `Part: fix`, step 1 |
| R51 | none | Acceptance step: read against `claude/plugins/kitsune/agents/verifier.md`, the report block and the `COMMANDS:` paragraph |
| R52 | none | Acceptance step: read against `claude/plugins/kitsune/agents/verifier.md`, the `Fix check` paragraph, and `claude/plugins/kitsune/skills/pipeline/SKILL.md`, stage 4 |
| R53 | none | Acceptance step: read against `claude/plugins/kitsune/skills/pipeline/SKILL.md`, stage 3 and the table's third row, `claude/plugins/kitsune/agents/reviewer.md`, `Part: fix`, and `claude/plugins/kitsune/agents/shipper.md`, the open findings paragraph |
| R54 | none | Acceptance step: read against `claude/plugins/kitsune/skills/pipeline/SKILL.md`, stage 3, the sentence on items from the verifier and the owner |
| R55 | none | Acceptance step: read against `claude/plugins/kitsune/skills/pipeline/SKILL.md`, stage 5, the review-gate deny, and the `Checked` paragraph |

## Review Focus

Failure modes the spec implies that no test here exercises:

1. The engine hands back the three reports of a first pass at different times, and the orchestrator moves on after the first. A finding of a later report is then never fixed.
2. The verifier writes evidence files while a reviewer reads the tree. A reviewer reports them as behaviour nobody asked for.
3. A session isolated in a worktree refuses the snapshot script because it sits outside the worktree. The fix check then runs on the builder's list of changed files (R50), which no test here exercises.
4. A fix round changes a file that `.gitignore` covers. The snapshot does not see it, so the fix reviewer does not read it.
5. A fix check finds new nits every time. The limit of two rounds ends it, and the PR names what is left.

## Risks

- The pane is 2,400 lines with over 400 tests. A change to how time adds up can shift a number in a test that looks unrelated. Mitigation: R45, the older time tests stay as they are.
- The skill text is the program. A sentence that can be read two ways gives two behaviours. Mitigation: each stage says what starts it, what it gets and what ends it.
