# Kitsune

Gates, skills and agents are described in the repo's README. This file covers the mod inside this plugin: the pane, run log, queue and status line for the pipeline, and the watcher of the run's PR. The mod decides no permission, that stays with the classifier and the gates. It acts only on the run its own session started: it submits a send-back or the retro as a prompt, and after a merge it deletes the run's branch and removes its worktree.

- `/kitsune` opens the pane, and a run that starts opens it once by itself: a mascot row (text for now), each pipeline of the session with its feature, stage, elapsed minutes, tokens, fix rounds, blockers and PR, the stages of the active run, the agent working now, the queue, and the last denials.
- `/kitsune:queue <feature>` lines a feature up. It is a stub skill the mod answers, and its body runs only when the mod is not there. When no pipeline is running, the mod submits a sentence that starts the `pipeline` skill for the next one, so one session works through several features.
- Every denial and every hook decision during a run is appended to `<git common dir>/ranger/run-logs/<feature>.log`, so a stalled run can be read without the transcript and the log survives the worktree.
- The status line shows `kitsune <feature> · <stage> · <agent> <elapsed>` while a run is on.
- The session that ran a pipeline watches that run's PR: it polls every two minutes with `gh`. A new comment by the repo owner starts a send-back when the session is idle and no run is active, at most three per PR. A merge prunes stale worktree entries, moves the checkout off `feat/<feature>`, deletes that branch, removes the run's worktree unless the session runs in it, and starts the retro. A dirty tree or a running turn waits with a toast. A PR closed without a merge stays watched, so a reopen is seen. Watch state lives in the session's `$.state`, so a closed session watches nothing and nothing catches up by itself: `/kitsune:pipeline <feature>` on the branch runs a send-back by hand, and asking in words for the cleanup and retro of a feature runs those.

Install: `claude plugin install kitsune@ranger` (marketplace `ranger`, repo `max-ranger/kitsune`). The mod comes with the plugin.

State comes from `.git/ranger/pipeline.json`, which the pipeline skill writes. The pipeline reads nothing from the mod, the watcher only submits sentences the skills also answer by hand, and a mod that fails to load leaves the gates and skills working.
