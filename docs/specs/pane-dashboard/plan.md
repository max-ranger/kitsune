# Plan: The Kitsune pane is a dashboard

Status: approved
Spec: ./spec.md

## Files to change

- `claude/plugins/kitsune/hooks/register.tsx`: the pane's `ui.render` hook is redrawn, the run's time is computed from the runbook's steps, the latest tool call per agent is kept, ended agents are recorded, and the permission request to a person is observed. The status line gains the waiting count.
- `claude/plugins/kitsune/types/index.d.ts`: the new state value for ended agents, with its shape tag.
- `claude/plugins/kitsune/hooks/kitsune.test.tsx`: the tests that assert the pane's rows are rewritten for the new form, and new tests cover the new requirements. The helpers that read the pane (`steps`, `agentTexts`, `header`, `brainLines`) change with it.
- `claude/plugins/kitsune/README.md` and `README.md`: the pane's sections and the desktop app's late attach.
- `claude/plugins/kitsune/skills/pipeline/SKILL.md`: one line in the first message of a run and of a send-back.
- `claude/plugins/kitsune/.claude-plugin/plugin.json`: version 4.4.0.
- `claude/plugins/kitsune/references/catalogue.md`: only if `scripts/catalogue.sh --check` asks for it.

Nothing else changes. The hook wiring, the watcher, the queue and the run log stay as they are.

## Before the first edit

Load the `impeccable` skill for hierarchy and density and the `kitsune:emil-design-eng` skill for motion. Take from them what applies to a pane drawn from the engine's elements. The layout sketch in the spec is the reference for order and grouping.

Read the engine's types for the elements in use before drawing: the props of the box, text and button elements on the `terminal` and the `desktop` surface, and the `ThemeKey` names. The plugin folder holds no copy of the types. Load the `plugin-authoring` skill, which writes this build's types and names their folder. A prop that one surface lacks must not be used.

Three facts from the types that the steps rely on:

- A button takes only text as children. A card is a box whose first row is the button.
- The progress element always draws a label and has no segments, and the test kit returns it as plain boxes and text. Every bar is therefore a box with a background inside a box.
- The permission check event carries the call's id and the agent's id. The permission request to a person is a separate event, `classic.PermissionRequest`, and its input names the agent.

## Order

Every step ends with `claude plugin test claude/plugins/kitsune` green. In the build, steps 2 to 7 were drawn in one pass of the render hook, because they share it, and their tests were rewritten after it. The suite was green again at the end of step 7 and after every later step, and the mod stayed loadable except for one edit that did not parse and was fixed in the next one.

1. Run time. Compute a run's time from the runbook's steps and format times.
   - Consumes: `Run.stages`, `isActive(run, now)`, the existing `runbook(run, now)`.
   - Produces: `runTime(run: Run, now: number): number` in milliseconds, and `span(ms: number): string` that gives seconds under a minute and an empty string at zero. Covers R10 to R13 and R101.
2. Section box, header and run card. Draw the header word, the run card's title row and badge, and the stage bar.
   - Consumes: `runTime`, `span`, `runbook`.
   - Produces: `section(title, children, tone?)`, the one box every later step uses, `badge(run, now)`, and `bar(share, tone?)`, a box with a background inside a box. Covers R1 to R9, R98, R14 to R21.
3. Totals and time split for runs that are not active.
   - Consumes: `section`, `runTime`, `span`, `runbook`.
   - Produces: `tile(label, value)` and the split bar. Covers R22 to R27.
4. Agent cards. Replace the agent rows with cards.
   - Consumes: `section`, `bar`, the existing `agentTree`, `agentSteps`, `flat`, `cut`.
   - Produces: `target(tool: string, input: unknown): string`, which gives the command, the file path, the search pattern or an empty string, and `lastCalls: Map<string, { tool: string; what: string }>` in module memory in place of `lastTools`. It is set in the existing `tool.call` hook before the call runs, where `lastTools` is set today, and cleared when the agent ends (`recordEnds`), not at the end of a turn. The target the hook derives today exists only on the path of a refused or failed call, for the run log. That path may use `target` too. Covers R28 to R41, R46 to R51 without the waiting part.
