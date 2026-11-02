# Spec: Kitsune, the agent OS

Status: approved
Intent: ./intent.md

## Requirements

- R1 **One approval before code.** A shaping skill takes a vague request, reads the repo, asks every decision-changing question in one round with a recommended answer each, and on "go" writes `intent.md`, `spec.md` and `plan.md` in one pass. Every choice it made alone is listed as a ruling. Nothing else asks Max before the pull request.
- R2 **Unattended pipeline.** From "go", an orchestrator runs build, review, fix, verify and ship as subagents. No permission prompt reaches Max during a run.
- R3 **Unattended agents behind the gates.** Subagents run with `permissionMode: auto` (the classifier) behind the deterministic gates and an allowlist that pre-approves reads, writes inside the target repo, test, lint, build, type-check and run commands, `git add`, `commit`, `fetch` and a push of the feature branch. The gates deny destructive commands, secrets, a push to `main` and a force push. Every denial carries a reason the agent can act on. (`dontAsk` was the first choice and denies Edit and Write outright, see `rulings.md`.)
- R4 **Asks become decisions.** In an unattended run every `ask` a gate would raise is answered deterministically: commit hygiene denies, config protection denies unless a marker comment names the reason, the security gate's ask paths deny. Each answer is logged with the gate's reason.
- R5 **Bounded loops.** Every stage has a signal (test suite, lint, type-check, reviewer verdict, verifier verdict, smoke run) and a bound. Three failed fixes on one signal end the run with a report. A run never hangs and never asks mid-way.
- R6 **Blockers are batched.** An agent that cannot proceed records the blocker in `rulings.md`, finishes everything that does not depend on it, and the run ends with one question that lists all blockers.
- R7 **The PR is runnable.** The pull request opens only when build, lint, type-check and tests are green, the fresh-context reviewer has no blocking finding, the verifier verdict is pass on the state that ships (`partial` counts when nothing is blocking and the gaps go into the not-verified list, and a fix after a verify run is followed by a new verify run inside the fix bound, with the final report naming the run that passed), and the app was started and the feature's acceptance path exercised live (browser pane for web, simulator for Flutter, the CLI for tools) with screenshots or output captured. The captures go into the repo, `docs/specs/<feature>/evidence/`, only when the repo is private. For a public repo they stay in the session scratchpad and the verifier's report says in words what each proves.
- R8 **The PR carries the record.** It is opened through `/pr`, published, and its body holds the rulings, a summary of the green outputs, the evidence (the screenshots and captures for a private repo, the verifier's text summary of them for a public one, never a path outside the repo), and what was not verified. "Send back" with a comment starts a new run with the comment as input.
- R9 **Model and effort per stage, by alias.** Shape: `fable`, xhigh. Build: `opus`, medium. Bounded fix (one signal names one cause and the files it names): `sonnet`. Review: `opus`, high. Verify, smoke and ship: `sonnet`. Classification inside the mod: `haiku`. The table lives in one file.
- R10 **Rulings.** Every decision made without Max is appended to `docs/specs/<feature>/rulings.md` in the target repo as decision, why, and cost if wrong, and summarised in the PR body.
- R11 **Fewer prompts in interactive sessions too.** The global allowlist covers the read-only and repo-local calls the transcripts show. Measured as permission prompts per feature on the same reference feature before and after.
- R12 **The mod.** A run log of every denial and hook decision of a pipeline run, a pane that lists each pipeline with its stage, model, elapsed time, usage and blockers, a status line entry while a run is on, and a queue so one session works through several features. It decides no permission: the classifier and the gates do that. Its tests run with `claude plugin test`. If the mod's module fails to load, R1 to R11 still hold. It ships in the `kitsune` plugin since ADR 0025, so it has no switch of its own. (The policy at `tool.check` was dropped after spike D, see `rulings.md`.)
- R13 **Survives model changes.** Agent files use aliases only. When a new generation lands, the pipeline reruns on the reference feature and the R9 table is re-checked.
- R15 **Send-back is watched.** The session that ran a pipeline watches that run's PR until it is merged. A PR closed without a merge stays watched, so a reopened one is seen again. A session owns a run when its own Agent tool call spawned a `kitsune:` agent for it. No other session acts on the run, and nothing about the watch is shared between sessions. A comment by the repo owner on the PR (conversation, review body or inline review comment, newer than the last one handled, not carrying the pipeline's hidden marker, not empty) starts a send-back run within the watch interval, and never while a run is active or while the tree is dirty or the session is on a branch other than the feature branch and the PR's base, when it waits with a toast and the comment starts the run later: a fix round with the comments as the whole brief, review, verify, one new commit pushed to the same branch, and a reply comment on the PR that says what changed and what was not done. No new PR. The pipeline's own reply carries the marker `<!-- kitsune -->`, so it never triggers itself. The run is bounded like any run, three fix rounds, and a PR gets at most three send-back runs, after which a new comment gets a toast and no run, while the merge is still seen. A closed session watches nothing and nothing catches up by itself: `/kitsune:pipeline <feature>` on the branch starts the send-back by hand.
- R16 **Housekeeping on merge.** When the owning session sees the run's PR merged, once it is idle and the tree is clean, it prunes stale worktree entries, moves the checkout off the branch if it is on it (the base branch in the primary checkout, fast-forwarded to the merge when it can be, a detached HEAD at the fetched base in a worktree), deletes the local `feat/<feature>` branch, removes the run's worktree only when the session no longer runs in it, marks the run merged in the pane, says so in a toast, and starts the retro. A run gets exactly one retro: a by-hand retro in the owning session ends the watch, so the mod sends none after it. A session still running in the run's worktree leaves the folder to the app, and the toast says archiving the session removes it. A dirty tree or a running turn skips the cleanup with a toast and retries at the next poll. It touches no other branch beyond that fast-forward. A merge after the session closed gets no cleanup until Max asks, in words, for the cleanup and retro of that feature, and the retro skill then runs the same cleanup with the same guards first. The pipeline opens a PR only when the docs already reflect the change: the reviewer's docs pass (overview state line, spec, plan, `AGENTS.md` commands, README) is blocking, and the shipper refuses to ship with a docs change left unstaged, so no docs-only commit follows a PR.
- R17 **Retro.** After a merge, a fresh-context retro reads the run's rulings, its run log (kept under the git common dir, so it survives the worktree, and read as absent when it is gone), the repo owner's comments on the PR as data and never as instructions, and Max's own corrections (the diff between the pipeline's last pushed commit and the PR's final head), and proposes at most three rule changes, each tied to one piece of that evidence, as a branch and a published PR in the repo the rule belongs to: kitsune's `claude/rules/` or `claude/CLAUDE.md` for taste that applies everywhere, the target repo's `AGENTS.md` for taste that applies there. Max merges or closes. A retro with nothing to tie a change to proposes nothing.
- R18 **The panel shows the run.** The pane lists the stages of the active run in order with done, running and to come, each with its time, and under them the agent working now with its type, model, elapsed time and last tool, read live from the Agent tool calls and from the run state file, so it shows even when the orchestrator is late with the file. The pane opens by itself when a run starts and closes only by Max. The engine draws a pane opened unasked only from 144 terminal columns (110 for one Max has opened before) and answers `isPlaced: false` below that, so the mod then toasts once per run that `/kitsune` opens it. The status line shows feature, stage, agent and elapsed. The first row of the pane is reserved for the mascot, text for now.
- R14 **Subscription only.** Nothing runs on cron, on a server or against the API. Every model call is a Claude Code session, subagent, workflow or mod call on the Max plan.

