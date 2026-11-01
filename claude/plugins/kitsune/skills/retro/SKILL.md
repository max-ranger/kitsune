---
name: retro
description: Use when the Kitsune mod says "Run the kitsune retro for the feature <feature>", after a pipeline's PR was merged, or when Max asks in words for the cleanup and retro of a merged feature, as after the session that ran it closed. Spawns the retro agent, which proposes at most three rule changes tied to evidence from the run. Not for a run that is not merged.
user-invocable: false
---

# Retro

You only hand over. Do not read the evidence yourself: the agent's fresh context is the point.

## When Max asks in words

The mod's sentence means its cleanup is done, so skip to "The retro". When Max asks by hand, run the mod's cleanup first, with the mod's guards, using `headRefOid` and `baseRefName` from `gh pr list --head feat/<feature> --state merged --limit 1 --json number,headRefOid,baseRefName`. No merged PR: say so in one line and stop.

1. `git status --porcelain` is empty. Otherwise say the tree is not clean and stop, with no cleanup and no retro.
2. `git worktree prune`, then `git fetch`.
3. If `refs/heads/feat/<feature>` exists: `git fetch origin refs/pull/<number>/head`, then `git merge-base --is-ancestor <local tip> <headRefOid>`. Exit 1 means local commits the PR did not carry: the branch stays, say so and stop, with no retro. Any other non-zero exit: say so and stop.
4. If HEAD is on `feat/<feature>`, move off it. In the primary checkout, where `git rev-parse --absolute-git-dir` equals `git rev-parse --path-format=absolute --git-common-dir`: `git switch <base>`, then `git merge --ff-only origin/<base>`. A base that cannot fast-forward stays as it is, and you say so. In a worktree: `git switch --detach origin/<base>`.
5. Find the worktree that has `feat/<feature>` checked out, from `git worktree list --porcelain`. If it is neither this session's checkout nor the primary one, `git worktree remove <path>`, never with `--force`. A failure stops here. This session's own worktree stays, and you say that archiving the session removes it.
6. `git branch -D feat/<feature>`, if the branch exists. Touch no other branch.

## The retro

1. Find the merged PR: `gh pr list --head feat/<feature> --state merged --limit 1 --json number,headRefOid,mergeCommit`. The branch may already be gone locally, and this still works. No merged PR: say so in one line and stop.
2. Spawn `kitsune:retro` with the Agent tool (the engine may launch it in the background, so wait for its result before the next step), with the feature, the PR number, the pipeline's last commit, `headRefOid` as the PR's final head and `mergeCommit.oid` as the merge commit. The pipeline's last commit is the contents of `$(git rev-parse --path-format=absolute --git-common-dir)/ranger/shipped/<feature>`, which the shipper writes after every push. No such file: pass `none`. Never pass `headRefOid` in its place, because it already holds what Max pushed himself.
3. Pass on its report in one message: the PRs it opened, or that it proposed nothing and why. Then stop. Max merges or closes.
