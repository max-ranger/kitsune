# Intent: The git gates read a git call behind a wrapper or an environment change

Status: ready
Author: Maximilian Ranger

## Problem

Every Claude-side git gate reads the command through one shared parser. The parser finds a git call when `git` is the command word, or stands behind `env`, `command`, `builtin`, `exec`, `nohup` or `time`. Measured on 2026-12-02 against 69 command shapes, two gaps remain.

- A git call behind any other command is not found at all. `timeout 60 git commit --no-verify` skips the secret scan without an ask. `sudo git push --force` and `xargs git push --force` pass the force push deny. `nice git commit -m x` passes the review gate with unreviewed code staged. `env -C /tmp git commit` and `env -S 'git commit -n'` are not found either.
- A git call with an environment change is found, but the gates judge it as if the change were not there. `GIT_CONFIG_GLOBAL=/dev/null git push origin main` runs without the kitsune hooks and the gate reports them in effect. `GIT_DIR=/other/.git git commit` commits in another repo while the review gate judges the session's repo.

The native git hooks feature named both as accepted gaps and as a task of its own, because the parser is shared by every git gate.

## Proposed outcome

- A git call behind `timeout` or `nice` gets the decision the same call gets without the wrapper, from every git gate.
- A git call behind any other command is found. Its visible words are judged as for a direct call, so a visible `--force` is denied and a visible `--no-verify` asks. A commit or push behind such a command asks, and the ask names the command.
- A commit or push with an environment variable set, changed or removed for it asks, unless the variable is on a named list of harmless ones. The ask names the variable.
- A command that passes today for a good reason still passes: quoted text, a plain commit, a commit message that names git commands.

## Affected users & systems

- Every Claude Code session on the machine: a wrapped or prefixed commit or push now gets a decision.
- The pipeline agents: an ask ends as a deny for an unattended agent, so a wrapped commit stops there.
- The kitsune plugin: the shared parser, the git-hooks gate, and through the parser the security gate, commit hygiene, the review gate and the lint and tests gate.

## Constraints

- A daily command must not start to ask or be denied.
- A gap in a list must end in an ask, never in a pass. The rule names what may pass.
- The gates run on every Bash call and must not get noticeably slower.
- An ask names the wrapper or the variable that caused it.
- bash 3.2 and Git Bash, `shellcheck -S warning` clean, no new dependency.
- Every rule has a pass row and an ask or deny row in the gate tests.

## Open questions

None.
