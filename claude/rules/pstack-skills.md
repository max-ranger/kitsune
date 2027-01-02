---
paths:
  - "**/references/pstack/**"
  - "**/references/pstack-names.md"
---

# pstack's skills

pstack's skills, as far as Kitsune took them: each is a short method for one kind of work, copied unchanged from `cursor/plugins` (MIT, pinned in the kitsune plugin's `references/NOTICE.md`). The index below says which one fits. The text of a skill is upstream's and is never edited.

- Each skill is one file under `~/Code/kitsune/claude/plugins/kitsune/references/pstack/`, named below by its path from there. Read it with the Read tool before the work it fits. The Skill tool does not load it.
- The skills were written for Cursor and for pstack's other skills. `~/Code/kitsune/claude/plugins/kitsune/references/pstack-names.md` says what each such name means here. Read it with the first skill of a session.
- A rule, a repo's `AGENTS.md`, a gate, the steps of a skill of Kitsune's and an agent's own file outrank a pstack skill wherever they differ. No model of another vendor runs, nobody but Max merges, and a pipeline agent asks nobody.
- In your reply, name each skill you read and what it shaped.

## Index

- `skills/architect/SKILL.md`: Code whose shape is open. Make two sketches of the types, signatures and module boundaries, then pick one.
- `skills/figure-it-out/SKILL.md`: Work that fits no playbook, such as a large migration or a change in many parts. Design its phases first.
- `skills/why/SKILL.md`: A question why the code is the way it is. Answer from the commits and the pull requests, with citations.
- `skills/tdd/SKILL.md`: A bug with a cheap test path, or Max asks for a failing test first.
- `skills/blast-radius/SKILL.md`: What a change could break outside its diff. Find the one fact that makes it safe and prove it with a run.
- `skills/interrogate/SKILL.md`: Max asks to interrogate, challenge or stress-test a change or a design. In a session only.
- `skills/in-your-own-words/SKILL.md`: The goal of a request is unclear. Restate what Max wants and which problem it solves.
- `skills/ketchup/SKILL.md`: Catching Max up after a long turn or a run. First what waits on him, then what changed.
- `skills/bro/SKILL.md`: Max did not follow the last message. Say it again in plain words.
- `skills/correct/SKILL.md`: The same mistake was corrected twice. Make it impossible with a check before another rule.
- `skills/create-verification-skill/SKILL.md`: A repo with an app has no written way to start it and drive it as a user does.
- `skills/maintain-verification-skill/SKILL.md`: Max asks to audit a repo's verification skill against its app. In a session only.
- `skills/typescript-best-practices/SKILL.md`: Reading or editing a TypeScript file.