5. Waits for you. Observe the engine's permission request to a person and mark the agent.
   - Consumes: the cards of step 4, the clock, the existing `tool.call` hook.
   - Produces: `asking` in module memory, one entry per held call with the agent's id and the time the request began, and `waitsForMax(id, now): boolean`. An entry is made in a new `classic.PermissionRequest` hook and removed when a hook beneath answers it with a decision, else when the existing `tool.call` hook sees that call return, whatever the outcome. The event for the moment an approved call starts, `tool.run`, is known to the desktop app's engine 2.1.330 and not to the terminal CLI 2.1.312, where a mod that names it fails validation and does not load. It is not used, so the mark of an approved call lasts until the tool ends. Two parallel calls of one agent are two entries. The request carries no call id, so the hook finds its call among the agent's calls under way (`inFlight`, set in `tool.call`) by tool and target. A request that a hook beneath answers with a decision removes its entry at once. The new hook returns what the hooks beneath it answer, unchanged, on every path, a thrown error included. Covers R42 to R46, R100, R52, R53.
   - If a real call shows that the event names no agent, stop this step, record the blocker in `rulings.md`, and go on with step 6.
6. Finished list.
   - Consumes: the engine's agent list as `syncAgents` reads it, `lastCalls`, `agentSteps`, the existing `turn.complete` hook, the run's own record of its agents.
   - Produces: the state value `finished` in `types/index.d.ts`, an array of `{ id, type, model, step, startedAt, endedAt, result, tokens }`, newest last, capped at 30, and its shape tag. The result is set by the first source that gives one: an ended status in the list, the end of the agent's turn, the Agent call's result. Covers R54 to R64, R99.
7. The rest of the pane: denials, earlier runs, queue, the empty hint and the brain.
   - Consumes: `section`, `runTime`, `span`, `badge`.
   - Produces: nothing later steps use. Covers R65 to R76.
8. Form and motion across the pane, on both surfaces.
   - Consumes: the whole drawing.
   - Produces: tests that walk the tree. Covers R77 to R93. Fix what they find.
9. Docs: the two READMEs, the pipeline skill's line, the version, the catalogue check.
   - The pipeline skill has no step for a first message today, only the closing report. Add one sentence to "Before the first stage" and one to "Send-back". Check the changed skill against `references/writing-for-baseline-delta.md`.
   - Covers R94 to R97.
10. `bash test.sh`, then the mutation check from `references/writing-good-tests.md` for the new tests.

## Send-back of 2026-11-25: the run's numbers are true

Max looked at the pane on the branch. The form is better. The numbers were not true: a run that took 3h 39m from the first shaping prompt to the PR showed 1h 44m, and a new session showed no tokens and no agents, because both lived in the session that ran the pipeline. The spec's R10, R22 to R24, R98 and R101 changed and R102 to R135 are new: R102 to R121 with this send-back, R122 to R124 with its first fix round, R125 to R127 with its second, R128 to R131 with the round after the third, when Max decided that a shaping is bound to its feature by name, and R132 to R134 with the fifth review, which made it one feature per shaping from three named files. R107, R123, R124 and R125 were reworded then.

Files: `hooks/register.tsx`, `types/index.d.ts`, `hooks/kitsune.test.tsx`, both READMEs, and `test.sh` only if step 8 needs it.

Every step ends with the mod tests green on both engines (step 8 says how), and the mod in the checkout stays loadable, since every new session on the machine loads it from this branch. Mutation checks run on a copy outside the checkout.

