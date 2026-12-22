# Rulings: fix-loop

Decisions made without Max. He decided on 2026-12-22: the loop's shape (one pass, one fix, a check of the fix), the PR that opens and names what is open after the second round, two reviewers at once in the first pass, the builder's test table, and the build in the shaping session.

| Date | Decision | Why | Cost if wrong |
|---|---|---|---|
| 2026-12-22 | The first pass splits the reviewer's jobs into a code part (code review, security review, limits, spacing) and a spec part (requirements, test table, plan, unrequested behaviour, docs) | Each part's jobs read the same things: the code part reads the diff, the spec part reads the spec, the plan and the docs next to the diff | One part runs much longer than the other, and the first pass waits for it |
| 2026-12-22 | One reviewer agent file with three parts, not three agent files | The shared rules stay in one place, and a session outside the pipeline still gets the whole review from a brief that names no part | A longer agent file that every reviewer loads |
| 2026-12-22 | The test table lives in the feature's `plan.md` | It reaches the reviewer without the orchestrator copying it, and it ships with the PR, where Max sees it | The plan grows by one row per requirement |
| 2026-12-22 | In a first run the fix check runs neither the code review skill nor the security review skill | They read the whole uncommitted change. In the run of 2026-12-22 four reviews narrowed by their brief took 11 to 27 minutes, as long as a full one | A fault in a fix's lines that only those skills would find reaches the PR |
| 2026-12-22 | In a send-back the fix reviewer runs the code review skill on the files the fix changed, and no security review | The commit gate asks for a code review since the last commit, and a send-back starts from the shipped commit. The gate stays as it is. The security review reads the whole branch | A security fault in a send-back's fix is found only by the reviewer's own read of the lines |
| 2026-12-22 | A command that could not run in the verifier's environment counts as `pass, not run` and goes to the PR's "Not verified" list | Before this change such a run shipped with the gap named. A stop there would make every run in that repo wait for Max | A head whose lint or type-check never ran is pushed, with the gap named in the PR |
| 2026-12-22 | The verifier's fix check boots the app and walks the acceptance path again | The old loop verified in full after every fix. Without the boot, the state that ships was never started and the PR's evidence would show the build before the fix | Some minutes per fix check in a project with a start command |
| 2026-12-22 | The verifier's report gets a commands line | After the second fix check the run opens the PR or stops, and a verdict of `fail` does not say which. One line the orchestrator can read decides it | One more line every verifier report must carry |
| 2026-12-22 | A send-back's two fix rounds include the round that takes Max's comments | One count for every run, and the pane shows one limit | Comments that need more than one repair round need a second send-back |
| 2026-12-22 | A failing test, lint or type-check command after the second fix check stops the run with no PR | "Push only green heads" in `rules/git.md` outranks opening the PR with a named gap | Max waits for that one case |
| 2026-12-22 | Nits the first fix check finds go into the second fix round. Nits the second finds are named in the PR as open | The limit of two rounds has to end somewhere, and a named nit is one comment away from a send-back | A PR arrives with a small gap open, which Max named as a failure. Rare by design, since both rounds take every nit |
| 2026-12-22 | The verifier's `Gaps` stay the PR's "Not verified" list. Only its `Blocking` items go into a fix brief | That is how the stages read today, and the verifier already sorts the two | A gap that was a real fault is not fixed in the run |
| 2026-12-22 | A snapshot command that is denied or fails does not stop the round. The fix reviewer then reads the files the builder's report lists as changed | A run that stops for a helper would wait for Max, which he named as a failure | That check trusts the builder's list of files, and a file the builder left out is not read |
| 2026-12-22 | The snapshot uses a throwaway index, not `git stash create` | `git stash create` leaves out untracked files, and a feature's new files are untracked until the ship | A script and a test to keep |
| 2026-12-22 | The run's time counts overlapping entries once, and the split keeps each part's own time | "Start to PR" has to stay the time that passed. The split says where agents worked | The parts of the split can add up to more than the run's time, which can confuse a reader once |
| 2026-12-22 | The fix reviewer runs on the reviewer file's model and effort | It is the only look at lines a fix wrote, and 57 of 103 later blocking findings in nine runs sat in such lines | A narrow job on the costlier model |
| 2026-12-22 | No text is taken from pstack or gstack. `NOTICE.md` names both as the source of the idea | The stages are Kitsune's own wording. The idea of one full check and a narrow one after a fix is in pstack's autopilot playbook and gstack's review reference | None seen |
| 2026-12-22 | Plugin version 4.9.0 | The pipeline's stages change for every repo | None |
| 2026-12-22 | The run digest's brief outside the repo is brought in step when the next run is sorted | It is not part of this repo | The next sorting starts with a brief that describes the old stages |

## Blockers

None.
