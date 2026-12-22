# Model routing

One table, aliases only (`fable`, `opus`, `sonnet`, `haiku`), so a new generation lands without an edit. When a generation changes, rerun the pipeline on the reference feature and re-check this table.

| Stage | Model | Effort | Why |
|---|---|---|---|
| Shape (`/feature`, with Max) | the session's own, `fable` | high | judgment, Max's session. `xhigh` only for a feature where a gain was measured |
| Builder check on a spec and its plan (`/feature` step 5, the `spec` skill) | `opus` | high | judgment on the spec and the plan, fresh context. The skill names both on the Agent call, since no agent file carries them |
| Build of visual work the shaping session designed (`/feature` step 6) | the session's own | the session's | it holds the design, which the spec cannot carry |
| Build, including the simplify pass at its end | `opus` | medium | the SWE-Bench Pro gap between Opus and Sonnet is the metric closest to "implement a plan in a real repo" |
| Bounded fix: one finding names one cause and the files it is in | `sonnet` | medium | Anthropic's own use case for Sonnet: a well-defined fix |
| Review (`/code-review`, `/security-review`) | `opus` | high | judgment |
| Verify, boot and smoke | `sonnet` | high | terminal work, where Sonnet leads, and the last judgment before the ship |
| Ship (`/pr`) | `sonnet` | medium | mechanical |
| Retro after a merge | `opus` | high | judgment, fresh context |
| Brain retain (the Stop and PreCompact hook, nested `claude -p`) | `sonnet` | default | judging facts against notes needs care, and it runs in the background |
| Brain import (`brain-import.sh`) | `sonnet` | default | turns documents into notes of the brain's shape |
| Brain consolidation (`/kitsune:brain consolidate`) | `sonnet` | default | the same triage as the retain, over one space |
| Router (the UserPromptSubmit hook) | `haiku` | default | runs on the prompt path, so latency decides |
| Operator (unattended playbooks) | `sonnet` | medium | terminal and connector work, stops before anything outward-facing |

How it is applied: an agent file's frontmatter carries the stage's default. The orchestrator overrides it per call through the Agent tool's `model` parameter, which outranks the file. The bounded-fix rule is decided by the orchestrator from the finding: one cause, named files, a signal that will say whether the fix worked.

Every agent file names its effort. A file that names none takes the level of the session that spawned it only when it runs on that session's own model. On another model the session's level does not apply. Naming the effort makes each stage's level the one in this table, whatever the session runs at. The engine ignores `permissionMode`, `hooks` and `mcpServers` in a plugin's agent file: the agents run in the permission mode of the session that spawned them, and the gates in `hooks/hooks.json` are what holds them.
