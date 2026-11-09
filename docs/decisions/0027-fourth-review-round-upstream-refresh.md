# 0027. Fourth review round: the vendored sources re-read, six lines taken, nothing installed

Date: 2026-11-10
Status: accepted

## Context
[0016](0016-second-review-cherry-pick-text-install-nothing.md) and [0021](0021-third-review-round-ponytail-5.md) fixed the rule that upstream text reaches the plugin only through a deliberate re-review against a named commit. On 2026-11-10 every pinned source was re-read against its head: addyosmani/agent-skills, obra/superpowers (v7.0.2), dotnet/skills, mattpocock/skills, DietrichGebert/ponytail (v5.3.3), vectorize-io/hindsight, emilkowalski/skill, vercel-labs/web-interface-guidelines, expo/skills, and the idea-only sources i-have-adhd, humanizer and ECC. `references/NOTICE.md` records the commits. Most of what moved upstream was tooling: ponytail's band, superpowers' harness scripts, hindsight's batch code, impeccable's engine. No license changed. The emil skill had drifted furthest: our copy was the March 2026 text, and upstream had since replaced Radix with Base UI and corrected its Motion hardware-acceleration advice for motion 14.2. The installed impeccable is 3.5.0 from June 2026, upstream is 4.8.2, and its marketplace source now points at a plugin folder with SessionStart, PostToolUse and Stop hooks.

## Decision
Take the corrected or added text that fits a file we already have, and nothing that adds a flow: the evidence line in the fresh-context review, Vercel's desktop overscroll rule, the emil skill re-synced to upstream head with the same local patch, hindsight's "no operations is a normal answer" line in the retain triage, and two writing-rule lines from i-have-adhd and humanizer. Install and vendor nothing new. Leave impeccable at 3.5.0 and name the gap in the README.

## Consequences
- The emil skill is upstream text again, so the next re-sync is a plain diff. The local patch stays three lines: the description, `user-invocable: false`, the removed initial-response block.
- Not taken: superpowers' brainstorming rewrite (approaches laid out in a message of their own, an approaches section in the design doc) and its subagent fix-loop references (five rounds, minor findings parked, a capability bump at round four). The feature skill already asks the decisions with a recommended answer in one round, `rulings.md` carries the choice and its cost, and the pipeline's bound of three rounds with Opus on any fix that is not bounded is the same capability bump. A second flow for the same prompts is the objection of 0003.
- Not taken: mattpocock's "fresh context window" line for fact-finding subagents (ours already spawn fresh general-purpose agents), emil's five new skills (animation-performance, remove-animations, choreograph, gestures, break-ui: one design skill per role, 0011), ECC's per-edit MultiEdit paths and Prettier TypeScript and JSON5 configs (our globs match them already).
- impeccable stays at 3.5.0 until Max decides: an install is his call (0011), and a second plugin's hooks on every edit and stop is the objection of 0021. The README names the gap.
- Door: two-way; cost if wrong: revert the plugin to 4.0.0 and the two rule lines.

## Alternatives considered
- Fetch upstream on a schedule: forbidden by 0016 and `AGENTS.md`, the re-review is the point.
- Take superpowers' approaches section into the spec template: a second place for the decision that `rulings.md` already records.
- Update impeccable in the same PR: an install is not a text change, and the hooks need their own look.
