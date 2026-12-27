# Vendored references

Cherry-picked from **addyosmani/agent-skills** (MIT, Copyright (c) 2025 Addy Osmani),
pinned at commit `6d9652ef3c1d10676d2bd61284e66c86cd3c6b41` (v0.6.20, 2026-12-19). First reviewed
2026-10-08 at `1401c8b`, re-reviewed 2026-12-20. Re-sync deliberately against a re-reviewed commit; never auto-fetch.

- `definition-of-done.md` — the standing bar every change clears (verbatim).
- `spec-template.md` — the SPEC skeleton distilled from `skills/spec-driven-development`.
- `plan-template.md` — the plan/task skeleton distilled from `skills/planning-and-task-breakdown`.
- `interview-method.md` — the one-question-at-a-time intent interview distilled from `skills/interview-me`.
- `fresh-context-review.md` — the adversarial second look distilled from `skills/doubt-driven-development`.

The skills in `../skills/` are our own; these files are the reference material they cite.

## Also cherry-picked (2026-10-12)

- **obra/superpowers** (MIT, Jesse Vincent), commit `522986dabe61efd8bee711a6ffe30df679cf6195` (v7.1.0, 2026-12-11, taken at v7.0.0 `bb92a77`, re-reviewed 2026-12-13, upstream unchanged on 2026-12-20): `writing-good-tests.md` (distilled), the claims-and-evidence table in `definition-of-done.md`, the plan additions in `plan-template.md`, the builder check in `interview-method.md`, two clauses in `agents/verifier.md`, the three-failed-fixes bound, the ruling format.
- **dotnet/skills** (MIT, Copyright (c) .NET Foundation and Contributors), commit `33c0c744b09ba5c8c0f73b0ec12cbedbc8806412` (2026-12-18, added 2026-10-18 at `10d85e2`, re-reviewed 2026-12-20): `writing-for-baseline-delta.md` (verbatim from `.agents/skills/improve-skill-quality/references/`; the PR numbers it cites are dotnet/skills PRs). The rules for writing a skill that beats the same model without it.
- **mattpocock/skills** (MIT, Matt Pocock), commit `6634aff3416b6cd9cc6ac825ab68349096ff35eb` (2026-12-19, taken at v1.3.1 `49dd158`, re-reviewed 2026-12-20): `skills/grill` (the rounds format of `grilling`), `skills/diagnosing-bugs` (distilled from `diagnosing-bugs`), the three module tests in `rules/simplicity.md`, the test anti-patterns, the boundary-mocking rule and the mock-drift line in `rules/testing.md`, the merge-danger section of the PR templates, the ADR offer test, the no-paths-in-specs rule, the line on vertical slices and the wide refactor in `plan-template.md` (from `to-tickets`), the sentence on the seam in `skills/spec` and `skills/feature` (from `to-spec`).

## Also cherry-picked (2026-10-28)

- **DietrichGebert/ponytail** (MIT, Dietrich Gebert), commit `c01848810e995f356b91dfcf5d1d24fa8c5dda67` (four commits after v5.4.0, 2026-12-14, taken at v5.3.2 `09c434a`, re-reviewed 2026-12-20), re-reviewed after Ponytail 5: the scope paragraph, the finish-the-change and moved-code lines and the marker form (the limit and when to upgrade) in `rules/simplicity.md`; the not-checked line in `rules/output.md`; the load pass and the marker ruling in the repo template's `docs/review.md`; the marker ruling in `agents/verifier.md`; the limits pass in `agents/reviewer.md`. Not taken: the codebase map, the band, the levels, the review output format (the brain's decision note `decisions/third-review-round-ponytail-5`).

## Also ported (2026-11-09)

- **vectorize-io/hindsight** (MIT, Copyright (c) 2025 Vectorize AI, Inc.), commit `8fab6bae82c5f10056434c5b014df2dbd7fc7b5c` (four commits after v1.3.3, 2026-12-18, ported at `c58c4bb`, re-reviewed 2026-12-20): the fact extraction prompt, the four consolidation verdicts (unrelated, repeats, changes, ends), the operations idea of the structured delta prompt and the calibrated injection wrapper, rewritten in plain words for Basic Memory's note shape in `prompts/retain-extract.md`, `prompts/retain-triage.md` and `prompts/framing.md`. `prompts/framing-short.md` is that wrapper shortened for the per-prompt recall.

## Vendored outside this folder

- **emilkowalski/skill** (MIT, Copyright (c) 2026 Emil Kowalski), commit `8191efe18fc813cc77854c0b7dc10960d18130fa` (2026-12-10): `skills/emil-design-eng/SKILL.md`, upstream text except our `description`, `user-invocable: false`, the removed initial-response block, the review-format section, which we reworded to say the rule once (2026-12-10), and the two pointers to upstream's `choreograph` skill, which we replaced by its rule in words since that skill is not vendored. First taken at `ecf66bb` (2026-03-25), re-synced 2026-12-13. Read to `82d613b20ae1ef6e8c1951232d8f8edabf784f95` on 2026-12-20: upstream added only a closing link to the skill's page on aiforui.dev, which we leave out, so the pin stays.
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

## Ideas only, no vendored text

Rewritten in our own words, so there is no pin to bump. The commit is the state last read, for the next review.

- **ayghri/i-have-adhd** (MIT), `658a9d0ff51e087300d864d8fa3569426337f997` (v0.5.0, 2026-12-10, unchanged on 2026-12-20): `rules/output.md`, and the no-idioms clause in `rules/writing.md` (2026-11-10).
- **blader/humanizer** (MIT), `772ddef05eaca885ea74a24eb3ff56c96a200a3b` (v5.0.2, 2026-12-20): `rules/writing.md`, including the run-up, restating-closer, staged-fragments and "-ing" tail line (2026-11-10).
- **affaan-m/ECC** (MIT), `794513ac4b188d2bca645a9e44e258c89c8ba92e` (2026-12-19): `scripts/config-protection.sh`.
- **garrytan/gstack** (MIT), `aedf1bd580711cb44749fab1b477ae25319d0e73` (read 2026-12-22): the pipeline's fix check, as in pstack, and the table that decides what follows a pass. `review/references/blocker-gate.md` narrows a recheck to the fix and keeps apart the questions of another repair, another broad review and the ship.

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
