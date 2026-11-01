# Model routing

One table, aliases only (`fable`, `opus`, `sonnet`, `haiku`), so a new generation lands without an edit. When a generation changes, rerun the pipeline on the reference feature and re-check this table.

| Stage | Model | Effort | Why |
|---|---|---|---|
| Shape (`/feature`, with Max) | the session's own, `fable` | xhigh | judgment, Max's session |
| Build | `opus` | medium | the SWE-Bench Pro gap between Opus and Sonnet is the metric closest to "implement a plan in a real repo" |
| Bounded fix: one finding names one cause and the files it is in | `sonnet` | default | Anthropic's own use case for Sonnet: a well-defined fix |
| Review (`/code-review`, `/security-review`) | `opus` | high | judgment |
| Verify, boot and smoke | `sonnet` | default | terminal work, where Sonnet leads |
| Ship (`/pr`) | `sonnet` | default | mechanical |
| Retro after a merge | `opus` | high | judgment, fresh context |
| Classification inside the mod | `haiku` | default | cheapest |

How it is applied: an agent file's frontmatter carries the stage's default. The orchestrator overrides it per call through the Agent tool's `model` parameter, which outranks the file. The bounded-fix rule is decided by the orchestrator from the finding: one cause, named files, a signal that will say whether the fix worked.
