# Spec: The Kitsune pane is a dashboard

Status: approved
Intent: ./intent.md

## Requirements

Words used below. A run is active as the mod already defines it. A live agent is one the engine reports as pending, running, waiting or idle. An ended agent is one it reports as completed, failed or killed, or one that left its list. The engine's `waiting` means held on the agent's own background work, on a plan's approval or on a child agent. It does not mean that the agent waits for Max, so the pane calls it `held`.

### Header

- R1 The first row shows the plugin icon and the word `running` while a pipeline run is active.
- R2 The word is `working` while no run is active and at least one agent is pending, running or held.
- R3 The word is `idle` in every other case.

### Run card

The run card shows the latest run: the active one, else the one updated last.

Words used below. A feature's passes are its first run and every send-back of it. The record is what the mod keeps about a feature next to its run log: when shaping started, the stage entries of every pass, the tokens and the agents. The session that runs the pipeline writes it, and every session in the repo reads it.

- R4 The title row of an active run shows the feature name with emphasis, a state badge, the run's time, its tokens, its fix rounds as `fix N/3`, its blockers and its PR as `PR <number>`.
- R98 The title row of a run that is not active shows the feature name with emphasis, a state badge, its blockers, its PR and when it ran. Its time, tokens and fix rounds are in the tiles of R22, not in the title row.
- R102 When it ran is the day and the clock time of the start and the clock time of the end, as in `Nov 24 · 13:11 to 16:51`. The start is the start of shaping when the shaping time is above zero, else the start of the first pass the mod knows. The end is the latest end of a stage entry.
- R103 When the end is on another day than the start, both carry their day, as in `Nov 24 13:11 to Nov 25 10:40`.
- R104 Clock times are in the machine's local time.
- R105 A run without a stage entry that ended shows no such times.
- R5 In a title row tokens are left out at zero, fix rounds at zero, blockers at zero, and the PR when the run has none.
- R6 The badge of an active run is `running` in the success colour.
- R7 The badge of a run whose stage is done and that is not merged is `done`.
- R8 The badge of a merged run is `merged` in the merged colour.
- R9 The badge of every other run that is not active is `stopped` in the warning colour.
- R10 A run's time is its shaping time plus the time of the stage entries of every pass of the feature. A running entry counts up to now while the run is active.
- R106 The shaping time is the time from the start of shaping to the start of the first pass. Shaping starts when the feature skill starts in the session that then runs the pipeline.
- R107 A run whose shaping start is not known has a shaping time of zero. This holds for a pipeline started without the feature skill in the same session, for a run whose feature no shaping of the session is for, and for a run without a record.
- R122 A send-back takes no shaping.
- R123 A pipeline the mod itself submitted, from the queue or the watcher, follows the same rule as one Max started: it takes the shaping that is for its feature, and no other.
- R124 A shaping that no run took stays until a first run of a feature it is for starts in that session.
- R125 A run takes a shaping only at the moment its first pass starts, only a shaping that started before that pass, and only one that is for its feature. A shaping that starts while a run is on is not that run's.
- R128 A shaping is for the first feature whose `intent.md`, `spec.md` or `plan.md` the main conversation writes while that shaping is the newest open one. These are the files the feature skill writes. The mod does not guess a shaping's feature from the order of events or from who started a run.
- R132 A later write into another feature's spec folder does not change which feature a shaping is for.
- R133 A write of any other file in a spec folder binds nothing. This holds for `rulings.md`, which the pipeline's own first step writes.
- R134 A write whose path holds `..` binds nothing.
- R129 A feature skill that starts while the open shaping is already for a feature opens a new shaping. The earlier one stays for its feature.
- R130 A feature skill that starts while the open shaping is for no feature yet keeps that shaping and its start.
- R131 A turn that counts for a shaping counts for the newest open one.
- R126 A turn's tokens count for one feature only.
- R127 The main turn in which a pass starts counts for that pass's feature, also while a shaping of another feature is open in the session.
- R108 A pass the record does not hold adds nothing. A send-back of a run from before the record existed counts the send-back alone.
- R11 In a run that is not active an entry without an end adds nothing, so the run's time no longer changes.
- R101 A stage entry whose name is none of build, review, fix, verify and ship adds nothing to the run's time, so the time tile and the time split always agree.
- R12 A time under one minute is shown in seconds.
- R13 A time of zero is not shown.

