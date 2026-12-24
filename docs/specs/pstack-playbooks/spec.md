# Spec: pstack's playbooks in Kitsune's own skills and agents

Status: approved
Intent: ./intent.md

Words used below. A **playbook** is one file of pstack's `skills/poteto-mode/playbooks/` folder. A requirement names it by its file name without the ending `.md`. The **copies folder** is the plugin's folder of pstack byte copies. The **pin file** is the file in it that pins each copy to a git blob id. The **copy script** is the script that copies and checks those files. The **index rule** is the new always-on rule. The **names reference** is the new reference file of the plugin. The **fixed points** are the rules of Kitsune that hold whatever a playbook says. A **pointer** is a playbook's path as Kitsune's own files write it, `playbooks/<name>.md`, as in `playbooks/bug-fix.md`.

"Playbook" has a second meaning in Kitsune: a chore note in the brain's `tasks/` space, which the task skill and the operator run. This spec never means that one.

## Requirements

### The copies

- R1 Each of these fifteen playbooks is in the copies folder at the path upstream gives it, byte for byte as the pinned commit holds it: `authoring-a-skill`, `autonomous-run`, `bug-fix`, `feature`, `hillclimb`, `investigation`, `multi-phase-plan`, `pause-safely`, `perf-issue`, `prototype`, `refactoring`, `runtime-forensics`, `session-pickup`, `trace-forensics`, `visual-parity`.
- R2 The pin file pins each of the fifteen with one line that holds its git blob id.
- R3 The pin file's commit line and every line it had before are unchanged.
- R4 None of these seven playbooks is anywhere in the copies folder: `autopilot-full`, `autopilot-stack`, `babysit`, `eval`, `opening-a-pr`, `shipping`, `worktree-cleanup`.
- R5 The copy script is unchanged.
- R6 The copy script's check passes on the repo's copies.
- R7 The test of the copy script writes out the pin file's line of each copied playbook, so a playbook that leaves the folder together with its line fails the test.
- R8 Where a copied playbook names another playbook by its path, that playbook is copied too.

### The index rule

- R9 A rule that loads in every session, with no path filter, has one line per copied playbook: its pointer, then the work it fits.
- R10 The index rule names no playbook that is not copied.
- R11 The index rule says where the copies are and that a playbook is read with the Read tool before the work it fits.
- R12 The index rule says where the names reference is.
- R13 The index rule says that a reply names each playbook that was read and the step it shaped.
- R14 The index rule says that a rule, a repo's agent guide, a gate, a skill's own steps and an agent's own file outrank a pstack playbook wherever they differ.
- R15 The index rule is Kitsune's own text. It has no `pstack:begin` marker and no sentence of upstream's. A phrase in quotes that names a thing is allowed.
- R16 The index rule says that it is about pstack's checklists for coding work, and not about the playbooks in the brain's `tasks/` space.

### The names reference

