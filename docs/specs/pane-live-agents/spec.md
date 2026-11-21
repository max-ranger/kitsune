# Spec: the Kitsune pane shows every live agent

Status: approved
Intent: ./intent.md

## Terms

- **Live agent**: an agent the engine's agent list reports with the status pending, running, waiting or idle.
- **Ended agent**: one the list reports as completed, failed or killed, or no longer reports.
- **Working agent**: a live agent that is pending, running or waiting. An idle agent is live and not working.
- **Busy**: the session has at least one working agent. An idle teammate alone does not make it busy.
- **Drawn**: the pane is open and the engine draws it. A pane Max closed, or one that waits because the terminal is too narrow, is not drawn.

## Requirements

### The Agents section

- R1 The pane has an Agents section that lists every live agent of the session, whatever its type, with or without a pipeline run.
- R2 An ended agent is not listed in the Agents section.
- R3 An agent spawned by another listed agent is drawn under that agent, indented one level per depth.
- R4 An agent whose parent is not listed is drawn at the top level.
- R5 Agents of one parent are ordered by start time, oldest first. A row keeps its place for as long as its agent is live.
- R6 Each agent has exactly one row when folded. The row holds, in this order: a status mark, the agent type, the model and effort, the elapsed time, the tokens used with the share of its context window, the last tool it called and the first line of its progress summary.
- R7 A value the engine does not report for an agent is left out of its row, and the row still draws.
- R8 A row longer than the pane is wide is cut at the pane's edge, never wrapped.
- R9 The status mark of a running agent moves once a second. The marks of pending, waiting and idle agents do not move.
- R10 An agent that belongs to the session's active pipeline run names its pipeline step in its row.
- R11 The section starts with a header line that names the count of working agents. With no working agent the header says so, dimmed, and stays in place.
- R12 At most 12 agent rows are drawn. Further agents are one line that names how many more there are.
- R13 When the engine's agent list cannot be read, the section shows its header only, and the rest of the pane draws as before.

### Detail and transcript

- R14 A press on an agent row unfolds it, and a second press folds it. Every row starts folded.
- R15 An unfolded row shows the agent's progress summary, cut to 6 lines, its task description when that differs from the summary, and its working directory when that differs from the session's.
- R16 An unfolded row has a button that puts the agent's transcript in the main view.
- R17 When the engine refuses to show the transcript, a toast names the reason and the view stays as it is.
- R18 While an agent's transcript is in the main view, that agent's button returns to the main conversation instead.

### One place per fact

- R19 The box under the runbook no longer shows a working agent or an orchestrator line. A running agent appears in the Agents section only.
- R20 The box shows the active run's last five denials, and is absent when there is no active run or the run has no denial.
- R21 The step rows of the runbook list the agents of each step with type, model, time, last tool and final status, as before this change.

### Redraws

- R22 While the session is busy, the pane redraws once a second.
- R23 A tool call of an agent causes no redraw of its own.
- R24 While the session is not busy and no pipeline run is active, no timer redraws the pane.

### Opening the pane

- R25 When an agent starts while the session was not busy, the pane opens itself, with or without a pipeline run.
- R26 Within one pipeline run the pane opens itself once. A pane Max closed during the run is not opened again by a later agent of that run.
- R27 The pane never takes the keyboard when it opens itself.
- R28 When the engine does not draw a pane the mod opened unasked, one toast says that `/kitsune` opens it. The toast is not repeated while the session stays busy.
- R29 `/kitsune` opens the pane at any time, as before.

### Status line

- R30 While exactly one agent is working, the status line names its type and its elapsed time in whole minutes. While several are working, it names their count.
- R31 While a pipeline run is active, the status line starts with the feature and the stage, as before.
- R32 While the session is busy or a run is active, and the pane is not drawn, the status line ends with the hint that `/kitsune` opens the pane.
- R33 With no working agent and no active run, the status line is cleared.
- R34 The status line is set only when its text changes.

### Limits

- R35 The feature makes no model call and writes no file.
- R36 Every requirement above holds on the terminal surface and on the desktop surface.

## Design

The engine's agent list is the one source of the Agents section. The pane's draw reads it each time, filters the live agents, builds the tree from each agent's parent and draws one row per agent. The mod copies none of it into session state, and decides who is live or working from the list alone.

