# Writing good tests

The value bar below is gstack's and is for the author of a test. The rest of this file is distilled from obra/superpowers `skills/test-driven-development/writing-good-tests.md` (MIT) and is the checklist the verifier and the author run. The rules that load with a test file are in `~/.claude/rules/testing.md`.

## Value bar, before a test is written

For whoever writes a test. The lines between the marker lines are gstack's, unchanged, from `test-audit/SKILL.md`, pinned by `gstack/manifest.txt` next to this file. Here the bar decides whether and how a new test is written, and it never removes a test that exists. A requirement of the spec keeps its test or its acceptance step, whatever the four answers are. For such a test the bar decides its shape, a row in an existing test or a test at the real boundary. Only a new test that no requirement asks for is dropped. The verifier judges tests by the gates and the mutation check below, not by this bar.

<!-- gstack:begin test-audit/SKILL.md 80-87 -->
**Test value bar.** Propose or write a test only with all four answers; otherwise extend an existing test or drop it:

1. What observable behavior, invariant or independent contract does it protect?
2. What credible regression makes it fail?
3. Why does existing coverage not already catch that? Prefer adding a row to an existing table-driven test or shared fixture over a near-duplicate.
4. Does it need a production seam (export, flag, wrapper, injection hook) that no production caller needs? If yes, test at the real boundary instead.

A test that breaks under a behavior-preserving refactor asserts implementation: rewrite it at the owning boundary, unless exact output is the declared contract (goldens, prompt bytes, wire formats).
<!-- gstack:end -->

## Gate before writing the test body

Name the production change that would make this test fail.

- Cannot name one → redesign the test around an observable behavior.
- "The source text changed" → run the artifact and assert its effects instead.
- Only an intentional decision would → that is a change detector; test the behavior that depends on the decision.

Confirm the expected value is derived without the code under test. If it reuses the code's logic or helpers, replace it with a literal or a hand-checked fixture.

## Gate before adding a mock or helper

List the real method's side effects; keep the ones the test depends on real and mock the slow or external level below them. Mock responses mirror the complete real structure. A method only tests call lives in test utilities, not production. About to assert on the mock itself? Unmock it or delete the assertion.

## Mutation check, before finishing a test file

Mentally mutate the production code; at least one test should fail for each realistic mutation:

- wrong constant or argument
- wrong branch handler
- missing state change or side effect
- empty or default return
- missing validation for zero, empty, nil, unauthorized or malformed input

A mutation nothing catches marks the behavior as unprotected, or the test as tautological.

## Warning signs

- Setup and assertion share the same object, guaranteeing equality
- The test can fail only through a crash or a missing selector
- The test fails on every intentional change, never on accidental breakage
- Expected values hidden behind loops, builders or helpers
- The test greps source text, or asserts a removed symbol stays removed
- The test exists for coverage and checks no outcome
- An assertion checks a mock test id, or fails if the mock is removed
- A method called only from test files
- Mock setup is more than half the test, or "just to be safe"
