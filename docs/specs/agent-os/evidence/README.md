# Evidence for the agent-os verify run (step 5, R15 to R18)

Taken on branch `feat/agent-os-step-5`, nothing committed, 2026-11-01. The repo is private, so the files ride in the feature's commit. Scratchpad paths are written `$SCRATCH`. No screenshots: nothing here has a surface to photograph.

| File | What it proves |
|---|---|
| `01-test-sh.txt` | `bash test.sh` exits 0: gate suites 250, 46, 68 and 2 pass, shellcheck clean, `claude plugin validate` passes for the plugin and the marketplace, `claude plugin test` runs 66 mod tests, 0 fail. |
| `02-typecheck.txt` | The mod and its tests type-check under the options in the `claude-code.d.ts` header, from a scratch tsconfig outside the plugin with `noEmit` (exit 0). No `.js` exists under `claude/`, and the plugin folder hashes are identical before the first check and after the last. |
| `03-headless-smoke.txt` | A real `claude -p` in a throwaway repo loads the mod without a failed-hook line (run 1). With an active `pipeline.json` the real engine shows the mod's status line `kitsune demo · build` (run 2), and when the model calls the Agent tool for `kitsune:verifier` the line gains and then loses `· verifier 0m` (run 3). A mod that throws at load leaves the shell hooks running (run 4, R12). The pane itself cannot be seen headless. |
| `04-mutation-check.txt` | 132 one-expression mutations of `register.tsx`, each run against the 66 tests in a scratch copy: 110 killed, 22 survived. Every survivor is listed with what it changes. |
| `05-real-git-housekeeping.txt` | The git commands of the cleanup and of the send-back checks, run in order against real repos: squash merge with the remote branch gone, a local commit the PR lacks (exit 1), an unknown PR head (exit 128), the run's worktree, the session's own worktree, a dirty tree and a vanished worktree folder. Real git agrees with what the mock answers, and refuses to remove a main working tree. |
| `06-gh-shapes.txt` | The `gh` fields the watcher and the retro skill read exist in real answers, for a merged PR, a PR with a conversation comment, the repo owner and the retro's merged-PR lookup. A real review and a real inline comment were not available to read. |
