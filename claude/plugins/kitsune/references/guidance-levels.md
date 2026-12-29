# Where guidance belongs

Read this before you add or change a line that tells an agent what to do, in a rule file, a repo's `AGENTS.md`, an agent file, a skill or a reference. The two sections between the marker lines are gstack's, unchanged, from `write-skill/SKILL.md`, pinned by `gstack/manifest.txt` next to this file. gstack adapted them from skill-diet (https://github.com/nicobailon/skill-diet, MIT, Copyright (c) 2026 Nico Bailon), whose licence text is `gstack/licenses/MIT-skill-diet.txt` next to this file. Everything outside the marker lines is Kitsune's own text. Where the two differ, Kitsune's holds.

## How it reads here

| In the text | Here |
|---|---|
| The table of levels, written for a skill | Kitsune has three levels above its first row. A rule file under `claude/rules/` without a `paths:` header loads in every session and every agent of every repo. One with the header loads when a file of that kind is touched. A repo's `AGENTS.md` loads in every session in that repo. An agent file loads in every run of its agent, as `SKILL.md` does in every use of a skill |
| "the tool" | A script, a hook or a test of the repo |
| The evidence the second step asks for, `tasks.json` and `/eval-plan` | gstack's eval files do not exist here. The evidence is a quoted piece of a run: a ruling, a comment or a correction of Max's, a finding of a review. For a skill it is also the check against `writing-for-baseline-delta.md` next to this file |

<!-- gstack:begin write-skill/SKILL.md 71-95 -->
## 2. Levels

Put each fact on the lowest level that still reaches the agent before it needs it.

| Level | Holds | Loaded |
|---|---|---|
| description | one trigger per case | every session |
| SKILL.md | what every task needs | every use |
| `references/` | what some tasks need, behind a line saying when to read it | that case |
| the tool's `--help` | flags, values, examples | when the agent picks the command |
| the tool's replies, errors, tests | the right name, the fix, the next step | when a guess is wrong |

## 3. Edit ladder

Stop at the first step that handles the change.
1. **Fix it below the skill.** A clearer error, a flag, a check or a test in the tool. Prose is for judgment calls.
2. **Earn its place.** Add a skill, step, instruction, check or default only with evidence it helps frontier models
   or a dated plan to measure it (skill-evals `tasks.json` or an /eval-plan prereg). If a fresh session does it right
   without the line, add nothing.
3. **Edit, don't append.** Change the line that already covers the idea; each meaning lives in one place.
4. **Pick its level** (section 2).
5. **Rule, not story.** One positive rule under a short name; the incident goes in the commit message.

Keep two or three safety lines inline for each risky area: writes, data leaving the machine, paid spend.
When code changes a name or flag a skill teaches, update the skill in the same change.
<!-- gstack:end -->
