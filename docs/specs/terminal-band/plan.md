# Plan: the run in a band above the terminal prompt

Status: approved
Spec: ./spec.md

<!-- Implementable by someone who never saw the conversation. Update in the same commit
     when the implementation departs from it. -->

Read first: `AGENTS.md` (the commands for both engines and the review policy), the `plugin-authoring` skill (the `AbovePrompt` row of its table, `examples/band.tsx`, and the doc comments of `AbovePrompt`, `tool.run` and `ui.mount` in its types file), and in `hooks/register.tsx` the pane's render hook, `refreshStatus`, `sync`, `syncAgents`, `paneDrawn` and the `classic.PermissionRequest` hook.

## Files to change

- `claude/plugins/kitsune/hooks/register.tsx`: the band's render hook, the shared drawing helpers moved out of the pane's hook, the memory of the run whose totals show, the memory of whether the pane is shown, the `tool.run` hook.
- `claude/plugins/kitsune/hooks/kitsune.test.tsx`: a `BAND` mount constant beside `PANE`, helpers that read the band's rows and bars, and the tests below.
- `claude/plugins/kitsune/.claude-plugin/plugin.json`: `version` 4.6.0, and the mod part of `description` names the band above the terminal prompt.
- `README.md`: the Mod paragraph gains the band (where it draws, when, its three rows, that it hides while the pane is shown) and says the `waits for you` mark goes when the approved call starts.
- `docs/specs/terminal-band/`: kept in step with what was built.

Not changed: `types/index.d.ts` (no new stored state), `hooks/hooks.json`, the skills, the agents, the catalogue.

## Order

1. Prove the seam. Add a `ui.render` hook on `{ component: 'AbovePrompt' }` that returns `next(e)`, and one test that mounts `{ plugin: 'kitsune', component: 'AbovePrompt', surface: 'terminal', props: { hasSurvey: false, isCollapsed: false, isWorking: false, maxRows: 20, bodyColumns: 80, scroll: { offset: 0, bodyRows: 20 }, view: {} } }` with no run and finds no row of the mod. If the test kit cannot mount this component on either engine, stop and report that as the blocker.
   - Consumes: nothing.
   - Produces: the test constant `BAND` and the helper `bandRows(ui): Promise<string[]>`, the text of each row the mod drew, empty when it drew none.
2. Move the drawing helpers out of the pane's hook, with no change to what the pane draws. A function `drawing(els: { Box, Text }, now: number)` returns `line`, `styled`, `bar`, `stageBar`, `splitBar` and `legend` (`pct` stays inside it, since only `bar` and `splitBar` use it). `stageBar(run, live, width, opts: { spin: string | null, time: (ms: number) => string, fixRow: boolean })` draws the running step's spinner only when `spin` is a string, writes times with `time`, and draws the `fix n/3` row under the review step only when `fixRow` is true. `splitBar(run, kind)` is the where-the-time-went bar, `null` for a run that is not `done` or `merged` or took no time. `legend(run, time)` gives its legend entries, each `{ name, row }` with the time written by `time`, so the pane draws one line per entry and the band joins them into one. The pane calls them with `spin`, `span` and `fixRow: true`, as it draws today.
   - Consumes: the helpers as they are inside the pane's hook today.
   - Produces: `drawing`, used by step 3 and step 5. All 341 existing tests pass with no edit.
3. Draw the live band. In the band's hook: pass when `e.surface !== 'terminal'` or `e.props.hasSurvey`. Read `runs`, take `activeRun`. Row one from `fit` of: the feature through `flat` in bold, the `running` badge as the pane's title draws it, `joined([agentMins(runTime(run, now)), tokens > 0 && short(tokens) + ' tokens', fixRounds > 0 && 'fix n/3', blockers > 0 && plural(blockers, 'blocker')])`, then the agent words. Rows two and three are `stageBar(run, true, e.props.bodyColumns, { spin: null, time: agentMins, fixRow: false })`, two rows at most. The agent words are built by one new function `agentWords(working: AgentInfo[], now: number): { works: string, waits: string }` that `refreshStatus` also calls, fed with the module's `lastWorking`, so the band makes no call to the agent list.
   - Consumes: `drawing` from step 2, `BAND` and `bandRows` from step 1.
   - Produces: `agentWords`, and the test helper `bandBars(ui)` that returns the width and tone of each bar box.
