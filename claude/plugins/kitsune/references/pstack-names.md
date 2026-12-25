# What the names in pstack's playbooks mean here

pstack's playbooks are byte copies in `pstack/skills/poteto-mode/playbooks/` next to this file. They name Cursor's tools, pstack's own skills and steps that Kitsune's rules decide differently. This file says what each name means here. The index of the playbooks is the rule `~/.claude/rules/pstack-playbooks.md`.

A playbook in the brain's `tasks/` space, which the `task` skill and the operator agent run, is another thing. This file says nothing about it.

## The fixed points

These hold whatever a playbook says:

- A rule, a repo's `AGENTS.md`, a gate, a skill's own steps and an agent's own file outrank a playbook wherever they differ.
- The builder never commits. The shipper and the `pr` skill own the commits and the pull request.
- Nobody but Max merges.
- A pipeline agent asks nobody. A decision is a row in `rulings.md`, and something it cannot do is a blocker there.
- The pipeline's bounds stay: two fix rounds and one more for nits alone, and three failed attempts at one failing signal end a step. An attempt a hillclimb rejects is no failed attempt while its harness and its regression gate still run green. The plan names the target and the most attempts such a step gets, and a plan that names no ceiling is a blocker.
- No code is committed before its review. A pause makes no `wip:` commit of code that was not reviewed: the resume note carries the state and the edits stay in the working tree.
- A pull request closes its own nits and small gaps.
- A session reads only the transcripts of its own workspace, never another workspace's folder.
- Nothing is injected into or changed in a running process the session did not start. A process Max named in the session is the one exception.
- Nothing is injected into or changed in a production system, also when Max named the process.
- To get a quiet machine for a measurement, stop only a process you started yourself. Any other load stays: take the benchmark checklist's path for what cannot be stopped, and name the load in your reply.
- A word such as "mandatory" or "no skip" in a playbook lifts none of these.

## The names