1. The record. One JSON file per feature at `<git common dir>/ranger/run-logs/<feature>.json`, next to the run log.
   - Produces: a type `RunRecord` in `types/index.d.ts` with the start of shaping, `passes` (each the state file's `started` and its stage entries), `usage` with the four kinds, and `agents` (id and the part it worked in, `shape` or a stage name). `readRecord($, feature)` gives the record, null for none or a file with the wrong shape, and `UNREADABLE` for a file that exists and does not parse (a poll caught it half written), which leaves the record a session already has. `persist($)` writes the whole file of each run the session claimed and swallows a failure, as `appendLog` does. One function, `runFile(feature, extension)`, builds the path of the record and of the run log, and gives none for a name that is not ASCII letters, digits, `.`, `_` and `-` starting with a letter or a digit, or that holds `..`.
   - Fix round 3: `persist` reads the record on disk before a write and skips it when that record holds a pass the session's own does not. A claim that finds the record unreadable and has no copy of its own marks the run as the session's (`owned`) but does not take `writes`, so nothing is written from an empty record and the next claim reads the file again.
   - Round 4: `readRecord` counts the reads in a row that found a feature's record unreadable, as the state file's reader counts its polls. Only the timer's poll counts, not a claim, a turn end, a tool call, a session start or a read of the writer, so one half-written moment counts once. Past three of those polls the record counts as none, so a claim writes over a record that stays broken. A session whose run has a name that gets no file keeps the record in its own state when the state file moves to a send-back, so the first pass still counts there.
   - The session that claimed the pass writes after a change it can compare, not on every poll. `Run.writes` says so, apart from `owned`, which keeps the watch and the PR. It is released when the state file's `started` moves to a pass this session did not claim. A session that does not write only reads. A session that claims a pass of a feature with a record reads it first and adds to it.
   - `Run` in session state gains the record as `record`, so the drawing reads state only and stays pure. The record holds the usage with its four kinds, and `Run.usage` goes. A run an older version stored has no record and shows `not recorded`, so the state's shape tag stays.
2. Shaping. The mod notes when the feature skill starts in the session: a submitted prompt that runs `/kitsune:feature` (`prompt.submit`), and the Skill tool called with that skill by the main conversation (`tool.call`). Both events are known to both engines, so `skill.prompt` is not used and needs no probe.
   - Produces: the session state value `shapings` (`Shaping[]` in `types/index.d.ts`, shape tag `shapings-1`), the open shapings oldest first, each with its start, its tokens, its agents and the one feature it is for (`feature`, none until bound), at most five. `featureOf` reads it, and reads the first of a list an older version stored. `startShaping` opens a new one when the newest open one is already for a feature (R129) and keeps it, with its start, while it is for none (R130). `bindShaping` sets the feature of the newest open one, and only when it has none (R132), after the main conversation's own `Write`, `Edit`, `MultiEdit` or `NotebookEdit` call returned without a denial or an error and its path ends in `docs/specs/<feature>/intent.md`, `spec.md` or `plan.md` (`specFeature`), with `<feature>` passing the record's name check `goodName`, which `runFile` uses too, and no part of the path being `..` (R128, R133, R134). A write of `rulings.md` binds nothing, since the pipeline's own first step writes it. A turn counts for the newest open shaping (R131).
   - A run takes the open shapings that are for its feature only at the claim that gives its record its first pass, and only those that started before that pass (R125). With more than one, the record takes the earliest start and the sum of their tokens and agents. Every later claim takes none, and so does a send-back (R122). Who started the run does not matter (R123). The taken shapings leave the list (R124), and a turn that ended during the claim's reads lands in the run through `takenBy`. The claim builds the record inside the state update. A shaping no run takes stays until the session ends.
   - If neither signal can be observed, record a blocker in `rulings.md`, leave the shaping time at zero and go on.
   - Fix round 3: a typed `/kitsune:feature` starts the shaping only once `next(e)` answered without a drop. The engine starts the prompt's turn inside `next`, and the model's Skill call comes inside the turn under way, so in both paths the main turn under way that counts for nothing is pointed to the shaping, unless a turn the mod submitted is under way. A new shaping also takes the main turn under way from an older shaping.
   - Round 4: the marks of the features the mod submitted are gone, with every path that set or cleared them. The state value `mod` (`ModWork`, shape tag still `mod-1`) holds only whether the next main turn is owed to the mod and the main turn under way (`main`: its key, whether the mod submitted it, and its target). `turn.start` reads and writes it before `next(e)` inside a guard, as the agent branch does. The main turn's target lives there and not in module memory, so a reload during a main turn keeps it. A value an older version stored loads: a missing `main` reads as none, and `started` and `turn` are ignored. The single `shaping` value an older version stored is no longer read.
3. Tokens. Count input, output, cache read and cache write of every `turn.complete`, main conversation and agents. A turn counts when shaping or the run was on at the turn's start, so the turn that ends the run counts in full. Today that turn is dropped, because the run is no longer active when it ends. The main turn under way when the session claims a pass counts for that pass's run, whatever it counted for before, also an open shaping of another feature (R127), since the orchestrator's turn that runs the pipeline starts before the run does. A main turn the mod submitted (a send-back, the queue's pipeline, a retro), and every turn that starts while it is under way, counts for no shaping. A turn's tokens land once (R126): a turn for a shaping that a run took in the meantime lands in that run.
   - Produces: `short(n)` for R116, used wherever a run's tokens are drawn. The finished rows and the agent cards show an agent's context size and keep their format.
