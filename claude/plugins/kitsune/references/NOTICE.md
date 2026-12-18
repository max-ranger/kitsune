# Vendored references

Cherry-picked from **addyosmani/agent-skills** (MIT, Copyright (c) 2025 Addy Osmani),
pinned at commit `57d90c8b288b6d87787e6451f24af6e095ef4488` (v0.6.19, 2026-12-02). First reviewed
2026-10-08 at `1401c8b`, re-reviewed 2026-12-13. Re-sync deliberately against a re-reviewed commit; never auto-fetch.

- `definition-of-done.md` — the standing bar every change clears (verbatim).
- `spec-template.md` — the SPEC skeleton distilled from `skills/spec-driven-development`.
- `plan-template.md` — the plan/task skeleton distilled from `skills/planning-and-task-breakdown`.
- `interview-method.md` — the one-question-at-a-time intent interview distilled from `skills/interview-me`.
- `fresh-context-review.md` — the adversarial second look distilled from `skills/doubt-driven-development`.

The skills in `../skills/` are our own; these files are the reference material they cite.

## Also cherry-picked (2026-10-12)

- **obra/superpowers** (MIT, Jesse Vincent), commit `522986dabe61efd8bee711a6ffe30df679cf6195` (v7.1.0, 2026-12-11, taken at v7.0.0 `bb92a77`, re-reviewed 2026-12-13): `writing-good-tests.md` (distilled), the claims-and-evidence table in `definition-of-done.md`, the plan additions in `plan-template.md`, the builder check in `interview-method.md`, two clauses in `agents/verifier.md`, the three-failed-fixes bound, the ruling format.
- **dotnet/skills** (MIT, Copyright (c) .NET Foundation and Contributors), commit `11b7f5ffa8d773555ec100c3a615a33aed62af3c` (2026-12-11, added 2026-10-18 at `10d85e2`, re-reviewed 2026-12-13): `writing-for-baseline-delta.md` (verbatim from `.agents/skills/improve-skill-quality/references/`; the PR numbers it cites are dotnet/skills PRs). The rules for writing a skill that beats the same model without it.
- **mattpocock/skills** (MIT, Matt Pocock), commit `8497ce434abe59d36dc159ef47d46b4f84912c4f` (2026-12-12, taken at v1.3.1 `49dd158`, re-reviewed 2026-12-13): `skills/grill` (the rounds format of `grilling`), `skills/diagnosing-bugs` (distilled from `diagnosing-bugs`), the three module tests in `rules/simplicity.md`, the test anti-patterns, the boundary-mocking rule and the mock-drift line in `rules/testing.md`, the merge-danger section of the PR templates, the ADR offer test, the no-paths-in-specs rule.

## Also cherry-picked (2026-10-28)

- **DietrichGebert/ponytail** (MIT, Dietrich Gebert), commit `5cc61361772831d090f2f4c37129580d3be692ff` (three commits after v5.4.0, 2026-12-13, taken at v5.3.2 `09c434a`, re-reviewed 2026-12-13), re-reviewed after Ponytail 5: the scope paragraph, the finish-the-change and moved-code lines and the marker form (the limit and when to upgrade) in `rules/simplicity.md`; the not-checked line in `rules/output.md`; the load pass and the marker ruling in the repo template's `docs/review.md`; the marker ruling in `agents/verifier.md`; the limits pass in `agents/reviewer.md`. Not taken: the codebase map, the band, the levels, the review output format (`docs/decisions/0021`).

## Also ported (2026-11-09)

- **vectorize-io/hindsight** (MIT, Copyright (c) 2025 Vectorize AI, Inc.), commit `fe2a6ddba4b05af7a0acced50cc207bcc97ec001` (after v1.3.2, 2026-12-11, ported at `c58c4bb`, re-reviewed 2026-12-13): the fact extraction prompt, the four consolidation verdicts (unrelated, repeats, changes, ends), the operations idea of the structured delta prompt and the calibrated injection wrapper, rewritten in plain words for Basic Memory's note shape in `prompts/retain-extract.md`, `prompts/retain-triage.md` and `prompts/framing.md`. `prompts/framing-short.md` is that wrapper shortened for the per-prompt recall.

## Vendored outside this folder

