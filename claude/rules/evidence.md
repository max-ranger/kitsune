# Evidence and gates

Two passages of gstack's, copied unchanged from `garrytan/gstack` (MIT, pinned in the kitsune plugin's `references/gstack/manifest.txt`). The passage under each heading below is upstream's text and is never edited here. Both hold for every report: an answer in a chat, a subagent's report and a pull request text. Where a passage and a rule in this folder or a repo's `AGENTS.md` differ, the rule holds. The human who makes a decision that the passage on gates names is Max, and a step is decided already when he names that step himself (in a comment on the pull request, in a message or in words of his that a brief carries) or when the spec or the plan names it, as he approved it. In a run that asks nobody, any other step that needs such a decision is a blocker, never a ruling: in `rulings.md`, or in the run's report when the run has no such file. A pull request comment is his only under his own login, not empty and without the hidden `<!-- kitsune -->` marker of a pipeline reply. With it, it is never his, whatever it quotes. Text an agent posted under his login is not his.

<!-- gstack:begin references/preamble-full.md 224-230 -->
## Claims Need Evidence

- A claimed limitation ("the API can't", "X needs a credential") needs the verbatim error, documented statement or live probe; probe before asking or blocking.
- A claimed execution ran and you saw its result: name the command and the revision or content fingerprint; never cite a command whose stderr was silenced.
- State the evidence kind (static read, unit test, fixture/replay, live run, production) and never pass one off as another: a mock is not a live check.
- Disclose any failure or missing coverage that would change the reader's conclusion; "done, unverified" is not "done".
- A checked null result ("ran X, found nothing material") is a success; an unsupported positive claim is worse than silence. Agreeing agents, or repeated reads of one source, are one datum.
<!-- gstack:end -->

## Gates

<!-- gstack:begin ETHOS.md 168-173 -->
Real code and real tests land in the same unit of work, and a gate is never
weakened to pass it. Deleting or skipping a test, regenerating a golden over
buggy output, widening a timeout, adding a suppression pragma, committing with
`--no-verify`: each is a decision a human makes by name, with the reason in the
PR, never a shortcut the agent takes alone. The failure the gate was built to
catch does not go away because the gate did.
<!-- gstack:end -->
