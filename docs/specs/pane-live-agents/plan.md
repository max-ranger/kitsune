# Plan: the Kitsune pane shows every live agent

Status: approved
Spec: ./spec.md

<!-- Implementable by someone who never saw the conversation. Update in the same commit
     when the implementation departs from it. -->

## What to know first

- The mod is `claude/plugins/kitsune/hooks/register.tsx`, its tests are `hooks/kitsune.test.tsx`, its state contract is `types/index.d.ts`. Tests run with `claude plugin test claude/plugins/kitsune`.
- The engine's API types are not in the repo. Load the `plugin-authoring` skill first: it names the types file of this build (`types/claude-code.d.ts` under the skill's folder) and its reference. Grep that file for `AgentInfo`, `AgentStatus`, `UiPane`, `UiOpenResult`, `UiViewResult`, `SiteView` and the `Text` props (`wrap: 'truncate-end'` exists). Read the doc comments there before using a call. Do not guess a signature. The skill's line about writing a mod into a dev-mods folder does not apply: this mod lives in the repo.
- `$.agent.list()` answers `AgentInfo[]`: `id`, `parentId?`, `type`, `status`, `label` (the progress summary, else the description), `description`, `startTime`, `cwd`, `model?`, `effort?`, `tokenCount`, `contextWindowSize?`. A workflow's agents are not in it.
- `$.ui.panes()` answers this plugin's open panes with `isPlaced`. `$.ui.view({ agentId })` moves the main view only from a handler of Max's own press, and answers `{ deny? }`. The pane's props carry `view` (`{ agentId? }`) and `bodyColumns`.
- A test answers a `$` call by hooking its event name, as the existing tests do for `fs.read` and `process.run`: `on('agent.list', () => ({ value: [...] }))`, `on('ui.panes', ...)`, `on('ui.open', ...)`, `on('ui.view', ...)`, `on('ui.status', ...)`.
- The plugin loads live from this checkout. After every step below: `claude plugin validate claude/plugins/kitsune` passes and `claude plugin test claude/plugins/kitsune` is green, before the next step starts.

## Files to change

- `claude/plugins/kitsune/hooks/register.tsx`: the Agents section, the heartbeat rule, the auto-open, the status line. The working-agent value and its helpers go.
- `claude/plugins/kitsune/hooks/kitsune.test.tsx`: new tests per requirement. The tests that encode the old rules change (list under Tests).
- `claude/plugins/kitsune/types/index.d.ts`: `AgentNow` and the `agent` key leave the contract. The comment on `expanded` names the agent rows too.
- `claude/plugins/kitsune/README.md`: the mod section describes the Agents section, the opening rule and the status hint.
- `README.md`: the one line about the mod's pane.
- `claude/plugins/kitsune/.claude-plugin/plugin.json`: version 4.3.0.

## Order

1. **The Agents section, read only.** A pure function builds the rows from a list, a helper reads the list, the pane draws the section between the runbook and the box. Covers R1 to R8, R11 to R13. The R9 test lands in step 2: a running mark moves only with the heartbeat that step adds.
   - Consumes: `$.agent.list()`, the pane's `bodyColumns`, the existing `tick`, `SPIN` and `shortType`, and `agentMins`, which truncates an agent's elapsed time to whole minutes.
   - Produces: `type AgentLine = { agent: AgentInfo; depth: number }`. `agentTree(list: AgentInfo[]): AgentLine[]` (live agents only, children under their listed parent, siblings by `startTime` then `id`, no recursion on an unknown or self-naming parent). `liveAgents($): Promise<AgentInfo[] | null>` (null when the call is missing or throws). `agentRowText(agent, now, lastTool, step): string`. `LIVE = new Set(['pending','running','waiting','idle'])`, `BUSY = new Set(['pending','running','waiting'])`, `MAX_AGENT_ROWS = 12`.
2. **Busy heartbeat.** The once-a-second redraw runs while the session is busy or a run is active. Covers R22, R24.
   - Consumes: `liveAgents`, `BUSY`, the existing `heartbeat($, on)` and `sync`.
   - Produces: `syncAgents($, open = true): Promise<void>`, which reads the list through `liveAgents`, sets module `busy: boolean`, switches the heartbeat, redraws once when busy changes, and refreshes the status line with the list it read. No `liveCount`: nothing reads it, the header and the status line count from the list they read. `session.start` passes `open` false (step 5), since the agents a reload finds did not just start. Called from `turn.start` and `turn.complete` when `e.agentId` is set, after every `Agent` tool call returns, from the five-second poll, and from each heartbeat tick before it redraws. The engine's list is the only source of who works: `syncAgents`, the pane's draw and `refreshStatus` all read it through `liveAgents`, and the mod keeps no record of ended agents. A list that still calls an agent running after its turn completed counts it as working until the first tick after the list stops doing so. `sync` no longer turns the heartbeat off while `busy` is true.
