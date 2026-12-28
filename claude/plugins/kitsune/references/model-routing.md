# Model routing

One table, aliases only (`fable`, `opus`, `sonnet`, `haiku`), so a new generation lands without an edit. When a generation changes, rerun the pipeline on the reference feature, named at the end of this file, and re-check this table.

| Stage | Model | Effort | Why |
|---|---|---|---|
| Shape (`/feature`, with Max) | the session's own, `fable` | high | judgment, Max's session. `xhigh` only for a feature where a gain was measured |
| Builder check on a spec and its plan (`/feature` step 5, the `spec` skill) | `opus` | high | judgment on the spec and the plan, fresh context. The skill names both on the Agent call, since no agent file carries them |
| Build of visual work the shaping session designed (`/feature` step 6) | the session's own | the session's | it holds the design, which the spec cannot carry |
| Build, including the simplify pass at its end | `opus` | medium | the SWE-Bench Pro gap between Opus and Sonnet is the metric closest to "implement a plan in a real repo" |
| Bounded fix: one finding names one cause and the files it is in | `sonnet` | medium | Anthropic's own use case for Sonnet: a well-defined fix |
| Review, each of the two parts of the first pass (code: `/code-review`, `/security-review`. Spec: requirements, the test table, docs) | `opus` | high | judgment |
| Review, a reader of the first pass (one of gstack's review texts, at most five a pass) | `opus` | high | the reviewer file's own model and effort. A reader is one more full read of the change |
| Review of one fix round (the fix part) | `opus` | high | the only look at lines a fix wrote, where most later findings of nine runs sat |
| Verify, boot and smoke, and the check of a fix round with the full commands | `sonnet` | high | terminal work, where Sonnet leads, and the last judgment before the ship |
| Ship (`/pr`) | `sonnet` | medium | mechanical |
| Retro after a merge | `opus` | high | judgment, fresh context |
| Brain retain (the Stop and PreCompact hook, nested `claude -p`) | `sonnet` | default | judging facts against notes needs care, and it runs in the background |
| Brain import (`brain-import.sh`) | `sonnet` | default | turns documents into notes of the brain's shape |
| Brain consolidation (`/kitsune:brain consolidate`) | `sonnet` | default | the same triage as the retain, over one space |
| Router (the UserPromptSubmit hook) | `haiku` | default | runs on the prompt path, so latency decides |
| Operator (unattended playbooks) | `sonnet` | medium | terminal and connector work, stops before anything outward-facing |

How it is applied: an agent file's frontmatter carries the stage's default. The orchestrator overrides it per call through the Agent tool's `model` parameter, which outranks the file. The bounded-fix rule is decided by the orchestrator from the finding: one cause, named files, a signal that will say whether the fix worked.

Every agent file names its effort. A file that names none takes the level of the session that spawned it only when it runs on that session's own model. On another model the session's level does not apply. Naming the effort makes each stage's level the one in this table, whatever the session runs at. The engine ignores `permissionMode`, `hooks` and `mcpServers` in a plugin's agent file: the agents run in the permission mode of the session that spawned them, and the gates in `hooks/hooks.json` are what holds them.

The reference feature is `loop-guard`, the loop guard for subagents. Its intent, spec and plan are in git at `e33ccb6:docs/specs/loop-guard/`, the merge that brought the feature in, and `0cf225d` is the commit before it. To rerun it, make a worktree on a new branch `feat/loop-guard-reference` at `0cf225d`, run `git cherry-pick 33c3af6` there (the base suite needs it from Basic Memory 1.1.0 on), copy the three files to `docs/specs/loop-guard-reference/`, and say in a session in that worktree: "Run the kitsune pipeline for loop-guard-reference from build through verify. The base is this branch, not `main`. Do not ship." The check is the merged test file, `e33ccb6:claude/plugins/kitsune/tests/loop-guard.test.sh`, saved under another name next to the build's own tests: all 106 of its tests pass. A run covers the build, bounded fix, review and verify rows, and it is one sample, so a proposal to move a stage needs a second run with only that stage changed. Remove the worktree and the branch once the results are read.