4. Time. `runTime` becomes the shaping time plus the entries of every pass with a known stage name. The parts of the split come from one function that both the tile and the split use, so they cannot disagree. The stage bar of an active run keeps the runbook's steps, and its shape segment takes the shaping time.
5. Title row and clock times. `whenRan(run)` gives the text of R102 and R103 from local time. Build the day and the clock from the date's local getters and a fixed list of month names, with no locale call.
6. Tiles. `tile(label, value, second?)`. Labels and second lines by R110 to R119 and R135, `not recorded` by R23.
7. The open nits of the last review:
   - An agent first seen already ended shows no time, instead of the time the mod was not loaded.
   - The context percent stops at 100.
   - An Agent call that errors gives `failed`.
   - An agent's entries in module memory are cleared when its Agent call returns, also when the agent list cannot be read.
   - `recordEnds` gets the read's sequence number and returns early when a newer read already ran.
8. Both engines. The test that advances a day an hour at a time takes 4 s on the terminal CLI and times out at 5 s on the desktop app's engine. Fewer steps do not help: each advance still runs every five-second poll of the day. The test instead draws a merged run whose entry has been open since the day before, and once more an hour later. Fix the two type warnings the app's engine reports (`register.tsx`, a children array typed `unknown[]`, and `setTimeout` in the test file). Run `claude plugin test` and `claude plugin validate` with both engines. The app's engine is the `claude` binary inside the newest folder under the desktop app's `claude-code` support folder. Its path never goes into a tracked file.
9. Docs: both READMEs describe the tiles, the title row and the record.

Tests for this send-back, all through the pane:

