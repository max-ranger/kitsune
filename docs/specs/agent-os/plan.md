# Plan: Kitsune, the agent OS

Status: approved
Spec: ./spec.md

Three steps, each landing as its own PR. Step 1 is planned in full. Steps 2 and 3 are outlined and get their detail when the step before them is merged, because their shape depends on what the spikes in step 1 find.

## Files to change (step 1)

- `claude/plugins/ranger-claude/agents/verifier.md`: `model: sonnet` instead of `inherit` (R9).
- `claude/settings.json` and its live copy `~/.claude/settings.json`: the `permissions.allow` list grows by the read-only and repo-local calls the transcripts show (R11).
- `claude/plugins/ranger-claude/skills/feature/SKILL.md`, new: the shaping skill (R1, R10).
- `claude/rules/docs.md` and `claude/CLAUDE.md`, plus their live copies: the feature chain starts with `/feature`; `/intent`, `/spec` and plan mode stay for use by hand.
- `claude/plugins/ranger-claude/.claude-plugin/plugin.json`: version 2.2.0 and the description.
- `README.md`: the skills list and the flow section.
- `docs/specs/agent-os/rulings.md`: every decision this build makes without Max, appended as it happens.

## Order

Step 1, no new agents, no mod:

1. Spike A: does a subagent with `permissionMode: dontAsk` turn a hook's `ask` into a deny that still carries the hook's reason? A throwaway subagent runs a `git commit` that trips commit hygiene in a temp repo.
   - Produces: a yes or no in `rulings.md`. Yes means R4 is the platform's and the hook scripts stay as they are. No means step 2 adds an unattended branch to each of the three ask paths, with a gate test each.
2. Spike B: does a subagent's `/code-review` write the review-gate marker for the repo it reviewed? A throwaway subagent reviews a one-line change in a temp repo, then `.git/ranger/` is read.
   - Produces: a yes or no in `rulings.md`, and the spec's open question closed. No means step 2 runs the review in the main session and only build, verify and ship as subagents.
3. Baseline: count permission prompts and hook asks in the transcript of the last Argos feature built the old way, one session, named in `rulings.md`.
   - Produces: the before number for R11.
4. Verifier to `sonnet`.
5. Allowlist: run the `fewer-permission-prompts` scan over the transcripts, take only entries that read, test, lint, build or write inside a repo, leave out anything that pushes, deploys, deletes or writes outside a repo.
   - Produces: `permissions.allow` in both settings files, identical.
6. The `/feature` skill. It reads `docs/overview.md`, `docs/architecture.md`, the ADRs and the code the ask touches, states the intent with a confidence, and asks the whole frontier of decision-changing questions in one numbered round, each with a recommended answer, worded so that "go" accepts them all. On "go" it writes `intent.md` (ready), `spec.md` (approved), `plan.md` (approved) and `rulings.md`, in one turn. An ask under half a day gets no files and one line saying so. It never asks one question per turn.
   - Consumes: the three templates under `claude/repo-template/docs/specs/_template/`, the grill round format, the interview method's builder check.
   - Produces: the entry point the step 2 orchestrator starts from.
7. Rules and `CLAUDE.md` updated, README updated, version bumped, `claude plugin update ranger-claude@ranger`, live copies refreshed.
8. Measure: Argos `client-update-nudges` built with the current interactive chain from its existing plan to the PR, counting human turns and question calls. Before any such run, `git log --all --grep=<slug>` and the plan's "As built" section are checked, because `sign-names` turned out to be built and merged.
   - Produces: the after number for R11. Target: under half the baseline.
9. `/pr` for step 1.

Step 2, the unattended loop (step 1 is merged):

1. Spike C: can a subagent with `permissionMode: dontAsk` edit and write files inside the repo without a prompt, and does an `Edit(**)` or `Write(**)` allow rule change that? A throwaway repo and `claude -p`.
   - Produces: the permission rules the repo template and the agent files need, in `rulings.md`.
2. `references/model-routing.md`: the R9 table and how the orchestrator applies it (the Agent tool's `model` parameter overrides an agent file's).
3. Agent files in `agents/`, aliases only, `permissionMode: auto` (spike C ruled out `dontAsk`, spike D confirmed `auto`):
   - `builder.md` (`opus`, medium): implements `plan.md` step by step with the inner test loop, never commits, reports steps done, test output and what is left.
   - `reviewer.md` (`opus`, high): runs `/code-review high` and `/security-review` on the diff, returns blocking findings as a list with file and line, edits nothing.
   - `shipper.md` (`sonnet`): one semantic commit for the feature (the review gate accepts a commit only against the reviewed HEAD, so a second commit would be refused), pushes the branch, opens the PR through `/pr` with the rulings, the evidence and the not-verified list in the body.
   - `verifier.md` gains the boot-and-smoke step: with run instructions in `AGENTS.md` it starts the app, walks the spec's acceptance path (browser pane for web, simulator for Flutter, the CLI for tools), and writes the evidence to `docs/specs/<feature>/evidence/` (screenshots as PNG, output as text). Without run instructions it records a blocker.