- R17 The names reference is a file of the plugin outside the copies folder.
- R18 For each of these names the copied playbooks use, the names reference has a table row that says what stands for it in a pipeline run and what in a session: a full model id, "your configured model", "the Subagents section" and "reasoning level". Delegating to a subagent, parallel subagents and one owner per worktree. `/loop`. The control skill. `AskQuestion`, "ask the user" and "the operator". "Opening a PR", a measurement cited in the PR and stacked PRs. The commit lines and the `wip:` commit. "merged" and a merge as part of a condition. `architect`. `interrogate`. `arena`. `tdd`. `why`. `unslop`. `figure-it-out`. `show-me-your-work`. `create-skill`. `benchmark-checklist` and a principle by name. `poteto-mode` and the sections of its mode file. `babysit`. A playbook's title used as a route. `agent-transcripts`, the Cursor projects folder and a cloud agent's URL. The resume note under `/tmp/`. The image diff. The throughput checkpoint. The live process. A fix outside the task in its own PR.
- R19 The names reference says what an agent does with a name that has no row: it skips that pointer, goes on with the playbook, and says so in one line of its reply.
- R20 The names reference states these fixed points: the builder never commits, the shipper and the `pr` skill own the commits and the pull request, nobody but Max merges, a pipeline agent asks nobody, the pipeline's two fix rounds and three failed attempts at one signal stay its bounds, with R82 saying which attempts of a hillclimb do not count, no code is committed before its review, and a pull request closes its own nits and small gaps.
- R21 The names reference says that a pause makes no `wip:` commit of code that was not reviewed. The resume note carries the state and the edits stay in the working tree.
- R22 The names reference says that a session reads only the transcripts of its own workspace, never another workspace's folder.
- R23 The names reference says that nothing is injected into or changed in a running process the session did not start.
- R24 The names reference says that a process Max named in the session is the one exception to R23.
- R25 The names reference says that nothing is injected into or changed in a production system.
- R26 The names reference says that a word such as "mandatory" or "no skip" in a playbook lifts none of the fixed points.
- R27 The names reference names each of the seven playbooks that were not taken, by its title, and what does its job in Kitsune.
- R28 For the image diff of the visual parity playbook the names reference names the repo's own screenshot comparison.
- R29 The names reference says that in a repo without a screenshot comparison a pipeline agent records a blocker.
- R30 The names reference says that in a repo without a screenshot comparison a session asks Max which tool to add.
- R31 The names reference says that no agent adds a screenshot tool on its own.
- R32 The names reference spells no full model id. It names models by alias.
- R33 The names reference says that it is about pstack's playbooks and not about the playbooks in the brain's `tasks/` space.
- R74 The names reference says that a rule, a repo's agent guide, a gate, a skill's own steps and an agent's own file outrank a playbook wherever they differ.
- R75 The names reference says, in its fixed points and in the row of the benchmark checklist, that only a process the agent or session started itself is stopped to get a quiet machine for a measurement. Any other load stays and is named in the reply.
- R76 The names reference says that in a pipeline run a rejected attempt is undone by reversing its own edits, never with `git checkout`, `git restore`, `git stash` or `git reset`.
- R77 The names reference says that the same holds in a session while the work is uncommitted.
- R78 The names reference says that in a pipeline run a measurement a playbook wants cited in the pull request goes into `rulings.md` as a row, which the shipper puts into the pull request it opens.
- R79 The names reference says that the builder's report keeps the order of the commits a playbook asks for, and that the shipper makes one commit for the whole feature.
- R80 The names reference says that the resume note goes into the day's session note in the brain whenever another session may resume, and that an existing note is never written over.
- R81 The names reference says that the resume note is a file in the session scratchpad only when the same session resumes.
- R82 The names reference says that an attempt a hillclimb rejects is no failed attempt while its harness and its regression gate still run green.
- R83 The names reference says that the plan names the target of a hillclimb step and the most attempts it gets.
- R84 The names reference says that a plan which names no ceiling for such a step is a blocker.
- R93 The names reference says that in a pipeline run a follow-up is named in the report and in a row of `rulings.md`, which the shipper puts into the pull request it opens.
- R95 The names reference says that in a session a follow-up is named in the session's pull request, or in its reply when it opens none.
- R96 The names reference says that in a send-back the row of a measurement reaches the pull request in the commit.
- R97 The names reference says that in a send-back the row of a follow-up reaches the pull request in the commit.
- R98 The names reference says that in a session a small gap inside the task is closed in the same change.
- R99 The names reference says that in a session a second pull request is opened only when Max asked.
- R100 The names reference says that in a pipeline run a small gap inside the feature is closed in the same change.
- R101 The names reference says that in a pipeline run the shipper opens the feature's one pull request through the `pr` skill.
- R102 The names reference says that in the row of a measurement the decision is the change that was kept.
- R103 The names reference says that in the row of a measurement the why holds the number before, the number after and the command that measured them.
- R104 The names reference says that the shipper never sees the builder's report.
- R105 The names reference says that in a session a pull request goes through the `pr` skill.
- R106 The names reference says that in a session a feature gets one pull request.
- R107 The names reference says that in a session a feature gets more than one pull request when Max asked for more.

### The pointers in Kitsune's own files

