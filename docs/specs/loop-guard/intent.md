# Intent: A loop guard for subagents

Status: ready
Author: Maximilian Ranger

## Problem

An agent that runs with nobody watching can repeat the same tool call and get the same result each time. The builder's rule that three failed attempts end a step is one sentence in its agent file. Nothing enforces it. A stuck agent uses the run's time and tokens until a turn limit ends it, and the run's report does not say that it happened.

The idea comes from the review of OpenJarvis, whose agents carry a guard that hashes each tool call and blocks a repeat. Kitsune's own rule says gates are hooks, not promises, and this one is still a promise.

## Proposed outcome

A subagent that repeats one call, or a round of two or three calls, three times in a row with the same results has the next repeat denied. The reason tells it how to go on. A main session never notices the guard.

## Affected users & systems

- Every subagent on the machine, in every repo: the pipeline's builder, reviewer, verifier and shipper, the operator, the retro, and the general agents a session spawns. The plugin is read live from the checkout, so the guard is on for all of them once it is merged.
- The plugin: the hook wiring, one new script, one new test file, the test runner, the commands in the agent guide, the hook table in the README.

## Constraints

- It never denies a call in a main session.
- A deny must not stop real work. It fires only on exact repetition, and its reason names a way forward.
- No model call, and no latency a person notices on a tool call.
- No chore for Max: no queue to review, no switch to keep in mind.
- It allows on every error of its own.

## Open questions

None.