4. The `pipeline` skill (`/pipeline <feature>`), run by the main session: checks the spec and plan are approved and the suite is green, creates `feat/<feature>` from the base branch, then spawns build, review, fix, verify and ship in order. Bounds: three fix rounds in all, each fix on `sonnet` when one finding names one cause and its files, else `opus`. A blocker is appended to `rulings.md` under "Blockers", the run continues with what does not depend on it, and the final report lists the PR, the rulings, the blockers as one question, and what was not verified.
   - Consumes: the four files `/feature` writes, the agents above.
   - Produces: a published PR, or a report that names the bound that stopped the run.
5. Allowlist: `git push -u origin *` and `gh pr create *` for the shipper. The security gate still denies a push to `main` and a force push.
6. README, plugin 2.3.0, `claude plugin validate`, `bash test.sh`.
7. Proven on Argos `client-update-nudges` with `/pipeline client-update-nudges` in an Argos session: the PR opens with no question to Max during the run. Human turns and question calls are counted from that transcript against the baseline (R11), and the verifier's verdict on it is compared once against a Fable run (the step 1 risk).

Step 3, the mod and the single command (step 2 is on its PR):

1. `/feature` ends by running `/pipeline` on "go" in the same session, so one command carries a feature from the ask to the PR. Skill change only.
2. A second plugin in the marketplace, `kitsune`, holding the mod, so it can be disabled on its own and the harness keeps working without it (R12). Developed in the session's mods folder with hot reload and `claude plugin test`, then copied into `claude/plugins/kitsune/`.
3. The mod's four pieces:
   - A run log: a `tool.call` hook that appends every denial and every hook decision of a pipeline run to `docs/specs/<feature>/run.log` in the target repo, so a stalled run can be read without the transcript.
   - A pane (`Kitsune`) that lists each pipeline of the session with its feature, stage, model, elapsed time, usage and blockers, drawn from state the pipeline skill writes (a small JSON file under `.git/ranger/pipeline.json`, never committed) and kept in `$.state`.
   - A queue: `/queue <feature>` adds a feature; when the session is idle the mod submits `/pipeline <feature>` for the next one through `$.prompt.submit`, so one session works through several features while Max is away.
   - A status line entry while a pipeline runs: feature and stage.
4. Tests: `*.test.ts` for the log hook, the pane's render on terminal and desktop, and the queue's hand-off, run by `claude plugin test`. `claude plugin validate` for the new plugin and the marketplace.
5. README, marketplace, plugin `kitsune` 0.1.0, `ranger-claude` 2.4.0 for the skill change.
6. Proof, once, for all three steps: `/feature` on a new Argos ask, or `/pipeline client-update-nudges` for a feature that already has its spec, in an Argos session with the mod on. Then the same pipeline once with the mod disabled (R12). Human turns and question calls counted against the baseline (R11).

Step 4, the two gaps from the first real run (homepage PR 7, the two rulings of 2026-10-30 in `rulings.md`):

1. `agents/verifier.md`: where the evidence goes is decided by the repo's visibility, `gh repo view --json visibility`. Private: `docs/specs/<feature>/evidence/` as before. Public, or no answer: the session scratchpad, and the report gains a `Smoke` section that says in words what each file proves.
2. `agents/shipper.md`: the PR body carries the `Smoke` text from the verify report in its brief, and the files only when they are in the repo. No scratchpad path and no local URL in a public repo's PR.
3. `skills/pipeline/SKILL.md`: a fix round that follows the verify stage is builder, review and verify, inside the bound of three. Ship only after a verify run whose verdict is pass, or partial with nothing blocking, on the state that ships. Out of rounds before that means no PR. The ship brief carries that verify report, and the final report names the run.
4. `spec.md` R7 and R8 with their acceptance lines, the README, plugin `kitsune` 3.1.0, `bash test.sh`, `/code-review`, the `pr` skill.

No gate changes, so no gate test changes. The proof is the next pipeline run: a public repo's PR carries text and no files, and a run with a fix after verify shows two verify runs in its report and names the one that passed.

## Tests

- Spikes A and B are the tests of R4 and of the open question. Their outputs are quoted in `rulings.md`.
- R9: the verifier's frontmatter names `sonnet`.
- R11: the before and after counts from steps 3 and 8.
- `bash test.sh` stays green. Step 1 changes no gate, so no gate test changes.

## Review focus

- The shaping skill's failure mode is a skill that reads well and still stops five times. Review it for any instruction that ends a turn before "go".
- The allowlist must not contain a push, a deploy, a delete, or a write outside a repo.

## Risks

- Spike A negative. Step 2 grows by three unattended branches and three tests. Bounded.
- A transcript baseline mixes features. Count one session, name it, accept the noise.
- The Sonnet verifier misses what Fable caught. Run the `sign-names` verification once on both and compare before step 2.