- R34 Every pointer in the index rule, the names reference, the plan template, an agent file, a skill file or the repo's agent guide names a copied playbook.
- R35 The builder's file, the verifier's file, the reviewer's file, the bug skill and the feature skill each name the names reference by its path in the plugin. The plan template names it as the file next to it.
- R36 The builder's file says which playbook to read before a step it fits: `refactoring` for a step that changes structure and keeps behaviour, `bug-fix` for a fix item or a step that corrects a fault, `perf-issue` for a step that must move a measured number, `hillclimb` for a step that must move a number over many attempts against a target, `visual-parity` for a step that moves a screen to new code and must look the same.
- R37 The builder's file says that the plan, the spec and the builder's own file decide what is built and what the builder may do, and that a playbook shapes only how a step is done.
- R38 The builder's file says that the builder commits nothing, opens no pull request, starts no subagent and asks nobody, whatever a playbook says.
- R39 The builder's report names each playbook it read and the step it shaped.
- R40 A builder that read no playbook says so in the same place of its report.
- R41 The verifier's file says to read `perf-issue` and the benchmark checklist before it proves a claim that states a measured number.
- R42 The verifier's file says to read `visual-parity` before it proves a claim that a screen looks as it did before.
- R43 The verifier's file says to name the playbook it read in the `Evidence` line of that claim.
- R44 The reviewer's file says that a change which only fails to follow a playbook is no finding, neither blocking nor a nit.
- R45 The reviewer's file says that a playbook which explains a fault the reviewer reports is named in the finding, once the reviewer read its file.
- R46 The bug skill says which playbook fits which case: `bug-fix` for a fault with a reproduction, `perf-issue` for a performance drop, `runtime-forensics` when the evidence must come from a running process, `trace-forensics` when a capture already exists.
- R47 The bug skill says to read `bug-fix` or `perf-issue` once its red command exists.
- R48 The bug skill says to read `runtime-forensics` or `trace-forensics` as soon as the evidence is a running process or a capture, also when no red command could be built.
- R49 The bug skill says that it holds wherever it and a playbook differ.
- R50 The bug skill's description is unchanged.
- R51 The feature skill says that a fork which a throwaway run of at most about 15 minutes can settle is settled by that run, as the `prototype` playbook says, and is not asked.
- R52 The feature skill says that this run writes only in the session scratchpad and nothing in the repo.
- R53 The feature skill says to read the `feature` playbook before it writes the plan.
- R54 The feature skill says to read the `multi-phase-plan` playbook before it writes a plan that lands as more than one pull request.
- R55 The feature skill's one-screen summary names the playbooks that were read.
- R56 The plan template says that a step which changes structure and keeps behaviour names the test or harness that pins the behaviour, as the `refactoring` playbook says.
- R57 The plan template says that a change which lands as more than one pull request is planned as the `multi-phase-plan` playbook says.
- R58 The plan template says that a plan more than one agent builds writes the throughput checkpoint of the `feature` playbook.
- R59 The plan template says that a plan one agent builds leaves the throughput checkpoint out.
- R85 The verifier's file says that the verifier stops no process it did not start itself.
- R86 The builder's file says that an attempt a playbook tells it to revert is undone by reversing its own edits, never with `git checkout`, `git restore`, `git stash` or `git reset`.
- R87 The plan template says that a pipeline run builds one pull request, so a plan for more than one covers the first.
- R88 The plan template says that the later pull requests are follow-ups, named in the spec's `Out of scope` section and in one row of `rulings.md`.
- R89 The feature skill says that a pipeline run builds one pull request, so a plan for more than one covers the first.
- R90 The feature skill says that the later pull requests are follow-ups, named in the spec's `Out of scope` section and in a row of `rulings.md`.
- R91 The feature skill says that it holds wherever it and a playbook differ: the build follows in the same turn unless Max said "shape only", and nothing waits for a second go.
- R94 The plan template says that a step which must move a number over many attempts against a target, the work of the `hillclimb` playbook, names the metric, the target and the most attempts it gets, and that without that ceiling the builder records a blocker.

### What stays as it is

- R60 The pipeline skill, the shipper's file, the model routing table, every hook script, every git hook, the principles rule and the committed catalogue are unchanged.

### The records

