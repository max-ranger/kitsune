# Evidence for the agent-os step 6 verify run (R18 to R21, the panel polish)

Taken on branch `feat/agent-os-step-6` at commit c01bc3e with the step 6 change uncommitted, 2026-11-02, Claude Code 2.1.312. The repo is private, so the files ride in the feature's commit. `$SCRATCH` stands for the session scratchpad. `AGENTS.md` names no command that starts an app, so there is no app to boot. There are no screenshots: a headless session has no surface, and nothing was drawn.

| File | What it proves |
|---|---|
| `01-test-sh.txt` | `bash test.sh` exits 0: the gate suites (250, 46, 68, 2), shellcheck, both `claude plugin validate` runs and the 93 mod tests all pass. |
| `02-typecheck.txt` | The mod and its tests type-check with `tsc` 6.0.3 against the engine's declarations (exit 0). A control with two injected type errors exits 2. |
| `03-headless-smoke.txt` | A real run's 11-entry state file fed to the mod draws the runbook on the terminal and the desktop surface (review `56m · fix 3/3`, verify running, the box `verify · orchestrator`). A spawned `kitsune:verifier` shows in the box and on the status line, and the ended run keeps five rows with no box. The real engine loads the mod on that file and reads the icon bytes. |
| `04-mutation-check.txt` | 33 mutants of the step 6 code against the 93 tests: 28 killed, 5 survive and each is explained. Raw failures for one mutant of each group the brief named. |
| `05-probes.txt` | The quiet idle measured: 0 `ui.invalidate` calls and 0 state writes in 60 s (a run on gives 64 and 8), 0 redraws in a 55 s real-engine session. The added doc lines pass the writing rules. The icon file as it ships. Three nits and two notes no test pins. |

Not verified here: how the desktop app draws the PNG embedded in the SVG (a live check Max does, the result becomes a ruling), how a terminal draws the `Image`, and the behaviour on the mobile and vscode surfaces. A headless session has no surface, so the pane was checked at the tree the kit hands back, never as paint. The path where an Agent call does not answer `async_launched` has no mod test and was not driven.
