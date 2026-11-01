# Intent: Kitsune, the agent OS

Status: ready
Author: Maximilian Ranger

## Problem

Max is the bottleneck of his own harness. The `ranger-claude` plugin and the SDLC skills work, and the stops they put in are the right stops. The problem is who stands at each stop. Today a feature passes five synchronous approvals before the first line of code (the intent interview, the spec approval, the plan-mode exit, then the `ask` decisions from commit hygiene, config protection and parts of the security gate, plus the permission prompts auto mode does not clear), and one or more more per commit. Each one waits for Max to read, re-explain and approve.

With three apps in development (Argos, Cerberus, Manticore), the dog club and a full-time job, the time from "I want this" to "a PR I can test" is dominated by waiting on Max, not by the agents' speed. Evidence from 2026-10-29: a day of far less progress than planned, a global allowlist of 11 entries that are all deploy commands, and a verifier that runs on Fable at xhigh effort for a read-only job.

## Proposed outcome

- One conversation shapes a feature. It ends with one "go". Intent, spec and plan exist after that conversation, not after three separate approvals.
- From "go" to an open pull request nobody waits on Max. Every decision an agent makes alone is written down as a ruling.
- The pull request is runnable. The app boots, the feature's acceptance path was exercised live, tests, lint and typecheck are green, a fresh-context review and a fresh-context verification have passed, screenshots are attached. Max checks out the branch, runs it, and merges or sends it back.
- Everything runs on this machine, inside the Claude desktop app and CLI, on the Max subscription. No API key, no server, no cron.
- Each stage runs on the model and effort it needs, so a feature costs fewer usage tokens than today for the same result.
- The mascot is Kitsune, the orchestrator Max talks to.
- The loop closes without Max at the keyboard: a comment on the PR starts the fix, a merge cleans up and starts a retro that turns the run's rulings and his corrections into rule changes he merges.
- The pane shows where the run is and which agent is working, live.

## Affected users & systems

- Max, the only user.
- The `ranger-claude` plugin: hooks (the `ask` paths), skills (`intent`, `spec`, `pr`), the verifier agent, new agents.
- The global `CLAUDE.md`, rules and `settings.json` (allowlist, marketplace source).
- The repo template, and every repo that installs the plugin (Argos, Cerberus, Manticore, Pegasus, ranger-infra, the templates).
- The dotfiles repo, which loses the Claude tooling and keeps a pointer.

## Constraints

- Subscription only. No Agent SDK, no API key, no hosted agents, no cron, no server.
- The gates stay deterministic classic hooks. Nothing, including the mod, approves what a deny gate refused.
- Every unattended loop has a machine-checkable signal and a bound: three failed fixes on one signal, then stop and report.
- A blocker never interrupts a run. It is recorded, the rest of the work continues, and the run ends with one batched question.
- Irreversible actions stay with Max: push to `main`, deploy, delete, merge.
- A Claude Code update must not take the harness down. Layers 1 and 2 work with the mod disabled.
- Taste lives in the rules files. A bad ruling is corrected in the rule, not in the run.
- Models are named by alias so a new generation arrives without an edit.

## Open questions

- [x] Does the review gate's marker get written when a subagent runs `/code-review`? Yes, measured 2026-10-29.
- [ ] Rename the plugin from `ranger-claude` to `kitsune`? Needed by the mod step, not before.
