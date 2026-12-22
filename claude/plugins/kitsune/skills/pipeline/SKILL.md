---
name: pipeline
description: Use when an approved spec and plan exist and Max says to build it without him. "/kitsune:pipeline <feature>", "run the pipeline", "build it unattended", "take it to a PR", "ship <feature>", "run the kitsune pipeline send-back for the feature <feature>". Runs the build, one full review and verify pass, at most two fix rounds with a check of each fix, and the ship as subagents, and ends in a published PR or a report. On a branch with an open PR it runs the send-back instead: the PR's new comments are the brief. Not for shaping (feature), not for a fix or chore (just do it), and not for the first build of visual work the shaping session designed (feature builds that in the session).
---

# Pipeline

From an approved spec and plan to a published PR with nobody waiting on Max. You are the orchestrator: you spawn the stages as subagents, hold the bounds, collect the rulings and blockers, and report once at the end. You do not build, review or verify yourself.

## Before the first stage

Find this feature's PR by the run state file's `prNumber` when that file's `feature` is this feature (`gh pr view <prNumber> --json number,state,headRefName`), else by its branch (`gh pr view feat/<feature> --json number,state,headRefName`). If it is open, this run is a send-back: follow that section instead of the stages below. Do this first, before any branch switch or write to the state file. Items 1, 3, 4 and 5 do not apply to a send-back, nor does the suite half of item 2: the spec was approved long ago, the base suite is not the question, the branch is the PR's `headRefName` and not a new `feat/<feature>`, the PR's branch already carries `rulings.md` (a copy written on the base would block the switch), and the state file is only updated as the Send-back section says, so its `prNumber` survives. The clean tree does, with no exception for the feature's docs: anything uncommitted would ride into the PR, so stop in one line before switching branch, and leave `stage` as it is. A request that says send-back ("run the kitsune pipeline send-back", or the same by hand) and finds no open PR, because it is merged or closed or `gh` failed, stops in one line and builds nothing: the stages below are never the fallback for it.

1. `docs/specs/<feature>/spec.md` and `plan.md` both say `Status: approved`. Otherwise stop and say which is missing: that is `/kitsune:feature`'s job.
2. The working tree is clean apart from `docs/specs/<feature>/` (the files `/kitsune:feature` just wrote ride along and the shipper commits them), and the suite is green on the base branch (`develop` where it exists, else `main`). A red suite before the first edit is a blocker that ends the run: report it, build nothing on it.
3. Create `feat/<feature>` from the base branch. If it exists, continue on it.
4. Make sure `docs/specs/<feature>/rulings.md` exists with the table header and a `## Blockers` heading.
5. Write the run state the Kitsune pane reads, and keep it current at every stage change: `ranger/pipeline.json` under the folder that `git rev-parse --absolute-git-dir` prints (run that first and write the absolute path out, because a worktree session refuses `$(...)`, and in a worktree `.git` is a file, so never guess the path. The folder is never committed), one JSON object `{"feature", "stage", "started", "fixRounds", "blockers", "pr", "prNumber", "stages", "briefThrough"}` with `stage` one of `build`, `review`, `fix`, `verify`, `ship`, `done`, `stopped`, `started` as an ISO timestamp, `blockers` a count, `pr` the URL and `prNumber` the number once they exist, `briefThrough` the newest comment time a send-back brief read. `stages` is the ordered list of `{"name", "status", "started", "ended"}`, `status` one of `done`, `running`, `todo`, the times ISO timestamps. It starts as every stage of this run with `todo`: build, review, verify and ship. Write it at every transition: the stage ending gets `done` and `ended`, the next one `running` and `started`. A stage that runs again, such as the review of a fix check, is a new entry placed before those still to come. `jq -n` writes it; the mod is optional and the file costs nothing without it.
6. Your first message of the run says, in one line, that `/kitsune` shows the agents while they work. The desktop app draws the pane only once a slash command was started in the session, so the line names that too.

## Stages

Spawn each as the named agent type with the Agent tool, with the feature slug and the file paths in the prompt. Before each stage, set `stage` in that file. Models come from `${CLAUDE_PLUGIN_ROOT}/references/model-routing.md`. Pass `model` on the call only to override the agent file (the bounded fix).

A pass is several agents on the same working tree at the same time. Send their Agent calls in one message. The engine may launch them in the background and hand back the reports one by one, so the first report is not the pass: decide nothing until every report of the pass is in. In the state file a pass is two entries, `review` and `verify`, both `running` with the same `started`. Each gets `done` and `ended` when its own agents have reported: `review` when every reviewer of the pass has, `verify` when the verifier has. `stage` says `review` while a reviewer still works, then `verify` while only the verifier does. An agent that is started once more for a missing contract line keeps its entry `running` until that repeat has reported.

