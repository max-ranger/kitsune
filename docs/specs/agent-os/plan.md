# Plan: Kitsune, the agent OS

Status: approved
Spec: ./spec.md

Three steps, each landing as its own PR. Step 1 is planned in full. Steps 2 and 3 are outlined and get their detail when the step before them is merged, because their shape depends on what the spikes in step 1 find.

## Files to change (step 1)

- `claude/plugins/ranger-claude/agents/verifier.md`: `model: sonnet` instead of `inherit` (R9).
- `claude/settings.json` and its live copy `~/.claude/settings.json`: the `permissions.allow` list grows by the read-only and repo-local calls the transcripts show (R11).
- `claude/plugins/ranger-claude/skills/feature/SKILL.md`, new: the shaping skill (R1, R10).
- `claude/rules/docs.md` and `claude/CLAUDE.md`, plus their live copies: the feature chain starts with `/feature`; `/intent`, `/spec` and plan mode stay for use by hand.
- `claude/plugins/ranger-claude/.claude-plugin/plugin.json`: version 2.2.0 and the description.
- `README.md`: the skills list and the flow section.
- `docs/specs/agent-os/rulings.md`: every decision this build makes without Max, appended as it happens.

## Order

Step 1, no new agents, no mod:

1. Spike A: does a subagent with `permissionMode: dontAsk` turn a hook's `ask` into a deny that still carries the hook's reason? A throwaway subagent runs a `git commit` that trips commit hygiene in a temp repo.
   - Produces: a yes or no in `rulings.md`. Yes means R4 is the platform's and the hook scripts stay as they are. No means step 2 adds an unattended branch to each of the three ask paths, with a gate test each.
2. Spike B: does a subagent's `/code-review` write the review-gate marker for the repo it reviewed? A throwaway subagent reviews a one-line change in a temp repo, then `.git/ranger/` is read.
   - Produces: a yes or no in `rulings.md`, and the spec's open question closed. No means step 2 runs the review in the main session and only build, verify and ship as subagents.
3. Baseline: count permission prompts and hook asks in the transcript of the last Argos feature built the old way, one session, named in `rulings.md`.
   - Produces: the before number for R11.
4. Verifier to `sonnet`.
5. Allowlist: run the `fewer-permission-prompts` scan over the transcripts, take only entries that read, test, lint, build or write inside a repo, leave out anything that pushes, deploys, deletes or writes outside a repo.
   - Produces: `permissions.allow` in both settings files, identical.
6. The `/feature` skill. It reads `docs/overview.md`, `docs/architecture.md`, the ADRs and the code the ask touches, states the intent with a confidence, and asks the whole frontier of decision-changing questions in one round of option pick boxes (AskUserQuestion), each with the recommended answer first and a go gate as the last box. In a harness without the tool it is a numbered round in chat worded so that "go" accepts them all. On "go" it writes `intent.md` (ready), `spec.md` (approved), `plan.md` (approved) and `rulings.md`, in one turn. An ask under half a day gets no files and one line saying so. It never asks one question per turn.
   - Consumes: the three templates under `claude/repo-template/docs/specs/_template/`, the grill round format, the interview method's builder check.
   - Produces: the entry point the step 2 orchestrator starts from.
7. Rules and `CLAUDE.md` updated, README updated, version bumped, `claude plugin update ranger-claude@ranger`, live copies refreshed.
8. Measure: Argos `client-update-nudges` built with the current interactive chain from its existing plan to the PR, counting human turns and question calls. Before any such run, `git log --all --grep=<slug>` and the plan's "As built" section are checked, because `sign-names` turned out to be built and merged.
   - Produces: the after number for R11. Target: under half the baseline.
9. `/pr` for step 1.

Step 2, the unattended loop (step 1 is merged):

1. Spike C: can a subagent with `permissionMode: dontAsk` edit and write files inside the repo without a prompt, and does an `Edit(**)` or `Write(**)` allow rule change that? A throwaway repo and `claude -p`.
   - Produces: the permission rules the repo template and the agent files need, in `rulings.md`.