- **emilkowalski/skill** (MIT, Copyright (c) 2026 Emil Kowalski), commit `8191efe18fc813cc77854c0b7dc10960d18130fa` (2026-12-10): `skills/emil-design-eng/SKILL.md`, upstream text except our `description`, `user-invocable: false`, the removed initial-response block, the review-format section, which we reworded to say the rule once (2026-12-10), and the two pointers to upstream's `choreograph` skill, which we replaced by its rule in words since that skill is not vendored. First taken at `ecf66bb` (2026-03-25), re-synced 2026-12-13.
- **vercel-labs/web-interface-guidelines** (MIT), commit `434b7f91364665f2f733b310ec54809bf8f37937` (2026-10-05): `claude/rules/web-interface.md` from `command.md`, the brand-voice copy rules pruned. First taken at `e3d624b` (2026-08-17), re-synced 2026-11-10. Upstream unchanged on 2026-12-13.
- **expo/skills** (MIT), commit `6ec5639dbb9c75b2e5ee89ff7f0b2c1c0bae9f1f` (2026-12-11): `claude/rules/flutter-ui.md`, rewritten for Flutter from Expo's native UI skills. First taken at `7ddc1f5`, re-reviewed 2026-12-13 with no text change.

## Ideas only, no vendored text

Rewritten in our own words, so there is no pin to bump. The commit is the state last read, for the next review.

- **ayghri/i-have-adhd** (MIT), `658a9d0ff51e087300d864d8fa3569426337f997` (v0.5.0, 2026-12-10): `rules/output.md`, and the no-idioms clause in `rules/writing.md` (2026-11-10).
- **blader/humanizer** (MIT), `5b35b0f0d205cdfc36fc3f07930ca5ed1751a2e3` (v4.1.0, 2026-12-12): `rules/writing.md`, including the run-up, restating-closer and "-ing" tail line (2026-11-10).
- **affaan-m/ECC** (MIT), `4adeee6732a12d1540f49a4d50a38ce8c97f9a53` (2026-11-19): `scripts/config-protection.sh`.

## Re-review (2026-11-10)

Every source above was read at the commit it is now pinned to. Taken: the evidence line in `fresh-context-review.md` (agent-skills), the desktop overscroll rule in `rules/web-interface.md` (web-interface-guidelines), the Motion 14.2 hardware-acceleration section and the Base UI variable in `skills/emil-design-eng` (emilkowalski/skill), the empty-operations line in `prompts/retain-triage.md` (hindsight), two lines in `rules/writing.md` (i-have-adhd, humanizer). Not taken, with the reasons in `docs/decisions/0027`: superpowers' brainstorming rewrite and subagent fix-loop references, mattpocock's fresh-context subagent line, emil's new skills. Unchanged upstream in what we took: dotnet/skills, ponytail (band fixes only), expo (frontmatter and feedback command only). No license changed.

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
- best-practice's `maxTurns`: no measured turn counts to set a cap from, and the three fix rounds and the loop guard already bound a run.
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
- ponytail's `/ponytail-task-to-pr`: the pipeline is that flow, and ten review rounds posted as PR comments go against our three fix rounds.
- hindsight's speaker rule (every fact names who said it): our `basis` field already separates `max`, `observed` and `proposed`. Its "stated after" fix is in its consolidation code, not in a prompt we ported.
- humanizer's informal-text rule, file mode and injection wording: they belong to a rewriting skill, and `rules/writing.md` is a rule for our own text. Its change that keeps en dashes in number ranges goes against Max's no-dash rule.
- ECC's `config-protection` change: its block message no longer tells the agent to disable the hook. Ours never did.
- dotnet/skills, i-have-adhd, expo: no change in what we took. Expo's skills now run commands through `@expo/agent-cli@latest` and ask the user before sending feedback, neither of which is in `rules/flutter-ui.md`.

Tools and plugins that are not pinned, checked on the same day:

- **Basic Memory**: the bootstrap installs the latest release, 1.1.0 on PyPI, the version the brain scripts were last fixed for. PyPI and OSV list no advisory for it.
- **impeccable, dart-flutter, vue-skills**: installed from their marketplaces at head, so there is no pin to bump. dart-flutter and vue-skills had no commit since the fifth round. impeccable is at 4.13.8 and still reads both variables `claude/settings.json` sets, `IMPECCABLE_HOOK_QUIET` and `IMPECCABLE_NO_TELEMETRY`. Since its change of 2026-12-07 the telemetry opt-out stops only the choice ping: the roll request to `impeccable.style/api` and the update check at boot stay on, and only `IMPECCABLE_OFFLINE` stops those two. Not set here, since it also turns off the feature the roll serves. Open for Max.
