# Intent: The Kitsune pane is a dashboard

Status: ready
Author: Maximilian Ranger

## Problem

The pane is rows of grey text. Max opened it in the desktop app after the `ledger` run and saw the same text as before the live-agents feature:

- One dim line, "Agents · none working", and nothing about the seven agents that had worked.
- A merged run that showed 2277 minutes, although its stages took under nine hours. The clock never stops.
- No emphasis, no colour, no bars. Of the 17 text elements the pane draws, 14 are dim.

The live-agents spec said what each row holds and never how the pane looks. It also ruled out a list of ended agents. The mod tests draw the pane against a stubbed engine, so nobody saw the real pane before the merge.

In the desktop app the pane also did not open by itself. A probe showed why: the app attaches no drawing surface to a session until Max starts a slash command. Before that the engine refuses every pane open with `no-surface`. Once the app is attached, a pane opened without asking is placed.

## Proposed outcome

- While agents work, Max sees at a glance which stage runs, what each agent is doing right now, how full its context is, and whether one waits for him.
- After a run he sees what it took and where the time went, and the agents that ended stay listed.
- In the desktop app the pane reads as a dashboard: separate sections, emphasis, colour for state, bars for shares.
- The pane stays calm. Only what is live moves.
- A run's time stops when the run ends.
- Max sees the real pane on the branch before he merges.
- The README says what the desktop app needs before it draws, and the pipeline tells Max how to open the pane.

## Affected users & systems

Max, in the desktop app first and in a terminal second. The change reaches the mod's drawing code and its tests, the mod's state contract, the pipeline skill and both READMEs. No other repo is touched and no data leaves the session.

## Constraints

Max named four outcomes as a failure even if every test is green:

- He still has to open a transcript to see what an agent does.
- He misses an agent that waits for him.
- The pane looks like text again in the real app.
- Motion in the pane distracts him while he works.

He also decided:

- The whole pane gets the new form, not only the run and the agents.
- One drawing serves every surface. The desktop app is the reference. There are no vector graphics.
- He checks the look in the desktop app on the branch before the merge.
- The late attach is handled by a hint in the pipeline's first message and by the README.

Standing rules of the mod that stay: the pane makes no model call and writes no file, and the mod decides no permission.

## Open questions

None.