### Stage bar

- R14 An active run shows a stage bar with one segment per step of its runbook, in the runbook's order.
- R15 A done segment is filled in the success colour and shows the step's name, a check and its time.
- R109 The shape segment's time is the shaping time. With a shaping time of zero it shows no time.
- R16 The running segment of an active run is filled in the highlight colour. Its name has emphasis, its time counts, and it carries a moving mark.
- R17 A segment still to come is empty, its name is dim, and it shows no time.
- R18 The review segment shows `fix N/3` when the run has fix rounds.
- R19 A stopped run shows the stage bar too. A segment whose entry never ended shows a stopped mark and does not move.
- R20 A run that is done or merged shows no stage bar.
- R21 A segment is not pressable.

### Totals and time split

- R22 A run that is not active shows four tiles under its title row: the time, the tokens, the agents and the fix rounds. A tile has a label, a value and, where a requirement below gives one, a second line.
- R110 The time tile shows the run's time. Its label is `Start to PR` for a run with a shaping time above zero and a PR, whose first known pass is a first run.
- R111 Its label is `Start to stop` for a run with a shaping time above zero and no PR, whose first known pass is a first run.
- R135 Its label is `Pipeline` for a run with a shaping time of zero whose first known pass is a first run, with or without a PR. This holds for a run without a record, for a pipeline started without the feature skill in the same session, and for a record whose shaping start is not before its first pass. The time is then the pipeline's alone, and the label says so.
- R112 Its label is `Send-back` when the first pass the mod knows is a send-back, with or without a PR.
- R113 The time tile's second line is `pipeline <time>`, the run's time without the shaping time, when the shaping time is above zero. With a shaping time of zero it has no second line.
- R114 The tokens tile shows every token the feature used: input, output, cache read and cache write of every turn of the main conversation and of its agents, from the start of shaping to the end of the turn in which the run ended, in the session that ran it, added over all passes.
- R115 The tokens tile's second line is `<count> new, rest cached`, the count being input plus output, when cached tokens were counted. Without cached tokens it has no second line.
- R116 A token count is written short: as it is under 1,000, in thousands as `640K` under one million, with one decimal as `1.2M` under ten million, and in whole millions as `98M` from there. This holds for the tiles, the title row of an active run and the rows of earlier runs.
- R117 The agents tile shows how many agents worked for the feature from the start of shaping to the end of the run, over all passes. An agent counts once.
- R118 The agents tile's second line is `N shaping, M pipeline` when both counts are above zero. Otherwise it has no second line.
- R119 The fix rounds tile shows the number of fix rounds, and its second line is `the limit is 3`. It always shows.
- R23 A run without a record shows `not recorded` as the value of the tokens tile and of the agents tile, and neither has a second line. A run with a record shows its counts, a zero included.
- R120 Every session on the same checkout shows the same time, tokens and agents for a run as the session that ran it, also after that session ended.
- R24 A run that is done or merged shows where the time went: one bar divided into parts, each part as wide as its share of the run's time, and a legend with each part's name and time. The parts are shape, build, review, fix, verify and ship, in this order. Shape is the shaping time. Every other part is the time of the stage entries of that name over all passes.
- R121 A legend entry of a part with more than one stage entry adds how many: `in N rounds` for fix and `in N passes` for every other part, as in `review 41m in 4 passes`. With one entry it adds nothing.
- R25 A part without time has no place in that bar and no entry in the legend.
- R26 A stopped run shows no time split.
- R27 An active run shows neither tiles nor a time split.