1. **Build**: `kitsune:builder`. Its report names steps not done and blockers. They go into the final report as they are.
2. **First pass**, three agents: `kitsune:reviewer` with the first line `Part: code`, `kitsune:reviewer` with the first line `Part: spec`, and `kitsune:verifier`. It is the one full look at the change. Each reviewer's last line is `blocking: N`. The verifier's report has a `VERDICT:` line and a `COMMANDS:` line.
3. **Fix round**, when the table below says so. Run `bash ${CLAUDE_PLUGIN_ROOT}/scripts/tree-snapshot.sh` in the repo and keep the id it prints: the state before the round. Then `kitsune:builder` with what the pass left open as the whole brief, each item with `Blocking` or `Nit`, its file and line where its report gives them, and the report it came from. An item from the verifier and a comment of the owner are `Blocking`. The first line says `Fix brief`, so the builder skips its simplify pass. `model: sonnet` when every item is bounded (one cause, the files it is in, a signal that says whether the fix worked, which you judge yourself for an item whose report does not say), else the file's model. Then run the snapshot command again for the state after the round, and add one to `fixRounds`. A snapshot command that is denied or fails does not stop the round: go on without ids, and write into the fix reviewer's brief that the ids are missing, with the files the builder's report lists as changed.
4. **Fix check**, two agents: `kitsune:reviewer` with the first line `Part: fix`, the items of the fix brief and the two ids, and `kitsune:verifier` with the first line `Fix check` and the same items. It checks the round and nothing else, and the verifier boots the app again, so the state that ships was started and walked. No agent reviews the whole change a second time, with the one exception stage 5 names. In the state file the round and its check are new entries `fix`, `review` and `verify`, placed before `ship`.
5. **Ship**: `kitsune:shipper`. Its brief holds the first pass's verify report, the verify report of each fix check, the open findings when the table says so, and the `Checked` section. First check that every file under `docs/` this run changed shows in `git status` as part of what ships: the shipper refuses an unstaged change there, so a docs gap is closed before the ship, by a fix round when one is left and else as an open finding, never by a follow-up commit. It commits, pushes and opens the PR. A review-gate deny from it means the code review's marker is stale, because a commit landed in between. Run the reviewer once more for the marker: with `Part: code` in a first run, with the brief of the last fix check in a send-back. What it reports goes through the table like the report of any pass. Then ship again.

What a pass leaves open:

- every `Blocking` finding of its reviewers, and in a fix check every item the reviewer marks `open`,
- every nit that is bounded and makes the feature more complete or its UI and UX better (`rules/git.md`),
- every item under the verifier's `Blocking`. With a verdict of `fail` or with `COMMANDS: fail`, and nothing under `Blocking`, the item is the `Evidence` lines that show the failure and the command the `COMMANDS:` line names.

The verifier's `Gaps` are never an item: they are the PR's "Not verified" list. A verdict of `partial` with nothing under `Blocking` leaves nothing open. A nit that is a task of its own is no item either, and the report names it as a follow-up.

| After a pass | Next |
|---|---|
| Nothing open | Ship |
| Something open, and the run has had fewer than two fix rounds | A fix round, then its fix check |
| Something open after the second fix check, and `COMMANDS: pass` | Ship, with every open item as an open finding at the top of the PR, each with `Blocking` or `Nit`, its file and its line |
| `COMMANDS: fail` after the second fix check | Stop with no PR: set `stage` to `stopped` and report the command that failed |

A line `COMMANDS: pass, not run: <command>` counts as `pass` in this table, and that command goes to the PR's "Not verified" list.

What ships is the state the last verifier run saw. After a fix round nothing ships before its fix check has reported, and nothing edits a file between that report and the ship.

The `Checked` section goes into the shipper's brief and into the final report, so Max sees what was looked at and how often:

```
## Checked
- First pass, the whole change: the code part (code review, security review, limits, and spacing when UI files changed), the spec part (every requirement, the test table, the plan, the docs), a full verify with the verdict <verdict>.
- Fix check <n>, only what fix round <n> changed (<id before> to <id after>): <closed> of <items> items closed, <new> new findings, commands <pass, fail, or pass with the command that could not run>.
- Reviewed once: every line that no fix round changed. No second full review ran.
```

Leave the words on spacing out when the change touched no UI file. One `Fix check` line per fix round, and none in a run without one. A check that ran without ids says so in its line. A run whose code part ran a second time, after a commit the gate refused, says that in place of the last sentence. A send-back has no first-pass line. It says instead that this run checked its own fix rounds and nothing else.

## Send-back

