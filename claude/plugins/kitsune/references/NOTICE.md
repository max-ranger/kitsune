# Vendored references

Cherry-picked from **addyosmani/agent-skills** (MIT, Copyright (c) 2025 Addy Osmani),
pinned at commit `1401c8b8030e023baeebb31781a6653fe8e93026` (2026-10-03). Reviewed
2026-10-08. Re-sync deliberately against a re-reviewed commit; never auto-fetch.

- `definition-of-done.md` — the standing bar every change clears (verbatim).
- `spec-template.md` — the SPEC skeleton distilled from `skills/spec-driven-development`.
- `plan-template.md` — the plan/task skeleton distilled from `skills/planning-and-task-breakdown`.
- `interview-method.md` — the one-question-at-a-time intent interview distilled from `skills/interview-me`.
- `fresh-context-review.md` — the adversarial second look distilled from `skills/doubt-driven-development`.

The skills in `../skills/` are our own; these files are the reference material they cite.

## Also cherry-picked (2026-10-12)

- **obra/superpowers** (MIT, Jesse Vincent), commit `bb92a77741419a4ab5f06e711a283343f1ada0c3` (v7.0.0): `writing-good-tests.md` (distilled), the claims-and-evidence table in `definition-of-done.md`, the plan additions in `plan-template.md`, the builder check in `interview-method.md`, two clauses in `agents/verifier.md`, the three-failed-fixes bound, the ruling format.
- **dotnet/skills** (MIT, Copyright (c) .NET Foundation and Contributors), commit `10d85e25fb42d5f65c568d5e979a005ee69eecb3` (2026-10-16), added 2026-10-18: `writing-for-baseline-delta.md` (verbatim from `.agents/skills/improve-skill-quality/references/`; the PR numbers it cites are dotnet/skills PRs). The rules for writing a skill that beats the same model without it.
- **mattpocock/skills** (MIT, Matt Pocock), commit `49dd158d1076134a641b33efb035946536778336` (v1.3.1): `skills/grill` (the rounds format of `grilling`), `skills/diagnosing-bugs` (distilled from `diagnosing-bugs`), the three module tests in `rules/simplicity.md`, the test anti-patterns and boundary-mocking rule in `rules/testing.md`, the merge-danger section of the PR templates, the ADR offer test, the no-paths-in-specs rule.

## Also cherry-picked (2026-10-28)

- **DietrichGebert/ponytail** (MIT, Dietrich Gebert), commit `09c434ab73ca43761c5d8b0c5d341926c2fba710` (v5.3.2, 2026-10-18), re-reviewed after Ponytail 5: the scope paragraph, the finish-the-change and moved-code lines and the marker form (the limit and when to upgrade) in `rules/simplicity.md`; the not-checked line in `rules/output.md`; the load pass and the marker ruling in the repo template's `docs/review.md`; the marker ruling in `agents/verifier.md`. Not taken: the codebase map, the band, the levels, the review output format (`docs/decisions/0021`).

## Also ported (2026-11-09)

- **vectorize-io/hindsight** (MIT, Copyright (c) 2025 Vectorize AI, Inc.), commit `c58c4bb8cbb30445f824175093d12cd9020d4f2a` (2026-11-09): the fact extraction prompt, the four consolidation verdicts (unrelated, repeats, changes, ends), the operations idea of the structured delta prompt and the calibrated injection wrapper, rewritten in plain words for Basic Memory's note shape in `prompts/retain-extract.md`, `prompts/retain-triage.md` and `prompts/framing.md`.