### Working now

- R28 The section `Working now` shows every live agent as a card. Its title counts the agents that are pending, running or held.
- R29 An agent that another agent spawned sits inside that agent's card, indented. Siblings keep their start order.
- R30 A card's first row shows a status mark, the agent's type with emphasis, the step name for an agent of the active run, the model alias and effort, and the elapsed time. A value the engine does not report is left out.
- R31 The second row is the action line: the tool and the target of the agent's latest tool call, known from the moment the call starts. For Bash the target is the command, cut at 80 characters. For a call with a file path it is the path. For a call with a search pattern it is the pattern. For every other call the line is the tool's name alone.
- R32 Before an agent's first tool call the card has no action line.
- R33 A card shows the first line of the agent's progress summary when it has one.
- R34 When the engine reports the agent's context size and its tokens are above zero, the card shows a bar filled to the share of the context in use, with the tokens and the percentage as text.
- R35 From 80 percent the bar is in the warning colour.
- R36 With tokens above zero and no context size the card shows the tokens as text and no bar.
- R37 With tokens at zero the card shows neither.
- R38 A running agent's mark is in the success colour and moves once a second.
- R39 A pending agent's mark is still, the card says `pending`, and the card is dim.
- R40 A held agent's mark is still and the card says `held`. The card is not dim.
- R41 An idle agent's mark is still, the card says `idle`, and the card is dim.
- R42 An agent with a tool call that has waited for Max's answer to a permission request for two seconds or more shows `waits for you`, and its card has a border in the warning colour. The mark goes when the call is refused or ends, or when a hook answers the request.
- R43 A permission request that is answered within two seconds marks nothing.
- R100 An ask that a classifier or a rule settles without Max marks nothing, however long it takes.
- R44 While at least one agent waits for Max, the section title adds how many, as in `Working now · 3 · 1 waits for you`.
- R45 While no agent waits for Max the title adds nothing.
- R46 At most 12 cards show. Then one line says how many more there are and how many of those wait for Max.
- R47 A press on a card's first row unfolds the card into the progress summary cut to 6 lines, the task when it says more than the summary, the folder when it is not the session's, and a button that puts the agent's transcript in the main view. A second press folds it.
- R48 While that transcript is in the main view, the button goes back to the main conversation.
- R49 A switch the engine refuses is a toast, and the pane stays as it is.
- R50 When the engine cannot give its agent list, the section shows `Agents · list unavailable` and no card.
- R51 With no live agent the section is absent.

### Status line

- R52 While at least one agent waits for Max, the status line adds `N waits for you`, or `N wait for you` for more than one.
- R53 While no agent waits for Max the status line is as it was.

### Finished

- R54 The section `Finished` lists the agents of this session that ended, newest first, one row each: a result mark, the type, the model alias, the step name for an agent of a run, the time it ran and the tokens it had used when last seen.
- R55 A completed agent's mark is a check in the success colour.
- R56 A failed agent's mark is a cross in the error colour, and the row says `failed`.
- R57 A killed agent's mark is in the warning colour, and the row says `stopped`.
- R99 An ended agent's result comes from the first of these that gives one: the ended status in the engine's list, the end of the agent's turn as the engine reports it, and the result of the Agent call that started it.
- R58 An ended agent that none of these gave a result for has a neutral mark.
- R59 At most 8 rows show. Then one line says how many earlier ones there are.
- R60 The session keeps the 30 newest ended agents.
- R61 An ended agent that works again under the same id leaves the list and is a card again.
- R62 The section is absent while no agent has ended in the session.
- R63 A finished row is not pressable.
- R64 The section stays when the engine cannot give its agent list.

### Denials

- R65 While the active run has denials, a box titled `Denials` with a border in the error colour shows its last five, one line each: the tool, the target and the reason.
- R66 An active run without a denial has no such box.
- R67 A run that is not active has no such box.

