# Intent: the pipeline starts one send-back by itself

Status: ready
Author: Maximilian Ranger

## Problem

A pipeline run that uses its fix rounds opens the pull request anyway and names what is still open at its top. Then it stops and waits for Max. In the five runs sorted on 2026-12-29 every run waited for his word after the ship, one or two messages a run, and his answer was the same each time: "Close the nits" or "Close the findings". The waits were hours long, three of them overnight. Max named "runs still wait for me" as one of four things that make the loop a failure.

A second thing hurts next to it. After a send-back the top of the pull request text still names the findings of the ship as open. In pull request 104 a session rewrote that top by hand. No file asks an agent to do it.

## Proposed outcome

- A first run that ships with findings named as open goes on with one send-back for those that wait on no decision of his, without a word from Max. Max decided this on 2026-12-29 with the words "Start it itself".
- It is one send-back. What is still open after it is named in its reply and at the top of the pull request, and then Max decides, as today.
- The reply, the pull request text and the pane each say that the pipeline started this send-back and that Max asked for none of it.
- After every send-back the top of the pull request text says what is open now.
- A run that ships with nothing open behaves as before.

In the five sorted runs this removes the first wait of each run. It does not remove every wait: four of the five needed a second message from Max.

## Affected users & systems

- Max, who reads the pull request, the reply and the final report.
- The pipeline skill and the shipper agent.
- The mod: its limit of three send-backs per pull request, and the pane.
- One new script that rewrites one section of a pull request text through `gh`.

## Constraints

- The pull request still opens when the rounds are used and names what is open at its top. The send-back the run starts comes after that ship.
- Each run keeps its bound: two fix rounds and one more for nits alone, in a first run and in a send-back alike.
- A pull request closes its own nits and small gaps. No ruling leaves one open by choice.
- Nobody but Max merges. No message leaves the machine in his name beyond the pipeline's own replies with their marker and the pipeline's own pull request text.
- The pipeline's own finding is never Max's word. A step that `rules/evidence.md` reserves for him stays his.
- Max named four things that would make this a failure even if it works as specified: the reply or the report ends with a question whether to close findings, he cannot tell whose send-back it is, it spends hours on findings that were not right, and it pushes to a pull request he is reading, has merged or has closed.

## Open questions

None.