- R61 The NOTICE file names the fifteen playbooks as taken, and the index rule and the names reference as Kitsune's own text.
- R62 The NOTICE file names each thing not taken with its reason: the seven playbooks, upstream's page that adapts pstack to Claude Code, and the lines of the mode file that route to a playbook.
- R63 The NOTICE file names the autopilot playbook it took an idea from by its real upstream path, under `skills/poteto-mode/playbooks/`.
- R64 The NOTICE file credits mattpocock/skills for the plan template's line on vertical slices and the wide refactor.
- R65 The NOTICE file credits mattpocock/skills for the sentence on the seam in the spec skill and in the feature skill.
- R66 The NOTICE file names no path under `docs/decisions/`. Each of the two places that named one names the brain's decision note that holds those reasons.
- R67 The NOTICE file's steps for a re-sync cover the playbooks: the test's line per playbook, the set of pointers the copies hold among themselves, the index rule and the names reference.
- R68 The README's list of rules names the index rule.
- R69 The README's paragraph on the references names the playbooks and the names reference.
- R70 The repo's agent guide says that the byte copies keep upstream's text, a model id included, next to its rule that models are named by alias.
- R71 The agent guide's line for the test of the copy script says that it also checks the playbook pointers.
- R72 The plugin's version is 4.11.0.
- R73 The full suite passes, with the validation of the plugin and of the marketplace run and not skipped.
- R92 The README's credits line for mattpocock/skills names the plan template's line on vertical slices and the wide refactor, and the sentence on the seam in the spec skill and in the feature skill.

## Design

**Whole files, upstream's layout.** The fifteen playbooks are copied whole into the copies folder under the path upstream uses. The pin file gains one line per file. The copy script already copies and checks any path a line of the pin file names, which a trial on a scratch copy of the folder showed: copy, check and a second copy all exit 0 with the fifteen lines added. So the script does not change.

**Why not all twenty-two.** Seven playbooks describe work Max decided against or that belongs to the third take. `babysit` is a poller on a pull request. `shipping` and `autopilot-full` merge. `autopilot-stack` stops before the merge, but it is the run of `autopilot-full` over several pull requests, and that run is not taken. `eval` rests on a judge from another vendor. `opening-a-pr` belongs to the third take, which decides on pstack's PR template. `worktree-cleanup` needs pstack's audit program and Cursor's folders, and Kitsune has its own cleanup after a merge.

**The names reference is Kitsune's, and it sits outside the copies folder.** The check fails on any file in the copies folder the pin file does not name. So the names reference is a plugin reference file next to that folder. Upstream's own page for Claude Code is not copied in this take: it has entries for some of the names these playbooks use, and it maps to pstack skills Kitsune does not have. The third take, whose skills use Cursor's tool names throughout, can take it.

**Two carriers.** Text loads only where a file already loads. The index rule reaches every session. The pointers in the builder, the verifier, the reviewer, the bug skill, the feature skill and the plan template reach the moment the work is done, and they name the plugin's own path, so they hold before Max's setup step copies the rule into his home folder. Five playbooks have the rule as their only carrier: `investigation`, `pause-safely`, `session-pickup`, `autonomous-run` and `authoring-a-skill`.

**Precedence.** A playbook shapes how a piece of work is done. What is built, who commits, who merges and who is asked are decided by the rules, the agent guide, the gates, a skill's own steps and the agent files. The names reference lists the fixed points, so an agent that meets "commit liberally" or "Run Opening a PR" in a playbook knows what it does instead.

**One pull request per run.** A pipeline run builds one plan into one pull request. So a change that needs several is planned for its first one, and the later ones are follow-ups the pull request names (R87 to R90).

**Seeing that it is used.** The builder's report and the feature skill's summary name the playbooks read, as the principles are named since the first take. Max sees in a run's report whether a playbook was read.

**Two file names that cannot be mixed up.** The index rule and the names reference get different file names, and both carry `pstack` in the name, because "playbook" already names a chore note of the brain.

**The tests** live in the test of the copy script, the seam that already checks the repo's own copies. They pin each playbook's line in the pin file, check both directions between the index rule and the fifteen names, tie each index line to words of its own description, check that every pointer in Kitsune's own files resolves and that the folder in front of it is the right one, check a few words of each fixed point, check that each wired file holds its pointers on a line with the words of their case, and check that the names reference has a full row for each name of R18.

## Constraint mapping