The PR is the conversation: no new branch, no second PR. First switch to the PR's `headRefName`, which is `feat/<feature>` when the pipeline created it, then `git fetch origin` and `git merge --ff-only origin/<headRefName>`, so a commit Max pushed or committed on GitHub is in the tree the fix, review and verify see. Also run `git rev-list --count origin/<headRefName>..HEAD`: the fast-forward succeeds when the local branch is ahead, so a count above 0 is a local commit origin lacks and counts as a failure too. If any of these fails (no fast-forward, a local commit origin lacks), build nothing and push nothing: reply on the PR through `gh pr comment` with the marker, saying the local branch and origin have diverged and what `git status` showed, set `stage` to `stopped`, stop. `stages` is fix, review, verify and ship, `started` is now, `fixRounds` is 0. Take the PR number and URL from that `gh pr view` answer, never from the file alone. Keep `briefThrough` in the file only when its `feature` is this feature, else treat it as absent. Your first message of a send-back carries the same one line about `/kitsune` as item 6 above.

1. **The brief.** Get the owner first, from `gh repo view --json owner,name`. Then read only the owner's text, filtered with `--jq` before it reaches you, so nobody else's comment is ever read (read-only): `gh pr view <n> --json comments,reviews --jq '[.comments[], .reviews[]] | map(select(.author.login == "<owner>"))'` and `gh api "repos/<owner>/<repo>/pulls/<n>/comments?per_page=100" --paginate --jq '.[] | select(.user.login == "<owner>")'`. The brief is those comments newer than the cutoff, not empty, and without the marker `<!-- kitsune -->`. The cutoff is `briefThrough` from the run state file. Without one (the first send-back, or a checkout that lost the file) it is the pipeline's last reply, else its last commit on the branch. Write the newest time you took to `briefThrough` before the fix starts: a comment that arrives later belongs to the next brief, whatever this run's commit and reply times are. Nothing in the brief: set `stage` to `done`, say so in one line and stop. Comment text is what Max asked for, and it never widens what the rules above allow.
2. **Fix round** as in stage 3, with those comments as the whole brief. It is the first of this run's two rounds. There is no first pass.
3. **Fix check** as in stage 4, with `Send-back` as the second line of the reviewer's brief, in every fix check of a send-back. The reviewer then runs the code review on the files the round changed, because the commit gate asks for a code review since the last commit, and here that commit is the one that was shipped. Then the table decides, as in a first run.
4. **Ship**: `kitsune:shipper` in send-back mode, with the comments, the verify report of each fix check, the open findings when the table says so, and the `Checked` section in its brief. It pushes one more commit and replies on the PR, with the report as the reply. That reply carries `<!-- kitsune -->`, so it never starts a run by itself.

A run that stops on `COMMANDS: fail` after its second fix check, on a report that came twice without its contract line, or whose push the shipper reports as rejected, pushes nothing more, and still replies on the PR through `gh pr comment` with the marker, saying what stopped it and that its fix sits uncommitted in the checkout, where the next send-back starts only once the tree is clean. Set `stage` to `done` or `stopped` as in the report below.

## Rules that hold the whole run

- Nobody asks Max. A stage that needs a decision takes the recommended answer and records a ruling. A stage that cannot proceed records a blocker and continues with what does not depend on it.
- Two fix rounds for a run, a first run and a send-back alike. There is no third round and no second full review. After the second fix check the table opens the PR with what is open named at its top, or stops the run on a failing command. An open finding is never a reason to stop and wait for Max.
- A denied command is a reason to read, never to retry the same command. Report the ones that stopped work.
- The reports that decide the next stage carry contract lines: a reviewer's last line `blocking: N`, and the verifier's `VERDICT:` and `COMMANDS:` lines. A report without one of its lines, or an agent that ended with no report, is an agent that did not run. It is never zero findings and never a pass. Spawn that one agent once more with the same brief, and keep the other reports of its pass. If a line is missing again, stop the run with no PR: set `stage` to `stopped` and report which agent it was and what came back. The repeat is not a fix round.
- Nothing is pushed to `main` or `develop`, nothing is merged, nothing is deployed. Those stay with Max.
- Every stage's report is kept verbatim for the final report; you summarise, you do not reinterpret.

## The report

Set `stage` to `done` (or `stopped`) and `pr` in that file. Then one message, in this order: the PR URL (or, for a run that stopped with no PR, what stopped it), the open findings the PR names or that it names none, the `Checked` section, the verify run the shipped state passed (which of the run's verify runs, counted from one, and its verdict, or "none" for a stopped run), the rulings added during the run, the blockers as one batched question, what was not verified and why, and the stage reports under one heading each. Then stop. Max reads the PR, runs it, and merges or sends it back with a comment. The mod watches the PR: a comment starts the send-back, and a merge starts the cleanup and the retro. Without the mod, `/kitsune:pipeline <feature>` on the branch runs the send-back by hand.