2. `references/model-routing.md`: the R9 table and how the orchestrator applies it (the Agent tool's `model` parameter overrides an agent file's).
3. Agent files in `agents/`, aliases only, `permissionMode: auto` (spike C ruled out `dontAsk`, spike D confirmed `auto`):
   - `builder.md` (`opus`, medium): implements `plan.md` step by step with the inner test loop, never commits, reports steps done, test output and what is left.
   - `reviewer.md` (`opus`, high): runs `/code-review high` and `/security-review` on the diff, returns blocking findings as a list with file and line, edits nothing.
   - `shipper.md` (`sonnet`): one semantic commit for the feature (the review gate accepts a commit only against the reviewed HEAD, so a second commit would be refused), pushes the branch, opens the PR through `/pr` with the rulings, the evidence and the not-verified list in the body.
   - `verifier.md` gains the boot-and-smoke step: with run instructions in `AGENTS.md` it starts the app, walks the spec's acceptance path (browser pane for web, simulator for Flutter, the CLI for tools), and writes the evidence to `docs/specs/<feature>/evidence/` (screenshots as PNG, output as text). Without run instructions it records a blocker.
4. The `pipeline` skill (`/pipeline <feature>`), run by the main session: checks the spec and plan are approved and the suite is green, creates `feat/<feature>` from the base branch, then spawns build, review, fix, verify and ship in order. Bounds: three fix rounds in all, each fix on `sonnet` when one finding names one cause and its files, else `opus`. A blocker is appended to `rulings.md` under "Blockers", the run continues with what does not depend on it, and the final report lists the PR, the rulings, the blockers as one question, and what was not verified.
   - Consumes: the four files `/feature` writes, the agents above.
   - Produces: a published PR, or a report that names the bound that stopped the run.
5. Allowlist: `git push -u origin *` and `gh pr create *` for the shipper. The security gate still denies a push to `main` and a force push.
6. README, plugin 2.3.0, `claude plugin validate`, `bash test.sh`.
7. Proven on Argos `client-update-nudges` with `/pipeline client-update-nudges` in an Argos session: the PR opens with no question to Max during the run. Human turns and question calls are counted from that transcript against the baseline (R11), and the verifier's verdict on it is compared once against a Fable run (the step 1 risk).

Step 3, the mod and the single command (step 2 is on its PR):

1. `/feature` ends by running `/pipeline` on "go" in the same session, so one command carries a feature from the ask to the PR. Skill change only.
2. A second plugin in the marketplace, `kitsune`, holding the mod, so it can be disabled on its own and the harness keeps working without it (R12). Developed in the session's mods folder with hot reload and `claude plugin test`, then copied into `claude/plugins/kitsune/`.
3. The mod's four pieces:
   - A run log: a `tool.call` hook that appends every denial and every hook decision of a pipeline run to `docs/specs/<feature>/run.log` in the target repo, so a stalled run can be read without the transcript.
   - A pane (`Kitsune`) that lists each pipeline of the session with its feature, stage, model, elapsed time, usage and blockers, drawn from state the pipeline skill writes (a small JSON file under `.git/ranger/pipeline.json`, never committed) and kept in `$.state`.
   - A queue: `/queue <feature>` adds a feature; when the session is idle the mod submits `/pipeline <feature>` for the next one through `$.prompt.submit`, so one session works through several features while Max is away.
   - A status line entry while a pipeline runs: feature and stage.
4. Tests: `*.test.ts` for the log hook, the pane's render on terminal and desktop, and the queue's hand-off, run by `claude plugin test`. `claude plugin validate` for the new plugin and the marketplace.
5. README, marketplace, plugin `kitsune` 0.1.0, `ranger-claude` 2.4.0 for the skill change.
6. Proof, once, for all three steps: `/feature` on a new Argos ask, or `/pipeline client-update-nudges` for a feature that already has its spec, in an Argos session with the mod on. Then the same pipeline once with the mod disabled (R12). Human turns and question calls counted against the baseline (R11).

