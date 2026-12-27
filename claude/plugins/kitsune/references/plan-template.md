### Step 4: Write Tasks

Each task follows this structure, whether it lands in the markdown task list or as an item in an external tracker (see Output Files):

```markdown
## Task [N]: [Short descriptive title]

**Description:** One paragraph explaining what this task accomplishes.

**Acceptance criteria:**
- [ ] [Specific, testable condition]
- [ ] [Specific, testable condition]

**Verification:**
- [ ] Tests pass: [the repository's focused-test command]
- [ ] Build succeeds: [the repository's build command]
- [ ] Manual check: [description of what to verify]

**Dependencies:** [Task numbers this depends on, or "None"]

**Files likely touched:**
- `src/path/to/file.ts`
- `tests/path/to/test.ts`

**Estimated scope:** [Small: 1-2 files | Medium: 3-5 files | Large: 5+ files]
```

### Step 5: Order and Checkpoint

Arrange tasks so that:

1. Dependencies are satisfied (build foundation first)
2. Each task leaves the system in a working state
3. Verification checkpoints occur after every 2-3 tasks
4. High-risk tasks are early (fail fast)

Add explicit checkpoints to the task list target:

```markdown
## Checkpoint: After Tasks 1-3
- [ ] All tests pass
- [ ] Application builds without errors
- [ ] Core user flow works end-to-end
- [ ] Review with human before proceeding
```

## Task Sizing Guidelines
## Plan Document Template

```markdown
# Implementation Plan: [Feature/Project Name]

## Overview
[One paragraph summary of what we're building]

## Architecture Decisions
- [Key decision 1 and rationale]
- [Key decision 2 and rationale]

## Task List

### Phase 1: Foundation
- [ ] Task 1: ...
- [ ] Task 2: ...

### Checkpoint: Foundation
- [ ] Tests pass, builds clean

### Phase 2: Core Features
- [ ] Task 3: ...
- [ ] Task 4: ...

### Checkpoint: Core Features
- [ ] End-to-end flow works

### Phase 3: Polish
- [ ] Task 5: ...
- [ ] Task 6: ...

### Checkpoint: Complete
- [ ] All acceptance criteria met
- [ ] Ready for review

## Risks and Mitigations
| Risk | Impact | Mitigation |
|------|--------|------------|
| [Risk] | [High/Med/Low] | [Strategy] |

## Open Questions
- [Question needing human input]
```

When tasks live in an external tracker, keep the Task List section above as an ordered index of tracker item IDs or links instead of a duplicate checklist.

## Parallelization Opportunities

When multiple agents or sessions are available:

- **Safe to parallelize:** Independent feature slices, tests for already-implemented features, documentation
- **Must be sequential:** Database migrations, shared state changes, dependency chains
- **Needs coordination:** Features that share an API contract (define the contract first, then parallelize)

## Ranger additions

From obra/superpowers `skills/writing-plans` and mattpocock/skills `to-tickets` (both MIT), distilled:

- **Interfaces per task.** `Consumes:` what this task uses from earlier tasks, exact signatures. `Produces:` what later tasks rely on, exact names and types. An implementer sees only their own task; this block is how neighbouring tasks agree on names.
- **Requirements per task.** `Requirements:` the numbers of the spec's requirements this task builds or tests, as in `R2, R5`. A task that serves none says `none` and why, as a refactor step that prepares a later one does. The reviewer's coverage check reads this line in both directions.
- **Vertical slices.** Every task ends in something demoable through a real seam (an endpoint answers, a screen renders, a CLI prints), not a layer. The exception is a wide refactor: one mechanical change whose blast radius fans across the codebase; sequence it expand → migrate → contract so each step ships green.
- **Review Focus.** The five input classes or failure modes the spec implies that no task's tests exercise, each with why it would bite a person. The verifier starts there.
- **Self-review before handing over.** Spec coverage: every requirement points at a task, and every task names its requirements or says `none` with the reason. Type consistency: names and signatures used in later tasks match what earlier tasks define. Proportion: a plan several times longer than its spec is a transcript of the program, not a plan; replace code blocks with the one sentence that decides something.

From pstack's playbooks (cursor/plugins, MIT), byte copies next to this file under `pstack/skills/poteto-mode/`, by pointer. `pstack-names.md` next to this file says what the names in them mean here.

- **A refactor step names its pin.** A task that changes structure and keeps behaviour names the test, snapshot or harness that holds the behaviour before anything moves, as step 1 of `playbooks/refactoring.md` says. Type check and lint are no pin.
- **A hillclimb step names its bounds.** A task that must move a number over many attempts against a target, the work of `playbooks/hillclimb.md`, names the metric, the target and the most attempts it gets. Without that ceiling the builder records a blocker.
- **More than one pull request.** A pipeline run builds one pull request, so the plan covers the first one. Order the whole change as `playbooks/multi-phase-plan.md` says, then name the later pull requests as follow-ups, in landing order with what each waits for: in the spec's `Out of scope` section and in one row of `rulings.md`, which the shipper puts into the pull request.
- **Throughput checkpoint.** A plan that more than one agent builds writes the four lines of step 3 of `playbooks/feature.md` before its order. A plan one agent builds leaves them out: its order is the checkpoint.

From pstack's skills, byte copies next to this file under `pstack/skills/`:

- **A verification skill comes first.** When the spec's Acceptance names a state to look at in the running app and the repo has no `.claude/skills/verify-<app>/`, the plan's first task creates it as `pstack/skills/create-verification-skill/SKILL.md` says, in the feature's own pull request. The task ends with the check that git sees the folder, as the paragraph "Verification skill" of the builder's file says (`agents/builder.md`, one folder above this file), also when the session builds the work itself. A repo with no app to run gets no such task.
