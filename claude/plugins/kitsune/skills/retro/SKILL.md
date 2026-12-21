---
name: retro
description: Use when the Kitsune mod says "Run the kitsune retro for the feature <feature>", after a pipeline's PR was merged, or when Max asks in words for the cleanup and retro of a merged feature, as after the session that ran it closed. Spawns the retro agent, which proposes at most three rule changes tied to evidence from the run. Not for a run that is not merged.
user-invocable: false
---

# Retro

You only hand over. Do not read the evidence yourself: the agent's fresh context is the point.

## When Max asks in words

The mod's sentence means its cleanup is done, so skip to "The retro". When Max asks by hand, find the merged PR as in step 1 of "The retro", then run the mod's cleanup first, with the mod's guards, using its `headRefOid`, `baseRefName` and `headRefName`. The branch below is that `headRefName`, which is `feat/<feature>` when the pipeline created it. No merged PR: say so in one line and stop.

1. `git status --porcelain` is empty. Otherwise say the tree is not clean and stop, with no cleanup and no retro.
2. `git worktree prune`, then `git fetch --prune`.
3. If `refs/heads/<headRefName>` exists: `git fetch origin refs/pull/<number>/head`, then `git merge-base --is-ancestor <local tip> <headRefOid>`. Exit 1 means local commits the PR did not carry: the branch stays, say so and stop, with no retro. Any other non-zero exit: say so and stop.
4. If HEAD is on `<headRefName>`, move off it. In the primary checkout, where `git rev-parse --absolute-git-dir` equals `git rev-parse --path-format=absolute --git-common-dir`: `git switch <base>`, then `git merge --ff-only origin/<base>`. A base that cannot fast-forward stays as it is, and you say so. In a worktree: `git switch --detach origin/<base>`.
5. Find the worktree that has `<headRefName>` checked out, from `git worktree list --porcelain`. If it is neither this session's checkout nor the primary one, `git worktree remove <path>`, never with `--force`. A failure stops here. This session's own worktree stays, and you say that archiving the session removes it.
6. `git branch -D <headRefName>`, if the branch exists. Touch no other branch.
7. If `refs/remotes/origin/<headRefName>` still exists after the pruned fetch: `git merge-base --is-ancestor <its tip> <headRefOid>`, and on exit 0 `git push origin --delete <headRefName>`. Any other exit: the remote branch stays, say so.
8. `bash "${CLAUDE_PLUGIN_ROOT}/scripts/cleanup-containers.sh" <project> <headRefName>`, where `<project>` is the folder name of the primary checkout: it removes the containers, networks and volumes named `<project>-<branch slug>` (rules/git.md) and prints them. Without docker it removes nothing and exits 0.

## The retro

1. Find the merged PR. When the run state file, `ranger/pipeline.json` under the folder that `git rev-parse --absolute-git-dir` prints, has this feature as its `feature` and a `prNumber`, use `gh pr view <prNumber> --json number,headRefOid,headRefName,baseRefName,mergeCommit,state`, and its `state` must be `MERGED`. Else use `gh pr list --head feat/<feature> --state merged --limit 1 --json number,headRefOid,headRefName,baseRefName,mergeCommit`. The branch may already be gone locally, and this still works. No merged PR: say so in one line and stop.
2. Spawn `kitsune:retro` with the Agent tool (the engine may launch it in the background, so wait for its result before the next step), with the feature, the PR number, the pipeline's last commit, `headRefOid` as the PR's final head and `mergeCommit.oid` as the merge commit. The pipeline's last commit is the contents of `ranger/shipped/<feature>` under the folder that `git rev-parse --path-format=absolute --git-common-dir` prints, which the shipper writes after every push. No such file: pass `none`. Never pass `headRefOid` in its place, because it already holds what Max pushed himself.
3. Pass on its report in one message: the PRs it opened, or that it proposed nothing and why. Then each rule that was missed again, with its file and the quoted evidence, or that no rule was missed again. Max merges or closes.
4. Retire the spec. When `docs/specs/<feature>/` exists on the base branch, the feature is shipped and the folder leaves the repo (`rules/docs.md`). From this session, never from a subagent, because the import may write `decisions/`: `bash "${CLAUDE_PLUGIN_ROOT}/scripts/brain-import.sh" docs/specs/<feature>/spec.md`, then the same for `plan.md` and `rulings.md` (the plugin root is the main checkout's, so the script finds the registered brain from any worktree). Skip `intent.md`, whose facts are in the spec, and `evidence/`, which holds counts, not knowledge. Read the notes the import names and remove through `bm tool edit` what is history (the build's phases, review rounds, the run's dates and counts, `[next]` items that are done) or points at the folder. Then read the `[state]` lines of `projects/<repo>.md` and bring them in step with what the merge shipped, through `bm tool edit`: no review checks that note before the merge, so this step is where it becomes true. Then a docs-only branch `docs/retire-spec-<feature>` off the fetched base, in a new worktree so the checkout stays as it is: `git rm -r docs/specs/<feature>`, every reference to the folder fixed (`git grep -n "specs/<feature>"`), one commit `docs(specs): <feature> is shipped, its spec moves into the brain`, push, PR through the `pr` skill, worktree removed. Max merges. Then stop.
