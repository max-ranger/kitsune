# AGENTS.md

## Project

Kitsune is Max Ranger's personal agent OS for Claude Code. It holds the `ranger-claude` plugin (deterministic gates, SDLC skills, the verifier agent), the global `CLAUDE.md` and rules, the repo template for new projects, and the autonomous pipeline that turns one shaping conversation into a runnable, reviewed PR. One user, one machine, the Max subscription. Nothing here is symlinked: the live copies sit in `~/.claude`, this repo is the record, and the plugin is installed as a cached copy from this repo's marketplace.

The thing being built now is described in `docs/specs/agent-os/`. Read `docs/overview.md` first.

## Commands

```bash
bash test.sh                                                   # every suite below plus validate and shellcheck
bash claude/plugins/ranger-claude/tests/git-gates.test.sh      # commit, push and review gates against throwaway repos
bash claude/plugins/ranger-claude/tests/verify-gate.test.sh
bash claude/plugins/ranger-claude/tests/config-protection.test.sh
bash claude/plugins/ranger-claude/tests/format-on-save.test.sh # needs the .NET SDK
claude plugin validate claude/plugins/ranger-claude
claude plugin validate .
shellcheck -S warning claude/plugins/ranger-claude/scripts/*.sh
```

Test a single hook by piping synthetic input:

```bash
printf '{"tool_input":{"command":"git commit -m x"},"cwd":"."}' | bash claude/plugins/ranger-claude/scripts/review-gate.sh
```

## Architecture

See `docs/architecture.md`. Hooks are wired in `claude/plugins/ranger-claude/hooks/hooks.json` and implemented in `scripts/`.

## Conventions & Gotchas

- Never add `Co-Authored-By` lines to commits.
- Every PreToolUse decision is JSON on stdout with `exit 0`. An `exit 2` discards the JSON and turns an ask into a silent block.
- A plugin change is invisible until `version` in `.claude-plugin/plugin.json` is bumped and `claude plugin update ranger-claude@ranger` has run. The plugin is a cached copy even from the local checkout.
- Gate markers live in `.git/ranger/` of the repo being worked on, never in this repo.
- Live config in `~/.claude` and the copies under `claude/` drift unless copied by hand. Change one, copy to the other, commit here.
- Vendored third-party text under `references/` and in some skills is pinned. Re-sync deliberately against a re-reviewed commit, never auto-fetch. Credits are in the README.
- Files written for people outside this chat follow `claude/rules/writing.md`: no semicolons, no em dashes, no arrows.
