# Kitsune

The pane, run log, queue and status line for the `ranger-claude` pipeline. It shows and logs; it decides nothing. Permissions stay with the classifier and the gates.

- `/kitsune` opens the pane: each pipeline of the session with its feature, stage, elapsed minutes, tokens, fix rounds, blockers and PR, the queue, and the last denials of the active run.
- `/queue <feature>` lines a feature up. When no pipeline is running, the mod submits `/pipeline <feature>` for the next one, so one session works through several features.
- Every denial and every hook decision during a run is appended to `docs/specs/<feature>/run.log` in the repo, so a stalled run can be read without the transcript.
- The status line shows `kitsune <feature> · <stage>` while a run is on.

Install: `/plugin install kitsune@ranger` (marketplace `ranger`, repo `max-ranger/kitsune`).

State comes from `.git/ranger/pipeline.json`, which the pipeline skill writes. Without this mod the pipeline runs exactly the same.
