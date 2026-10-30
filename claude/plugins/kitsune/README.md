# Kitsune

Gates, skills and agents are described in the repo's README. This file covers the mod inside this plugin: the pane, run log, queue and status line for the pipeline. The mod shows and logs and decides nothing. Permissions stay with the classifier and the gates.

- `/kitsune` opens the pane: each pipeline of the session with its feature, stage, elapsed minutes, tokens, fix rounds, blockers and PR, the queue, and the last denials of the active run.
- `/kitsune:queue <feature>` lines a feature up. It is a stub skill the mod answers, and its body runs only when the mod is not there. When no pipeline is running, the mod submits a sentence that starts the `pipeline` skill for the next one, so one session works through several features.
- Every denial and every hook decision during a run is appended to `docs/specs/<feature>/run.log` in the repo, so a stalled run can be read without the transcript.
- The status line shows `kitsune <feature> · <stage>` while a run is on.

Install: `claude plugin install kitsune@ranger` (marketplace `ranger`, repo `max-ranger/kitsune`). The mod comes with the plugin.

State comes from `.git/ranger/pipeline.json`, which the pipeline skill writes. The pipeline reads nothing from the mod, and a mod that fails to load leaves the gates and skills working.
