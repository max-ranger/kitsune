# Kitsune, overview

**What:** Max Ranger's personal agent OS for Claude Code. The `kitsune` plugin (deterministic gates, SDLC skills, the pipeline agents, the mod), the global `CLAUDE.md` and rules, the repo template for new projects, and the autonomous pipeline that turns one shaping conversation into a runnable, reviewed pull request.
**State:** 2026-10-29: repo created, the Claude tooling moved here from dotfiles (plugin 2.1.1, ADRs 0001 to 0023). The agent OS is specified in [specs/agent-os/](specs/agent-os/). All three steps are built: `/kitsune:feature` shapes with one approval and hands over to `/kitsune:pipeline`, which runs build, review, fix, verify and ship as subagents, and the mod shows the runs, queues features and logs denials. All of it is one plugin, `kitsune` 3.3.1 (ADR 0025). The first real run (homepage PR 7) showed two gaps, closed in step 4: evidence stays out of public repos, and a fix after verify is verified again. Step 5 closes the loop: the session that ran a pipeline watches its PR, a comment starts a send-back, a merge cleans up and starts a retro, and the pane shows the stages and the working agent. A closed session watches nothing, and Max asks in words for the cleanup and retro. That loop has only run against mod tests. The next real run and merge are its proof, and the proof run on a new Argos ask is next. Step 6 polishes the pane: the plugin icon with a `running` or `idle` word, the latest run as a runbook of fixed steps that unfold into their agents, a box with the agent working now, a spinner while a run is on and no redraw while idle, and five earlier runs as one line each. Whether the desktop app draws the icon inside its SVG is not checked yet.
**Stack:** bash and jq hooks, markdown skills and rules, JSON manifests, later one TypeScript mod. No build step. Runs inside Claude Code (desktop app and CLI) on the Max subscription. No API key, no server, no cron.
**Load:** one person, one machine, up to three sessions at once, one per app.

## Where things are

- Architecture: [architecture.md](architecture.md)
- Decisions: [decisions/](decisions/). 0001 to 0023 came from dotfiles and keep their numbers. New ones continue from 0024.
- Specs in flight: [specs/agent-os/](specs/agent-os/)
- Review policy: [review.md](review.md)
- Plugin: `claude/plugins/kitsune/` (shell hooks in `scripts/`, the mod in `hooks/register.tsx`, `skills/`, `agents/`, vendored `references/`, `tests/`)
- Global config, copied by hand to `~/.claude`: `claude/CLAUDE.md`, `claude/rules/`, `claude/settings.json`, `claude/docs/`
- Repo template for new projects: `claude/repo-template/`
- Cowork project instructions: `claude/cowork-template/`
- Brand: `assets/brand/` (icon and two splash arts)

## Conventions worth knowing

- Copy-based, nothing symlinked. On the dev machine `claude plugin list` shows the plugin read from this checkout, so the checkout's branch is what every new session loads. Keep it on `main` outside builds.
- Hooks are tested with synthetic JSON input against throwaway git repos: `bash test.sh`.
- The verify gate does not yet recognise this repo's `test.sh` as a test runner, so it does not fire here. Known gap, fix in the plugin when the gate is next touched.
- Models are named by alias (`opus`, `sonnet`, `haiku`, `fable`) everywhere, never by full id, so a new generation lands without an edit.