### Earlier runs, queue and the empty pane

- R68 Up to five earlier runs are listed under the title `Earlier runs`, one row each: the feature, the state word of R6 to R9, the time by R10 and R11, the tokens by R114 when above zero, and the PR as `PR <number>`. A row of a run without a record shows no tokens.
- R69 Without an earlier run the section is absent.
- R70 The queue is one row titled `Queue` with the queued features in order.
- R71 With an empty queue the row is absent.
- R72 With no run in the session and no agent, live or ended, the pane shows the hint that names `/kitsune:feature`, `/kitsune:pipeline` and `/kitsune:queue`.

### Brain

- R73 The section `Brain` shows the notes per space, the last retain with its age, facts, ops and errors, and the last five writes with age, op and path.
- R74 An error count above zero is in the error colour.
- R75 An error count of zero has no colour of its own.
- R76 Without brain state the section says `No brain state yet`.

### Form

- R77 The run, `Working now`, `Finished`, `Denials`, the earlier runs with the queue, and `Brain` are each a box of their own with a border or a background, and each has a title row.
- R78 The feature name in the run card, the agent type on a card that is not dim, and every section title are drawn with emphasis.
- R79 Only these are dim: steps to come, pending and idle agents, hints, ages, and the rows of earlier runs. A dim row has no emphasis.
- R80 No text in the first row or the action line of a running, held or waiting agent is dim.
- R81 State colours are the theme's named colours for success, warning, error and merged, and its highlight colour. The mod sets no literal colour value.
- R82 The context share, the stage bar and the time split are bars made of boxes with a background, the filled part as wide as the share. None is built from text characters.
- R83 Every text is cut at the width of the box it sits in. Nothing wraps, and nothing runs past the pane's edge.
- R84 Tiles that do not fit in one row continue in the next.
- R85 Text that comes from a model or from a tool's input passes the mod's existing filter for drawn text before it is drawn. This covers the action line, the summary, the task, the folder and the denials.

### Motion

- R86 While an agent works or a run is active, the pane redraws once a second.
- R87 Between two redraws in which no run changed and no agent started, ended, changed status, or began or stopped waiting for Max, only elapsed times and the moving marks differ. No element is added, removed or reordered.
- R88 The moving marks are those of running agents and of the running stage. Nothing else moves, and nothing blinks.
- R89 With nothing working and no run active, no timer redraws the pane.

### Surfaces

- R90 The pane is one drawing for every surface.
- R91 In the desktop app the engine accepts the drawing as it is.
- R92 In a terminal the engine accepts the same drawing, and it shows the same sections and content.
- R93 In VS Code and the mobile app nothing is drawn differently, and the icon rule per surface stays as it is.

### Late attach and docs

- R94 The plugin's README and the repo's README say that the desktop app draws nothing of the mod until a slash command was started in the session, and that `/kitsune` opens the pane.
- R95 Both READMEs describe the pane's sections as this spec defines them.
- R96 The pipeline skill tells the orchestrator to say in its first message of a run, in one line, that `/kitsune` shows the agents.
- R97 The pipeline skill tells it to say the same line in the first message of a send-back.

## Design

One drawing, built from the engine's box, text and button elements. The desktop app is the reference. A terminal draws the same tree in character cells.

Two limits of the engine shape the drawing:

- A bar is a box with a background inside a box, the inner one as wide as the share. The engine's progress element always draws a label and has no segments, and the test kit hands it back as plain boxes and text, so no test could assert one.
- A button takes only text. A card is therefore a box whose first row is the button, and the rows under it are text.

Layout, top to bottom. The sketch shows order and grouping, not exact characters.