3. **Last tool, step name, unfold and transcript.** Covers R10, R14 to R18, R23.
   - Consumes: step 1's row, the `tool.call` hook, the `expanded` atom, `Run.agents` (their `agentId` and `entry`), `runbook`'s step mapping, the pane's `view` prop.
   - Produces: module `lastTools: Map<string, string>` set in the `tool.call` hook from `e.agentId` and `e.tool`, with no state write and no invalidate. Fold keys `agent:<id>` in `expanded`. The unfolded rows and the transcript button, which calls `$.ui.view` and toasts a `deny`.
   - Produces also: an `agent.spawn` hook that gives a run-history entry its `agentId` at the agent's start. Today the id arrives only from an `async_launched` answer, so a foreground agent has none while it runs, and R10 and R21 would fail for it. The hook awaits `next(e)`, and when `e.parentAgentId` is absent and the answer holds an `agentId`, it patches the entry of `Run.agents` that has no id yet and whose Agent call carries the same `tool_use_id`, while that call still runs (the `tool.call` hook notes `tool_use_id` in a module set before its `next`, and stores it on the entry as `callId`). Both events carry `tool_use_id` in the types of this build, so the fallback by type is not built. The existing `async_launched` branch stays and finds nothing left to patch. Every lookup of one call's entry (spawn, async launch, foreground end, a throwing call) matches on `callId`, never on the millisecond `startedAt`. `callId` is optional, so entries an older version stored keep loading under the same shape tag. A call that throws ends its entry as failed even after the spawn gave it its id.
4. **One place per fact.** The working-agent value goes, the box keeps the denials, the status line reads the list. Covers R19 to R21, R30, R31, R33, R34.
   - Consumes: `busy`, `liveAgents`, `activeRun`.
   - Produces: `agentNow`, `AgentNow`, `showAgent`, `patchAgentNow` and `endAgent` are deleted. `refreshStatus($, now, list?)` (the list a caller just read, else read here) builds its text from the run and the working agents (the `BUSY` set), with the elapsed time in whole minutes through `agentMins`, and calls `$.ui.status` only when the text differs from module `lastStatus`. It runs at the end of every `syncAgents`, so on every heartbeat tick, and wherever it runs today. `patchAgents` no longer runs per tool call: the run history's `lastTool` is written once at the agent's `turn.complete`, from `lastTools`. The `kitsune:retro` call still ends the watch of the feature it names.
5. **Opening and the hint.** Covers R25 to R29, R32.
   - Consumes: `syncAgents`'s change from not busy to busy, `activeRun`, the `opened` atom, `$.ui.panes()`.
   - Produces: `openUnasked($, active, now)`, shared by the run start and the busy edge, which derives the key from the active run: it does nothing when the `opened` atom already holds `key`, else stores the key (a run that starts inside a busy stretch that itself opened the pane takes the open over and opens nothing: module memory notes that the stretch opened it once `$.ui.open` returned, and resets when busy turns false, so a key left by an earlier stretch or a reload does not count), opens without `focus`, and toasts once when `isPlaced` is false. During an active run the key is the run's id (`<feature>@<started>`), so the existing one-open-per-run rule holds. Outside a run the key is `agents@<the time the session became busy>`, so each busy stretch opens and toasts once, and only for an agent that newly started: an agent listed as idle that turns running opens nothing. At an agent's `turn.complete` its `lastTools` entry is dropped once its end has used it. Pressing a row drops the `agent:` fold keys of agents no longer listed, and nothing when the list cannot be read. A failed list read leaves `busy`, the statuses last seen and the status line as they were. `refreshStatus` appends the hint when the pane is absent from `$.ui.panes()` or not placed.
6. **Words and version.** The two READMEs, the command description of `/kitsune`, version 4.3.0. Then `bash test.sh`.
   - Consumes: the finished behaviour.
   - Produces: nothing later steps use.

## Tests

New, each looped over `['terminal', 'desktop']` (R36):

