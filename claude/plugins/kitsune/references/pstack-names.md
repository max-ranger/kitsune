# What the names in pstack's playbooks and skills mean here

pstack's playbooks are byte copies in `pstack/skills/poteto-mode/playbooks/` next to this file. They name Cursor's tools, pstack's own skills and steps that Kitsune's rules decide differently. This file says what each name means here. The index of the playbooks is the rule `~/.claude/rules/pstack-playbooks.md`.

pstack's skills are byte copies too, in `pstack/skills/<name>/` next to this file. Each is read as a file and never loaded by the Skill tool. Their index is the rule `~/.claude/rules/pstack-skills.md`. What this file says of a playbook holds for a copied skill as well.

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
- Each of these holds for a copied skill as it holds for a playbook.
- No model of another vendor runs. Where a copy asks for more than one model, the models are Claude's, named by alias.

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
| `architect` | The plan is the shape. A shape the plan did not decide is a ruling. | The byte copy `pstack/skills/architect/SKILL.md` next to this file, read before the plan: in `/kitsune:feature` before its round, else in plan mode or with the Plan agent. Where it sends a large design to an arena, the `arena` row holds. |
| `interrogate` | The pipeline's reviewer does it after the build. The copy is not run. | The byte copy `pstack/skills/interrogate/SKILL.md` next to this file. The phases it takes from the arena skill, which is not copied, are these: start two or three fresh subagents through the Agent tool, each with `isolation: worktree` and one of Claude's models by alias, give each the brief the copy quotes, and run each finding's command again yourself before you keep the finding. Its `interrogate reviewers` line is that choice of subagents. |
| `arena` | Not taken: it runs competing builders and a judge on other models. One builder builds, and the reviewer is the separate review. A copied skill's step that runs an arena is skipped. | Not taken either. Where the shape is open, two cheap variants as `playbooks/prototype.md` says. Where a copied skill asks more than one model the same question, two or three fresh subagents on Claude's models answer it, and you merge their answers. |
| `tdd` | The builder's failing test first, and `~/.claude/rules/testing.md`. For a fix item with a cheap test path, the byte copy `pstack/skills/tdd/SKILL.md` next to this file. Where the copy says to add no test, every requirement still keeps its test or its acceptance step. | The byte copy `pstack/skills/tdd/SKILL.md` next to this file, and `~/.claude/rules/testing.md`. |
| `why` | The byte copy `pstack/skills/why/SKILL.md` next to this file. The record is `git log -S`, `git blame`, the pull request's discussion and a search of the brain. | The same. |
| `unslop` | `~/.claude/rules/writing.md`. | The same. |
| `figure-it-out` | Outside a step's scope: a blocker. | The byte copy `pstack/skills/figure-it-out/SKILL.md` next to this file, read in `/kitsune:feature` before the plan when the work fits no playbook. Its checkpoint before a long run is that skill's go, and nothing else waits for Max. |
| `show-me-your-work` | The report and `rulings.md` carry the trail. | A log file in the session scratchpad, with the columns the playbook itself names. |
| `how` | Read the code yourself, with Grep, Glob and Read. | The Explore agent for a wide search. Grep, Glob and Read for the rest. |
| `/visualize` | Not used. A report is text. | A Mermaid diagram in the reply, or the session's own chart tool. Never an invented number. |
| `blast-radius`, `bro`, `correct`, `create-verification-skill`, `in-your-own-words`, `ketchup`, `maintain-verification-skill`, `typescript-best-practices` | The byte copy `pstack/skills/<name>/SKILL.md` next to this file, when the agent's own file, or a rule with a path filter that loads for the work, names it. Otherwise it is skipped. | The byte copy `pstack/skills/<name>/SKILL.md` next to this file. The rule `~/.claude/rules/pstack-skills.md` says which work it fits. |
| `create-skill` | `guidance-levels.md` next to this file for the level a line belongs on and for how it is edited, then `writing-for-baseline-delta.md` next to this file, then `claude plugin validate` and the catalogue check. | The same. |
| `benchmark-checklist`, a principle by name, with or without `principle-` in front | The byte copies `pstack/skills/benchmark-checklist/SKILL.md` and `pstack/skills/principle-<name>/SKILL.md` next to this file. `~/.claude/rules/principles.md` is the index of the principles. Where the checklist says to stop what runs on a busy machine, stop only a process you started yourself. | The same. |
| `poteto-mode`, "Non-negotiables", "Autonomy", "the Principles section" | Parts of pstack's mode file, which is not copied. The agent's own file and the rules stand for them. Its Principles section is `~/.claude/rules/principles.md`. | The rules in `~/.claude/rules/` and the repo's `AGENTS.md`. Its Principles section is `~/.claude/rules/principles.md`. |
| `babysit` | No poller exists here. | The same. Kitsune's mod watches a pipeline's pull request. |
| A playbook's title as a route, such as "Bug fix", "Feature", "Perf issue", "Hillclimb", "Prototype" | The file of that name in the playbooks folder, when the step's work is of that kind. | The same file. A real build of feature size goes through `/kitsune:feature`. |
| `agent-transcripts`, `~/.cursor/projects`, a cloud agent's URL | The spec folder, `rulings.md`, `git log` and the brief are the trail. | `~/.claude/projects/<this workspace's folder>/<session id>.jsonl`, the brain's session notes and the pushed branch. |
| `/tmp/<slug>-resume.md` | Not used. A run does not pause. | The day's session note in the brain (`sessions/`), whenever another session may resume: a block appended with `bm tool edit --command append --project brain` when the note exists, the note written with `bm tool write --project brain` when it does not, and an existing note never written over. A file in the session scratchpad only when this same session resumes. |
| The image diff, "pixel-diff" | The repo's own screenshot comparison, such as Playwright's screenshot assertion or Flutter's golden tests. A repo without one: a blocker. No agent adds a tool on its own. | The same tool. A repo without one: ask Max which to add, and add none before he answered. |
| The throughput checkpoint, "todo items" | One builder builds. The plan's order is the checkpoint. | The task list. |
| The live process, "CDP eval", "hotfix the live code" | A process the agent started itself in its worktree. | A process this session started, or one Max named. Never a production system. |
| A fix outside the task in its own PR | A small gap inside the feature is closed in the same change. Anything else is a follow-up named in the report and in a row of `rulings.md`. The shipper puts that table into the pull request it opens, and in a send-back the row reaches the pull request in the commit. | A small gap inside the task is closed in the same change. Anything else is a follow-up the session names in its pull request, or in its reply when it opens none. A second pull request only when Max asked. |

A name with no row is looked up on upstream's page for Claude Code, which the last section of this file is about. A name that is in neither is skipped: go on with the playbook or the skill, and say in one line of your reply which name you skipped.

## The playbooks not taken

pstack has seven more. A playbook that names one of them by its title means this:

- Opening a PR: the `pr` skill and the shipper.
- Shipping, Autopilot-full: the pipeline, which ends at a published pull request. They merge, and here Max merges.
- Autopilot-stack: the pipeline too. It is Autopilot-full's run without the merge, over several pull requests. A pipeline run ends at one.
- Babysit: no poller. The mod watches a pipeline's pull request and starts a send-back on a new comment.
- Eval: nothing does its job here. It rests on a judge from another vendor.
- Worktree cleanup: the mod's cleanup after a merge and `scripts/cleanup-containers.sh` in this plugin.

## Upstream's page for Claude Code

`pstack/docs/harness/claude-code.md` next to this file is upstream's own page that maps Cursor's tools, subagent fields and paths to Claude Code's. It is a byte copy. For a name in a playbook or a skill, the table above holds first. A name with no row there is looked up on that page. These parts of the page do not hold here:

- Its `<pstack>` folder is `pstack/` next to this file. That folder holds only what its `manifest.txt` names, so a skill file that is not there was not taken.
- `/pstack:<name>` is no command here. A skill is read as a file, and Max is never told to type one.
- `TodoWrite` is the session's task list. A pipeline agent keeps the list in its report.
- `pstack:poteto-agent` and `pstack:comment-sicko` do not exist here. A session uses a general-purpose subagent in their place, and a pipeline run skips the step.
- `pstack-models.md` and `setup-pstack` are not used. `model-routing.md` next to this file and the agent files name the models.
- `gh pr create` gives way to the `pr` skill in a session and to the shipper in a pipeline run.
- There is no Bugbot here. A step that needs it is skipped.
