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
