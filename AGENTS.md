# AGENTS.md

## Project

Kitsune is Max Ranger's personal agent OS for Claude Code. It holds the `kitsune` plugin (deterministic gates, SDLC skills, the pipeline agents, the mod, the brain hooks), the global `CLAUDE.md` and rules, the brain, the machine setup, the repo template for new projects, and the autonomous pipeline that turns one shaping conversation into a runnable, reviewed PR. One user, one machine, the Max subscription. Nothing here is symlinked: the live copies sit in `~/.claude`, this repo is the record, and the plugin is read from this checkout through this repo's marketplace.

The specs of the features built here are under `docs/specs/`. Everything else about the repo (what it is, its layers, its state, its decisions) is in the brain, in the project note the session brief carries.

## Commands

```bash
bash test.sh                                                   # every suite below plus validate, shellcheck and the mod tests
claude plugin test claude/plugins/kitsune                      # the mod tests, hooks/kitsune.test.tsx
bash claude/plugins/kitsune/tests/git-gates.test.sh      # commit, push and review gates against throwaway repos
bash claude/plugins/kitsune/tests/verify-gate.test.sh
bash claude/plugins/kitsune/tests/config-protection.test.sh
bash claude/plugins/kitsune/tests/format-on-save.test.sh # needs the .NET SDK
bash claude/plugins/kitsune/tests/brain.test.sh          # the brain hooks, the import, the bootstrap dry run; needs bm
bash claude/plugins/kitsune/tests/catalogue.test.sh
bash claude/plugins/kitsune/scripts/catalogue.sh --check # the committed catalogue matches the skills and agents
bash bootstrap/install.sh --dry-run                      # what the machine setup would change, changes nothing
claude plugin validate claude/plugins/kitsune
claude plugin validate .
claude plugin test claude/plugins/kitsune
shellcheck -S warning claude/plugins/kitsune/scripts/*.sh bootstrap/install.sh bootstrap/scripts/install-dotnet.sh
```

Test a single hook by piping synthetic input:

```bash
printf '{"tool_input":{"command":"git commit -m x"},"cwd":"."}' | bash claude/plugins/kitsune/scripts/review-gate.sh
```

## Architecture

Hooks are wired in `claude/plugins/kitsune/hooks/hooks.json` and implemented in `scripts/`. Skills and agents are markdown under `skills/` and `agents/`, the mod is `hooks/register.tsx`, the brain MCP server is registered in `.mcp.json`. The layers and the data flow are in the brain's project note.

## Knowledge

Knowledge lives in the brain, the Basic Memory project `brain` in `brain/` of this checkout: the hooks bring the project note into the session, more comes from `bm tool search`, and new facts go there through `bm tool write` and `bm tool edit`. This repo keeps only `AGENTS.md`, `docs/overview.md` (a pointer), `docs/specs/<feature>/` and `docs/review.md`. Nothing else is written under `docs/`.

## Conventions & Gotchas

- Never add `Co-Authored-By` lines to commits.
- Every PreToolUse decision is JSON on stdout with `exit 0`. An `exit 2` discards the JSON and turns an ask into a silent block.
- `claude plugin list` shows `Read from: ~/Code/kitsune/claude/plugins/kitsune`: the marketplace source is this directory, and the plugin loads from the checkout, not from the cache folder. So the checkout's branch is what every new session on the machine loads, with no version bump and no `claude plugin update`. Keep this checkout on `main` outside builds.
- Gate markers live in `.git/ranger/` of the repo being worked on, never in this repo. The mod's run logs live in `<git common dir>/ranger/run-logs/`.
- The mod can act without a prompt: it submits send-back and retro sentences and deletes the PR's branch after a merge. A change there gets a test in `hooks/kitsune.test.tsx` for what must not happen.
- Live config in `~/.claude` and the copies under `claude/` drift unless copied by hand. Change one, copy to the other, commit here.
- Vendored third-party text under `references/` and in some skills is pinned. Re-sync deliberately against a re-reviewed commit, never auto-fetch. Credits are in the README.
- Models are named by alias (`opus`, `sonnet`, `haiku`, `fable`) everywhere, never by full id, so a new generation lands without an edit.
- Files written for people outside this chat follow `claude/rules/writing.md`: no semicolons, no em dashes, no arrows.
- The brain's content is never committed. Git tracks only `brain/README.md`, `brain/schema/` and the `.gitkeep` files, by the rule in the root `.gitignore`. Tests use a throwaway brain with its own `BASIC_MEMORY_CONFIG_DIR`.
- The plugin's hooks are live from this checkout, the brain hooks included: a broken brain script reaches every new session on the machine. They fail open and stay off until the `brain` project is registered.
