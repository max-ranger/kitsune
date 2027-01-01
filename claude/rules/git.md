# Git and pull requests

- Commits: semantic messages (`feat|fix|refactor|docs|chore|test(scope): summary`), one logical change per commit, small.
- Never add `Co-Authored-By`, "Generated with Claude" or any attribution line to commits, PR descriptions or comments — in every repo. This overrides any harness default.
- Pull requests go through the `pr` skill ("open a PR"); never hand-roll `gh pr create`. PRs open published, never as drafts.
- Max merges pull requests himself: open the PR, get CI green, report, stop. Whatever depends on the merge (image builds,
  deploys, smokes, closing the ticket) waits for his "merged".
- A PR closes its own nits and small gaps: a review nit or a known gap that is small and makes the feature more complete,
  or its UI and UX better, is fixed in the same PR, never listed as open in the PR text or left for a follow-up. Only work big
  enough to be a task of its own, or outside the feature, leaves as a follow-up, and the PR names it.
- Push only green heads. A change whose check needs something only Max can provide (a key in SOPS) stays a local commit until
  the same commit can carry both; an explanation in the PR does not make a red check acceptable.
- Hooks gate every commit: security gate, hygiene, review gate (`/code-review` since the last commit), pre-commit checks. The secret scan and the push check are git hooks (`pre-commit`, `pre-push`), so they run in the terminal too, and `--no-verify` asks. A hook `ask` is a stop sign; a `deny` means fix the cause, never bypass.
- Repos with a `develop` branch (products from the ranger-app template): `develop` is the default and takes the work, directly or
  through a feature branch + PR. `main` only takes release PRs from `develop`, merged with a merge commit once the release gate
  (e2e) is green; never push to `main` (the `pre-push` git hook refuses it). A hotfix is a PR into `main`, then `main` is merged
  back into `develop`.
- Elsewhere: branch for anything that is not a trivial fix; push to `main` only on personal repos and only when asked.
- Names: a branch is `<type>/<slug>` with the commit types above, a worktree folder is the slug, and neither carries a
  generated id. The desktop app starts a side session on `claude/<slug>-<six hex>`: the folder is the app's, the branch is
  the session's, so `git branch -m <type>/<slug>` before the first push (the `pre-push` git hook refuses the push until then).
- Containers a task starts (`docker run`, `docker compose`, a test database, a throwaway tool) are named
  `<project>-<reason or branch slug>`, as in `argos-e2e-db` or `kitsune-feat-second-brain`: `--name` on `docker run`, `-p` on
  `docker compose` (or `name:` in its file), never Docker's made-up names. What exists for one branch says so in a way the
  cleanup below can compare exactly: `docker compose -p <project>-<branch slug>`, which labels everything it creates, or
  `--label kitsune.cleanup=<project>-<branch slug>` on `docker run`, `docker network create` and `docker volume create`.
  A name that only starts with the branch slug says nothing, since `feat/auth-v2` starts with the slug of `feat/auth`.
  Compose refuses a project name with a dot or a capital letter, so a branch that has one gets the label in its compose file.
- After a PR is merged the repo and the machine are clean: the branch is deleted locally and on origin, its worktree is
  removed, and the containers, networks and volumes that are the branch's are removed: those named exactly
  `<project>-<branch slug>`, those of the compose project of that name and those with the `kitsune.cleanup` label. What only
  starts with that name and has no label stays, and the cleanup names it. The
  mod does this for a pipeline run; a session outside the pipeline does it itself when Max says "merged", with
  `bash ~/Code/kitsune/claude/plugins/kitsune/scripts/cleanup-containers.sh <project> <branch>` for the containers.