```
[icon] running

+- ledger  [running]            1h12m · 610K tokens · fix 0/3 -+
|  shape ✔     build 1h04m     review     verify     ship      |
|  [filled]    [moving fill]   [empty]    [empty]    [empty]    |
+---------------------------------------------------------------+

+- Working now · 3 · 1 waits for you ---------------------------+
|  +- ● builder · build     opus · high                  12m -+ |
|  |  Edit src/backend/Ledger/LedgerEntry.cs                  | |
|  |  [bar 48%]  96k · 48% of context                         | |
|  |    +- ● Explore        haiku                       40s -+ | |
|  |    |  Grep ClubSeeding                                   | | |
|  +----------------------------------------------------------+ |
|  +- ! general-purpose     sonnet    waits for you       2m -+ |
|  |  Bash dotnet ef migrations add Ledger                    | |
|  +----------------------------------------------------------+ |
+---------------------------------------------------------------+

+- Finished · 3 ------------------------------------------------+
|  ✔ builder · opus · build                        18m · 210k   |
|  ✘ Explore · haiku · failed                       20s · 3k    |
+---------------------------------------------------------------+

Denials, Earlier runs with the queue, Brain: one box each.
```

After a run that is done or merged, the run card changes to:

```
+- account-data  [done]  PR 144          Nov 24 · 13:11 to 16:51 -+
|  [Start to PR   ] [Tokens              ] [Agents            ] [Fix rounds    ]
|  [3h 39m        ] [98M                 ] [17                ] [3             ]
|  [pipeline 1h44m] [640K new, rest cached] [2 shaping, 15 pipeline] [the limit is 3]
|  Where the time went
|  [shape 53% | build 11% | review 19% | fix 14% | verify 3% | ship 1%]
|  shape 1h 56m   build 24m   review 41m in 4 passes   fix 30m in 3 rounds   verify 7m   ship 2m
+------------------------------------------------------------------+
```

The numbers are those of a real run, read from its session's transcript. Max approved this card as a drawn proposal on 2026-11-25, after the first build showed 1h 44m and no tokens for it.

Data:

- The record is one JSON file per feature next to the run log, under the repo's git common dir. It holds the start of shaping, the stage entries of every pass, the token counts by kind, and the agents with the part they worked in. The session that claimed the pass under way writes it from the mod's hooks, whole, whenever one of these changes. It stops writing when the state file moves to a pass it did not claim. It never writes over a record on disk that holds a pass it does not have, and a claim that finds the record unreadable, with no copy of its own, does not take the writing, so the next claim reads it again. A record that the timer's poll finds unreadable more than three times in a row counts as none, so a claim then writes over it. No other read counts: not a claim's, a write's, a turn end's, a tool call's or a session start's. A write skipped for an unreadable file is tried again on the poll, for the run the state file names. So is a write that failed. A run the state file no longer names waits for the next change. When that run's file stays unreadable, the next change skips it again, and no poll counts toward its cap. Every session reads it when it reads the run's state file. A new owner, as in a send-back run from another session, reads the record first and adds to it.
- The run's time and each part's time come from the record's passes, and from the state file's stage entries for the pass under way. Without a record they come from the state file alone.
- The start of shaping is the moment the feature skill starts in a session: a typed `/kitsune:feature` that entered, or the model's Skill call for it. The mod keeps the open shapings in session state, each with its start, its tokens, its agents and the one feature it is for, or none. A shaping learns its feature from the main conversation's own write of `intent.md`, `spec.md` or `plan.md` in `docs/specs/<feature>/`, the files the feature skill writes (R128, R132 to R134). A run takes the shapings that are for its feature and they leave the state. Two shapings are for one feature when the feature skill ran twice for it. With more than one, the record has the earliest start and the sum of their tokens and agents.
- Tokens are counted at the end of every turn, of the main conversation and of each agent, with the four kinds the engine reports. A turn counts for what was on at its start: the run this session runs, else the newest open shaping (R131). The main turn under way when the feature skill starts counts for the shaping, since the skill asks its rounds inside it (R114). The main turn in which a pass starts counts for that pass's run (R127). A main turn the mod submitted, and every turn that starts while it is under way, counts for no shaping.
- The mod keeps no record of which features it started. Its own main turn, owed or under way, is kept in session state, so that a turn the mod submitted counts for no shaping, also after a reload.
- A card's action line needs the latest tool call per agent: its tool and its target. The mod already sees every tool call with the agent's id before the call runs. It derives the target there and keeps the latest one per live agent in module memory. Today it derives a target only for a call that was refused or failed, for the run log.
- The finished list is new session state: the 30 newest ended agents with type, model, step, start, end, result and the tokens last seen. A run's own record of its agents stays as it is.
- Whether an agent waits for Max comes from the engine's permission request to a person, which names the agent but not the call. The mod ties it to the agent's call under way with that tool and target. It ends at once when a hook beneath answers the request with a decision, and otherwise when the mod's own tool call hook sees that call return. A call Max approved keeps the mark until the tool ends. The event that fires when an approved call starts, `tool.run`, is in the desktop app's engine 2.1.330 and not in the terminal CLI 2.1.312, and a mod that names it does not load there (see rulings.md). The mod only observes: it passes on what the hooks beneath it answer, unchanged, on every path.
- Step rows are no longer pressable, so the stored fold state keeps only agent keys. Stored step keys from an older version are ignored.

