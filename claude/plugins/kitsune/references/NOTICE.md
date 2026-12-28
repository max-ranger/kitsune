# Vendored references

Cherry-picked from **addyosmani/agent-skills** (MIT, Copyright (c) 2025 Addy Osmani),
pinned at commit `702dac3bb2282d8c88c003acb15070e21331cd08` (v0.6.21, 2026-12-22). First reviewed
2026-10-08 at `1401c8b`, re-reviewed 2026-12-27. Re-sync deliberately against a re-reviewed commit; never auto-fetch.

- `definition-of-done.md` — the standing bar every change clears (verbatim).
- `spec-template.md` — the SPEC skeleton distilled from `skills/spec-driven-development`.
- `plan-template.md` — the plan/task skeleton distilled from `skills/planning-and-task-breakdown`.
- `interview-method.md` — the one-question-at-a-time intent interview distilled from `skills/interview-me`.
- `fresh-context-review.md` — the adversarial second look distilled from `skills/doubt-driven-development`.

The skills in `../skills/` are our own; these files are the reference material they cite.

## Also cherry-picked (2026-10-12)

- **obra/superpowers** (MIT, Jesse Vincent), commit `522986dabe61efd8bee711a6ffe30df679cf6195` (v7.1.0, 2026-12-11, taken at v7.0.0 `bb92a77`, re-reviewed 2026-12-13, upstream unchanged on 2026-12-20): `writing-good-tests.md` (distilled), the claims-and-evidence table in `definition-of-done.md`, the plan additions in `plan-template.md`, the builder check in `interview-method.md`, two clauses in `agents/verifier.md`, the three-failed-fixes bound, the ruling format.
- **dotnet/skills** (MIT, Copyright (c) .NET Foundation and Contributors), commit `33c0c744b09ba5c8c0f73b0ec12cbedbc8806412` (2026-12-18, added 2026-10-18 at `10d85e2`, re-reviewed 2026-12-20): `writing-for-baseline-delta.md` (verbatim from `.agents/skills/improve-skill-quality/references/`; the PR numbers it cites are dotnet/skills PRs). The rules for writing a skill that beats the same model without it.
- **mattpocock/skills** (MIT, Matt Pocock), commit `688f28b1fffc493a91d0d92f4a41ec1a8a853194` (2026-12-23, taken at v1.3.1 `49dd158`, re-reviewed 2026-12-27): `skills/grill` (the rounds format of `grilling`), `skills/diagnosing-bugs` (distilled from `diagnosing-bugs`), the three module tests in `rules/simplicity.md`, the test anti-patterns, the boundary-mocking rule and the mock-drift line in `rules/testing.md`, the merge-danger section of the PR templates, the ADR offer test, the no-paths-in-specs rule, the line on vertical slices and the wide refactor in `plan-template.md` (from `to-tickets`), the sentence on the seam in `skills/spec` and `skills/feature` (from `to-spec`).

## Also cherry-picked (2026-10-28)

- **DietrichGebert/ponytail** (MIT, Dietrich Gebert), commit `c01848810e995f356b91dfcf5d1d24fa8c5dda67` (four commits after v5.4.0, 2026-12-14, taken at v5.3.2 `09c434a`, re-reviewed 2026-12-20), re-reviewed after Ponytail 5: the scope paragraph, the finish-the-change and moved-code lines and the marker form (the limit and when to upgrade) in `rules/simplicity.md`; the not-checked line in `rules/output.md`; the load pass and the marker ruling in the repo template's `docs/review.md`; the marker ruling in `agents/verifier.md`; the limits pass in `agents/reviewer.md`. Not taken: the codebase map, the band, the levels, the review output format (the brain's decision note `decisions/third-review-round-ponytail-5`).

## Also ported (2026-11-09)

- **vectorize-io/hindsight** (MIT, Copyright (c) 2025 Vectorize AI, Inc.), commit `fc7ea87f381ddba852e4038da6d8fb1539415ec7` (after v1.4.1, 2026-12-23, ported at `c58c4bb`, re-reviewed 2026-12-27): the fact extraction prompt, the four consolidation verdicts (unrelated, repeats, changes, ends), the operations idea of the structured delta prompt and the calibrated injection wrapper, rewritten in plain words for Basic Memory's note shape in `prompts/retain-extract.md`, `prompts/retain-triage.md` and `prompts/framing.md`. `prompts/framing-short.md` is that wrapper shortened for the per-prompt recall.

## Vendored outside this folder

- **emilkowalski/skill** (MIT, Copyright (c) 2026 Emil Kowalski), commit `3ee2f065beba5b627beba0217d79d17b9c2a8423` (2026-12-27): `skills/emil-design-eng/SKILL.md`, `RECIPES.md` and `TECHNIQUES.md`, upstream text except our `description`, `user-invocable: false`, the removed initial-response block, the removed closing link to aiforui.dev, and the pointers to upstream skills that are not vendored. The sentence that sends other work to `choreograph`, `gestures` and `improve-animations`, the `gestures` pointer in the drag recipe and the `improve-animations performance` pointer in `TECHNIQUES.md` are removed, the `choreograph` pointer in the stagger recipe is replaced by its rule in words, and the pointer to `pick-ui-library` says to take the component from the library the project already uses. First taken at `ecf66bb` (2026-03-25), re-synced 2026-12-13 at `8191efe` and 2026-12-27, when upstream had split the skill into the three files.
- **vercel-labs/web-interface-guidelines** (MIT), commit `434b7f91364665f2f733b310ec54809bf8f37937` (2026-10-05): `claude/rules/web-interface.md` from `command.md`, the brand-voice copy rules pruned. First taken at `e3d624b` (2026-08-17), re-synced 2026-11-10. Upstream unchanged on 2026-12-13 and on 2026-12-20.
- **expo/skills** (MIT), commit `759923e0f388dbdab41d014a47fbf87a74bf6621` (2026-12-17): `claude/rules/flutter-ui.md`, rewritten for Flutter from Expo's native UI skills. First taken at `7ddc1f5`, re-reviewed 2026-12-20 with no text change.

