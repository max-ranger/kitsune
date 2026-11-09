# Kitsune, overview

**What:** Max Ranger's personal agent OS for Claude Code. The `kitsune` plugin (deterministic gates, SDLC skills, the pipeline agents, the mod, the brain hooks), the global `CLAUDE.md` and rules, the brain, the machine setup, the repo template for new projects, and the autonomous pipeline that turns one shaping conversation into a runnable, reviewed pull request.
**State:** 2026-11-09: the second brain is built on `feat/second-brain` ([specs/second-brain/](specs/second-brain/), ADR 0026), plugin 4.0.0. The brain is a Basic Memory project in `brain/`: one note per thing, in eight spaces, content kept off git. Hooks push it into every session (a brief at start, matching notes per prompt, gotchas on a failed command, a short brief for the plugin's agents) and a retain on Sonnet writes back what a session learned, changing notes in place. A router on Haiku suggests a skill for long prompts, `/kitsune:task` runs chores from playbooks in the brain, and the pane shows the brain. The machine setup moved here as `bootstrap/`, and the old cross-repo notes and the auto-memory files are imported into the brain. Max retires the two repos that held them after checking the import. Before that, the agent OS ([specs/agent-os/](specs/agent-os/)) was built and merged in six steps: `/kitsune:feature` shapes with one approval and hands over to `/kitsune:pipeline`, which runs build, review, fix, verify and ship as subagents, and the session that ran it watches the PR for send-backs, the cleanup and the retro.
**Stack:** bash and jq hooks, markdown skills and rules, JSON manifests, one TypeScript mod, Basic Memory for the brain. No build step. Runs inside Claude Code (desktop app and CLI) on the Max subscription. No API key, no server, no cron.
**Load:** one person, one machine, up to three sessions at once, one per app.

## Where things are

- Architecture: [architecture.md](architecture.md)
- Decisions: [decisions/](decisions/). 0001 to 0023 came with the Claude tooling, 0004, 0006, 0007, 0009, 0012 and 0015 with the machine setup, all with their numbers. New ones continue from 0027.
- Specs in flight: [specs/second-brain/](specs/second-brain/). Done: [specs/agent-os/](specs/agent-os/)
- The brain: `brain/` (README and templates in git, the notes and `brain/.kitsune/` state on the machine only), registered in `~/.basic-memory/config.json` as the project `brain`
- Machine setup: `bootstrap/` (`install.sh`, `install.ps1`, the Brewfile, winget, VS Code, PowerShell, the `.gitignore` template, .NET)
- Review policy: [review.md](review.md)
- Plugin: `claude/plugins/kitsune/` (shell hooks in `scripts/`, the mod in `hooks/register.tsx`, `skills/`, `agents/`, vendored `references/`, `tests/`)
- Global config, copied to `~/.claude` by `bootstrap/install.sh`: `claude/CLAUDE.md`, `claude/rules/`, `claude/settings.json` (merged), `claude/docs/`
- Repo template for new projects: `claude/repo-template/`
- Cowork project instructions: `claude/cowork-template/`
- Brand: `assets/brand/` (icon and two splash arts)

## Conventions worth knowing

- Copy-based, nothing symlinked. On the dev machine `claude plugin list` shows the plugin read from this checkout, so the checkout's branch is what every new session loads. Keep it on `main` outside builds.
- Hooks are tested with synthetic JSON input against throwaway git repos: `bash test.sh`.
- The verify gate does not yet recognise this repo's `test.sh` as a test runner, so it does not fire here. Known gap, fix in the plugin when the gate is next touched.
- Models are named by alias (`opus`, `sonnet`, `haiku`, `fable`) everywhere, never by full id, so a new generation lands without an edit.
