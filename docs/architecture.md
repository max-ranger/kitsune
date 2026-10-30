# Architecture

## Entry points

- `claude/plugins/kitsune/hooks/hooks.json` wires Claude Code events to `scripts/*.sh` and names the mod's module, `hooks/register.tsx`. Every PreToolUse script prints a JSON decision on stdout and exits 0.
- `claude/plugins/kitsune/skills/*/SKILL.md` are the on-demand instructions. `feature` and `pipeline` are on the menu as `/kitsune:feature` and `/kitsune:pipeline`. `intent`, `spec`, `grill`, `adr`, `pr`, `diagnosing-bugs` and `emil-design-eng` set `user-invocable: false`, so the model and the agents call them and the menu stays short (ADR 0025).
- `claude/plugins/kitsune/agents/*.md` are the subagent definitions. Frontmatter sets `model`, `effort`, `tools` and `permissionMode`.
- `.claude-plugin/marketplace.json` at the repo root publishes the plugin as `kitsune@ranger`. Its `renames` map carries installs of the old name `ranger-claude` over.
- `claude/CLAUDE.md` and `claude/rules/` are the global instructions, copied to `~/.claude`.

## Module boundaries

Three layers, each working without the one above it:

1. **Gates** (classic settings hooks, stable API). Security, secret and hygiene checks on commits, the review gate, pre-commit lint and tests, the design pre-trigger, config protection, the verify gate on Stop. They are deterministic and never trust evidence the agent can forge (ADR 0019).
2. **Skills and agents** (markdown). The shaping skill, the orchestrator, builder, reviewer, verifier and shipper agents. This layer carries judgment and runs the pipeline as subagents.
3. **The mod** (TypeScript, early-access API). The pipeline pane, the feature queue, the run log, the status line. It ships in the same plugin as layers 1 and 2. If its module fails to load after a Claude Code update, layers 1 and 2 still work (ADR 0025).

## Data flow

- A feature's artifacts live in the target repo: `docs/specs/<feature>/intent.md`, `spec.md`, `plan.md`, `rulings.md`.
- Gate markers (reviewed HEAD, last edit, last test run) live in `.git/ranger/` of the repo being worked on, per worktree, never committed.
- Pipeline state for the mod lives in the mod's own store, per session and across sessions.
- Nothing leaves the machine except git pushes and the PR.

## External systems

- Claude Code's plugin system (marketplace, hooks, agents, mods).
- `gh` for pull requests, `az repos` for Azure DevOps.
- The Claude Max subscription: every model call, subagent and workflow draws on it. No API key.

## Known trade-offs

- Gates are hooks, not suggestions: [0005](decisions/0005-gates-are-hooks-skills-fire-on-demand.md).
- The git gates parse the whole command: [0018](decisions/0018-git-gates-parse-the-command.md).
- Gates ignore bypasses and forged evidence: [0019](decisions/0019-gates-ignore-evidence-the-agent-forges.md).
- The verify gate counts a test run by start time and repo: [0020](decisions/0020-verify-gate-counts-runs-by-start-and-repo.md).
- One agent guide per repo, in the root: [0023](decisions/0023-one-agent-guide-per-repo-in-the-root.md).