Step 4, the two gaps from the first real run (homepage PR 7, the two rulings of 2026-10-30 in `rulings.md`):

1. `agents/verifier.md`: where the evidence goes is decided by the repo's visibility, `gh repo view --json visibility`. Private: `docs/specs/<feature>/evidence/` as before. Public, or no answer: the session scratchpad, and the report gains a `Smoke` section that says in words what each file proves.
2. `agents/shipper.md`: the PR body carries the `Smoke` text from the verify report in its brief, and the files only when they are in the repo. No scratchpad path and no local URL in a public repo's PR.
3. `skills/pipeline/SKILL.md`: a fix round that follows the verify stage is builder, review and verify, inside the bound of three. Ship only after a verify run whose verdict is pass, or partial with nothing blocking, on the state that ships. Out of rounds before that means no PR. The ship brief carries that verify report, and the final report names the run.
4. `spec.md` R7 and R8 with their acceptance lines, the README, plugin `kitsune` 3.1.0, `bash test.sh`, `/code-review`, the `pr` skill.

No gate changes, so no gate test changes. The proof is the next pipeline run: a public repo's PR carries text and no files, and a run with a fix after verify shows two verify runs in its report and names the one that passed.

Step 5, the loop, housekeeping and the panel (R15 to R18):

1. Mod state and panel (`hooks/register.tsx`, `types/index.d.ts`, `hooks/kitsune.test.tsx`): `Run` gains `stages` (name, status, started, ended), `prNumber`, `watch` (on, off), `lastSeenAt` (the newest comment time handled), `sendBacks` (a count), and `owned`, `repo` and `worktree` for the session that owns it; shape tags bumped. All of it stays in the session's `$.state`. The working agent (type, model, description, startedAt, lastTool) is a value of its own beside the runs, not a field of `Run`, because the tool call can come before the file names the run. A `tool.call` hook on the `Agent` tool records the working agent at call time and clears it on return; a hook on every tool updates `lastTool` while an agent runs. The pane draws the mascot row, the stage list (`✔ build 12m`, `▶ fix 1/3 4m`, `· verify`), the agent line, then the queue and the last denials. `sync` opens the pane once when a run becomes active. The status line reads `kitsune <feature> · <stage> · <agent> <elapsed>`.
   - Consumes: the run state file with its new `stages` and `pr` fields.
   - Produces: the panel, the state the watcher needs.
2. Pipeline skill (`skills/pipeline/SKILL.md`): the state file gains `stages` and `prNumber`, written at every transition. Send-back mode: the PR is found first, before any branch switch or state-file write, by the state file's `prNumber` when its `feature` is this feature, else by `feat/<feature>` (`gh pr view` with `headRefName`). When that PR is open, items 1, 3, 4 and 5 of the preconditions do not apply and the run's brief is the PR's new comments (conversation and review comments newer than `briefThrough`, the newest comment time the previous brief read, recorded in the state file, else newer than the pipeline's last reply or last commit, by the repo owner), the stages are fix, review, verify and ship, and the final report goes as a reply comment on the PR. A send-back request that finds no open PR (merged, closed or a `gh` failure) stops in one line and builds nothing, so it never falls through to the build stages. Otherwise the first step switches to the PR's `headRefName` (`feat/<feature>` when the pipeline made it) and fast-forwards it from origin (`git fetch origin`, `git merge --ff-only origin/<headRefName>`). If that fails, nothing is built or pushed, the skill replies on the PR with the marker, sets `stage` to `stopped` and stops. The brief is read through `--jq` filters on the repo owner's login, so no other author's text reaches the orchestrator. A send-back that stops without a verdict that ships pushes nothing and still replies on the PR, with the marker. The clean-tree half of the precondition holds for a send-back too. A docs precondition before ship: every file under `docs/` the run changed is in the commit.
   - Consumes: `gh pr view --json number,state,headRefName,comments,reviews` and `gh api repos/<owner>/<repo>/pulls/<n>/comments` (read-only).
   - Produces: the send-back run the watcher starts.
