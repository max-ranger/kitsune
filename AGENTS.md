# AGENTS.md

## Project

Kitsune is Max Ranger's personal agent OS for Claude Code. It holds the `kitsune` plugin (deterministic gates, SDLC skills, the pipeline agents, the mod), the global `CLAUDE.md` and rules, the repo template for new projects, and the autonomous pipeline that turns one shaping conversation into a runnable, reviewed PR. One user, one machine, the Max subscription. Nothing here is symlinked: the live copies sit in `~/.claude`, this repo is the record, and the plugin is read from this checkout through this repo's marketplace.

The thing being built now is described in `docs/specs/agent-os/`. Read `docs/overview.md` first.

## Commands

```bash
bash test.sh                                                   # every suite below plus validate, shellcheck and the mod tests
claude plugin test claude/plugins/kitsune                      # the mod tests, hooks/kitsune.test.tsx
bash claude/plugins/kitsune/tests/git-gates.test.sh      # commit, push and review gates against throwaway repos
bash claude/plugins/kitsune/tests/verify-gate.test.sh
bash claude/plugins/kitsune/tests/config-protection.test.sh
bash claude/plugins/kitsune/tests/format-on-save.test.sh # needs the .NET SDK
claude plugin validate claude/plugins/kitsune
claude plugin validate .
claude plugin test claude/plugins/kitsune
shellcheck -S warning claude/plugins/kitsune/scripts/*.sh
```

Test a single hook by piping synthetic input:

```bash
printf '{"tool_input":{"command":"git commit -m x"},"cwd":"."}' | bash claude/plugins/kitsune/scripts/review-gate.sh
```

## Architecture

See `docs/architecture.md`. Hooks are wired in `claude/plugins/kitsune/hooks/hooks.json` and implemented in `scripts/`.

## Conventions & Gotchas

- Never add `Co-Authored-By` lines to commits.
- Every PreToolUse decision is JSON on stdout with `exit 0`. An `exit 2` discards the JSON and turns an ask into a silent block.
- `claude plugin list` shows `Read from: ~/Code/kitsune/claude/plugins/kitsune`: the marketplace source is this directory, and the plugin loads from the checkout, not from the cache folder. So the checkout's branch is what every new session on the machine loads, with no version bump and no `claude plugin update`. Keep this checkout on `main` outside builds.
- Gate markers live in `.git/ranger/` of the repo being worked on, never in this repo. The mod's run logs live in `<git common dir>/ranger/run-logs/`.
- The mod can act without a prompt: it submits send-back and retro sentences and deletes `feat/<feature>` after a merge. A change there gets a test in `hooks/kitsune.test.tsx` for what must not happen.
- Live config in `~/.claude` and the copies under `claude/` drift unless copied by hand. Change one, copy to the other, commit here.
- Vendored third-party text under `references/` and in some skills is pinned. Re-sync deliberately against a re-reviewed commit, never auto-fetch. Credits are in the README.
- Files written for people outside this chat follow `claude/rules/writing.md`: no semicolons, no em dashes, no arrows.
