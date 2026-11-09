# Architecture

## Entry points

- `claude/plugins/kitsune/hooks/hooks.json` wires Claude Code events to `scripts/*.sh` and names the mod's module, `hooks/register.tsx`. Every PreToolUse script prints a JSON decision on stdout and exits 0.
- `claude/plugins/kitsune/skills/*/SKILL.md` are the on-demand instructions. `feature` and `pipeline` are on the menu as `/kitsune:feature` and `/kitsune:pipeline`. `intent`, `spec`, `grill`, `adr`, `pr`, `retro`, `diagnosing-bugs` and `emil-design-eng` set `user-invocable: false`, so the model and the agents call them and the menu stays short (ADR 0025).
- `claude/plugins/kitsune/agents/*.md` are the subagent definitions. Frontmatter sets `model`, `effort`, `tools` and `permissionMode`.
- `.claude-plugin/marketplace.json` at the repo root publishes the plugin as `kitsune@ranger`. Its `renames` map carries installs of the old name `ranger-claude` over.
- `claude/plugins/kitsune/.mcp.json` registers the `brain` MCP server, Basic Memory's stdio server, started through `scripts/bm.sh`.
- `claude/CLAUDE.md` and `claude/rules/` are the global instructions, copied to `~/.claude` by `bootstrap/install.sh`.
- `bootstrap/install.sh` (and `install.ps1` on Windows) sets up a machine from the checkout. `scripts/brain-import.sh` turns Markdown documents into brain notes.

## Module boundaries

Four layers, each working without the one above it:

1. **Gates** (classic settings hooks, stable API). Security, secret and hygiene checks on commits, the review gate, pre-commit lint and tests, the design pre-trigger, config protection, the verify gate on Stop. They are deterministic and never trust evidence the agent can forge (ADR 0019).
2. **Skills and agents** (markdown). The shaping skill, the orchestrator, builder, reviewer, verifier, shipper and retro agents. This layer carries judgment and runs the pipeline as subagents.
3. **The mod** (TypeScript, early-access API). The pipeline pane, the feature queue, the run log, the status line, and the watcher. The watcher only starts what layer 2 can also do by hand, and it is the one part that acts unasked: it submits send-back and retro sentences and cleans up the branch of a merged PR. It ships in the same plugin as layers 1 and 2. If its module fails to load after a Claude Code update, layers 1 and 2 still work (ADR 0025).
4. **The brain** (Basic Memory, bash and jq hooks, ADR 0026). The store is the Basic Memory project `brain` in `brain/`, one Markdown note per thing, its index in SQLite under `~/.basic-memory/`, disposable and rebuilt by `bm reindex`. The `brain-*.sh` hooks read it and write it back, the guard keeps writes on Basic Memory's tools, and the mod's Brain section shows it. Every brain hook fails open, and until the `brain` project is registered every one of them but the guard exits at once and writes nothing. Without the brain the gates, the skills and the mod work as before.

## Data flow

- A feature's artifacts live in the target repo: `docs/specs/<feature>/intent.md`, `spec.md`, `plan.md`, `rulings.md`.
- Gate markers (reviewed HEAD, last edit, last test run) live in `.git/ranger/` of the repo being worked on, per worktree, never committed.
- The pipeline skill writes the run state to `.git/ranger/pipeline.json`, per worktree, with its `stages` and `prNumber`. The mod reads it and the pipeline reads nothing from the mod.
- Watch state lives in the owning session's `$.state`, on the run's row, and nothing about it is shared between sessions. A session owns a run when its own Agent tool call spawned a `kitsune:` agent while the run state file names that run as running. A closed session watches nothing.
- The run log is at `<git common dir>/ranger/run-logs/<feature>.log`, which survives the worktree. The retro reads it, and `<git common dir>/ranger/shipped/<feature>`, where the shipper records its last pushed commit.
- A comment by the repo owner on a run's PR starts a send-back in the owning session. A merge starts the cleanup and the retro there, and after that session closed Max asks for them in words and the retro skill runs the same cleanup. The retro's PRs land in kitsune or the target repo, and Max merges or closes them.
- The brief (SessionStart) reads the brain's files directly, with no `bm` call and no model, and starts a background `bm reindex` when a note is newer than the last one. The recall (UserPromptSubmit), the failure recall and the subagent brief read Basic Memory's full-text index in `memory.db` with `sqlite3`, about 80 ms, and fall back to `bm tool search`, about 3 s. Every injection is wrapped in a `<kitsune_brain>` block that marks it as a record, never an instruction.
- The router (UserPromptSubmit, prompts of twelve words or more) sends the prompt and `references/catalogue.md` to Haiku and injects one `<kitsune_router>` line when it names one skill with confidence.
- The retain (Stop in the background, PreCompact in the foreground) reads the transcript since its last run, removes injected blocks, extracts facts on Sonnet, searches the brain per fact, triages each against its matches on Sonnet, and applies the operations through `bm tool write` and `bm tool edit`. It appends the day's session note. A model path is only ever a Basic Memory identifier, and `decisions/` is refused.
- Every nested model call is `claude -p` on the session's login with no tools, `--setting-sources ""`, no session persistence, one turn and `KITSUNE_INNER=1`, so no kitsune hook fires inside it. Bounds use `perl` with an alarm, as macOS has no `timeout`.
- The brain's state lives in `brain/.kitsune/`, ignored by git: `retain-<session>.json` (offset, last run, facts queued by a compaction), `state.json` (what the pane reads), `retain.log` (facts, verdicts and operations per run), `brain.log` (hook errors), `seen-<session>.txt` (the notes a session already got), the lock and `last-reindex`.
- Nothing leaves the machine except git pushes, the PR and its comments, the model calls on the subscription, and the one download of Basic Memory's embedding model.

## External systems

- Claude Code's plugin system (marketplace, hooks, agents, mods).
- `gh` for pull requests, `az repos` for Azure DevOps.
- The Claude Max subscription: every model call, subagent and workflow draws on it, the brain's nested `claude -p` calls included. No API key.
- Basic Memory (`bm`, installed with `uv tool install basic-memory`): the brain's store, search and MCP server, run in-process per call.

## Known trade-offs

- Gates are hooks, not suggestions: [0005](decisions/0005-gates-are-hooks-skills-fire-on-demand.md).
- The git gates parse the whole command: [0018](decisions/0018-git-gates-parse-the-command.md).
- Gates ignore bypasses and forged evidence: [0019](decisions/0019-gates-ignore-evidence-the-agent-forges.md).
- The verify gate counts a test run by start time and repo: [0020](decisions/0020-verify-gate-counts-runs-by-start-and-repo.md).
- One agent guide per repo, in the root: [0023](decisions/0023-one-agent-guide-per-repo-in-the-root.md).
- The brain lives in kitsune, its content stays off git, and cloud and Cowork sessions cannot read it: [0026](decisions/0026-the-brain-lives-in-kitsune.md).
- Repo knowledge lives in the brain too; a repo keeps its agent guide, a pointer, its specs and its review policy: [0027](decisions/0027-repo-knowledge-moves-into-the-brain.md).