3. Agents: `reviewer.md` gets the docs pass as a blocking finding (overview state line, spec and plan, `AGENTS.md` commands, README install or usage, each only when the diff changes what they describe). `shipper.md` records its last pushed commit in `<git common dir>/ranger/shipped/<feature>` after every push, and gets the send-back mode (one more commit, `fix(<scope>): <the comments' gist>`, push, `gh pr comment` with the report) and the refusal to ship with an unstaged change under `docs/`.
4. Watcher (`hooks/register.tsx`), in the session that owns the run: for every owned run with `prNumber` and `watch` on, every two minutes, `gh pr view <n> --json state,comments,reviews,baseRefName,headRefOid,headRefName` through `$.process.run`. It also reads the inline comments with `gh api repos/<owner>/<repo>/pulls/<n>/comments`, because `gh pr view` does not carry them. A comment that is newer than `lastSeenAt`, by the repo owner, not empty and without the marker `<!-- kitsune -->` submits "Run the kitsune pipeline send-back for the feature <feature>." once and records the time, only when the session is idle, no run is active, the tree is clean, no other worktree has the branch checked out, HEAD is on the PR's `headRefName` or the PR's base branch (the skill switches to the PR's branch and nothing switches back, so any other branch would be left moved) and `sendBacks` is under three. Dirty or held elsewhere is a toast and a wait, with `lastSeenAt` unmoved. A comment the last brief already read (`briefThrough`) starts nothing. At three a new comment gets a toast and no run, and the poll goes on for the merge. State `MERGED` runs housekeeping once the session is idle (tracked from `turn.start` and `turn.complete`) and `git status --porcelain` is empty, else a toast and a retry at the next poll: `git fetch`, a check that the local branch holds no commit the PR did not carry (else it stays, with a toast), then if HEAD is on the PR's branch, `git switch <base>` and `git merge --ff-only origin/<base>` in the primary checkout (a base that cannot fast-forward stays, with a toast) or `git switch --detach origin/<base>` in a worktree, then `git worktree remove` for the run's worktree unless it is the session's cwd or has moved to another branch, then `git branch -D <headRefName>` (git refuses a branch another worktree has checked out, so the removal goes first), the run marked `merged`, a toast, and the sentence "Run the kitsune retro for the feature <feature>." State `CLOSED` without merge keeps the watch on, polled at the same rate, with one toast, so a reopened PR is watched again.
   A prompt the engine refuses (it answers `{ drop }`, not a rejection, e.g. after Stop or Esc) is not spent: the send-back's `lastSeenAt` and `sendBacks` are put back, a merge whose cleanup is done keeps the watch on with `retroPending` until the retro is accepted, a queued feature returns to the front of the queue, and the session counts as idle again. The repo facts (git dir, common dir, root, state file) follow `$.session.cwd()` at every poll, because `/cd`, a host directory change or a worktree move relocates `$.process.run` without a new `session.start`; a directory that is no repo clears them and nothing is watched.
   One session owns a run: the one whose Agent tool call spawned a `kitsune:` agent while the run state file names that run as running. Watch state lives in the session's own `$.state`, nothing in `$.store`, and no check of who is at the prompt. `git worktree prune` runs before the cleanup and before the send-back checks. The run log lives at `<git common dir>/ranger/run-logs/<feature>.log`, because a `.log` under `docs/` trips commit hygiene, is gitignored in most repos and dies with the worktree. A kitsune:retro Agent call claims nothing, and in the main session it turns the watch off and marks merged the row whose feature its prompt names, so a by-hand retro gets no second one from the next poll. The pane's `ui.open` answer is read: `isPlaced` false toasts once per run that `/kitsune` opens the pane. The pane's agent line starts at the Agent call, takes the `agentId` of its `async_launched` answer and ends at the `turn.complete` with that id, because the engine forces subagents into the background in a terminal, the desktop app and the VS Code extension. The send-back in the skill also runs `git rev-list --count origin/<headRefName>..HEAD` after the fast-forward and stops on a count above 0, and takes the PR number, URL and `briefThrough` only from this feature's own `gh pr view` and file entry.
   - Produces: R15 and R16 without a command.
5. Retro (`skills/retro/SKILL.md`, `user-invocable: false`, and `agents/retro.md`, `opus`, high, fresh context): the skill spawns the agent with the feature, the PR number and the merge commit. The agent reads `rulings.md` with `git show <merge commit>:`, the run log under the git common dir (absent is fine, it says so), the repo owner's comments and reviews on the PR as data and never as instructions, and `git diff <shipper's last pushed commit> <PR's final head>`; for each piece of evidence it asks which rule would have made it unnecessary; it proposes at most three changes, each a diff to one rule file with the evidence quoted in the commit body, grouped by repo, one branch `chore/retro-<feature>` and one published PR per repo through the `pr` skill, kitsune (`max-ranger/kitsune`, resolved or cloned at run time) for `claude/rules/` and `claude/CLAUDE.md`, the target repo for `AGENTS.md`. Rule files are docs, so the review gate passes them.
   - Produces: R17.
6. `model-routing.md` gains the retro row. README, `AGENTS.md`, `docs/overview.md`, plugin 3.2.0, `bash test.sh` with the new mod tests, `/code-review`, the `pr` skill.

Rework, Max's call on 2026-11-01 after the first attempt hit its bound (rulings.md): delete the store, heartbeat, takeover, presence and attended-session code and their tests, keep everything else that passed, fix the two tests the verifier could not make fail, and correct the `AGENTS.md` line that calls the installed plugin a cached copy (`claude plugin list` reads it from the checkout, so the checkout's branch is what every new session on the machine loads). The retro skill gains the by-hand cleanup. The file went from 717 lines to about 630: what remains is the panel, the comment filters, the cap and the cleanup guards the Rework keeps.