The mod's memory keeps three things for the life of the loaded module. It keeps the last tool each agent called, taken from the tool calls the mod already hears. It keeps the status each agent had when the list was last read, so an idle agent that wakes is not taken for a new start. And it keeps whether the current busy stretch opened the pane itself. None of it is in session state. After a reload all three are blank until the next event or the next read of the list.

The section sits where the box's agent line sat, between the runbook and the denials. Its header is always there, so the rows below it move only when an agent starts or ends.

The second, older record of "the one working agent" goes. The status line and the pane both read the list. The runbook's own history of which agent ran in which step stays, because the engine drops ended agents and the runbook must still show them. That history takes an agent's last tool once, when the agent ends, so a tool call no longer writes state and no longer redraws the pane.

A pipeline agent is tied to its step from its start, whether the engine runs it in the foreground or the background: the mod takes the agent's id when the engine reports the spawn, not when the Agent call returns. So R10 and R21 hold for both.

The heartbeat that redraws once a second runs while the session is busy or a run is active. The turn starts and turn ends of agents, the Agent tool calls and the existing five-second poll read the list and start or stop it. Each of its ticks reads the list again before it redraws, so with no active run it stops at the first tick that finds no working agent. While the list still calls an agent working after its turn ended, the pane and the status line count it as working. It leaves at the first tick after the list stops doing so, within one second.

The pane opens itself on the change from not busy to busy. During an active pipeline run the existing rule stays in force: one open per run.

Model names are shown by family alias (opus, sonnet, haiku, fable) when the engine's model id holds one, else as the id. In the pane, elapsed time is in seconds below one minute and in minutes above. The status line counts in whole minutes only, so its text changes at most once a minute.

## Constraint mapping

| Constraint (from intent) | How the design satisfies it |
|---|---|
| No flicker, no jumping | Fixed order by parent and start time (R5), a header that stays (R11), one redraw a second (R22), no redraw per tool call (R23) |
| Not too much text | One row per agent (R6), cut at the edge (R8), detail folded (R14), 12 rows at most (R12) |
| No stale or wrong rows | The engine's list is read at every draw, ended agents leave at once (R2), nothing is copied into session state |
| The pane opens, and a closed one comes back | Opens when an agent starts (R25), `/kitsune` (R29), the status hint (R32) |
| No token cost | No model call, no file (R35). The progress summary is the engine's own |
| The mod keeps loading during the build | Each plan step ends with the plugin validation and the mod tests green |
| No permission decided, no prompt submitted | The feature adds a draw, a status text, an unasked open without focus (R27) and a view switch on Max's own press (R16) |

## Out of scope

- Agents of other sessions on the machine. A later feature may add them.
- Agents a workflow runs. The engine's agent list does not hold them.
- A band above the prompt and extra text on the app's own agent rows. Max chose the pane alone.
- A list of ended agents in the Agents section. Pipeline agents stay in the runbook's step rows.
- Stopping or messaging an agent from the pane.
- Cost in money per agent.

## Areas of concern

- The engine may not draw an unasked pane on a narrow terminal. Handling: the toast (R28) and the status hint (R32).
- An older Claude Code on another machine may lack the agent list. Handling: R13.
- A teammate that runs in a terminal pane of its own reports no model and no tokens. Handling: R7.
- A progress summary is model text of any length. Handling: one line in the row, 6 lines unfolded, cut at the edge.
- A parent id that names the agent itself or an unknown agent. Handling: R4, and the tree is built without recursion on unknown ids.
- The plugin is live from this checkout during the build. Handling: validation and tests after every step.

## Open questions

None.

## Acceptance

One seam proves every requirement: the mod tests, run by `claude plugin test claude/plugins/kitsune`, which mount the pane on the terminal and desktop surfaces against an engine whose agent list, pane list, open, view, status line and clock the test answers.

- R1 to R13: mount the pane with a stubbed agent list and read the rows.
- R14 to R18: press rows and buttons on the mounted pane, with the view call answered or refused by the test.
- R19 to R21: mount during a run with denials and with agents, and read the box and the step rows.
- R22 to R24: advance the mocked clock and count the draws, and raise an agent's tool call and count again.
- R25 to R29: raise agent starts and ends, and read the open calls, their arguments and the toasts.
- R30 to R34: read the status line calls.
- R35: the test counts the model and file-write calls, and none arrives.
- R36: every test body loops over both surfaces.

Also green: `claude plugin validate claude/plugins/kitsune` and `bash test.sh`.

Not provable at this seam: the look of the pane in the real desktop app with real agents. Max checks that after the merge.