4. Hide the band while the pane is shown. `paneShown($): Promise<boolean | null | undefined>` returns `null` when a placed pane carries no `isShown`, and `undefined` when the call throws. `paneDrawn` had one caller, `refreshStatus`, so it goes: the hint there reads `!(shown ?? true)`, so it is unchanged. A module variable `paneUp: boolean | null` is set by `notePane` wherever `paneDrawn` was asked, at every five-second poll by a call of its own (`refreshStatus` asks only while a run is live or an agent works, and the totals show when neither is), and to `true` in the `/kitsune` command's hook after its open resolved placed. `notePane` ignores an `undefined` answer, so a thrown read keeps the last known `paneUp` (`/kitsune`'s `true` included), while `paneUp` starts at `null` and the band draws until an answer is known. A change of `paneUp` calls `$.ui.invalidate('ui.render')`. The band passes when `paneUp === true`. Pane reads are numbered (`paneAsked`, `paneFrom`): `notePane` drops an answer asked before a newer one applied, and the `/kitsune` hook takes the newest number. The poll asks about the pane first, in a `try` of its own, so a throw in the run sync, `persistStale`, `syncAgents` or `syncBrain` cannot stop the band from following the pane. A `ui.close` hook, which returns what `next(e)` answers and never keeps the pane open, sets `paneUp` to `false` with the newest number when `e.id` is the Kitsune pane and the answer is no `{ deny }`, so the band is back at once. It has a `.catch` that passes the call on. A pane that goes behind another pane, or becomes shown without `/kitsune`, raises no event that was found, so only those follow the five-second poll. A pane the engine dropped (origin `unload`, for which the opener's hooks do not run) follows the poll as well.
   - Consumes: the band's hook from step 3.
   - Produces: `paneUp`.
5. Show the totals of an ended run. A module variable `bandRun: string` holds `runId` of the latest run `sync` saw live, set beside `lastActive` and reset to `''` at `session.start`. The band, with no live run, looks up the run with that id in `runs`. Row one is as in step 3 with the badge of `kindOf`, the total time, and `tokens not recorded` when the run has no record. For `done` and `merged` with time above zero, row two is `splitBar` and row three the legend in one `line` cut at the width. For `stopped`, rows two and three are `stageBar(run, false, …)`. In the `prompt.submit` hook, after `next`, when the answer has no `drop` and `e.origin.kind` is one of `composer`, `bridge` or `sdk`: start, without awaiting it and with a `.catch(() => undefined)`, a `sync($)` (not a poll, so the prompt adds nothing to the count of unreadable record reads), so a run another session drives that ended within the last five seconds is known as ended, and then, when no run is live, `bandRun = ''` and a redraw. The hook returns the answer of `next(e)` at once: the sync waits on the agent list and the pane list with no limit, as the `tool.run` hook's refresh does. The event is the main conversation's by its type and carries no agent id. It fires at Enter, also for a prompt typed during a turn, so a prompt queued while the run is live clears nothing.
   - Consumes: `drawing`, `kindOf`, `partsOf`, `runTime`, `total`.
   - Produces: `bandRun`.
6. The `tool.run` hook, for every tool: when `asking` holds `e.tool_use_id`, delete it and ask for a redraw and start a status refresh without waiting for it (a `.catch` on it, so its failure is nobody's unhandled rejection), then `return next(e)`. A lost read of the agent list must not hold a call Max allowed. Give it `.catch((_$, e, next) => (next.called ? undefined : next(e)))`, the form of the `tool.call` hook. The types make `next` replay-safe in a `.catch`, so both forms are safe, and this one passes nothing on a second time. The bookkeeping is inside a `try` so a throw there still reaches the one `next(e)`.
   - Consumes: `asking`, `refreshStatus`.
   - Produces: nothing later steps use.
7. Docs and version: `plugin.json`, the README paragraph, and this folder if anything departed.
8. Run everything on both engines: the two `plugin test` commands and both `plugin validate` commands from `AGENTS.md`, then `bash test.sh`.

## Tests

One behaviour per test, expected values as literals, through `$.ui.mount` and the events only.

- R1, R17, R18, R24 to R27: a live review-stage run at 80 columns draws three rows with the literal texts and the bar tones.
- R2, R3, R4: the same state mounted on `desktop`, `vscode` and `mobile` draws no row of the mod.
- R5: `hasSurvey: true` draws none.
- R6, R7, R9, R52: `ui.panes` answering shown, then not shown after a five-second clock step, then placed without `isShown`, then throwing. One more for `/kitsune` hiding it at once and staying hidden when the next pane read throws, one for the placed pane with `isShown: false` while the totals show, with no run live and no agent working, and one for a pane read asked before `/kitsune` that answers late (the numbering). One for the poll's run sync failing, with the band still following the pane.
- R12 to R16: a prompt of Max returns its answer at once while the agent list never answers, and with a half-written record and three polls a prompt of origin `composer` while the totals show leaves the record unchanged (the prompt is no poll).
- R8: the `ui.close` hook, in three tests: the pane closes and the band is back with no clock step, a close of another pane id changes nothing, and a pane read asked before the close that answers "shown" after it leaves the band drawn. The kit cannot raise a person's close, so another plugin's command opens the pane id and closes it (origin `plugin`).
- R10, R11: no state file, and a working agent with no run, draw none.
- R12 to R16, R51: live, then ended, then a dropped prompt, then prompts of origin `task-notification` and `plugin`, then one of origin `composer`, then a second run, then a session start on an ended file. One more: the state file flips to `done` and a prompt of origin `composer` follows before any poll, and the band shows no totals.
- R19 to R23: a record with tokens and without, zero and one fix round, zero and two blockers, no, one and two working agents, and an agent held on a permission request for two seconds.
- R28, R29: a 20 second old run reads `0m`. Two mounts one second apart are deeply equal.
- R30, R31: a feature name with a control character and a 200 character name at 40 columns.
- R32 to R38: one test per ending and one without a record.
- R39 to R41: band, pane and status text on one state.
- R43 to R46: permission request, two seconds, `tool.run`, then the mark is gone in all three. The test kit refuses a call whose request gets no decision and cannot play a person's allow, so the test raises `tool.run` with the held call's id while the request is still open, as the engine does after Max allows. The answer of the hook equals the tool's. A refused state read inside the hook's status refresh still runs the tool once (a test takes one `clock.now` hook, the mock clock's), and so does an agent list that never answers. A tool that throws when it runs is run once and its failure reaches the caller as it is, which reaches the hook's own `.catch`.
- R47: `state.get` throws while the band draws.
- R48, R49: step 8.

Mutations that must each fail a test: the band ignores `surface`. The band ignores `paneUp`. `bandRun` is never cleared. `bandRun` is cleared by every origin. `stageBar` is called with a spinner or with the fix row. Times use `span`. `tool.run` returns without `next`. `agentWords` reads another list than the status line. Pane reads are not numbered (an old answer brings the band back after `/kitsune`, or hides it after a close). The poll asks about the pane after the run sync, outside its own `try`. The `prompt.submit` hook does not read the state first, syncs as a poll, or awaits its clearing. A thrown pane read counts as `null` and overwrites a known `true`. The `ui.close` hook is missing, ignores the pane id, or does not take the newest read number. The `tool.run` catch swallows the failure and answers of its own.

## Review focus

- A run that ends while the pane is shown, then the pane closes: the totals must show, since the run was live in this session.
- Two sessions on one checkout: the band of the session that does not own the run. It follows the state file like the status line does. Check that an ended run it never saw live shows no totals.
- A reload in the middle of a live run: `bandRun` is empty until the next `sync`, which runs at `session.start`. Check that the band is back without a five-second gap.
- A terminal narrower than the step labels: nothing wraps into a fourth row.
- `tool.run` for a call of the main conversation (no agent id) and for a call that never asked: the hook must do nothing but pass.

## Risks

- The test kit cannot mount `AbovePrompt`: step 1 finds it first, and the run stops.
- The move in step 2 changes a pane row: the existing tests are the guard, and they are not edited.
- The live terminal repaints the unchanged band each second: seen only in the live look after the build. If it does, the heartbeat's redraw request is the place to change, in a follow-up.
- An older CLI does not load a mod that names `tool.run`: accepted, see the rulings.
