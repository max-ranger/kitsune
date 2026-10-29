# Kitsune, overview

**What:** Max Ranger's personal agent OS for Claude Code. The `ranger-claude` plugin (deterministic gates, SDLC skills, the verifier agent), the global `CLAUDE.md` and rules, the repo template for new projects, and the autonomous pipeline that turns one shaping conversation into a runnable, reviewed pull request.
**State:** 2026-10-29: repo created, the Claude tooling moved here from dotfiles (plugin 2.1.1, ADRs 0001 to 0023). The agent OS is specified in [specs/agent-os/](specs/agent-os/). All three steps are built: `/feature` shapes with one approval and hands over to `/pipeline`, which runs build, review, fix, verify and ship as subagents (plugin `ranger-claude` 2.4.0), and the `kitsune` mod shows the runs, queues features and logs denials (0.1.0). The proof run on Argos `client-update-nudges` is next, with the mod on and once with it off.
**Stack:** bash and jq hooks, markdown skills and rules, JSON manifests, later one TypeScript mod. No build step. Runs inside Claude Code (desktop app and CLI) on the Max subscription. No API key, no server, no cron.
**Load:** one person, one machine, up to three sessions at once, one per app.

## Where things are

- Architecture: [architecture.md](architecture.md)
- Decisions: [decisions/](decisions/). 0001 to 0023 came from dotfiles and keep their numbers. New ones continue from 0024.
- Specs in flight: [specs/agent-os/](specs/agent-os/)
- Review policy: [review.md](review.md)
- Plugin: `claude/plugins/ranger-claude/` (hooks in `scripts/`, `skills/`, `agents/`, vendored `references/`, `tests/`)
- Global config, copied by hand to `~/.claude`: `claude/CLAUDE.md`, `claude/rules/`, `claude/settings.json`, `claude/docs/`
- Repo template for new projects: `claude/repo-template/`
- Cowork project instructions: `claude/cowork-template/`
- Brand: `assets/brand/` (icon and two splash arts)

## Conventions worth knowing

- Copy-based, nothing symlinked. The plugin is installed from the GitHub marketplace `max-ranger/kitsune`, on the dev machine from the local checkout. Either way it is a cached copy: bump `version` in the plugin manifest and run `claude plugin update ranger-claude@ranger` after a change.
- Hooks are tested with synthetic JSON input against throwaway git repos: `bash test.sh`.
- The verify gate does not yet recognise this repo's `test.sh` as a test runner, so it does not fire here. Known gap, fix in the plugin when the gate is next touched.
- Models are named by alias (`opus`, `sonnet`, `haiku`, `fable`) everywhere, never by full id, so a new generation lands without an edit.
