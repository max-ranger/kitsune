# AGENTS.md

> Agent guide for this repo: fill the placeholders, delete what doesn't apply. `CLAUDE.md` only
> imports this file, so edit here. Keep it to what an agent can't infer from the code;
> architecture and decisions live in the brain, per-stack conventions come from the global rules.
> When a correction reveals a project rule, record it here.

## Project

<!-- One paragraph: what this repo is, who it serves, anything non-obvious. -->

## Commands

<!-- Copy-paste-ready: dev, build, test, lint. Exact commands. The verify gate expects `test`. -->

## Architecture

<!-- One line here only if an entry point is non-obvious. The structure itself is in the brain's project note. -->

## Knowledge

Knowledge lives in the brain, the Basic Memory project `brain` in the kitsune checkout: the kitsune hooks bring the project note into the session, more comes from `bm tool search`, and new facts go there through `bm tool write` and `bm tool edit`. This repo keeps only `AGENTS.md`, `docs/overview.md` (a pointer), `docs/specs/<feature>/` and `docs/review.md`. Nothing else is written under `docs/`.

## Conventions & Gotchas

- Never add `Co-Authored-By` lines to commits.
<!-- Project quirks: required env vars, flaky areas, things that bit you before. -->