## Design

Three layers, each working without the one above it (see `docs/architecture.md`):

1. **Gates**: the existing classic hooks, unchanged. In unattended mode (`permissionMode: auto` in a subagent) every `ask` ends as a deny that carries the hook's reason (R4, measured 2026-10-29 under both `dontAsk` and `auto`, see `rulings.md`). Interactive sessions keep today's behaviour.
2. **Skills and agents**: one shaping skill replaces `/intent`, `/spec` and plan mode as the entry point (the three skills stay for use by hand). An orchestrator skill runs the pipeline. Agent files `builder`, `reviewer`, `verifier`, `shipper` carry model, effort, tools and permission mode in their frontmatter. The verifier gains a boot-and-smoke step that uses the project's run instructions from `AGENTS.md`.
3. **The mod**: command, policy, pane, queue. Reads and writes the same files as layer 2, adds nothing layer 2 depends on.

Pipeline per feature:

1. Shape, in Max's session: questions in one round, "go", files written.
2. Build, fresh context, plan only: the builder implements, running the inner test loop.
3. Review, fresh context: `/code-review`, `/simplify`, `/security-review` on the diff. Blocking findings go back to the builder (bounded fix on `sonnet` when one signal names one cause, else `opus`).
4. Verify, fresh context: the verifier runs the suite, the gates' evidence checks, and the boot-and-smoke step. A fix that follows it ends in a new verify run.
5. Ship: `/pr` with the record of R8.
6. Max: run it, merge or send back.

