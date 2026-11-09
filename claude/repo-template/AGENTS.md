# AGENTS.md

> Agent guide for this repo: fill the placeholders, delete what doesn't apply. `CLAUDE.md` only
> imports this file, so edit here. Keep it to what an agent can't infer from the code;
> architecture and decisions live in `docs/`, per-stack conventions come from the global rules.
> When a correction reveals a project rule, record it here.

## Project

<!-- One paragraph: what this repo is, who it serves, anything non-obvious. -->

## Commands

<!-- Copy-paste-ready: dev, build, test, lint. Exact commands. The verify gate expects `test`. -->

## Architecture

See `docs/architecture.md`. <!-- One line here only if an entry point is non-obvious. -->

## Knowledge

Repo knowledge lives in `docs/`. Everything else lives in the brain, the Basic Memory project `brain` in the kitsune checkout. The kitsune hooks bring it into the session, more comes from `bm tool search`, and changes go through `bm tool write` and `bm tool edit`.

## Conventions & Gotchas

- Never add `Co-Authored-By` lines to commits.
<!-- Project quirks: required env vars, flaky areas, things that bit you before. -->