- R102 to R105: a done run in one day, one across midnight, and one without an ended entry. The expected clock text is built from the test machine's own offset for that instant by plain arithmetic, so the test holds in any time zone and does not repeat the code.
- R10, R106 to R109: shape through the hooks, then a run, and read the time, the second line and the shape segment. A run without shaping. A send-back with and without the first pass in the record.
- R110 to R113 and R135: one test per label, and the second line with and without shaping time.
- R114 to R116: turns that report all four kinds, the turn that ends the run, an agent's turn, and one count for each range of R116.
- R117, R118: agents during shaping and during the run, and one that ends and works again.
- R119, R23, R120: a second session on the same folder reads the same card. A state file without a record. A record that does not parse.
- R24, R121, R25: a run with four review entries and three fix entries.
- The nits of step 7: one test each.
- R122: a send-back of a run without a record takes none of a shaping that is for its feature and that started before the send-back, and the shaping stays for its other feature's first run.
- R123: a feature the queue starts takes no shaping of another feature, and the queue's run of the feature the shaping is for takes it. A run the queue starts takes its feature's shaping also after a reload between the submit and its first claim. A send-back the watcher submits takes no shaping of another feature, also before its file names a stage entry.
- R124: the tests of R122 and R123 show that a shaping no run took stays for the first run of a feature it is for.
- R125: a shaping that starts while a run without one is on is not that run's, and its own feature's first run takes it. A run whose first claim comes after a shaping for its feature that started during its pass takes none. A later claim takes none, also after a reload. A first pass of beta takes none of a shaping for alpha, and alpha's later first pass takes it.
- R126: a shaping agent's turn that ends while the run takes the shaping lands in the run once. An agent turn that ends while a later agent claims the run keeps its tokens.
- R127: a send-back Max starts while another feature is shaped counts its main turn for its own run. A retro the mod submits while another feature is shaped counts for no shaping, and neither does its agent.
- Passes are ordered by their start: a stale state file of an older pass keeps the first pass and the shaping time right.
- A failure of the mod's agent-list bookkeeping at a turn's start still counts the turn for what was on at that start.
- Fix round 3. R114: the main turn in which the model starts the feature skill counts for the shaping, and so does the turn of a typed `/kitsune:feature` that the engine starts before the prompt hook returns. A typed one that a hook beneath drops starts no shaping. A reload in the middle of a retro's turn forgets nothing. A queued run that stops before any claim leaves its feature free to take a shaping later. The record: a session whose state file names another feature never writes over a pass another session wrote, and a claim on an unreadable record writes nothing. The finished list: an older agent-list read that a newer one superseded does not bring back an agent the 30-row cap dropped.
- Round 4. R128: a shaping whose main conversation writes alpha's spec by an absolute path, a relative path or a worktree's path is for alpha. A write or an edit by an agent, a shell command, a read, a write outside `docs/specs/`, a write onto the specs folder itself, a write into `_template`, into a name that fails the name check or into a name with a space, and a write the engine refuses bind nothing. Each of these is told by R129 and R130: the feature skill started again ten minutes later keeps an unbound shaping and its start. The fourth review's sequence: the queue starts alpha, the pipeline stops before any state file, Max shapes alpha, writes its spec and starts it, alpha's record has the shaping's start and tokens, and a later first run of beta takes none. R129 to R131: two shapings in one session, the second started by a typed skill whose turn began while the first was open, each feature takes its own, and turns after the second start count for it. A stored state of the older version loads. Fifth review. R132: a shaping that wrote alpha's spec and then beta's is for alpha only. The reviewer's sequence (alpha shaped, beta shaped, then the pipeline of alpha adds `## Blockers` to alpha's `rulings.md`): alpha takes its 100 tokens, beta keeps its own start and 20. R133: a write or an edit of `rulings.md`, of another file name in the folder, and of a name that only ends like `spec.md`, binds nothing. R134: `docs/specs/x/../y/spec.md` and `docs/specs/x/../../docs/specs/y/spec.md` bind nothing. Each of `intent.md`, `spec.md` and `plan.md` binds. A stored shaping with a list of features reads as its first. The nits: a record that stays unreadable is written over by a later claim, a run whose name gets no file keeps its first pass through a send-back, and a reload during a main turn after the claim keeps the turn's tokens in the run.

Second send-back of 2026-11-25: Max looked at the real pane and found it right for a run with a record. One gap was left: a run whose shaping start is not known showed its pipeline time under `Start to PR`, as every run from before the record does. R110 and R111 now need a known shaping start, and R135 is new: `Pipeline` for a run without one, with or without a PR. R102 to R135 are new in the whole send-back. The label reads the same shaping time as the second line of R113, so the two cannot disagree. Four tests came with it: a run with a record and no shaping start says `Pipeline` with a PR and one without a PR, and a run with a shaping start keeps `Start to PR` and keeps `Start to stop`. The stored shaping with a list of features now has its test too. Existing tests that expected `Start to PR` or `Start to stop` for a run with no shaping start expect `Pipeline`.

Fix round 1 of the second send-back closes nine nits. Six come with a test, the plan's own list of requirements is the seventh, and two have none (the next sentences say why). The title row's time range starts at the shaping start only when the shaping time is above zero. The record's writes run one at a time (round 3 replaced how). A failing state write in `entered` puts the feature back in the queue, with no test since the test kit cannot make a state write fail. The wait of `waits for you` is not changed, since the engine gives the mod no signal that hooks beneath are still deciding (the rulings say what was found). A session that ran the first pass shows the record on disk once another session wrote a send-back pass. One claim counts one unreadable read of a record. The fix after the merge changed this: only the timer's poll counts. A refused feature skill call opens no shaping. An agent's last tool is read before the agent is forgotten.

Fix round 2 of the second send-back closes four nits. A bound of 5 seconds per write and a late rewrite kept a hung write from holding its hook (round 3 removed both). The re-read of the run after the disk read stays. A write that finds the record unreadable writes nothing. `turn.complete` guards its own count, so a throw there does not skip `sync` and the queue's next start. A throw in `sync` itself still skips that start. No test covers the guard, since the kit cannot make that read fail.

Fix round 3 of the second send-back replaces the chain of writes, its bound and the late rewrite with one writer that no hook waits on. `persist` marks the record as changed and starts the writer when none runs, and returns at once. The writer writes while a change is unwritten, so the newest record is the last one written. A write that never returns holds no hook. It stops the record writes of every session in that process until the mod reloads, a new session after `/clear` or a resume included (the paragraph below says why that stays). The tests read the record file only after the writer has run. New tests: a write that never returns holds no hook, also for three later turn ends, and changes made during a held write end with the newest record on disk. The re-read and the unreadable skip keep their tests.

Fix of the nits after the pane merge, three changes to that writer and its tests. First, a write skipped for an unreadable file, or one that failed, is asked for again by the timer's poll (`persistStale`): when the run the state file names (`namedFeature`, noted by `sync`) is one this session writes and its text differs from the one last written, the poll calls `persist`. A failed write forgets its text in the writer's catch, so the poll sees it as unwritten. The poll leaves a run the state file no longer names alone, so a record that stays unreadable is not read again on every poll. Second, only the timer's poll counts toward the cap of unreadable reads (`sync($, true)`): a claim, a turn end, a tool call, a session start and the writer's own read count nothing. Third, the test of a write that never returns arms the hang before the call that claims the run, so a claim that waited on the write fails it. Tests: a half written record that reads again, one that stays half written past the cap, a write that fails during a turn end and lands on the next poll, the reads of a run the state file no longer names across polls, and claims, turn ends, a session start and the writer's reads with a broken record on disk. A reset of the writer at a session start, so that a new session in the same process writes again after a write that never returns, was built over two rounds and removed in the third: each review found a new way an old writer or poll tick could still act with the old session's engine handle, and a write that never returns is not ordinary use. That case stays a limit (`rulings.md`).

Review focus for this send-back:

- The record is a file another session wrote. Its strings reach the pane. A feature name, a stage name or an agent type from it passes the same filter as model text, and a number that is not a finite number counts as zero.
- The record's path is built from the feature name. A name with a slash or `..` must not leave the run-logs folder.
- Two writers. A session that does not own the run never writes.
- A turn's tokens count once. An agent's turn and the main turn around it report apart, so nothing is added twice.

## Tests

- R1 to R3: one test per header word.
- R4 to R13, R98, R101: draw a run in each state and read the title row. One test draws a merged run at two times a day apart and expects the same time. One test expects no time and no tokens in the title row of a run that is not active.
- R14 to R21: draw an active run and a stopped run and read the segments. A press on a segment changes nothing.
- R22 to R27: draw a done, a merged, a stopped and an active run and read the tiles and the split.
- R28 to R41: stub the agent list with one agent per status, with and without context size, with and without tokens, before and after a tool call.
- R42 to R46, R52, R53: raise a permission request for an agent's call, advance the clock by one and by three seconds, and read the card, the title and the status line. Let the call return and read them again. Hold two calls of one agent and end one.
- R100: a call whose `tool.check` hook beneath takes five seconds and then allows, with no permission request raised, marks nothing. The kit raises a permission request for every ask, so a check that waits is the stand-in for a classifier or a rule that settles an ask.
- R31: one call each with a command, a file path, a search pattern and none of them.
- R46: 14 agents, 2 of the hidden ones waiting.
- R47 to R49: press a card twice, press the transcript button, and refuse the switch.
- R50, R51, R64: the list fails, and the list is empty.
- R54 to R63, R99: end agents as completed, failed and killed, drop one from the list with and without a turn end the mod heard, end 31, and wake an ended one.
- R65 to R76: draw each box with and without its content.
- R77 to R85: a walk over the tree for each surface. One test puts a line break, a bidi control and 300 characters into a Bash command and into a summary.
- R86 to R89: two draws a second apart with the same data, and a count of draws while idle.
- R90 to R92: the drawing tests loop over the terminal and the desktop surface, as the existing ones do with `startOn`.
- R93: no test, since the test kit mounts no other surface. The reviewer reads that the drawing branches on the surface only for the icon.
- R94 to R97: no test. The reviewer reads the files.

## Review focus

- Text from a model or a tool's input in the new places. The action line is new and takes a Bash command or a path straight from a tool call. If it skips the filter, a crafted command can draw control characters or fake a row in Max's pane.
- The permission observer. If any path returns something other than the engine's verdict, the mod decides a permission, which the repo's review policy blocks.
- A narrow pane with deep nesting. At 24 columns and five levels the indent can eat the whole width, so a card would draw nothing or throw.
- Runs with odd stage data: an entry without a start, an end before its start, a date that does not parse, a run without stages. The time must never be negative or `NaN`, and the split must never divide by zero.
- An agent id that ends and works again. It must not be both a card and a finished row, and its tokens must not count twice.

## Risks

- The engine refuses the drawing on one surface and skips the whole pane. Every drawing test runs on both surfaces, and a prop is checked against the types before it is used.
- The test rewrite is large. Steps 2 to 7 each rewrite only the tests of the part they redraw, so the suite is green after every step.
- The new module memory is lost on a reload of the mod. `lastCalls` and `asking` are then empty until the next tool call, and the finished list is state, so it survives.
- The checkout is on the feature branch during the build, and every new session on the machine loads the mod from it. Each step leaves the mod loadable.
