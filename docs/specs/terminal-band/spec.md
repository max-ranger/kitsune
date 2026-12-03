# Spec: the run in a band above the terminal prompt

Status: approved
Intent: ./intent.md

## Requirements

Words used below. The band is the mod's row group in the engine's `AbovePrompt` site. A run is live while the mod counts it as active, by the same rule the pane and the status line use. The run card is the pane's card of that run.

### Where the band draws

- R1 On the terminal surface, while a run is live, the mod draws the band.
- R2 On the desktop surface the mod draws nothing in the band and returns what the hooks beneath answer.
- R3 On the VS Code surface the mod draws nothing in the band and returns what the hooks beneath answer.
- R4 On the mobile surface the mod draws nothing in the band and returns what the hooks beneath answer.
- R5 While a survey holds the band, the mod draws nothing in it.
- R6 While the Kitsune pane is placed and shown, the mod draws nothing in the band.
- R7 The band leaves at once when `/kitsune` opens the pane, and within five seconds when the pane becomes shown in any other way.
- R8 The band is back at once when the Kitsune pane is closed by Max or by a plugin.
- R52 The band is back within five seconds when the Kitsune pane goes behind another pane, and also when the engine dropped the pane (it closed it with origin `unload`, which raises no `ui.close` for the mod).
- R9 On an engine that cannot say whether the pane is shown, the band draws.

### The toast for a pane left undrawn

- R53 On a session drawn on the terminal alone, while a run is live and the engine leaves the pane undrawn when the mod opens it, the mod shows no toast that the pane waits undrawn.
- R54 On every other set of surfaces, a terminal with another surface attached included, and when the engine's surface list cannot be read, the toast comes as before, once per run.
- R55 On the terminal surface, when agents work and no run is live, the toast comes as before, once per busy stretch.

### When the band draws