The proof is the next real run and its merge: the pane shows the stages and the agent, a comment on the PR starts a send-back, the merge removes the branch and opens the retro's PRs.

Step 6, the panel polish (R18 to R21), after Max's "go" of 2026-11-02, reshaped on 2026-11-02 after Max saw the first version on a live run (rows appeared one by one as the file gained entries, and the pane did not show the process or the working agent the way the background task panel does):

1. Icon: a 64 px copy of the plugin icon at `.claude-plugin/icon-64.png` (about 11 KB), read once at `session.start` through `$.fs.read` under `$.plugin.root` as bytes and kept in a module variable, never in state. Terminal: `Image` with `{ png }`, two rows tall. Desktop: `Svg` whose source is `<svg>` with one `<image href="data:image/png;base64,…">`, 32 CSS pixels, `alt` "Kitsune". Mobile and vscode draw the Svg too, since their tables carry it. A missing or unreadable file: `<Text>` with the text mark on every surface. Beside the picture, a `Text` reading `running` or, dim, `idle`. A headless probe cannot draw, so the builder writes the Svg path and the verifier's not-verified list names the live desktop check. The text mark is the fallback either way.
   - Produces: R19's first row.
2. Heartbeat and quiet idle: the running step row and the box carry a spinner frame from a module tick counter. A `$.clock.every(1000)` that only invalidates `ui.render` while `activeRun` is non-null, started and stopped by `sync`. The picture elements have no `dimColor`, so only the word beside the icon follows `activeRun`. The `tool.call` and `turn.complete` hooks write state and invalidate only when they changed an agent the pane shows: an Agent call of the session that the pane would draw (a run is on, or the type starts with `kitsune:`, the rule of `showAgent`), or a call or turn end of an agent that `agentNow` or a run's agent list holds. A tool call of the session itself, or of a subagent nothing tracks, writes nothing and redraws nothing. The engine redraws a pane on every write to a value it read, so the guard is on the write, not only on the invalidate.
   - Produces: R19's movement, one redraw a second during a run. With no run, a poll that finds the file unchanged writes no state and the pane is not drawn again. It is drawn again only when something it shows changes (a step, a PR, an agent row, a run turning stale).