| Constraint (from intent) | How the design satisfies it |
|---|---|
| Upstream's text is never retyped | Byte copies through the copy script, pinned by blob id (R1, R2, R6). The index rule and the names reference are Kitsune's own words (R15, R61) |
| Nothing from the clone is run | The copy script reads git objects from the clone and runs nothing in it |
| No other vendor's judge, no poller, no outside message | `eval` and `babysit` are not taken, and `arena` has a row that says so (R4, R18, R27) |
| Max merges, no commit before review, no question in a run | The fixed points (R20, R21, R26, R38) |
| A pull request closes its own nits and small gaps | R20 |
| No less autonomy, no setup nobody calls | Pointers at the place of work (R36 to R59), a report line (R39, R55), nothing new that asks Max |
| The copy script, the pipeline skill, the shipper and the gates stay | R5, R60 |

## Out of scope

- pstack's skills and its PR template. That is the third take.
- The seven playbooks of R4, and upstream's page for Claude Code.
- A tool for comparing screenshots. Each repo uses its own.
- A change to the pipeline's stages, to the model routing or to any gate.
- Running the machine setup. Max copies the new rule into his home folder with the setup's config step, from the main checkout.
- The brain's project note. The retro writes it after the merge.

## Areas of concern

- The index rule costs context in every session. Handling: one line per playbook, no upstream text, no examples.
- A playbook's wording is strong ("Mandatory", "no skip"). Handling: the precedence line in the rule, the fixed points in the names reference (R26), and R38 in the builder's file.
- The copies hold a full model id, which the agent guide forbids elsewhere. Handling: R70 names the exception and R32 keeps Kitsune's own file free of ids.
- The rule is live only after Max's setup step. Handling: the wired pointers use the plugin's path, and the pull request says which five playbooks wait for the step.
- No agent of the build's own run loads the new paragraphs, since the plugin loads from the main checkout. Handling: the tests prove the text, and the pull request lists the first real use as not verified.

## Open questions

None.

## Acceptance

The seam is the test of the copy script, which the full suite runs, together with the copy script's own check. A requirement on wording is proven by the test where a string can show it, and by a read of the sentence for the rest.

- R1, R6: the copy script's check exits 0 on the repo's copies.
- R2, R7: the test's line per playbook finds each line of the pin file.
- R3: `git diff` of the pin file against the base branch shows added lines only.
- R4: the test finds no file of the seven names anywhere in the copies folder.
- R5, R60: `git diff --stat` against the base branch lists none of those files.
- R8: the test finds the pointers inside the copies and each one's file.
- R9: the test finds, for each of the fifteen names, a line of the index rule that starts with its pointer and goes on with words, and in it the literal words of its own description. A read confirms that the words name the work.
- R10, R34: the test resolves every pointer in Kitsune's own files.
- R11, R12: the test finds the folder of the copies and the path of the names reference in the index rule. A read confirms the sentences.
- R14: the test finds the words of the precedence in the index rule. A read confirms the rest of the bullet.
- R15: the test finds no `pstack:begin` in the index rule. A read confirms that no sentence is upstream's.
- R17, R18: the test finds the names reference outside the copies folder, and for each name of R18 a table row with a filled cell for the pipeline run and for the session.
- R20 to R26, R74, R82 to R84: the test finds words of each fixed point in a bullet of the names reference. A read confirms the rest of each sentence.
- R27: the test finds the lines on Shipping, Autopilot-full and Autopilot-stack. A read confirms the others.
- R75: the test finds the words on the process, on the load that stays and on naming that load in a fixed point, and the words on the process in the row of the benchmark checklist. A read confirms the rest of each sentence.
- R76 to R81, R93, R95 to R107: the test finds the words in the cell of the row for the case each one names. A read confirms the rest of each cell.
- R35: the test finds the names reference's path in each of those files, and the folder of the copies next to it.
- R38, R85 to R91, R94: the test finds the words of the sentence in the file that must hold it. A read confirms the sentence.
- R36, R41, R42, R46, R51, R53, R54, R56 to R58: the test finds each pointer in the file that must hold it, on a line with the words of its case. A read confirms the sentence.
- R13, R16, R19, R28 to R33: a read of the index rule and of the names reference against each statement.
- R37, R39, R40, R43 to R45, R47 to R49, R52, R55, R59: a read of the changed paragraphs.
- R50: `git diff` shows no change in the bug skill's frontmatter, and the catalogue check passes.
- R61 to R72, R92: a read of the NOTICE file, the README, the agent guide and the plugin's metadata file.
- R73: `bash test.sh` exits 0, and its output shows the two validations as run, with no line that says they were skipped.