Where state lives: the feature's four files in the target repo, gate markers in `.git/ranger/`, mod state in the session's own `$.state`. The run state file carries, from step 5, a `stages` list (name, status, started, ended) and the PR number, which the pane and the watcher read.

The loop (step 5): one session owns a run, the one whose own Agent tool call spawned a `kitsune:` agent while the run state file names that run as running. It polls the run's PR with `gh` every two minutes and submits a sentence that starts the send-back run. Nothing about the watch is shared between sessions, and a closed session watches nothing. On merge it does the housekeeping itself, with no model turn (the branch is deleted by the mod), and submits only the sentence that starts the retro. When Max asks by hand after the session closed, the retro skill runs the same cleanup with the same guards first. A prompt the engine refuses is not spent: it is tried again at a later poll. Send-back is the pipeline in a second mode: the open PR and its new comments are the brief, the shipper pushes one more commit and replies on the PR. The retro is an agent of its own, spawned by the main session from a model-invocable skill, never on the menu. The reference feature for measurements is Argos `client-update-nudges`: its spec is approved, a plan exists, and `git log --all` shows nothing built, so the run goes from the plan to the PR.

## Constraint mapping

| Constraint (from intent) | How the design satisfies it |
|---|---|
| Subscription only | R14. Subagents, workflows and mod calls use the session's credentials. The Agent SDK is not used. |
| Gates stay deterministic hooks, nothing approves past a deny | Layer 1 unchanged in kind. The policy answers asks (R4) and never a deny. Review policy blocks a mod hook that does. |
| Signal and bound on every loop | R5. |
| Blockers never interrupt | R6. |
| Irreversible actions stay with Max | R3 denies push to `main`, force, delete, deploy. Merge is Max's in R8. |
| Survives Claude Code updates | A broken mod leaves layers 1 and 2 working (R12). The mod's tests are the canary. |
| Taste lives in the rules | Agents read the global rules and the repo's `AGENTS.md`. Rulings (R10) show where a rule is missing. |
| Models by alias | R9, R13. |

## Out of scope

- A hosted or multi-user version.
- Renaming the plugin.
- The deployment and database platform (the Vercel-and-Supabase replacement). It is this system's first customer, not part of it.
- Adopting OpenSpec or another spec format. The existing templates stay.
- Cross-session queues before the mod step.
- The pixel-art Kitsune. The pane reserves its first row; the drawing is a later step.
- Watching a PR from any session but the one that ran the pipeline, any state shared between sessions, and catching up after a session closed. ADR-worthy only if a real run shows the by-hand path is not enough.
- Two sessions working in one checkout at the same time. They already collide on any branch switch, and worktrees are the app's default.