- R10 With no live run and no ended run to show, the mod draws nothing in the band.
- R11 Agents that work outside a pipeline run draw no band.
- R12 When a run that was live in this session ends, the band shows that run's totals.
- R13 The totals leave when a prompt is entered that Max wrote (the engine's origin `composer`, `bridge` or `sdk`).
- R51 A prompt of any other origin, such as a task notification, an idle notice, a scheduled trigger or a prompt the mod submits itself (origin `plugin`), leaves the totals where they are.
- R14 A prompt the engine drops leaves the totals where they are.
- R15 A new live run takes the band from the totals of an earlier run.
- R16 A run that had already ended when the session started or the plugin reloaded shows no totals.

### What the band shows for a live run

- R17 The band is at most three rows, at every width and in every state.
- R18 Row one holds the feature name, the badge `running` and the run's time.
- R19 Row one holds the run's tokens once the record has a count above zero, and no token text before that.
- R20 Row one holds `fix n/3` once a fix round ran, and nothing for zero fix rounds.
- R21 Row one holds the blocker count when it is above zero, and nothing for zero.
- R22 Row one says who works, in the status line's words: one working agent as its type and minutes, several as a count, none as nothing.
- R23 Row one says how many agents wait for Max, in the status line's words and in the warning colour, and nothing when none waits.
- R56 Row one names this session's working and waiting agents (R22, R23) only for a run this session owns. For a live run of another session it names none of them.
- R24 Rows two and three are the stage bar of the run card: one column per fixed step of the run (five for a feature, four for a send-back), a label over a bar. The run card's `fix n/3` row under the review step is left out, since row one says it.
- R25 A done step has a check mark, its time and a full bar in the success colour.
- R26 The running step is bold, has its time and a full bar in the claude colour.
- R27 A step still to come is dim, has no time and an empty bar.
- R28 The band has no spinner and no seconds. Every time in it is in whole minutes, and a time under one minute reads `0m`.
- R29 Two draws within the same minute, with no change to the run, the agents or the width, give the same tree.
- R30 The feature name passes the same filter as in the pane before it is drawn.
- R31 Every row is cut at the band's width, never wrapped.

### What the band shows for an ended run

- R32 For a run that ended as `done`, row one holds the feature name, the badge `done`, the run's total time, its tokens, `fix n/3` when a fix round ran and the blocker count when above zero.
- R33 For a `done` run with time above zero, row two is the where-the-time-went bar of the run card: one segment per part that took time, each as wide as its share, in the run card's colours.
- R34 For a `done` run with time above zero, row three names each part with its time, in one row.
- R35 A `done` run whose time is zero shows row one alone.
- R36 A run that is `merged` while its totals show is drawn as a `done` run, with the badge `merged`.
- R37 For a run that ended as `stopped`, row one has the badge `stopped` in the warning tone, and rows two and three are the stage bar with the interrupted step marked as in the run card.
- R38 An ended run without a record says `tokens not recorded` in row one.

### Agreement

- R39 For the same state and the same time, the band's tokens, fix rounds, blockers, step names and step statuses are those of the run card.
- R40 For the same state and the same time, every time in the band that is one minute or more equals the run card's.
- R41 For the same state and the same time, and a run this session owns, the band's words for working and waiting agents are the status line's, once the status line's text is set (R57).
- R57 While a status pane read younger than ten heartbeat ticks is out, a refresh starts no second pane read and sets the status text at once, with the pane state last known, so the status line follows the stage while the pane list does not answer.
- R59 A pane answer sets the status text unless a newer refresh already set it, so an older answer that arrives after a newer one changes no text.
- R58 A pane answer that the numbering drops, because it was asked before `/kitsune`'s own note or before a newer answer, still sets the status text of its refresh, with the pane state known and not its own answer, so the hint that `/kitsune` opens the pane does not come back right after the pane opened and the text still reaches the stage.
- R60 A status pane read asked before a session start sets no status text after it.
- R61 A status pane read still out at a session start does not count as out in the new session, so the new session asks its own.
- R42 The status line entry is unchanged, with the band drawn or not.

### The waits for you mark

- R43 When a call that waited for Max is allowed and starts to run, that call no longer marks its agent as waiting, in the pane, the status line and the band.
- R44 A call that is refused, or ends, clears the mark as before.
- R45 The mod's hook on the start of a call passes the call on unchanged and returns what the tool returned.
- R46 When the hook's own bookkeeping fails, the tool still runs, exactly once.

### Failure and engines

- R47 When the mod cannot read the run state while drawing the band, it draws nothing in the band, and the prompt and the pane are unaffected.
- R48 The mod loads, validates and passes its tests on the terminal CLI 2.1.333 and on the desktop app's engine.
- R49 Every test of the pane that passed before passes unchanged.

### Docs

- R50 The README's paragraph on the mod and the plugin's description name the band. The plugin version is 4.8.0.

## Design

One more `ui.render` hook, on the `AbovePrompt` component. It answers with a column of at most three rows, or passes with `next(e)` when the band has nothing to show. It reads what the pane's hook reads: the runs in the session's state, the feature's record inside them, the module's last known working agents and the wait marks. It makes no call to the agent list of its own.

The pane's drawing helpers (a row of styled parts cut at a width, a bar, the stage bar, the where-the-time-went bar and its legend) move out of the pane's hook so both hooks call the same code. The stage bar takes how a time is written and whether the running step spins: the pane keeps seconds and the spinner, the band asks for whole minutes and no spinner. Moving them changes nothing the pane draws.

Which ended run the band shows is module memory: the id of the latest run seen live since the session started or the plugin reloaded. A prompt of one of the three origins R13 names clears it when no run is live once the prompt's own read of the run state is done. The clearing runs after the prompt's answer is returned. So a prompt entered during a live run also clears that run's totals when the run ends within the moment that read takes (see the rulings). Before it looks for a live run, the mod reads the run state as the poll does, so a run another session drives that ended within the last five seconds counts as ended. The origins are named one by one, so a kind the engine adds later clears nothing. Nothing is added to the session's stored state, so the type contract does not change.

Whether the pane is shown is learned in three ways. The `/kitsune` command's open sets it to shown. The engine's `ui.close` event, which it raises when the pane is closed by Max or a plugin, sets it to not shown at once. For a pane that goes behind another pane, becomes shown without `/kitsune` or is dropped by the engine (origin `unload`, for which the opener's hooks do not run), no event was found, so the mod asks the engine where it already asks (for the status line's hint) and at each five-second poll while a run is live or its totals show. The poll asks only when the engine's surface list holds the terminal, or cannot be read, since no other surface draws a band. A session that never saw a run has no band to hide and asks in no poll. No read of the pane list is awaited, so one that never answers holds neither the poll nor the band. While a status read is out, a refresh sets the status text from the pane state last known and asks no second read for ten heartbeat ticks (R57), and an answer that is the newest to set text is the one that counts (R59). Every read is numbered, and an answer asked before a newer one applied does not change the pane state, but it still sets the status text from the state known (R58). A session start drops every answer asked before it, for the band and for the status text (R60, R61). The answer is kept in module memory, and a change redraws. A placed pane without the shown flag is an answer the engine cannot give: it counts as not shown for the band and still as shown for the status line's hint. A pane list that throws is no answer: the last known value stays, so the one `/kitsune` just set is not undone. Before any answer is known the band draws (R9).

The heartbeat already asks for a redraw once a second while a run is live. The band's tree depends only on values that change with a stage, an agent, a wait mark, the tokens or a minute, so those redraws return the same tree.

A prompt's clearing of the totals clears only the run whose totals showed when the prompt arrived, so a new live run that a sync took in the meantime keeps the band.

When the mod opens the pane on its own and the engine leaves it undrawn, it toasts that `/kitsune` opens it. On a session drawn on the terminal alone the band draws a live run there, so the toast is left out while a run is live (R53). Agents with no run draw no band, so the toast stays then (R55), and so it does on every other set of surfaces (R54), because a phone or an app attached to a terminal session has no band. The mod reads the engine's list of surfaces at the moment it would send the toast, since a session can gain surfaces after it starts, and leaves the toast out only when the list is exactly the terminal. A read that fails keeps the toast.

A `tool.run` hook for every tool notes that the call started, which keeps a later permission request of the same agent for the same tool from being matched to it (the note goes when the call ends), drops the call from the calls that wait for Max, asks for a redraw and starts a status refresh when that changed a mark, and passes on. The refresh is not waited for, so a lost read of the agent list never holds a call Max allowed, and the refresh does not wait on the pane list. The mod's `tool.call` hook already matches every tool, so the engine behaviours a hook turns off for a tool are already off.

## Constraint mapping

| Constraint (from intent) | How the design satisfies it |
|---|---|
| It takes too much room | At most three rows (R17). Nothing without a run (R10, R11). The totals leave at the next prompt (R13). The engine's own collapse key still works. |
| It flickers or redraws | No spinner, whole minutes (R28). Same tree within a minute (R29). |
| It repeats the pane | Hidden while the pane is shown (R6 to R8). Terminal only (R2 to R4). |
| Its numbers disagree | Same functions as the run card and the status line, proven per value (R39 to R41). |
| Both engines | R48. |
| The mod decides no permission | R45, R46. |
| A drawing failure breaks nothing | R47, and the engine skips a hook that throws. |

## Out of scope

- A band in the desktop app, VS Code or mobile.
- The PR number in the band. Max did not pick it.
- A layout of its own for very narrow terminals. Rows are cut at the width, as in the pane.
- Agent cards, the queue, earlier runs and the brain section. They stay in the pane.
- Any change to the status line's text.
- A press or a button in the band.
- The cost of the mod's `tool.call` hook for Code Mode, see the concerns.

## Areas of concern

- The test kit may not mount `AbovePrompt` the way it mounts a pane. Handling: the first build step is one test that mounts it. If it cannot, the run stops with that as the blocker.
- Whether the terminal repaints an unchanged band at each one-second redraw request cannot be told from the tests. Handling: R29 at the test seam, plus a look at the live band in a terminal before the merge.
- A mod that names `tool.run` does not load on a CLI that does not know the event. Max's CLI is 2.1.333, which validates it. Handling: R48, and the ruling names the cost.
- The engine's doc on `tool.call` and `tool.run` says a hook that may match a tool turns off, for that tool, the move to the background, a served call's live output and Code Mode's wait for a stopped result. The mod's `tool.call` hook matches every tool today, so this cost exists before this feature and `tool.run` adds none. Whether it hurts Max's use of Code Mode is not known. Handling: named in the PR, no change here.
- `prompt.submit` may not fire for a mod command such as `/kitsune`. Handling: R7 covers that case by its own rule, so the totals need not leave there.

## Open questions

None.

## Acceptance

The seam for every requirement but R48 and R50 is `claude plugin test claude/plugins/kitsune`: the band is mounted through the test engine's `$.ui.mount` with `component: 'AbovePrompt'`, the pane with `component: 'Pane'`, and the status line is read from the `ui.status` calls.

- R1 to R5, R10, R11: mount the band per surface and state, assert rows or none.
- R6, R7, R9, R52: the test's `ui.panes` answer says shown, not shown, placed without the shown flag, or throws. Advance the mock clock by five seconds for R7 and R52, once during a live run and once while the totals show.
- Pane reads: a pane list that never answers during a live run, and a new agent still reaches row one. A session on the desktop alone makes no pane read in the polls while a run's totals show, and a terminal with a phone attached still follows the pane. A read asked before a session start that answers "shown" after it leaves the band drawn. An agent that leaves the list as ended still reaches Finished in the poll's `syncAgents` while the pane list never answers.
- R57: the pane list never answers from a point on and the stage moves from review to verify at the poll: the status line ends on verify, with the hint of the state last known. Over 60 seconds of the test's clock the pane list is asked at most 18 times, one status read per ten ticks (6) and the band's own poll read every five seconds (12).
- R59: the existing test "a status whose pane answer comes late does not overwrite a newer status" guards the check. A second test releases the first round's answer, which says review, after a newer refresh set verify: no status text changes.
- R58: an agent works, so the status refresh asks the pane list. A "not placed" answer asked before `/kitsune` and released after it leaves the status line without the hint. A status read answered after a pane close took a newer pane number still sets the text of its refresh, with the pane state the close left.
- R60, R61: a status read held across a second session start sets no text when it answers. The second session starts on a half-written state file, so only its agent refresh asks a pane read, and that read is still out when the old one answers. The new session's own read is asked and its answer sets the hint.
- R56: a live run the session does not own and a working agent: row one names no agent, the status line names it.
- R8: close the pane through `ui.close` with no clock step, and the band is back. A close of another pane id changes nothing. A pane read asked before the close and answering "shown" after it leaves the band drawn. The test kit cannot raise a person's close, so another plugin's command opens the pane id and closes it, and the event carries origin `plugin`. The mod does not read the origin.
- R12 to R16, R51: drive a run from live to ended through the state file the test serves, then `prompt.submit` with `drop`, with the origins `task-notification` and `plugin` and with the origin `composer`, then a second run, then a fresh session start on an ended file. One more: the test holds the prompt's clearing at its sync's ask for the agent list, a run goes live and a poll takes it, and the run ends inside the hold, and the band shows that run and later its totals, which stay once the clearing goes on.
- R17 to R31: the tests of R22 and R23 first make the session own the run through a kitsune agent's Agent call (R56). Mount at 40, 80 and 200 columns and assert the row count, the row texts and the bar boxes. R29 compares two mounts one second apart.
- R32 to R38: one test per ending, with and without a record.
- R39 to R41: one test mounts band and pane on the same state and time and compares the values, and compares the agent words with the last `ui.status` text.
- R42: the existing status line tests pass unchanged.
- R43 to R46: raise a permission request, then `tool.run` with the held call's id, and read the pane, the status text and the band. Two calls of one agent to the same tool and target, the first allowed and started, then a request for the second: the mark shows while the second waits and goes when the second starts, while the first still runs. A state read refused inside the hook, an agent list that never answers, and a tool that throws when it runs, each prove R46: the tool ran once and the caller gets its answer or its failure as it is.
- R47: a state read the engine refuses.
- R48: `claude plugin test` and `claude plugin validate` on the terminal CLI and on the desktop app's engine, and `bash test.sh`.
- R49: the pane tests are not edited, apart from a helper both kinds of test share. Two exceptions. The helper `fullPane` got one line, `held.catch(() => undefined)`, so the call it holds does not end as a rejection nothing handled on the desktop engine. The test "a pane the engine leaves undrawn says once per run…" lost its terminal case, since R53 changes what the terminal does there (see the rulings for both).
- R53: the test's `ui.open` answers not placed, the session starts on the terminal, the engine's surface list answers `terminal` alone, and a run is live. After the polls of twenty seconds, no toast, the pane was opened once and the band draws the run.
- R54: the same open and run on the desktop, VS Code and mobile surfaces, each the only surface in the list, give one toast that names `/kitsune` and the reason, once per run. The same on the terminal with the list `terminal` and `mobile` gives one toast. The same with a surface list that throws gives one toast.
- R55: the test "on a session drawn on the terminal alone, a pane the engine leaves undrawn gets one toast while an agent works and no run is live": the surface list answers `terminal` alone, the open answers not placed, an agent works and no run is live. Exactly one toast, as before.
- R50: read the README paragraph and `plugin.json`.
- Live look, outside the test seam: a terminal session in a throwaway repo whose run state file names a running run shows the band, and no band once `/kitsune` opened the pane.
