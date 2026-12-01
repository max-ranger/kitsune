# Intent: the run in a band above the terminal prompt

Status: ready
Author: Maximilian Ranger

## Problem

Max wants to work in the terminal again. The Kitsune pane draws there, but the engine opens it unasked only from 144 terminal columns (110 once Max opened it before), and it takes half the screen. In a normal terminal window a pipeline run is one line of text in the status line: feature, stage and the working agent. The stage bar, the run's time and tokens, the fix rounds and the bar that says where the time went are only in the pane.

A second gap is in every surface: an agent keeps its `waits for you` mark after Max approved the call, until the tool ends. Clearing it at the start of the call needs the engine's `tool.run` event. The terminal CLI did not know that event before 2.1.333, and a mod that names an unknown event does not load.

## Proposed outcome

While a pipeline runs, a terminal session shows the run in at most three rows above the prompt, at any width and with the pane closed: the feature, the run's time, tokens, fix rounds and blockers, who works and who waits for Max, and the stage bar. When the run ends the rows show its totals and where the time went, until Max enters his next prompt. The `waits for you` mark goes the moment an approved call starts to run.

## Affected users & systems

Max, in terminal sessions of Claude Code on his machine. The Kitsune mod (`claude/plugins/kitsune/hooks/register.tsx`) and its tests. The desktop app keeps the pane as its dashboard and gets no band. The `waits for you` change reaches the pane and the status line on every surface.

## Constraints

Max named all four as a failure even if the band works:

- It takes too much room.
- It flickers or redraws.
- It repeats the pane.
- Its numbers disagree with the pane or the status line.

From the repo:

- The mod loads and its tests pass on both engines, the terminal CLI and the desktop app's own.
- The mod decides no permission and never changes a tool call.
- A failure in the mod's drawing never breaks the prompt or the pane.

## Open questions

None.
