# Intent: Native git hooks for the secret scan and the push check

Status: ready
Author: Maximilian Ranger

## Problem

Kitsune's commit gates are Claude Code hooks on the Bash tool. They read the text of the command through a parser and guess what git will do. Two things follow.

- A commit or push that does not go through Claude's Bash tool is not checked at all: Max's terminal, a git GUI, an MCP git tool.
- Inside Bash, the gates only see the spellings the parser follows. An alias, `sudo git`, a `GIT_DIR=` prefix or a path in a variable is judged against the wrong repo or not at all. The secret scan also has to predict what an earlier `git add` in the same command will stage, on a scratch copy of the index.

The evaluation of LifeOS showed the other shape: LifeOS moved its secret scan and its push check into real git `pre-commit` and `pre-push` hooks, which see every tool and every spelling. Max decided on 2026-12-01 that kitsune gets the same, as a feature of its own.

## Proposed outcome

- A commit from any tool is refused when it stages a `.env` file, a key file or a line that looks like a secret. The check reads the bytes git is about to commit.
- A push from any tool is refused when it updates `main` in a repo that has a `develop` branch, rewrites or deletes `main`, `master` or `develop`, or publishes a branch name the desktop app generated.
- The hooks are installed once per machine by the bootstrap and apply to every repo.
- The Claude-side gates keep only what a git hook cannot do: asking Max.

## Affected users & systems

- Max, in his terminal and in any git tool: commits and pushes are now checked there too.
- Every Claude Code session on the machine: a finding now arrives as a failed git command, not as a hook decision.
- The kitsune plugin: `secure-commits.sh` stops scanning, `security-gate.sh` loses the rules the push hook takes over.
- `bootstrap/install.sh` and `bootstrap/install.ps1`: a new step.
- Every repo under `~/Code`: the global `core.hooksPath` applies to all of them. None has hooks of its own today.

## Constraints

- A false alarm must be cheap in Max's terminal. The patterns stay what they are today, and a finding names file and line.
- A broken kitsune hook must not stop commits in every repo. A hook that cannot do its check says so and passes.
- A commit must not get noticeably slower.
- A repo where the hooks are not in effect must not go unnoticed.
- The agent cannot skip the hooks without Max: `--no-verify` and an override of `core.hooksPath` ask.
- The hooks use bash, git and the standard text tools only, and run on macOS bash 3.2 and Git Bash.
- No secret text is printed by a hook.

## Open questions

None.
