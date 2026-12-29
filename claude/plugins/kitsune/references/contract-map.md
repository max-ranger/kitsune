# Proving a change without a UI

For the verifier, when the diff changes a surface without a UI: an API route, a CLI command, a script that a program or a person calls, a job, a worker or a webhook, but never a test file or a script that runs tests. The table between the marker lines is gstack's, unchanged, from `qa/sections/system-functional.md`, pinned by `gstack/manifest.txt` next to this file. Everything outside the marker lines is Kitsune's own text. Where the two differ, Kitsune's holds.

## How it reads here

- Go through the table once for each surface without a UI that the diff changes, and for no other surface. Of a script with several commands the surface is the command the diff changes, with all that it does, also what the diff left alone.
- A contract is what the spec, the repo's docs, or the surface's own help and error text, a script's header comment included, say the surface does. A row for which none of them states a contract is `not applicable`, with that as its reason.
- A contract that a test of the project's suite proves is recorded with that test's file and its name or label, once the test passed in a run of this verification. Do not probe it again.
- A probe runs the real surface with made-up data, in the scratchpad directory your environment names or against an instance you started yourself. It edits nothing in the repo. Where the surface would change anything else, such as the home folder, live state, Docker or a remote service, the probe runs against a throwaway stand-in, and a contract you cannot isolate like that is `blocked`.
- The map gets about five minutes of a run, counted on the table's rows and not on the suite run before them. A row you have not reached by then is `not run`.
- The `Contracts:` part of your report has, for each surface, one line for each row of the table. The line of a row names the row, the contracts of it that passed, each by its source, with the test or the probe that proves them, and the outcome. A contract that is not `pass` has a line of its own, with its source, what you expect, the probe with its setup or the test, and the outcome. A row for which no source states a contract is one line with `not applicable` and the reason. A probe on a line is the exact command with its setup. A contract that is `fail` because of the diff is also an item under `Blocking`, with the probe and its output. That holds whatever its effect on a user, because a source states the contract. A contract that is `fail` for a fault that was there before the diff is a line under `Gaps`, with the probe, its output and the words `not caused by the diff`. A contract or a row that is `blocked`, `not run` or `inconclusive` is also a line under `Gaps`.

<!-- gstack:begin qa/sections/system-functional.md 25-45 -->
## Contract map

Record each contract/source, isolated setup, exact probe, expectation and outcome:
pass/fail/blocked/not run/inconclusive/not applicable (reason).

| Contract | Observe |
|---|---|
| Successful execution | Expected return/output and final business effect, not just launch/acceptance |
| Invalid/missing input | One probe per documented input rule of each field (allowed characters, format, sign, range, arity) breaking only it: declared rejection, correct status and no forbidden state change |
| Authentication/authorization | Valid identity, missing/invalid identity, wrong owner/role and durable no-effect boundary |
| CLI process contract | Exact exit code, stdout and stderr separately; resulting file/state changes |
| State transitions | Initial, intermediate and completed/failed states and their permitted transitions |
| Timeout/cancellation | Deadline, partial state, termination of owned work and recovery |
| Retry | Attempts/backoff/terminal state promised by the repository; no unbounded retry |
| Duplicates/idempotency | Repeated request/event and number of durable effects under the documented guarantee |
| Concurrency/order | Controlled competing operations in both relevant completion orders; final invariant |
| Partial-failure recovery | Interrupt after an effect, restart/replay, inspect completion/dead-letter state and duplicates |

Do not impose universal exactly-once delivery. Separate acceptance, enqueue, processing,
retry/dead-letter and final effect; 2xx is not completion. Expected rejection/injected
failure may pass; a missing service preventing execution blocks coverage.
<!-- gstack:end -->