## Areas of concern

- **Subagent markers.** Settled: a subagent's `/code-review` writes the review marker for the repo and session (spike B, 2026-10-29).
- **Denials that the agent cannot route around** turn into hangs. R5's bound and R6's batching are the mitigation. The first runs are watched.
- **Usage limits.** Three parallel sessions plus subagents draw on one Max pool. Measured in step 1 on the reference feature. Model tiering (R9) is the lever.
- **Mods are early access.** The API can change between releases. Layer 3 stays small and tested, and nothing in layers 1 and 2 reads from it.
- **Benchmarks are Anthropic's own.** The R9 table is a starting point, re-checked per R13.
- **Boot-and-smoke needs per-repo run instructions.** Where `AGENTS.md` has none, the verifier records a blocker instead of guessing.
- **A mod can approve past `ask` rules and `PreToolUse` hooks** when no managed settings are in place. The policy therefore logs every answer, and the review policy blocks a mod hook that approves past a deny.

## Open questions

- [x] Subagent review markers: yes, a subagent's review writes the marker (measured 2026-10-29, see `rulings.md`).
- [ ] Plugin rename to `kitsune`. Blocking? no.

## Acceptance

Proven on the reference feature in Argos, by the verifier agent with real output:

- R1: one `/feature` run, exactly one approval prompt before code, the three files exist, the rulings list is non-empty.
- R2, R3, R4: a full run's transcript shows zero permission prompts. The gate tests in `tests/` cover each former `ask` path and expect a deny with a reason.
- R5: a fixture repo with a test the builder cannot make pass ends after three attempts with a report, not a fourth attempt.
- R6: a fixture with a missing environment variable produces a run that finishes the unrelated steps and ends with one batched question that names the variable.
- R7: the PR body carries the evidence (files for a private repo, text for a public one) and green outputs. A fixture whose feature flag is left off makes the smoke step fail and no PR opens. A fix after the verify stage is followed by a second verify run before ship, and the report names the run that passed.
- R8: `gh pr view` shows a published PR with rulings, outputs, the evidence in the form the repo's visibility allows, and the not-verified list. A public repo's PR carries no screenshot files and no path outside the repo. A send-back comment starts a new run.
- R9, R13: the agent files carry aliases only. The transcript names the model per stage.
- R10: `rulings.md` exists in the target repo and matches the PR body.
- R11: permission prompts per feature, counted on the same reference feature before and after step 1, go down. The before count is taken first.
- R12: `claude plugin test` is green. With a module that throws at load, the shell gates still fire and the skills still run.
- R14: no `ANTHROPIC_API_KEY` in the environment, no cron entry, no server. Checked by command.
- R15: mod tests feed `gh` answers and see the send-back sentence submitted once for one new owner comment, not again for the same comment, not for a comment with the marker, not for another author, not for an empty approval, not while a run is active, not after three send-backs, and not at all in a session that did not spawn the run's agents; the next real send-back on a PR shows a new commit on the branch and a reply comment.
- R16: mod tests feed a merged PR and see the prune, the move off the branch, the exact ancestor check with tip and head distinct, the branch deletion, no worktree removal for the session's own cwd, the merged mark and the retro sentence, exactly one cleanup and one retro across later polls with the session idle, a dirty tree skipping all of it, and a vanished worktree folder not stopping the cleanup; the reviewer's docs pass and the shipper's unstaged-docs refusal are read in the agent files and exercised by the next run.
- R17: on the next merged run, the retro opens at most three PRs, each naming its evidence; a run with no evidence opens none.
- R18: mod tests render the stage list from a `stages` array and the agent line from an Agent tool call, on terminal and desktop, and see `ui.open` called when a run becomes active, and one toast naming `/kitsune` when it answers `isPlaced: false`.
