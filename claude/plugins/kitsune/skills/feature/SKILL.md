---
name: feature
description: Use when Max describes something to build that is bigger than half a day and no spec exists yet. "/kitsune:feature", "I want to build", "new feature", "let's do X", "add a view, screen or flow", or a vague ask that would otherwise go straight to code. One conversation, one approval, then intent, spec, plan and rulings are written together. Not for fixes or chores (just do them). Not when docs/specs/<feature>/spec.md is already approved (plan or build from it).
---

# Feature

One shaping conversation replaces `intent`, `spec` and plan mode as the entry point. Max says what he wants. This skill finds out what it has to know, asks the decisions in one round, and on "go" writes the files and hands them to the pipeline. Before "go" nothing is written. After "go" nothing is asked, and the next thing Max sees is the PR.

The failure this skill exists to remove is five stops before the first line of code. A question per turn is that failure in a new coat.

## Process

0. Size gate. Fixes, chores and changes under half a day get no files: say so in one line and do the work. If `docs/specs/<feature>/intent.md` or `spec.md` already exists, continue from the first missing or unapproved file and never redo an approved one.
1. Read before asking: `AGENTS.md`, the brain's project note and the decisions that touch the area (`bm tool search "<words>" --project brain`), and the code the change reaches. Trace the real flow and list what the change must touch: callers, tests, fixtures, config, exports. Anything that can be looked up is looked up, in the repo, its docs, the brain or the web. Max is asked only for decisions.
2. State the hypothesis in one sentence with a confidence number. Below about 70 percent, add what is missing.
3. Ask the whole frontier in one round, as option pick boxes through the AskUserQuestion tool, never as questions in chat text. Order it by damage: the premise first (does this need to exist, and is the problem what Max thinks it is), then every hard-to-reverse choice (stack, data model, hosting, identity, public contracts) with its door and blast radius, then scope, then detail. Include once: what would make this a failure even if it technically works, and what would make Max wince if it were built wrong. Per question: a header of at most twelve characters, the question in one sentence (door and blast radius included where the choice is hard to reverse), two to four options with the recommended one first and marked `(Recommended)`, and in each option's description what it costs if it is the wrong pick. Multi-select where the answers are not exclusive. The tool adds "Other" for a free answer, so no option for it. The tool takes four questions per call, so a round of five to eight is two calls in the same turn, the premise and the one-way doors in the first. The last question of the round is the go gate: header `Go`, options `Go (Recommended)` (write the files and run the pipeline), `Shape only` (write the files, no pipeline) and `Fold in first` (show the answers folded in, then ask again). At most eight questions before the gate. More than eight means the ask is not ready, and the first question becomes which half to drop. Without the tool (a harness that lacks it) the round goes in chat, worded so that "go" accepts the recommendation, one block per question:

   ```
   ❓ Qn, <title>: <the question, with the options if there are any>
   ➡️ <the recommendation, and the cost if it is wrong>
   ```

4. The answers come back from the boxes. Fold them in. An answer that opens a decision hidden behind it gets a second round, never a question per turn. Two rounds is the limit. A third means something foundational is missing: say so and ask whether to step back.
5. On `Go` from the gate (or "go" or "yes" in chat), write in one turn, formats from `${CLAUDE_PLUGIN_ROOT}/skills/intent/SKILL.md`, `${CLAUDE_PLUGIN_ROOT}/skills/spec/SKILL.md` and `${CLAUDE_PLUGIN_ROOT}/references/plan-template.md`:
   - `docs/specs/<feature>/intent.md`, `Status: ready`.
   - `docs/specs/<feature>/spec.md`, `Status: approved`. Numbered, testable requirements. No file paths, no code, except a snippet that encodes a decision more precisely than prose. Acceptance names the seam each requirement is proven at, the highest existing seam that reaches the behaviour.
   - `docs/specs/<feature>/plan.md`, `Status: approved`. Implementable by someone who never saw the conversation: files to change, order with the requirements each step serves and what it consumes and produces, tests per requirement, review focus, risks.
   - `docs/specs/<feature>/rulings.md`: every decision this conversation made without Max, as a table of date, decision, why, cost if wrong. "Whatever you think" is an answer, and it goes here as a ruling.
   Then run the builder check from `${CLAUDE_PLUGIN_ROOT}/references/interview-method.md` with a fresh subagent on the spec and the plan, and fold what it finds into the files or into the rulings. It does not go back to Max.
6. Show what a reviewer needs on one screen: the requirements, the rulings, what is out of scope, and the branch name the build will use. Then, in the same turn, run the `pipeline` skill for the feature (`${CLAUDE_PLUGIN_ROOT}/skills/pipeline/SKILL.md`): build, review, fix, verify and ship without a further word from Max, ending in the PR. If Max said "shape only", stop before the pipeline instead.

## Rules

- A question whose answer is in the repo is a bug in this skill, not a question.
- Facts are looked up. Only decisions are asked.
- Every file follows the writing rule (`~/.claude/rules/writing.md`): plain words, no semicolons, no em dashes, no arrows.
- `<feature>` is a short slug, no date, no number.
- When the implementation later departs from the spec or the plan, the file is updated in the same commit.