- R1, R2: a list with a `kitsune:builder`, an `Explore` and a completed agent, no run file. The two live ones have rows, the completed one has none.
- R3, R4, R5: a parent with two children given out of start order, and a child whose parent is not in the list. Assert indent and order as literal row prefixes.
- R6, R7: one agent with every field, and one with every optional field of `AgentInfo` absent (`model`, `effort`, `contextWindowSize`, `parentId`) and `tokenCount` 0. Assert the full row text as a literal, and that the bare one draws with no `undefined` and no `NaN`. A test helper `agentInfo(partial)` fills the fields the type requires (`kind`, `taskStatus`, `tokenSamples`, `hasRow`, `label`, `description`, `cwd`), so every fixture type-checks.
- R8: a 500-character summary in an 80-column pane. The row is one line of at most 80 cells.
- Model text: a summary with line and paragraph separators, bidi controls and zero-width characters. The row and the unfolded lines read as literal texts with spaces in their place, split on the separators.
- R9: advance the mocked clock one second. The running row's mark changes, the waiting row's does not.
- R10: a run file with `review` running and a claimed reviewer agent. Its row names `review`. Once with the Agent call answering `async_launched`, once with the call still pending (a foreground agent), the id coming from the `agent.spawn` answer.
- R11, R13: an empty list, and an `agent.list` call that throws (the stub throws when the test sets `agents` to `'fail'`). The header is there both times and the runbook rows still draw.
- R12: 15 live agents give 12 rows and a line that says 3 more.
- R14, R15: press a row, read the detail lines, press again, they are gone.
- R16, R17, R18: press the button with `ui.view` answering `{}`, then `{ deny: 'x' }` (a toast holds `x`), then mount with `view: { agentId }` and read the button's other label and its `ui.view` argument `{}`.
- R19, R20: during a run with one live agent and two denials, the box holds the two denials and no agent text. With no denial there is no box.
- R21: the existing step-row tests stay green. One new assertion, for a foreground and a background agent: the history row holds the last tool after the agent's turn ended.
- R22, R23, R24: count `ui.render` draws over three mocked seconds while busy (three), after an agent's tool call with the clock still (none), and with no live agent and no run (none). An agent the list still calls running after its `turn.complete` keeps its row and its count, and once the list says it completed the next tick draws the header with none working and no tick draws after it. A teammate whose next `turn.start` comes while the list still calls it running is counted and keeps the heartbeat. The test kit draws lazily, before the next read, so the test reads the pane after each one-second advance. A draw is counted by the pane's read of the `expanded` value (a test `state.get` hook that passes on), which nothing else reads while no row is pressed, so a state write counts as much as an invalidate.
- R25, R27: an agent starts in a quiet session with no run file. One `ui.open` call arrives and it carries no `focus`.
- R26: during one run, the first agent opens the pane, all agents end, a second agent starts. No second `ui.open`.
- The busy stretch: an idle teammate that turns running opens nothing, also after one failed list read in between. A run that starts in a stretch whose `ui.open` threw opens the pane.
- R28: `ui.open` answers `{ isPlaced: false, reason }`. One toast names `/kitsune`. A second agent start while busy brings no second toast.
- R29: there was no `/kitsune` test. A new one runs the command and reads the open call and the answer.
- R30 to R34: read the `ui.status` calls for one agent, three agents, a run with an agent, a busy session whose `ui.panes` is empty (the hint), a session with one idle agent only (`undefined`), a quiet session (`undefined`), ten one-second ticks inside one minute (no further call), and twelve ticks during a run with one working agent (one call).
- R35: `model.complete` and `fs.write` counted in an agents-only session (agent start, tool call, heartbeats, unfold, end). Neither is called. The test counts the calls.

Changed, because they encode the old rules: the tests named "the box shows the agent working now", "a kitsune: agent spawned while no file names a running run shows in the box", "an agent of another type spawned during a run this session owns shows in the box and under its step", "with no run on, an agent of another type, its tool call and its turn end redraw nothing", "with no run on, a tool call of the session or of an untracked subagent redraws nothing, the retro's own call does", "a run that ends while another type's agent is shown", "the running step and the box carry a spinner", and every assertion on the old status line text. Each keeps what is still true (the step rows, the run history, no redraw from a tool call) and takes the new rule for the rest. No test is deleted without a new one that covers the same behaviour.

Mutation check before leaving the test file: removing the live filter, the parent nesting, the sort, the row cap, the busy guard on the heartbeat, the one-open-per-run key or the status text comparison each fails at least one test.

## Review focus

- **A list entry with missing fields** (a teammate in a pane of its own has no model and 0 tokens). A row that prints `undefined` or divides by an absent window size would be on screen for the whole run.
- **Unasked actions of the mod.** The auto-open must carry no `focus`, must not reopen within a run, and nothing in this change may call `$.prompt.submit`. A pane that grabs the keyboard mid-typing loses Max's input.
- **Model text in the pane.** A summary with line breaks, control characters or 5,000 characters must stay one cut line folded and 6 lines unfolded.
- **The reload case.** After a reload `lastTools` is empty and module `busy` is false while agents still run. The first poll must find them, start the heartbeat and draw rows without a last tool.
- **Redraw count.** Any `update` of a value the pane read redraws it. A leftover per-tool-call write to `runs` would bring the flicker back without failing a behaviour test, so the draw-count test (R23) must count real draws.

## Risks

- A broken mod reaches every new session on the machine while the branch is checked out. Mitigation: validate and test after each step, and the checkout returns to `main` once the PR is open.
- An older engine lacks `$.agent.list` or `$.ui.panes`. Mitigation: both calls are guarded, and a failure means the header only (R13) and no hint.
- The engine keeps ended agents in its list for an unknown time. Mitigation: the live filter is by status, never by presence.
- The engine's list may still call an agent running just after its turn completed. Mitigation: each heartbeat tick reads the list, so the lag shows for at most one second after the list catches up.
- The old `agent` value of a running session's state is no longer in the contract. Mitigation: nothing reads it, and `claude plugin validate` checks the keys the module names.
