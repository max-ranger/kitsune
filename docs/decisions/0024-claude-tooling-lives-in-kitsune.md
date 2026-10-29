# 0024. The Claude tooling lives in its own repo, Kitsune, not in dotfiles

Date: 2026-10-29
Status: accepted

## Context
dotfiles describes itself as documentation of a machine setup: Homebrew, Git, VS Code, copied by hand, nothing run. The Claude tooling that grew inside it is a different kind of thing: a plugin with hook scripts and four test suites, skills, an agent, a marketplace, and now the agent OS described in `docs/specs/agent-os/`, which adds agents and a TypeScript mod. By 2026-10-29, 73 of the 107 files in dotfiles were under `claude/`, and 17 of its 23 ADRs were about Claude tooling. The agent OS might one day be hosted or shared, and then a brand and a mascot matter. A setup reference and a tool with a test suite want different review policies, different READMEs and different names.

## Decision
The Claude tooling moves whole into its own repository, `kitsune`, flat under `~/Code` like a product: `claude/` (plugin, global `CLAUDE.md`, rules, settings, repo template, cowork template, docs), the marketplace manifest, and ADRs 0001 to 0023 with their numbers. The marketplace keeps the name `ranger` and the plugin keeps the name `ranger-claude`, so every repo's `ranger-claude@ranger` keeps working after one source change. dotfiles keeps the machine setup and a pointer here.

## Consequences
- One repo holds the harness, its tests, its decisions and its spec. The review policy can demand `shellcheck` and gate tests without touching the Brewfile.
- Every machine and cloud session changes one marketplace source, from `max-ranger/dotfiles` to `max-ranger/kitsune`. The repo template and the global settings already point here.
- ADR numbers have gaps (0004, 0006, 0007, 0009, 0012, 0015 stayed in dotfiles). New ADRs continue from 0024.
- The handbook and ranger-infra stay where they are. Knowledge and infrastructure are not tooling.
- A later rename of the plugin to `kitsune` is a separate decision. It touches hook markers, agent names and every repo's settings.
- Door: two-way; cost if wrong: one `git mv` back and one marketplace source change.

## Alternatives considered
- Keep it in dotfiles under `claude/`. The repo's own README says it is documentation, not a tool, and the agent OS would have made that false.
- A `ranger-os` repo under `ranger-ecosystem/`. Fits the tooling convention, but a thing that may be hosted or shared wants a name that is not the owner's.
- Move the handbook and ranger-infra in as well. That recreates the entanglement the move removes.
