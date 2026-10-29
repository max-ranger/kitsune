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

Step 2, the unattended loop, detailed once step 1 is merged:

- Agents `builder`, `reviewer`, `shipper` in `agents/`, aliases only, `permissionMode: dontAsk`, effort per R9. The verifier gains the boot-and-smoke step, reading the run instructions from the target repo's `AGENTS.md`.
- An orchestrator skill that runs build, review, fix, verify and ship with the bounds of R5 and the blocker batching of R6, appending to `rulings.md`.
- `references/model-routing.md` holds the R9 table.
- Gate tests for any ask path spike A sends to the scripts.
- Proven on a second Argos feature with no spec yet, which also proves R1.

Step 3, the mod, detailed once step 2 holds:

- `/feature` becomes a command that runs the shaping skill and then the pipeline.
- The policy of R3 at `tool.check`, every answer logged. A pane per pipeline. A queue per session.
- `claude plugin test` suite. Proven to be optional: the step 2 run repeats with the mod disabled.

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
