# Vendored references

Cherry-picked from **addyosmani/agent-skills** (MIT, Copyright (c) 2025 Addy Osmani),
pinned at commit `301b02b12bff98e4688e6984af6556802322bbde` (2026-11-01). First reviewed
2026-10-08 at `1401c8b`, re-reviewed 2026-11-10. Re-sync deliberately against a re-reviewed commit; never auto-fetch.

- `definition-of-done.md` — the standing bar every change clears (verbatim).
- `spec-template.md` — the SPEC skeleton distilled from `skills/spec-driven-development`.
- `plan-template.md` — the plan/task skeleton distilled from `skills/planning-and-task-breakdown`.
- `interview-method.md` — the one-question-at-a-time intent interview distilled from `skills/interview-me`.
- `fresh-context-review.md` — the adversarial second look distilled from `skills/doubt-driven-development`.

The skills in `../skills/` are our own; these files are the reference material they cite.

## Also cherry-picked (2026-10-12)

- **obra/superpowers** (MIT, Jesse Vincent), commit `22f0b463e7a5e579904dd6211a520321035526f7` (v7.0.2, 2026-11-03, taken at v7.0.0 `bb92a77`, re-reviewed 2026-11-10): `writing-good-tests.md` (distilled), the claims-and-evidence table in `definition-of-done.md`, the plan additions in `plan-template.md`, the builder check in `interview-method.md`, two clauses in `agents/verifier.md`, the three-failed-fixes bound, the ruling format.
- **dotnet/skills** (MIT, Copyright (c) .NET Foundation and Contributors), commit `96c3d68dad2855e3ab5178aa1a262789d86a1466` (2026-11-06, added 2026-10-18 at `10d85e2`, re-reviewed 2026-11-10): `writing-for-baseline-delta.md` (verbatim from `.agents/skills/improve-skill-quality/references/`; the PR numbers it cites are dotnet/skills PRs). The rules for writing a skill that beats the same model without it.
- **mattpocock/skills** (MIT, Matt Pocock), commit `4ae2317ddb22b046e26455e4f9c9b3aaaf62212d` (2026-10-31, taken at v1.3.1 `49dd158`, re-reviewed 2026-11-10): `skills/grill` (the rounds format of `grilling`), `skills/diagnosing-bugs` (distilled from `diagnosing-bugs`), the three module tests in `rules/simplicity.md`, the test anti-patterns and boundary-mocking rule in `rules/testing.md`, the merge-danger section of the PR templates, the ADR offer test, the no-paths-in-specs rule.

## Also cherry-picked (2026-10-28)

- **DietrichGebert/ponytail** (MIT, Dietrich Gebert), commit `96608e078b2d5ea607c5c3b8b5a54d1c1fba6846` (v5.3.3, 2026-10-29, taken at v5.3.2 `09c434a`, re-reviewed 2026-11-10), re-reviewed after Ponytail 5: the scope paragraph, the finish-the-change and moved-code lines and the marker form (the limit and when to upgrade) in `rules/simplicity.md`; the not-checked line in `rules/output.md`; the load pass and the marker ruling in the repo template's `docs/review.md`; the marker ruling in `agents/verifier.md`. Not taken: the codebase map, the band, the levels, the review output format (`docs/decisions/0021`).

## Also ported (2026-11-09)

- **vectorize-io/hindsight** (MIT, Copyright (c) 2025 Vectorize AI, Inc.), commit `58e8ccf119a60028cad7b4407c4c25a8313d7096` (2026-11-09, ported at `c58c4bb`, re-reviewed 2026-11-10): the fact extraction prompt, the four consolidation verdicts (unrelated, repeats, changes, ends), the operations idea of the structured delta prompt and the calibrated injection wrapper, rewritten in plain words for Basic Memory's note shape in `prompts/retain-extract.md`, `prompts/retain-triage.md` and `prompts/framing.md`.

## Vendored outside this folder

- **emilkowalski/skill** (MIT, Copyright (c) 2026 Emil Kowalski), commit `715c1807e08c497cfd1dc4feb450a2a3300ef2a9` (2026-11-09): `skills/emil-design-eng/SKILL.md`, upstream text except our `description`, `user-invocable: false` and the removed initial-response block. First taken at `ecf66bb` (2026-03-25), re-synced 2026-11-10.
- **vercel-labs/web-interface-guidelines** (MIT), commit `434b7f91364665f2f733b310ec54809bf8f37937` (2026-10-05): `claude/rules/web-interface.md` from `command.md`, the brand-voice copy rules pruned. First taken at `e3d624b` (2026-08-17), re-synced 2026-11-10.
- **expo/skills** (MIT), commit `a9e5bd3fa00b4e61f632e43f85da73aee1942582` (2026-11-01): `claude/rules/flutter-ui.md`, rewritten for Flutter from Expo's native UI skills. First taken at `7ddc1f5`, re-reviewed 2026-11-10 with no text change.

## Ideas only, no vendored text

Rewritten in our own words, so there is no pin to bump. The commit is the state last read, for the next review.

- **ayghri/i-have-adhd** (MIT), `1ecea1993b7fce257ffbd686c070948b5e07eda6` (2026-10-11): `rules/output.md`, and the no-idioms clause in `rules/writing.md` (2026-11-10).
- **blader/humanizer** (MIT), `0ef9fe5bc3572734fd3ae6c448fe00a30cd5dcf0` (2026-10-28): `rules/writing.md`, including the run-up, restating-closer and "-ing" tail line (2026-11-10).
- **affaan-m/ECC** (MIT), `d2ef2680594f9a17526a6e1a2e18b3d242c5d17b` (2026-11-06): `scripts/config-protection.sh`.

## Re-review (2026-11-10)

Every source above was read at the commit it is now pinned to. Taken: the evidence line in `fresh-context-review.md` (agent-skills), the desktop overscroll rule in `rules/web-interface.md` (web-interface-guidelines), the Motion 14.2 hardware-acceleration section and the Base UI variable in `skills/emil-design-eng` (emilkowalski/skill), the empty-operations line in `prompts/retain-triage.md` (hindsight), two lines in `rules/writing.md` (i-have-adhd, humanizer). Not taken, with the reasons in `docs/decisions/0027`: superpowers' brainstorming rewrite and subagent fix-loop references, mattpocock's fresh-context subagent line, emil's new skills. Unchanged upstream in what we took: dotnet/skills, ponytail (band fixes only), expo (frontmatter and feedback command only). No license changed.