Boundaries that stay: the pane makes no model call, drawing it writes no file, and the mod decides no permission. The record is written by the mod's hooks, as the run log is.

## Constraint mapping

| Constraint (from intent) | How the design satisfies it |
|---|---|
| Max must not need a transcript to see what an agent does | R31 to R33: every card says the latest tool and its target, and the first line of the progress summary |
| Max must not miss an agent that waits for him | R42 to R46 and R100 mark the card, count it in the title and in the line for hidden cards, and keep an ask nobody put to him from marking anything. R52 puts it in the status line, which shows while the pane is closed |
| The pane must not look like text again | R77 to R82: boxes with titles, emphasis, named colours, bar elements, and a short list of what may be dim. Max looks at the real pane before the merge |
| Motion must not distract | R86 to R89: one redraw a second, only times and the marks of what runs change, nothing blinks |
| Whole pane | R65 to R76 give the denials, the earlier runs, the queue and the brain the same form |
| One drawing, app first, no vector graphics | R90 to R93. The design uses only elements every surface has |
| Max checks the look before the merge | Acceptance: the look check is listed as open in the PR with its steps |
| Late attach: hint and README | R94 to R97 |
| No model call, no file, no permission decision | Design: data comes from state, module memory, the engine's own events and the record. Drawing writes nothing. The record is written by the hooks that already write the run log. The permission observer passes the verdict on unchanged |
| What the pane says about a run is true (Max, 2026-11-25) | R10, R102 to R135 and R23: the time includes shaping and every pass, tokens include the cache, both come from a record every session reads, and a run without one says `not recorded` |

## Out of scope

- Vector graphics: a token sparkline per agent and a timeline of the run.
- The small widget form of the desktop app. This app build opens a pane asked for as a widget as a normal docked pane.
- Making the desktop app attach by itself. Only the app can do that.
- A band above the prompt.
- Agents of other sessions, and agents a workflow runs.
- Stopping or messaging an agent from the pane.
- Cost in money.
- A design of its own for the terminal.
- Opening the transcript of an ended agent.
- A record for runs from before the record existed. They show `not recorded`.
- Time across features, such as a day's work. The pane counts a feature, not a day.
- Listing earlier runs from the records of other sessions. The list stays this session's.
- Shaping in one session and the pipeline in another. Such a run has no shaping time.
- A shaping whose files are not written by the main conversation with the file tools, such as one written through a shell command or by an agent. Such a shaping is for no feature and no run takes it.
- Clearing `waits for you` at the moment an approved call starts. It needs the `tool.run` event, which the terminal CLI 2.1.312 does not know. Until every engine in use knows it, an approved call keeps its mark until the tool ends.

