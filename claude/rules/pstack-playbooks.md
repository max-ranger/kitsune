---
paths:
  - "**/references/pstack/**"
  - "**/references/pstack-names.md"
---

# pstack's playbooks

Short checklists for one kind of coding work each, copied unchanged from `cursor/plugins` (MIT, pinned in the kitsune plugin's `references/NOTICE.md`). The index below says which one fits. The text of a playbook is upstream's and is never edited.

- Each playbook is one file under `~/Code/kitsune/claude/plugins/kitsune/references/pstack/skills/poteto-mode/`, named below by its path from there. Read it with the Read tool before the work it fits. No skill loads it.
- The playbooks were written for Cursor and for pstack's own skills. `~/Code/kitsune/claude/plugins/kitsune/references/pstack-names.md` says what each such name means here. Read it with the first playbook of a session.
- A rule, a repo's `AGENTS.md`, a gate, a skill's own steps and an agent's own file outrank a pstack playbook wherever they differ. Nobody but Max merges, a code commit comes after its review, and a pipeline agent asks nobody.
- In your reply, name each playbook you read and the step it shaped.
- A playbook in the brain's `tasks/` space, which the `task` skill and the operator run, is another thing. This rule says nothing about it.

## Index

- `playbooks/bug-fix.md`: A fault to correct. Reproduce it, find the cause by evidence, ship the smallest fix.
- `playbooks/perf-issue.md`: One thing is too slow. Measure, fix, measure again.
- `playbooks/hillclimb.md`: One number to improve over many attempts against a target.
- `playbooks/runtime-forensics.md`: A diagnosis that needs evidence from a running process.
- `playbooks/trace-forensics.md`: A diagnosis from a capture that already exists: a profile, a heap snapshot, a trace.
- `playbooks/investigation.md`: A question about the code that ends in an answer and no code change.
- `playbooks/feature.md`: Building new behaviour in a session once its shape is decided. Feature-sized work still starts with `/kitsune:feature`.
- `playbooks/refactoring.md`: A change of structure that must keep behaviour.
- `playbooks/prototype.md`: A design or approach decision that a throwaway build settles faster than a discussion.
- `playbooks/visual-parity.md`: Moving a screen or a component to new code that must look the same.
- `playbooks/multi-phase-plan.md`: Planning a change that lands as more than one pull request.
- `playbooks/autonomous-run.md`: A run that goes on without Max until a stated condition holds.
- `playbooks/pause-safely.md`: Max says to pause, and another session must be able to resume.
- `playbooks/session-pickup.md`: Taking over work another session began.
- `playbooks/authoring-a-skill.md`: Writing or changing a skill.
