# Intent: the Kitsune pane shows every live agent

Status: ready
Author: Maximilian Ranger

## Problem

Max cannot see what the agents of a session are doing right now. The Kitsune pane was built for this and falls short:

- It shows one working agent. Agents that run in parallel are invisible.
- It shows `kitsune:` agents, and other types only during a pipeline run. An ad-hoc agent outside a run never appears.
- It records agents from the main session's own Agent calls. An agent spawned by another agent never appears.
- It shows the last tool name, not what the agent is working on, and no model, effort or token count per agent.
- It opens by itself only when a pipeline run starts. In every other session Max has to know the `/kitsune` command, and nothing on screen tells him.

The engine already keeps a live list of every agent of the session, with status, a progress summary, model, effort, tokens and parent. The pane ignores it and keeps its own narrower bookkeeping.

## Proposed outcome

With the pane open, Max sees every live agent of the session as a tree, one row each, with what it is doing, its model and effort, its elapsed time and its tokens. A press on a row shows the full summary and offers the agent's transcript. The pane opens by itself when an agent starts, with or without a pipeline. When the pane is closed while agents run, the status line says how to open it.

## Affected users & systems

- Max, in every Claude Code session on his machines, in the terminal and the desktop app.
- The mod of the kitsune plugin: its pane, its status line and its state contract.
- The plugin's README and the repo's README, which describe the pane.
- Not affected: the gates, the brain hooks, the pipeline skill, the run state file and the PR watcher.

## Constraints

- No flicker and no jumping: rows keep their order, and the pane redraws at most once a second while agents run.
- Not too much text: one row per agent, the detail folded.
- No stale or wrong rows: the list comes from the engine at every draw, and the mod keeps no copy of it.
- The pane opens when an agent starts, and Max can always get a closed pane back.
- The feature costs no tokens: it makes no model call.
- The plugin loads live from this checkout, so the mod keeps loading and its tests stay green at every step of the build.
- The mod still decides no permission and submits no prompt because of this feature.

## Open questions

None.
