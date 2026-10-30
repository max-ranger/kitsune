---
name: pipeline
description: Use when an approved spec and plan exist and Max says to build it without him. "/kitsune:pipeline <feature>", "run the pipeline", "build it unattended", "take it to a PR", "ship <feature>". Runs build, review, fix, verify and ship as subagents with bounds, and ends in a published PR or a report. Not for shaping (feature) and not for a fix or chore (just do it).
---

# Pipeline

From an approved spec and plan to a published PR with nobody waiting on Max. You are the orchestrator: you spawn the stages as subagents, hold the bounds, collect the rulings and blockers, and report once at the end. You do not build, review or verify yourself.

## Before the first stage

1. `docs/specs/<feature>/spec.md` and `plan.md` both say `Status: approved`. Otherwise stop and say which is missing: that is `/kitsune:feature`'s job.
2. The working tree is clean apart from `docs/specs/<feature>/` (the files `/kitsune:feature` just wrote ride along and the shipper commits them), and the suite is green on the base branch (`develop` where it exists, else `main`). A red suite before the first edit is a blocker that ends the run: report it, build nothing on it.
3. Create `feat/<feature>` from the base branch. If it exists, continue on it.
4. Make sure `docs/specs/<feature>/rulings.md` exists with the table header and a `## Blockers` heading.
5. Write the run state the Kitsune pane reads, and keep it current at every stage change: `$(git rev-parse --absolute-git-dir)/ranger/pipeline.json` (in a worktree `.git` is a file, so never spell the path by hand; the folder is never committed), one JSON object `{"feature", "stage", "started", "fixRounds", "blockers", "pr"}` with `stage` one of `build`, `review`, `fix`, `verify`, `ship`, `done`, `stopped`, `started` as an ISO timestamp, `blockers` a count, `pr` the URL once it exists. `jq -n` writes it; the mod is optional and the file costs nothing without it.

## Stages

Spawn each as the named agent type with the Agent tool, in the foreground, with the feature slug and the file paths in the prompt. Before each stage, set `stage` in that file. Models come from `${CLAUDE_PLUGIN_ROOT}/references/model-routing.md`; pass `model` on the call only to override the agent file (the bounded fix).

1. **Build**: `kitsune:builder`. Its report names steps not done and blockers; they go into the final report as they are.
2. **Review**: `kitsune:reviewer`. Its last line is `blocking: N`.
3. **Fix**, while `N > 0` and a fix round is left: `kitsune:builder` with the blocking findings as the whole brief, `model: sonnet` when every finding is bounded, else the file's model. Then review again. The third round's result stands: remaining findings go to the report, the run continues.
4. **Verify**: `kitsune:verifier`. A verdict of `pass`, or `partial` with nothing under `Blocking`, goes to ship, and that report is the record the PR carries (its gaps are the "Not verified" list). Anything else, with a fix round left: a fix round as in 3 (builder, then review, and a blocking finding from that review takes the next round if one is left, else goes to the report), then verify again. What ships is the state the last verify run saw: a fix round that follows a verify is never followed by ship without a new verify, however small the fix. These rounds count against the same bound of three. Out of rounds before a verdict that ships: the run stops with no PR (R7), and the report names the findings that stopped it.
5. **Ship**: `kitsune:shipper`, with the verify report the shipped state passed in its brief. It commits, pushes and opens the PR. A review-gate deny from it means the reviewer's marker is stale (a commit landed in between): run the reviewer once more, then ship again.

## Rules that hold the whole run

- Nobody asks Max. A stage that needs a decision takes the recommended answer and records a ruling. A stage that cannot proceed records a blocker and continues with what does not depend on it.
- Three fix rounds for the whole run, not per stage. The fourth problem is reported, not fixed. A fix round before verify is builder and review. After verify it is builder, review and verify, and it ends with the verify.
- A denied command is a reason to read, never to retry the same command. Report the ones that stopped work.
- Nothing is pushed to `main` or `develop`, nothing is merged, nothing is deployed. Those stay with Max.
- Every stage's report is kept verbatim for the final report; you summarise, you do not reinterpret.

## The report

Set `stage` to `done` (or `stopped`) and `pr` in that file. Then one message, in this order: the PR URL (or the bound that stopped the run), the verify run the shipped state passed (which of the run's verify runs, counted from one, and its verdict, or "none" for a stopped run), the rulings added during the run, the blockers as one batched question, what was not verified and why, and the stage reports under one heading each. Then stop. Max reads the PR, runs it, and merges or sends it back with a comment, which starts a new run with the comment as the brief.
