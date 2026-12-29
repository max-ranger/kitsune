## The Process

### Step 1: Hypothesize, with a confidence number

Before asking anything, write down your current best read of what the user wants in **one sentence**, plus an honest confidence number (0–100%):

```
HYPOTHESIS: You want a way to answer "how are we doing?" in standup, and "dashboard" was the convention that came to mind.
CONFIDENCE: ~30% — missing: who it's for, what "metrics" means in context, and what success looks like
```

The number forces honesty. If you wrote down a high number but can't actually predict the user's reactions to the next three questions you'd ask, the number is wrong. Start at the confidence level you can defend.

When confidence is below ~70%, append a brief reason on the same line — what's still unresolved or missing. This tells the user exactly what the interview needs to surface, and prevents the number from being a vague signal.

### Step 2: Ask one question at a time, each with a guess attached

Format:

```
Q: <one focused question>
GUESS: <your hypothesis for the answer, with the reasoning that produced it>
```

Wait for the user to react before asking the next question.

**Why one at a time, not a batch:**

- The user can't react to your hypotheses if you bury them in a list
- Batches encourage skim-reading and surface answers
- The third question often depends on the answer to the first; asking them all at once locks in the wrong framing
- The user's energy for thinking carefully is finite; spend it one question at a time

**Why attach a guess:**

- The user reacts faster to a wrong guess than they generate an answer from scratch
- It commits you to a hypothesis you can be visibly wrong about, which keeps you honest
- It surfaces *your* assumptions, which is what the interview is meant to expose

The risk here is a polite user agreeing with your guess to be agreeable. Mitigate by being visibly willing to be wrong, and occasionally guess in a direction you expect the user to push back on.

### Step 3: Listen for "want vs. should want"

The most dangerous answers are the ones where the user says what a thoughtful answer *sounds like* rather than what they actually want. Watch for:

- Answers that pattern-match best-practice talk ("I want it to be scalable", "clean architecture") without specifics
- Answers that defer to convention ("the way most apps do it", "the standard approach")
- Phrases like "I should probably…", "I think I'm supposed to…", "good engineering practice says…"
- Buzzwords as goals — when "modern", "scalable", "robust" are the answer instead of a specific outcome

When you hear these, the question to ask is:

> *"If you didn't have to justify this to anyone, what would you actually want?"*

That single question often does more work than the previous five.

### Step 4: Restate intent in the user's own words

When your confidence is high, write back what you now think the user wants. Keep it tight (5–8 lines), use their language where possible, and structure it so the user can confirm or correct line by line:

```
Here's what I now think you want:

- Outcome:      <one line>
- User:         <one line — who benefits>
- Why now:      <one line — what changed>
- Success:      <one line — how we know it worked>
- Constraint:   <one line — the binding limit>
- Out of scope: <one line — what we're explicitly not doing>

Yes / no / refine?
```

Including "Out of scope" is non-negotiable. Half of misalignment is silent disagreement about what is *not* being built.

### Step 5: Confirm — explicit yes, not "whatever you think"

The gate is an explicit "yes." The following are **not** yes:

- "Whatever you think is best." → The user is delegating, which means they don't have 95% confidence either. Re-ask with two concrete options framed as a choice.
- "Sounds good." → Ambiguous. Ask: "Anything you'd refine?" Silence isn't confirmation.
- "Sure, let's go." → Often a polite exit, not an endorsement. Same follow-up.
- Silence followed by "okay let's start." → The user has given up on the interview, not converged. Stop and ask whether you've missed something.

If they correct you, fold the correction in and restate. Loop until you get an explicit yes.

### Step 6: Terminal Turn & Stop Rule (CRITICAL)

When the user confirms the statement of intent with an explicit "yes":

1. **Deliver the confirmed Statement of Intent.**
2. **Offer downstream paths** (offer to save it to `docs/intent/[topic].md`, draft a spec with `spec-driven-development`, or move to task planning after the spec).
3. **STOP YOUR TURN IMMEDIATELY.** Do NOT invoke tools or start downstream work in this turn. Hand control back to the user to choose the next step.

### The 95% Confidence Stop

You're done when you can answer yes to this:

> *Can I predict the user's reaction to the next three questions I would ask?*

If yes, you have shared understanding. Stop interviewing and produce the restate. If no, you're not done; ask the next question.

This is a checkable test, not a vibe. It also has a floor: if you've gone several rounds and still can't predict, that's information about the ask, not a reason to keep grinding. Stop and tell the user: "I've asked X questions and I still can't predict your reactions. Something foundational is missing. Want to step back?"

## Output

## Ranger additions

- Facts are the interviewer's job, never the user's: anything that can be looked up in the repo, the docs, the brain or the web is looked up; the user is asked only for decisions.
- Two questions that find the expensive mistakes: "what would make this a failure even if it technically works?" (the anti-goals) and "what would make you wince if I got it wrong?"
- Batched challenge rounds (the `grill` skill: whole frontier per round, numbered, recommendation attached) are for attacking a plan; the one-question interview above is for understanding an ask. Do not mix them in one turn.

## Builder check

After a spec or design exists, a fresh general-purpose subagent gets this prompt, domain and path filled in:

> You are a talented <domain>. You've been handed a design document and asked to plan building what it describes; you cannot talk to its author. Read <path>. First restate, in three to five sentences and from the document alone, what will be built and how it works. Then report only the questions you'd still need answered before you could plan this well: places where you'd have to guess and a wrong guess would matter. For each, the question and why the answer changes the plan, ranked by importance. Skip what the document leaves to the builder, what you could decide yourself, and wording nitpicks. If nothing important is left, say "nothing important left".

(adapted from obra/superpowers `skills/brainstorming/builder-check-prompt.md`, MIT)

The restatement is the first check. Compare it with what the author meant. Where it is wrong, or describes something that cannot work, the document let a careful reader get it wrong, and that is a finding to fix in the text.

When a plan exists beside the spec, the subagent gets both paths and this addition to the prompt:

> Then compare the two files and list: each requirement no plan step builds or tests, each plan step no requirement asks for, each thing the two files call by different names, each requirement whose pass or fail rests on an adjective without a number or an example (fast, simple, secure), each requirement that is not true in every case it covers (a first run, a send-back and a plain session), and each requirement that leaves an outcome open, such as one that says what happens for one value of a choice (one kind, status or mode) while no requirement says it for another value.

A plan step no requirement asks for is removed, or the requirement is added to the spec. A check that comes back empty, or without the restatement, did not run: start it once more, and if it fails again record that in `rulings.md`. It is never "nothing important left".

(the restatement and the empty-check rule are ideas from google/elephant-goldfish-model, Apache-2.0, and the two-way comparison is an idea from github/spec-kit `templates/commands/analyze.md`, MIT, all in our own words. The two items on cases and on an open outcome are Kitsune's own)