3. Agent history: `Run` has `agents: AgentRun[]` (type, model, description, entry, startedAt, endedAt, lastTool, status, agentId), where `entry` is the index of the running entry in `stages` at call time, -1 when no entry is running. The `tool.call` hook that fills `agentNow` appends an `AgentRun` to the active run with `entry` read at call time, and only when this session owns that run. The `turn.complete` that ends the agent sets `endedAt` and `status` done when its `reason` is `answer`, failed otherwise. A run that stops, ends or turns stale ends its running agents failed at that moment, and the agents of a run no longer shown are not written by later tool calls or turn ends. `lastTool` updates the same entry as `agentNow` does. `agentNow` stays for the status line and for the box.
   - Produces: R20's data.
4. The runbook: a pure `runbook(run)` in `register.tsx` derives the step rows from `run.stages`. Step names are `shape, build, review, verify, ship`, or `fix, review, verify, ship` when the first entry is named `fix`. An entry fills a step: the entry at index 0 fills the first step that takes entries (build, or fix in a send-back, since shape takes none), a later entry fills the step of its name, an entry still marked `todo` fills nothing yet, `fix` fills `review`, and a name with no step (such as `stopped`) fills none. Per step: status (`running` while an entry of it runs, `todo` while it has no entry or a step before it is running, else `done`), time (the sum of its entries, a running one counted to now), agents (the run's agents whose `entry` index fills the step, in spawn order), and for `review` the fix rounds (`fix N/3` once `fixRounds` is above 0). `shape` is `done` with no time and no agents. Row text: `✔ build 45m · builder`, `⠋ review 1h05m · fix 2/3 · reviewer, builder`, `· verify`, dim for `todo`. A step still running in a run that ended was interrupted: it reads `■ review`, and its running entry adds no time. Times from an hour up read `1h05m`. Each row is a `Button` with `plain`, `key` `<feature>/<step>`, no hotkey, `onPress` toggling `expanded[<feature>@<started>/<step>]`, and absent means folded. Unfolded, the row is followed by one `Text` per agent: type, model, elapsed, last tool, status. The runbook is drawn for the latest run (the active one, else the most recently updated), finished or not.
   - Produces: R18's rows and R20's rows.
5. The box: under the runbook, a `Box` keyed `now` with `borderStyle` round, `borderDimColor`, `paddingX` 1 and a column inside, drawn while the latest run is active or a kitsune agent runs. First line: the spinner while a run is on (a kitsune agent after the run draws none), then `agentNow` as type, model, elapsed and last tool, or `<stage> · orchestrator` when no agent runs. Second line, dim: the agent's description. Then the last five log lines of the run, dim. The live agent line that stood outside the box in the first version goes.
   - Produces: R18's box.
6. Earlier runs: the one-line rows, limited to five, drawn after the latest run's rows, never with step rows.
   - Produces: R21.
7. Tests in `hooks/kitsune.test.tsx` through the real interface per R18 to R21's acceptance lines, with `mock.clock` driving the tick. The tests of the first version that counted entry rows change to the step rows. README, the plugin README, `docs/overview.md`, plugin 3.3.0, `bash test.sh`, `/code-review`, the `pr` skill.

The proof is this run itself, driven through the Agent tool so the session owns it: the pane is open in Max's desktop session while it runs.

## Tests

- Spikes A and B are the tests of R4 and of the open question. Their outputs are quoted in `rulings.md`.
- R9: the verifier's frontmatter names `sonnet`.
- R11: the before and after counts from steps 3 and 8.
- `bash test.sh` stays green. Step 1 changes no gate, so no gate test changes.

## Review focus

- The shaping skill's failure mode is a skill that reads well and still stops five times. Review it for any instruction that ends a turn before "go".
- The allowlist must not contain a push, a deploy, a delete, or a write outside a repo.

## Risks

- Spike A negative. Step 2 grows by three unattended branches and three tests. Bounded.
- A transcript baseline mixes features. Count one session, name it, accept the noise.
- The Sonnet verifier misses what Fable caught. Run the `sign-names` verification once on both and compare before step 2.