## Areas of concern

- The engine skips the whole pane when a surface refuses one prop of the drawing. The mod tests draw on the terminal and the desktop surface through the engine, which checks the tree. The look check on the branch is the last guard.
- R42 depends on the engine telling a mod that a person is asked about a tool call of a given agent. The engine's types say it does: the permission request to a person is an event of its own and carries the agent's id. No real session has confirmed it. If a real call shows otherwise, the builder records a blocker, builds the rest, and the PR names R42 to R46, R52 and R100 as not met.
- A permission request can be answered by a hook within a moment. R43 keeps such a request from flashing a mark. Two seconds is a guess and may need tuning after real use.
- Two parallel calls of one agent can both wait for Max. The record of who waits is kept per call, so the end of one does not clear the other.
- The tokens of an ended agent are the last reading before it ended, so they can be slightly low.
- A large share of the existing mod tests assert today's text rows. They change with the drawing. A test that only loses its old wording is rewritten for the new form, not deleted.
- How long the engine keeps an ended agent in its list is not measured. The finished list therefore relies on the mod's own record.
- The record has one writer at a time, the session that owns the run. Two sessions that run the same feature in one repo at once would overwrite each other. The load is one session per repo, so nothing guards it.
- The shaping time is wall time. It includes the time Max takes to answer, which is what `Start to PR` says.
- A record that cannot be read counts as no record, so the tiles say `not recorded` and nothing fails.
- Two engines are in use, the terminal CLI and the desktop app's own. The first build was verified on the CLI only, and one test timed out on the app's engine. The mod tests and the validation run on both.

## Open questions

None.

## Acceptance

One seam proves the drawing: `claude plugin test claude/plugins/kitsune`. The tests start a session on the terminal and on the desktop surface, draw the pane through the engine, and assert the tree: element types, props and text.

- R1 to R27, R98, R101, R65 to R76: draw runs in each state (active, done, merged, stopped) and assert the header word, the badge, the title row, the times, the stage bar, the tiles, the time split and the other boxes.
- R102 to R135 and R23: run a shaping and a pipeline through the mod's hooks in one session, with turns that report all four kinds of tokens, and assert the card. Then start a second session on the same repo folder and assert the same card there. Draw a run with a state file and no record and assert `not recorded`. Run a send-back and assert that the first pass still counts.
- The mod tests pass and the validation shows no type warning on both engines in use: the terminal CLI and the desktop app's engine.
- R28 to R51, R54 to R64, R99, R100: stub the engine's agent list with agents in each status and assert cards, rows, counts and caps. The clock stub proves the two seconds of R42 and R43.
- R52, R53: assert the status line text.
- R77 to R85: walk the whole tree and assert the boxes and titles, where emphasis and dim sit, that every colour is a named theme colour, that each bar is a box with a background inside a box, and that no text is longer than its box. Hostile text in a tool's input and in a summary is drawn filtered.
- R86 to R89: draw twice one second apart with unchanged data and compare the trees. Count draws with nothing working.
- R90 to R92: every drawing test runs on the terminal and the desktop surface. The engine refuses a tree the surface does not accept, so a passing draw proves R91 and R92.
- R93: the test kit mounts no VS Code or mobile surface. The reviewer reads that the drawing branches on the surface only for the icon.
- R94 to R97: read the two READMEs and the pipeline skill. R96 and R97 are proven by the skill's text, since what the orchestrator then says is a model's output.
- `bash test.sh` exits 0.

The real look is not provable by the pipeline. Max proves it in the desktop app on the branch before he merges: switch the kitsune checkout to `feat/pane-dashboard`, open a new session, start a slash command, type `/kitsune`, and start two or three agents. The verifier lists this under what it did not verify, and the PR repeats the steps.