## Byte copies of pstack (2026-12-23)

**cursor/plugins** (https://github.com/cursor/plugins), the plugin pstack 0.15.51 at commit `6e5454d3122958dd6a90e7299668a37cf2440ec3`. MIT, Copyright (c) 2026 Lauren Tan. The licence text is `pstack/LICENSE` in this folder. Taken:

- The 24 principle files, the benchmark checklist and the licence file, as byte copies under `references/pstack/`. `references/pstack/manifest.txt` pins each one to its git blob id.
- Lines 15 and 31 to 72 of `pstack/skills/poteto-mode/SKILL.md`, unchanged between marker lines in `claude/rules/principles.md`. The manifest pins them by sha256.
- These playbooks, taken on 2026-12-24, as byte copies under `references/pstack/skills/poteto-mode/playbooks/`, each pinned by the manifest: `authoring-a-skill.md`, `autonomous-run.md`, `bug-fix.md`, `feature.md`, `hillclimb.md`, `investigation.md`, `multi-phase-plan.md`, `pause-safely.md`, `perf-issue.md`, `prototype.md`, `refactoring.md`, `runtime-forensics.md`, `session-pickup.md`, `trace-forensics.md`, `visual-parity.md`.
- These skills, taken on 2026-12-26, as byte copies under `references/pstack/skills/`, each pinned by the manifest: `architect`, `blast-radius`, `bro`, `correct`, `create-verification-skill` with the three files of its `references/feature-map-example/`, `figure-it-out`, `in-your-own-words`, `interrogate`, `ketchup`, `maintain-verification-skill`, `tdd`, `typescript-best-practices` with its `references/patterns.md`, `why`.
- Upstream's page for Claude Code, `docs/harness/claude-code.md`, taken on 2026-12-26 as a byte copy under `references/pstack/docs/harness/`, pinned by the manifest.
- Idea only, no text: the pipeline's fix check. Step 4 of `pstack/skills/poteto-mode/playbooks/autopilot-full.md` verifies in full once and sends a single verifier after a small fix.
- Kitsune's own text about the playbooks and the skills, not upstream's: `references/pstack-names.md` says what the names in them mean here, `claude/rules/pstack-playbooks.md` says which playbook fits which work, and `claude/rules/pstack-skills.md` says which skill fits which work.

Not taken, with the reason:

- `babysit`: a poller on a pull request.
- `shipping` and `autopilot-full`: they merge, and Max merges.
- `autopilot-stack`: it stops before the merge, but it is the run of `autopilot-full`, which is not taken: Cursor cloud agents that each own one pull request and babysit it. Kitsune's pipeline is that run here, and it ends at one published pull request.
- `eval`: a judge from another vendor.
- `opening-a-pr`: it waits for the follow-up on the pull request text, with the skills `unslop` and `technical-writing`.
- `worktree-cleanup`: it needs pstack's audit program and Cursor's folders, and the mod cleans up after a merge.
- Lines 106 to 110 of `pstack/skills/poteto-mode/SKILL.md`, which route to a playbook: the index rule does that in Kitsune's words, for the playbooks taken.
- `arena`: competing builders and a judge that must come from another vendor.
- `show-me-your-work`: `rulings.md` is the trail here, one of the skill's sections asks a model of another vendor to review the trail, and it ships a shell script.
- `reflect`: its input is the session transcript, which the retro agent never sees, and the retain hook already mines each turn into the brain.
- `how`: the Explore agent does this, and `references/pstack-names.md` has a row for it.
- `swarm`: the Agent tool fans out in a session, and a pipeline agent starts no subagent.
- `no-comments`: it spawns pstack's own `comment-sicko` agent.
- `no-prose`: it prunes text through the `eval` playbook, which rests on a judge from another vendor.
- `recall`: the brain's session notes and its hooks rebuild context.
- `reframe`, `sharpen`, `teach`: prompts a person types, which no work state calls.
- `automate-me`: `claude/CLAUDE.md`, the rules and the brain's `me` space are that.
- `setup-pstack`: `references/model-routing.md` and the agent files name the models.
- `poteto-help`: help pages for pstack's own commands.
- `make-bot-ui`, `ketchup-video`: another product, and video tooling.
- `create-formal-verification-skill`, `maintain-formal-verification-skill`, `statechart`: model checking, with programs that are never copied as text.
- `setup-benny`, `triage-issue-reports`, `reproduce-and-fix-issues`: Cursor Automations for an issue tracker.

A re-sync is done on purpose, in this order. Commands run from the repo root:

1. Review the new upstream commit and fetch it into a local clone.
2. Write the manifest anew: the commit, the blob ids from `git ls-tree` and the sha256 of the two blocks.
3. Bring the lines in `claude/plugins/kitsune/tests/vendor-pstack.test.sh` that call `pinned` in step with the new manifest. They write out the commit, the licence file, the benchmark checklist, the two blocks, each playbook, each copied skill file and upstream's page. Bring the test's set of pointers the copied playbooks hold among themselves (`AMONG`) and its lists of playbook names and of skill names, each with words of its index line, in step too.
4. Run `bash claude/plugins/kitsune/scripts/vendor-pstack.sh copy <clone>`. It never fetches. Delete by hand a copy whose line left the manifest, and its folder when the manifest names no other file in it.
5. Bring the index in `claude/rules/pstack-playbooks.md` and the table in `references/pstack-names.md` in step with the playbooks the manifest names, and with the names they use. Bring the index in `claude/rules/pstack-skills.md`, and the rows and the last section of `references/pstack-names.md`, in step with the skills the manifest names and with the names they use.
6. Cut the two blocks into `claude/rules/principles.md` anew with `git show` and `sed -n`, and bring their marker lines in step with the manifest.
7. Run `bash claude/plugins/kitsune/scripts/vendor-pstack.sh check`.

## Byte copies of gstack (2026-12-27)

**garrytan/gstack** (https://github.com/garrytan/gstack) at commit `aedf1bd580711cb44749fab1b477ae25319d0e73`. MIT, Copyright (c) 2026 Garry Tan. The licence text is `gstack/LICENSE` in this folder. This is the commit the take was read at. Upstream changed three of the ten files of the take of 2026-12-27 after it (`review/checklist.md`, `review/specialists/cross-cutting.md` and `review/specialists/security.md`) and both files of that take's two pinned ranges. `1c8954f6b92afb38152d7b68f0cbca206bda1092` of 2026-12-23, 68 commits later, still holds all ten, and the commits after it delete most of them by 2026-12-25. The later versions were not read for that take. For the take of 2026-12-28, upstream was compared at `02281892935757bbb16d7a8b1ab6a279b01f538d` of that day, 152 commits after the pin: `qa/sections/system-functional.md` is deleted there, and the four other new ranges and the licence file of skill-diet stand unchanged, the ranges at the same line numbers. No later version was taken. Taken:

- `review/checklist.md` and eight texts under `review/specialists/` (`testing`, `security`, `reliability`, `targeted`, `api-contract`, `data-migration`, `performance`, `cross-cutting`), as byte copies under `references/gstack/`. `references/gstack/manifest.txt` pins each one to its git blob id.
- Lines 22 to 67 of `ship/sections/review-army.md` and lines 516 to 518 of `review/sections/full-workflow.md`, unchanged between marker lines in `references/gstack-names.md`. The manifest pins them by sha256.
- Kitsune's own text, not upstream's: the rest of `references/gstack-names.md`, which says what in the copies does not hold here, the part `Part: reader` of `agents/reviewer.md`, and the table in `skills/pipeline/SKILL.md` that picks the readers. Picking a reader by the changed paths is upstream's idea, from lines 66 to 76 of `review/sections/review-army.md`.
- Ideas only, no text, from lines 94 to 152 of `review/sections/review-army.md`: a reader reads its text by path, no finding is a full result, and a fault that shows in another file names the changed line.
- gstack's own notice credits tstack (https://github.com/t3dotgg/tstack, MIT, Copyright Theo Browne) for ideas in `review/checklist.md`, the three severity words and two stop rules. By that notice no sentence of tstack is in the file.
- Taken on 2026-12-28, five ranges, each unchanged between marker lines in one file of Kitsune's and pinned by sha256 in the same manifest: lines 224 to 230 of `references/preamble-full.md` and lines 168 to 173 of `ETHOS.md` in `claude/rules/evidence.md`, lines 25 to 45 of `qa/sections/system-functional.md` in `references/contract-map.md`, lines 80 to 87 of `test-audit/SKILL.md` in `references/writing-good-tests.md`, and lines 71 to 95 of `write-skill/SKILL.md` in `references/guidance-levels.md`.
- gstack's own notice says that the levels table and the edit ladder, the range from `write-skill/SKILL.md`, are adapted from skill-diet (https://github.com/nicobailon/skill-diet, MIT, Copyright (c) 2026 Nico Bailon) at `5f41df1`. Its licence text is the byte copy `gstack/licenses/MIT-skill-diet.txt` in this folder.
- Kitsune's own text of the take of 2026-12-28, not upstream's: everything outside the marker lines in the four files that got a block, and the sentences in `agents/verifier.md`, `agents/builder.md` and `agents/retro.md` that send an agent to them.

Not taken, with the reason:

- Lines 13 to 20 of `ship/sections/review-army.md`, `docs/review-policy.md` and lines 196 to 215 of `review/sections/review-army.md`: they let a bounded bug ship and ask for four gates before a finding blocks. Max decided the other way. `references/gstack-names.md` names the same rule inside the copied files as not holding.
- `review/gate-integrity.md`: the checklist has its own section on gates, this file is written around gstack's own commands and programs, such as `/ship` and `gstack-gate-diff`, and it is adapted from a skill of a third party whose licence was not read.
- The text of lines 94 to 152 of `review/sections/review-army.md`: the prompt of gstack's own dispatcher, with JSON output and a learnings program.
- The specialist texts `maintainability` and `simplification`: upstream runs both as advice only, the builder's simplify pass does that job, and advice becomes nits that a fix round must close.
- The specialist text `state-machines`: it covers proposal, hold and approval records only, and its output is a matrix that a gstack program checks.
- The specialist text `testing-reliability`: a shorter text for upstream's light review. Its eight categories are among the ten of `testing`, which is taken.
- Lines 58 to 170 and 188 to 237 of `ship/sections/plan-completion.md`: the reviewer's spec part checks every requirement, the plan and the test table, and the second range compares with a committed baseline that a pipeline run does not have before the ship.
- Lines 175 to 193 of `review/sections/plan-completion.md`: they look for the reason of a missing item in the branch's commits, which a pipeline run does not have before the ship.
- Lines 10 to 43 of `review/sections/shared-code-reuse.md`: a rubric for extraction advice, which belongs to the two advice texts that were left, and it names a gstack program.
- Lines 119 to 126 of `review/sections/edge-case-audit.md`: one paragraph built around the rule that a finding needs concrete harm. The `cross-cutting` text is upstream's reader without a checklist.
- Lines 175 to 180 of `ETHOS.md`: the last sentence starts inside line 178 and points at `review/gate-integrity.md`, which is not copied. A pinned range cannot end inside a line. Three of its four clauses are in lines 227 to 229 of the range from `references/preamble-full.md`.
- Lines 275 to 283 of `references/preamble-full.md`, the reuse ladder: `claude/rules/simplicity.md` holds its four rungs as rungs 2 to 5, its sentence on root causes and its sentence on finishing what remains.
- Lines 1 to 23 of `model-overlays/fable-5.md` and lines 1 to 11 of `model-overlays/claude.md`: written for one model family, while the agents run on four. Line 1 of the first file is a directive of gstack's template program. One paragraph tells an agent to start subagents and one to stop and wait for the user, which a pipeline agent does not do. Three of the seven paragraphs were in Claude Code's own system prompt, almost word for word, in the desktop session that read them on 2026-12-28.
- Lines 261 to 318 of `plan-eng-review/sections/review-sections.md`: lines 270 to 315 are the block pinned from `ship/sections/review-army.md`, but for a backslash in three lines. Lines 263 to 268 let a bounded bug ship. Lines 317 and 318 need a user and a learnings log.
- `qa/templates/functional-report-template.md`: the verifier has its own report form. The template names gstack's callers and the checkpoint files of gstack's own tooling.
- Lines 89 to 94 of `test-audit/SKILL.md`: lines 89 to 92 are the card format of gstack's program, with a byte limit and a JSON form. Line 94 asks for a record line for each regression test, and the first half of its rule is in pstack's `tdd` skill.
- Lines 58 to 79 and 95 to 232 of `test-audit/SKILL.md`, the audit: a sweep of a whole repository for tests that already exist. It runs gstack's programs and retires a test only in a batch the user approved, so in a run that asks nobody it only reports. The take list of this comparison gave it a weekly run as its carrier, and Kitsune has not built one.
- Lines 12 to 38 of `write-skill/references/diet.md`: lines 26 to 31 need gstack's eval programs, and line 55 of that file says the cuts do not ship without an eval run.
- Lines 87 to 95 of `complexity-killer/SKILL.md` and lines 3 and 22 to 24 of `docs/cut-skills.md`: the first lay out the output of the program `gstack-complexity-killer`. The second describe gstack's own practice and link to its eval repository. Nothing in Kitsune judges a gate or a skill for removal, and Kitsune measures no skill against a plain prompt.
- Every program and helper of gstack's, and its reviewer on a second model.

The removal rule, counted per reader: after three pipeline runs in which that reader ran, it is unwired when no fix round closed a finding of its own. Then its row leaves the table in `skills/pipeline/SKILL.md`, its `blob` line leaves the manifest, its copy is deleted, and steps 3 and 6 of the re-sync below follow. A reader the cap left out of a run has not run in it. After three runs in which any reader ran, every reader is unwired and the copies of their texts go when the readers together reported nothing that a fix round closed and that no other agent of the first pass had. What stays when a reader's copy goes: the manifest and `gstack/LICENSE` while one pinned range stands in a host file, and `gstack/licenses/MIT-skill-diet.txt` while the range from `write-skill/SKILL.md` does.

A re-sync is done on purpose, in this order. Commands run from the repo root:

1. Review the new upstream commit and fetch it into a local clone. Run nothing from the clone.
2. Write `references/gstack/manifest.txt` anew: the `source gstack` line, the commit, the blob ids from `git ls-tree` and the sha256 of every range.
3. Bring every place that repeats the pin in step with the new manifest: in this section the commit, the sentences about later upstream versions, the bullet with the two line ranges and the bullet with the five, the four host files that second bullet names, the credit line for gstack in `README.md`, and every line of `claude/plugins/kitsune/tests/vendor-gstack.test.sh` that quotes a line of the manifest, a line of this section, a marker line of a host file or that credit line. When a file joined or left the manifest, read every file that `git grep -l gstack` lists outside `references/gstack/`, and bring in step each sentence, table row and check that counts the files or speaks of that file, by its name or in other words.
4. Run `bash claude/plugins/kitsune/scripts/vendor-pstack.sh copy <clone> claude/plugins/kitsune/references/gstack`. It never fetches. Delete by hand a copy whose line left the manifest.
5. Cut every range anew with `git show` and `sed -n` into the file that holds its block: `references/gstack-names.md`, `references/contract-map.md`, `references/writing-good-tests.md`, `references/guidance-levels.md` or `claude/rules/evidence.md`. Bring the marker lines in step with the manifest, and read the copied texts again for sentences that Kitsune's own text in those files must name.
6. Run `bash claude/plugins/kitsune/scripts/vendor-pstack.sh check claude/plugins/kitsune/references/gstack claude/plugins/kitsune/references/gstack-names.md claude/plugins/kitsune/references/contract-map.md claude/plugins/kitsune/references/writing-good-tests.md claude/plugins/kitsune/references/guidance-levels.md claude/rules/evidence.md` and `bash claude/plugins/kitsune/tests/vendor-gstack.test.sh`. A red check names what is not in step yet.

## Ideas only, no vendored text

Rewritten in our own words, so there is no pin to bump. The commit is the state last read, for the next review.

- **ayghri/i-have-adhd** (MIT), `658a9d0ff51e087300d864d8fa3569426337f997` (v0.5.0, 2026-12-10, unchanged on 2026-12-20): `rules/output.md`, and the no-idioms clause in `rules/writing.md` (2026-11-10).
- **blader/humanizer** (MIT), `772ddef05eaca885ea74a24eb3ff56c96a200a3b` (v5.0.2, 2026-12-20): `rules/writing.md`, including the run-up, restating-closer, staged-fragments and "-ing" tail line (2026-11-10).
- **affaan-m/ECC** (MIT), `88e768f5966094ce7ee163d205ce61c0a566ae31` (2026-12-23): `scripts/config-protection.sh`.
- **garrytan/gstack** (MIT), `34db7fa2473e1a5584b733b066e6e01972c12a36` (read 2026-12-27, the idea taken at `aedf1bd580711cb44749fab1b477ae25319d0e73`, read 2026-12-22): the pipeline's fix check, as in pstack, and the table that decides what follows a pass. `review/references/blocker-gate.md` narrows a recheck to the fix and keeps apart the questions of another repair, another broad review and the ship. Its byte copies, taken on 2026-12-27 and 2026-12-28, have their own section above.

## Re-review (2026-11-10)

Every source above was read at the commit it is now pinned to. Taken: the evidence line in `fresh-context-review.md` (agent-skills), the desktop overscroll rule in `rules/web-interface.md` (web-interface-guidelines), the Motion 14.2 hardware-acceleration section and the Base UI variable in `skills/emil-design-eng` (emilkowalski/skill), the empty-operations line in `prompts/retain-triage.md` (hindsight), two lines in `rules/writing.md` (i-have-adhd, humanizer). Not taken, with the reasons in the brain's decision note `decisions/fourth-review-round-vendored-sources-re-read`: superpowers' brainstorming rewrite and subagent fix-loop references, mattpocock's fresh-context subagent line, emil's new skills. Unchanged upstream in what we took: dotnet/skills, ponytail (band fixes only), expo (frontmatter and feedback command only). No license changed.

## Fifth review round (2026-12-09)

Twelve sources were read. Nothing was installed. The commit is the state read.

Adapted text:

- **heydamir/unslop** (CC BY 4.0, Damir Sokolovsky, https://github.com/heydamir/unslop), commit `8091f22aaf303843caf45528541f746b4767e3de` (2026-12-04): the "Spacing and alignment" section of `claude/rules/web-interface.md`, from the spacing part of `skills/unslop/SKILL.md`, `references/signs.md` and the nested-radius line of `references/tokens.md`. Changed: reworded, cut to what a reviewer can check in a diff, the 4px grid replaced by the project's own scale.
- **elayadesign/redesign-skill** (MIT), commit `7df13f6a289f4a7f91c5fe3efd70f51fd584ec28` (2026-10-26): the two lines on alignment across side-by-side cards and on optical correction in the same section.

Ideas only, in our own words:

- **google/elephant-goldfish-model** (Apache-2.0), `4b0b3ba3ad539dde881cf311a981bf1716caa2a0` (2026-12-09): the restatement and the empty-check rule in the builder check of `interview-method.md`, the Ranger additions in `fresh-context-review.md`, the contract-line rule in `skills/pipeline`.
- **github/spec-kit** (MIT), `8a8c831ff2440e807d1fb907b04d9434aec6f9e4` (2026-12-09): the two-way comparison of spec and plan in the builder check, the `Requirements:` line per plan step, the `Unrequested` finding in `agents/reviewer.md`.
- **GoogleChrome/modern-web-guidance** (Apache-2.0, guide text CC BY 4.0), `583b65a74d801452949eee62242c1e432b804b1e` (2026-12-07): the "Native before hand-built" list in `claude/rules/web-interface.md`.
- **shanraisshan/claude-code-best-practice** (MIT), `6f30a92617ffb7dbdc1144aa5cebbb5619547dfd` (2026-12-09): the explicit `effort` in every agent file and `disallowedTools` on the operator.

Not taken, with the reason:

- unslop, redesign-skill, landing-page-design and taste-skill as skills: they duplicate or contradict the installed design skills, and three of the four are written for marketing pages.
- modern-web-guidance as installed: its skill runs an unpinned npm package before every web task, and the package reports search terms to its publisher.
- spec-kit's constitution, numbered feature folders, per-stage approvals and git extension: the ceremony removed earlier.
- elephant-goldfish's ten reviewer personas: one controlled measurement in its repo, and no gain in real problems found.
- best-practice's `maxTurns`: no measured turn counts to set a cap from, and the limit of fix rounds and the loop guard already bound a run.
- watermarks-remover and Playwright MCP: no change to the earlier decisions.

## Sixth review round (2026-12-13)

Every source above was read again, from the commit of its last review to its head. The pins above and the list below name the state read, for the next round. No license changed. Nothing was installed.

State read of the fifth round's sources, which have no pin line above:

- **heydamir/unslop**, `896748a3220f50b16070b065941d9abba9e9b4f3` (2026-12-11): README only, no change to the text we adapted.
- **elayadesign/redesign-skill**, `7df13f6a289f4a7f91c5fe3efd70f51fd584ec28`: unchanged.
- **GoogleChrome/modern-web-guidance**, `583b65a74d801452949eee62242c1e432b804b1e`: unchanged.
- **google/elephant-goldfish-model**, `0ea9ff6db731676878ede3385cf99a2e4fdf0c16` (2026-12-11): a workflow picker, install docs and CI. Nothing for us.
- **github/spec-kit**, `425e9b14305d3e19547f36b9371c849c96fe6a74` (2026-12-11, after 1.5.0): extensions, PowerShell 7 and a link from the plan to its spec, which our one folder per feature already gives. Nothing taken.
- **shanraisshan/claude-code-best-practice**, `9b02b27cad2b7e42f6490c58d3a527fe01fd2607` (2026-12-13, tracks Claude Code v2.1.346): changelog entries only, no new agent or skill field.

Taken:

- **emilkowalski/skill**: the whole diff of `skills/emil-design-eng/SKILL.md`. The examples use the custom `var(--ease-out)` curve instead of the built-in `ease-out`, the 300ms rule names its exceptions (modals, drawers, sheets, toasts), the Motion example imports from `motion/react` and passes a motion value to `useSpring`, the compositor claim is limited to `transform` and `opacity`, the stagger delays are not uniform, and the enter and exit example no longer says "enter 2s".
- **mattpocock/skills**: the mock-drift anti-pattern of `tdd` as a line in `rules/testing.md`, and "every fact looked up" in the done line of `skills/grill`.
- **vectorize-io/hindsight** (v1.3.1 and v1.3.2): one person named two ways is one subject, in `prompts/retain-triage.md`, since our prompt carried the same "a word apart is a different thing" rule that split "Marta" from "Marta Ruiz". Order is not a date, in `prompts/retain-extract.md`.
- **DietrichGebert/ponytail** (v5.4.0): the values just below and just above every limit, as the limits pass of `agents/reviewer.md`.
- **blader/humanizer** (v4.1.0): "the hard part is" as a run-up and the "Overall" closer, as two examples in `rules/writing.md`.

Not taken, with the reason:

- emil's new skills (`fix-layout-shift`, `interrupt-ui`, `learn-taste`, `ask-emil`) and its packaging as a plugin: the decision of the last round stands, one skill is vendored.
- agent-skills' versioned specs, deferred list and delta specs: our spec has its "Out of scope" section, and a shipped spec moves to the brain, so there is no shipped spec in the repo to write a delta against. The moved `references/shared/` paths do not reach us, and `definition-of-done.md` is unchanged.
- mattpocock's ADR rule (delete the old ADR when the code moves on): ours keeps the old decision with a `superseded` line, which is Max's ruling. Its grilling change that waits for sub-agents: our grill looks facts up itself.
- superpowers v7.1.0: the brainstorming short path, the branch guard and the task briefs belong to its own executors. Its plan template dropped line numbers from file paths, and ours never had them. Its worktree cleanup now asks before it removes uncommitted files: our mod calls `git worktree remove` without `--force`, so git already refuses a worktree with changes.
- ponytail's `/ponytail-task-to-pr`: the pipeline is that flow, and ten review rounds posted as PR comments go against our limit of fix rounds.
- hindsight's speaker rule (every fact names who said it): our `basis` field already separates `max`, `observed` and `proposed`. Its "stated after" fix is in its consolidation code, not in a prompt we ported.
- humanizer's informal-text rule, file mode and injection wording: they belong to a rewriting skill, and `rules/writing.md` is a rule for our own text. Its change that keeps en dashes in number ranges goes against Max's no-dash rule.
- ECC's `config-protection` change: its block message no longer tells the agent to disable the hook. Ours never did.
- dotnet/skills, i-have-adhd, expo: no change in what we took. Expo's skills now run commands through `@expo/agent-cli@latest` and ask the user before sending feedback, neither of which is in `rules/flutter-ui.md`.

Tools and plugins that are not pinned, checked on the same day:

- **Basic Memory**: the bootstrap installs the latest release, 1.1.0 on PyPI, the version the brain scripts were last fixed for. PyPI and OSV list no advisory for it.
- **impeccable, dart-flutter, vue-skills**: installed from their marketplaces at head, so there is no pin to bump. dart-flutter and vue-skills had no commit since the fifth round. impeccable is at 4.13.8 and still reads both variables `claude/settings.json` sets, `IMPECCABLE_HOOK_QUIET` and `IMPECCABLE_NO_TELEMETRY`. Since its change of 2026-12-07 the telemetry opt-out stops only the choice ping: the roll request to `impeccable.style/api` and the update check at boot stay on, and only `IMPECCABLE_OFFLINE` stops those two. Not set here, since it also turns off the feature the roll serves. Open for Max.

## Seventh review round (2026-12-20)

Every source above was read again, from the commit of its last review to its head. Seventeen of twenty-two had moved. The pins above and the list below name the state read, for the next round. No license changed. Nothing was installed.

State read of the sources that have no pin line above:

- **heydamir/unslop**, `7b01aa91a3f0074dadc00d6d4b3d098ab12dcbfd` (2026-12-18): proof slots on a marketing page are never filled with made-up numbers, image generation is asked first, and the story video starts from the real screen. The spacing text we adapted is unchanged.
- **elayadesign/redesign-skill**, `7df13f6a289f4a7f91c5fe3efd70f51fd584ec28`: unchanged.
- **GoogleChrome/modern-web-guidance**, `f86bda736bdb4cf7391e097b74adb0c2c8b700d0` (v1.0.5, 2026-12-14): new guides for a rating input and for element shape, and reworked security guides. Nothing for the "Native before hand-built" list.
- **google/elephant-goldfish-model**, `3eeb6e990fce6b160e68811fb7534247c6a26a80` (2026-12-20, after v0.2.0): an evaluation harness, OpenCode and Windsurf support, hash-pinned dependencies. Nothing for us.
- **github/spec-kit**, `ef49c03881f773da55019f50bc41156a6334ec43` (2026-12-17, after 1.5.1): catalog entries and script fixes. Nothing taken.
- **shanraisshan/claude-code-best-practice**, `499903aebbc163e215d9ee9fe9342afb5f10c9a3` (2026-12-20, tracks Claude Code v2.1.353): reports that the advisor is deprecated, see below. No agent or skill field we lack a decision on.

Taken:

- **blader/humanizer** (v5.0.0 to v5.0.2): the row of short fragments that stages a result ("No hacks. No workarounds."), as one more example in the run-up line of `rules/writing.md`.
- **vectorize-io/hindsight** (v1.3.3): a thread stays whole, in `prompts/retain-extract.md`. Upstream found that an attempt without its result is useless later and that the model wrote its own guess at a cause. Our prompt asked for a gotcha with its cause and fix and, in the same file, for one short sentence about one side of a thing. A gotcha is now one fact of up to three sentences, and a cause is given only when the transcript states it.

Not taken, with the reason:

- emil's closing link to aiforui.dev in every skill: a link to a web page is no rule, and a skill should not point the model at a site to fetch. Its new `ui-research` skill: the earlier decision stands, one skill is vendored. Its removal of hidden characters touched two files we do not vendor, and our copy holds none.
- humanizer 5's protection rules (quotes, voice, writing samples), its return formats and its file mode: they belong to a rewriting skill. Its "sayings that sound deep" pattern is covered by the no-idioms clause.
- hindsight's change that lets the code compare the times instead of the model: our triage has no time marks. Its scan chunking and its brace fix are in code we did not port.
- mattpocock's `code-review` without a word cap, `implement` reviewing every commit of the session, and "only cite URLs you have opened this session" in `teach`: skills we did not take from. Its `setup-pre-commit` skill was removed and its `chief-of-staff` skill renamed, neither of which we use.
- agent-skills v0.6.20: fixes in hooks, evals and the security and performance skills. The four skills we distilled and `definition-of-done.md` are unchanged.
- ponytail: one commit in the band's usage import. dotnet/skills: evaluation runs and new .NET skills, `writing-for-baseline-delta.md` unchanged. expo: only `expo-migrate-module`. ECC: `config-protection` unchanged.
- unslop's proof-slot rule: we took its spacing section only, and `rules/writing.md` already forbids filling a gap with a guess.

Tools and plugins that are not pinned, checked on the same day:

- **Claude Code's advisor**: `claude/settings.json` sets `advisorModel` to `fable`. The Claude Code docs now say the advisor is deprecated and turns off on 2027-01-05 for Claude subscriptions. They recommend one strong main model instead, and `CLAUDE_CODE_ENABLE_DEPRECATED_ADVISOR=1` keeps it on from v2.1.353. The setting is left as it is. Open for Max.
- **Basic Memory**: still 1.1.0 on PyPI. PyPI and OSV list no advisory for it. Its `main` has unreleased fixes (a note's vector writes are serialized, `insert_after_section` inserts after the section body).
- **impeccable**: 4.13.16, still reads `IMPECCABLE_HOOK_QUIET` and `IMPECCABLE_NO_TELEMETRY`. The quiet switch is now called a legacy override next to `hook.quiet` in `.impeccable/config.json`, and it still wins when set. New since 2026-12-19: after a login impeccable writes lines into the agents' rule files outside the project only after the person says yes. The open point of the last round stands: only `IMPECCABLE_OFFLINE` stops the roll request and the update check. OSV lists no advisory for the npm package.
- **dart-flutter**: head `4525385` (2026-12-18). Its skills now steer away from the deprecated `material` and `cupertino` libraries and drop the synthetic-package option for localization. Installed at head, so it arrives by itself.
- **vue-skills**: no commit since 2026-10-23.

## Eighth review round (2026-12-27)

Every source above was read again, from the commit of its last review to its head. Eleven had moved. The pins above and the list below name the state read, for the next round. No license changed. Nothing was installed.

State read of the sources that have no pin line above:

- **heydamir/unslop**, `86c7e48a902b3ebab404a79489efdf16ae068773` (2026-12-26): fixes in its snapshot and story scripts. The spacing text we adapted is unchanged.
- **elayadesign/redesign-skill**, `7df13f6a289f4a7f91c5fe3efd70f51fd584ec28`: unchanged.
- **GoogleChrome/modern-web-guidance**, `f86bda736bdb4cf7391e097b74adb0c2c8b700d0`: unchanged.
- **google/elephant-goldfish-model**, `b60338cdfbccfd2783ada25473513f3b2a20ac5f` (2026-12-22): its skills read and write a spec through format modules, with OpenSpec as a second format. Nothing for us.
- **github/spec-kit**, `571736d35db0f0611f2faf90bc0703f2eb632670` (2026-12-22): the task template links to its design documents by a relative link. Nothing taken.
- **shanraisshan/claude-code-best-practice**, `6d0529c181aca25c34430a46d5e01108762ac85b` (2026-12-27, tracks Claude Code v2.1.358): daily changelog entries that report no drift, read by their commit subjects.

Taken:

- **emilkowalski/skill**: the whole skill anew. Upstream merged its animation skills into this one on 2026-12-25 and split it into three files. `SKILL.md` is now a build sequence of seven steps with five hard rules and a "Never Ship" table, and it loads `RECIPES.md` (thirteen components) and `TECHNIQUES.md` only when the work needs them, so a session reads 212 lines instead of 665. New rules that our copy lacked: a closed element that stays mounted gets `visibility: hidden`, a `var(--ease-out)` is defined in the same answer, the reduced-motion rule matches the specificity of the start and end states, hold-to-confirm fires from a timer and not from `transitionend`, a flick is judged by the last move and a flick back cancels, and a `pointercancel` returns the element. Our local patch is in the pin line above. The earlier patch to the review-format section is gone, since upstream's new "Output" section already says the rule once.

Not taken, with the reason:

- emil's other skills (`choreograph`, `gestures`, `improve-animations`, `pick-ui-library`, `animate-expo` and the rest): the earlier decision stands, one skill is vendored. Its pointers to them are cut as the pin line says.
- agent-skills v0.6.21: the plan and the tasks share one review in `spec-driven-development`, which our one approval in `skills/feature` already does. Its TDD skill follows the repo's test policy on when the full suite runs, and our verify gate decides that here. Fixes in examples of skills we did not take from. `definition-of-done.md` is unchanged.
- mattpocock's rule to qualify a generic noun in `domain-modeling`, and links to aihero.dev in its docs: a skill we did not take from.
- hindsight v1.4.0 and v1.4.1: a sessions API, knowledge banks, and a scan that shows an appended turn the earlier turns it goes back to. All of it is code we did not port. The fact extraction prompt and the consolidation folder are unchanged.
- gstack: `review/references/blocker-gate.md`, the file our fix check's table comes from, was deleted on 2026-12-23 when its `/review` became one short page read by one agent. Our table stays, and the text it came from is at `aedf1bd`. Its usage counts on new installs do not reach us, since nothing of gstack is installed.
- ECC: 234 commits, none in `config-protection`. Its new opt-in hard block for destructive shell commands is what our security gate does.
- cursor/plugins: head `3f7f415a493a0d5d42c8a178469f0146e8e7f6a1` (2026-12-24) adds third-party plugins only. No commit under `pstack/` since the pin, still 0.15.51, so the manifest stays.
- superpowers, dotnet/skills, ponytail, i-have-adhd, humanizer, expo and web-interface-guidelines: no commit since the seventh round.

Tools and plugins that are not pinned, checked on the same day:

- **Claude Code's advisor**: `claude/settings.json` still sets `advisorModel` to `fable`. The turn-off date the docs gave in the last round, 2027-01-05, is nine days away. The docs were not read again today. Open for Max.
- **Basic Memory**: still 1.1.0 on PyPI. PyPI and OSV list no advisory for it. Its `main` is 145 commits past the release, with fixes to the MCP server's instructions and to indexing.
- **impeccable**: 4.13.21 on npm. Its hook reference still says the legacy `IMPECCABLE_HOOK_QUIET` wins when set, and its release scripts still set `IMPECCABLE_NO_TELEMETRY`. The engine source was not read for the two names. New since the last round: its critique never rates a page Good while a P0 or P1 finding stands, and a feature can now refuse to start below a minimum version the update check fetched, a gate that `IMPECCABLE_OFFLINE` turns off too. The open point stands: only `IMPECCABLE_OFFLINE` stops the roll request and the update check. OSV lists no advisory for the npm package.
- **dart-flutter**: head `4525385`, no commit since 2026-12-18.
- **vue-skills**: no commit since 2026-10-23.