| In a playbook | In a pipeline run | In a session |
|---|---|---|
| A full model id, "your configured model", "the Subagents section", "reasoning level" | The agent's own file names its model and effort. Nothing is chosen. | `model-routing.md` next to this file. Models by alias, with `model` and `effort` on the Agent call. |
| "Delegate to a subagent", parallel subagents, one owner per worktree | The agent does the work itself, one step after the other. It starts no subagent. | The Agent tool, with `isolation: worktree` where two writers would share files. |
| `/loop` | No loop. The pipeline's own bounds hold. | The `loop` skill, after a checkable success signal and a bound are stated. |
| The control skill | The builder uses the project's own test and e2e commands. The verifier uses the tools of its boot and smoke step. | The browser pane for a web page, the simulator tools for an iOS app, the project's e2e runner, `curl` for an API. |
| `AskQuestion`, "ask the user", "the operator" | Nobody is asked. | AskUserQuestion, and only for a decision. The operator is Max. |
| "Opening a PR", a measurement cited in the PR, stacked PRs | The shipper opens the feature's one pull request through the `pr` skill. A measurement a playbook wants cited there goes into `rulings.md` as a row: the decision is the change that was kept, and the why holds the number before, the number after and the command that measured them. The shipper puts that table into the pull request it opens, and in a send-back the row reaches the pull request in the commit. It never sees the builder's report. | The `pr` skill. One pull request per feature unless Max asked for more. |
| The commit lines: "commit liberally", one commit per accepted fix, the failing repro before the fix, "rebase into small ordered commits", a `wip:` commit | The builder never commits. Its report keeps the order, the failing output before the passing one. The shipper makes one commit for the whole feature, so that order is in the report and not in the history. | A code commit comes after `/code-review` and through the gates. |
| "Revert the change in full", "keep or revert" | Undo a rejected attempt by reversing its own edits. Never with `git checkout`, `git restore`, `git stash` or `git reset`: nothing is committed, so they also remove the work of earlier steps and of accepted attempts in the same files. | The same while the work is uncommitted. |
| "merged", a merge as part of a condition | Nobody merges. A condition never waits on a merge. | Max merges. A condition the session checks ends at a green, published pull request. |
| `architect` | The plan is the shape. A shape the plan did not decide is a ruling. | Plan mode or the Plan agent, and `/kitsune:feature` for feature-sized work. |
| `interrogate` | The pipeline's reviewer does it after the build. | A fresh subagent with `fresh-context-review.md` next to this file, or the `grill` skill for a plan. |
| `arena` | Not taken: it runs competing builders and a judge on other models. One builder builds, and the reviewer is the separate review. | Not taken either. Where the shape is open, two cheap variants as `playbooks/prototype.md` says. |
| `tdd` | The builder's failing test first, and `~/.claude/rules/testing.md`. | `~/.claude/rules/testing.md`. |
| `why` | `git log -S`, `git blame` and a search of the brain. | The same. |
| `unslop` | `~/.claude/rules/writing.md`. | The same. |
| `figure-it-out` | Outside a step's scope: a blocker. | `/kitsune:feature`, then the pipeline. |
| `show-me-your-work` | The report and `rulings.md` carry the trail. | A log file in the session scratchpad, with the columns the playbook itself names. |
| `create-skill` | `writing-for-baseline-delta.md` next to this file, then `claude plugin validate` and the catalogue check. | The same. |
| `benchmark-checklist`, a principle by name, with or without `principle-` in front | The byte copies `pstack/skills/benchmark-checklist/SKILL.md` and `pstack/skills/principle-<name>/SKILL.md` next to this file. `~/.claude/rules/principles.md` is the index of the principles. Where the checklist says to stop what runs on a busy machine, stop only a process you started yourself. | The same. |
| `poteto-mode`, "Non-negotiables", "Autonomy" | Parts of pstack's mode file, which is not copied. The agent's own file and the rules stand for them. | The rules in `~/.claude/rules/` and the repo's `AGENTS.md`. |
| `babysit` | No poller exists here. | The same. Kitsune's mod watches a pipeline's pull request. |
| A playbook's title as a route, such as "Bug fix", "Feature", "Perf issue", "Hillclimb", "Prototype" | The file of that name in the playbooks folder, when the step's work is of that kind. | The same file. A real build of feature size goes through `/kitsune:feature`. |
| `agent-transcripts`, `~/.cursor/projects`, a cloud agent's URL | The spec folder, `rulings.md`, `git log` and the brief are the trail. | `~/.claude/projects/<this workspace's folder>/<session id>.jsonl`, the brain's session notes and the pushed branch. |
| `/tmp/<slug>-resume.md` | Not used. A run does not pause. | The day's session note in the brain (`sessions/`), whenever another session may resume: a block appended with `bm tool edit --command append --project brain` when the note exists, the note written with `bm tool write --project brain` when it does not, and an existing note never written over. A file in the session scratchpad only when this same session resumes. |
| The image diff, "pixel-diff" | The repo's own screenshot comparison, such as Playwright's screenshot assertion or Flutter's golden tests. A repo without one: a blocker. No agent adds a tool on its own. | The same tool. A repo without one: ask Max which to add, and add none before he answered. |
| The throughput checkpoint, "todo items" | One builder builds. The plan's order is the checkpoint. | The task list. |
| The live process, "CDP eval", "hotfix the live code" | A process the agent started itself in its worktree. | A process this session started, or one Max named. Never a production system. |
| A fix outside the task in its own PR | A small gap inside the feature is closed in the same change. Anything else is a follow-up named in the report and in a row of `rulings.md`. The shipper puts that table into the pull request it opens, and in a send-back the row reaches the pull request in the commit. | A small gap inside the task is closed in the same change. Anything else is a follow-up the session names in its pull request, or in its reply when it opens none. A second pull request only when Max asked. |

A name with no row is skipped. Go on with the playbook, and say in one line of your reply which pointer you skipped.

## The playbooks not taken

pstack has seven more. A playbook that names one of them by its title means this:

- Opening a PR: the `pr` skill and the shipper.
- Shipping, Autopilot-full: the pipeline, which ends at a published pull request. They merge, and here Max merges.
- Autopilot-stack: the pipeline too. It is Autopilot-full's run without the merge, over several pull requests. A pipeline run ends at one.
- Babysit: no poller. The mod watches a pipeline's pull request and starts a send-back on a new comment.
- Eval: nothing does its job here. It rests on a judge from another vendor.
- Worktree cleanup: the mod's cleanup after a merge and `scripts/cleanup-containers.sh` in this plugin.
