# Spec: pstack's skills at the place of work

Status: approved
Intent: ./intent.md

Words used below. A **skill** is one folder of pstack's `skills/` folder, named by its folder name. It is a file an agent reads, never a skill the Skill tool loads. The **page** is upstream's page that maps Cursor's names to Claude Code. The **copies folder** is the plugin's folder of pstack byte copies. The **pin file** is the file in it that pins each copy to a git blob id. The **copy script** is the script that copies and checks those files. The **skills rule** is the new always-on rule. The **playbooks rule** and the **names reference** exist since the second take. A **skill pointer** is the path of a copied skill's file with the copies folder in front of it. A **verification skill** is a folder a product repo keeps under `.claude/skills/verify-<app>/`, which says how to start the app and drive each feature the way a user does. A **full verify** is the verifier's run on the whole change. A **fix check** is its short run after one fix round.

## Requirements

### The copies

- R1 Each of these eighteen files is in the copies folder at the path upstream gives it, byte for byte as the pinned commit holds it: the page, the main file of each of the thirteen skills `architect`, `blast-radius`, `bro`, `correct`, `create-verification-skill`, `figure-it-out`, `in-your-own-words`, `interrogate`, `ketchup`, `maintain-verification-skill`, `tdd`, `typescript-best-practices` and `why`, the three files of the feature map example of `create-verification-skill`, and the patterns file of `typescript-best-practices`.
- R2 The pin file pins each of the eighteen with one line that holds its git blob id.
- R3 The pin file's commit line and every line it had before are unchanged.
- R4 None of these skills has a folder anywhere in the copies folder: `arena`, `reflect`, `show-me-your-work`, `technical-writing`, `unslop`.
- R5 The copy script is unchanged.
- R6 The copy script's check passes on the repo's copies.
- R7 The test of the copy script writes out the pin file's line of each of the eighteen, so a file that leaves the folder together with its line fails the test.

### The skills rule

- R8 A rule that loads in every session, with no path filter, has one line per copied skill: its path from the copies folder, then the work it fits.
- R9 The skills rule has thirteen index lines and none for anything else.
- R10 The skills rule says where the copies are, that a skill's file is read with the Read tool before the work it fits, and that the Skill tool does not load it.
- R11 The skills rule says where the names reference is and that it is read with the first skill of a session.
- R12 The skills rule says that a rule, a repo's agent guide, a gate, the steps of a skill of Kitsune's and an agent's own file outrank a pstack skill wherever they differ.
- R13 The skills rule says that no model of another vendor runs, that nobody but Max merges and that a pipeline agent asks nobody.
- R14 The skills rule says that a reply names each skill that was read and what it shaped.
- R15 The skills rule is Kitsune's own text. It has no `pstack:begin` marker and no sentence of upstream's.
- R16 The index line of `interrogate` says that it is for a session only.
- R17 The index line of `maintain-verification-skill` says that it is for a session only.

### The names reference

- R18 The names reference says that it covers the copied skills as well as the playbooks, where the skill copies are, and that the skills rule is their index.
- R19 The names reference says that every fixed point holds for a copied skill as it holds for a playbook.
- R20 The names reference says that no model of another vendor runs, and that where a copy asks for more than one model the models are Claude's, by alias.
- R21 The row of `architect` says that in a session the byte copy is read before the plan.
- R22 The row of `architect` says that in a pipeline run the plan is the shape.
- R23 The row of `interrogate` says that in a pipeline run the reviewer does it and the copy is not run.
- R24 The row of `interrogate` says that in a session the byte copy is read, and that the phases it takes from the arena skill are two or three fresh subagents through the Agent tool, each in its own worktree, on Claude's models.
- R25 The row of `interrogate` says that in a session each finding's command is run again before the finding is kept.
- R26 The row of `arena` says that in a pipeline run a copied skill's step that runs an arena is skipped.
- R27 The row of `arena` says that in a session a step that asks more than one model the same question is answered by two or three fresh subagents on Claude's models, whose answers the session merges.
- R28 The row of `tdd` says that in a pipeline run the byte copy is read for a fix item with a cheap test path.
- R29 The row of `tdd` says that in a pipeline run every requirement keeps its test or its acceptance step, also where the copy says to add no test.
- R30 The row of `tdd` says that in a session the byte copy and the testing rule hold.
- R31 The row of `why` says, for a pipeline run and for a session, that the byte copy is read and that the record is `git log -S`, `git blame`, the pull request's discussion and a search of the brain.
- R32 The row of `figure-it-out` says that in a pipeline run work outside a step's scope is a blocker.
- R33 The row of `figure-it-out` says that in a session the byte copy is read in the feature skill before the plan, when the work fits no playbook.
- R34 The row of `figure-it-out` says that its checkpoint before a long run is the feature skill's go, and that nothing else waits for Max.
- R35 The row of the mode file names its Principles section, and says for a pipeline run and for a session that the principles rule is that section.
- R36 A row for `how` says that in a pipeline run the agent reads the code itself with Grep, Glob and Read.
- R37 The row for `how` says that in a session the Explore agent does a wide search, and the same three tools do the rest.
- R38 A row for `/visualize` says that in a pipeline run it is not used, because a report is text.
- R39 The row for `/visualize` says that in a session it is a Mermaid diagram in the reply or the session's own chart tool, and never an invented number.
- R40 One row covers the eight other copied skills: `blast-radius`, `bro`, `correct`, `create-verification-skill`, `in-your-own-words`, `ketchup`, `maintain-verification-skill`, `typescript-best-practices`.
- R41 That row says that in a pipeline run the byte copy is read when the agent's own file, or a rule with a path filter that loads for the work, names it, and is skipped otherwise.
- R42 That row says that in a session the byte copy is read, and that the skills rule says which work it fits.
- R43 The names reference says that a name with no row is looked up on the page, and that a name found in neither is skipped and named in one line of the reply.
- R44 The names reference has a section on the page: where the copy is, and that the table of the names reference holds first.
- R45 That section says that the page's `<pstack>` folder is the copies folder, which holds only what the pin file names, so a skill file that is not there was not taken.
- R46 That section says that `/pstack:<name>` is no command here and that Max is never told to type one.
- R47 That section says that `TodoWrite` is the session's task list, and that a pipeline agent keeps the list in its report.
- R48 That section says that `pstack:poteto-agent` and `pstack:comment-sicko` do not exist here: a session uses a general-purpose subagent, and a pipeline run skips the step.
- R49 That section says that `pstack-models.md` and `setup-pstack` are not used, and that the model routing table and the agent files name the models.
- R50 That section says that `gh pr create` gives way to the `pr` skill in a session and to the shipper in a pipeline run.
- R51 That section says that there is no Bugbot here and that a step which needs it is skipped.
- R52 The names reference spells no full model id.
- R53 Every name that had a row before this change still has exactly one row.

### The verifier

- R54 The verifier's file says that in a full verify its second look reads `blast-radius` and takes its steps 1 to 5 for the diff: the one fact the change is safe because of, proven with one script that runs the real code.
- R55 The verifier's file says that this script is written in the scratchpad directory and never in the repo.
- R56 The verifier's file says that the script's text and its output are pasted into the report.
- R57 The verifier's file says that the proof gets about ten minutes, and that a fact not proven by then is `unproven`.
- R58 The verifier's file says that a fact the run disproves goes under `Blocking`.
- R59 The verifier's file says that an unproven fact goes under `Gaps`.
- R60 The verifier's report has a `Blast radius:` line that holds the fact, the step of the skill's scale it reached, and the proof or `unproven`.
- R61 The verifier's file says that a fix check runs no blast radius and that its `Blast radius:` line says so.
- R62 The verifier's file names the scratch script among the places the verifier writes.
- R63 The verifier's file says that in a repo with a verification skill the verifier reads it before it starts the app, and follows its launch, drive, evidence and cleanup steps in place of the generic tools. The sentence is part of the boot and smoke step, which a full verify and a fix check both run.
- R64 The verifier's file says that the evidence still goes to the folder the boot and smoke step names, in a private repo and in a public one.
- R65 The verifier's file says that a step of the verification skill that fails because of the diff is an item under `Blocking`, with the step and its output, in each of its three cases: the app no longer does what the feature file says, the diff changed that behaviour and left the feature file as it was, or the diff wrote that step wrong.
- R144 The verifier's file says that a step of the verification skill that fails for a reason the diff did not cause is a line under `Gaps` with the step and its output.
- R66 The verifier's file says that the verifier fixes neither the verification skill nor the app.
- R67 The boot and smoke step is unchanged for a repo without a verification skill.
- R125 The verifier's file says that when nothing in the diff runs, because it changes only text such as docs, rules or agent files, the proof is skipped, the `Blast radius:` line reads `not applicable` with that reason, and nothing goes under `Gaps`.
- R126 The verifier's file says where the names reference is, on the line that sends it to `blast-radius`.
- R127 The verifier's file says that the verification skill's launch command stands for the one the agent guide names, also when the agent guide names none.

### The builder

- R68 The builder's file says that for a plan step which creates the repo's verification skill the builder reads `create-verification-skill` in full and does its sections 1 to 4, with `.claude/skills/` where the copy says `.cursor/skills/`.
- R69 The builder's file says that the questions of that skill are answered from the code, that what the code does not answer is a row in `rulings.md`, and that nobody is asked.
- R70 The builder's file says that section 5 of that skill is skipped.
- R71 The builder's file says that the files of the verification skill are written with the Write and Edit tools only.
- R72 The builder's file says that a denied write there is a blocker, that the builder goes on with the next step that does not depend on it, and that it never writes there with a Bash command in its place.
- R73 The builder's file says that the builder stops every process it started for the skill's proof run, and no other.
- R74 The builder's docs check also searches the repo's verification skill, when the repo has one, for sentences its change made false. The docs check runs in a build brief and in a fix brief alike.
- R75 The builder's report names each of pstack's skills it read and the step it shaped, or says that it read none.
- R128 The builder's file says that after the first file of the verification skill is written the builder asks git whether an ignore rule hides it, and that when the rule is in the repo's own `.gitignore` it adds three lines at the end of that file which let git see `.claude/skills/verify-<app>/` and nothing else under `.claude/skills/`.
- R129 The builder's file says that an ignore rule in any other file is a blocker, that a folder git still does not see after the three lines is a blocker too and the three lines are taken out again, and that the files are never added with `git add -f`.
- R145 The builder's file says that the evidence step of the verification skill it writes sends evidence to the folder the caller names, and to a new temp folder when the caller names none, and that the skill never picks a path inside the repo by itself.
- R146 The builder's file says that the evidence of the builder's own proof run goes to the scratchpad directory, the one place outside the repo it writes to for this step.
- R151 The builder's file says that after the last file is written no file of the skill's folder is left ignored: a file another ignore rule hides is renamed or moved inside the folder.
- R152 The builder's file says that a helper script of the skill is called with `bash <script>`.

### The plan template

- R76 The plan template says that when the spec's Acceptance names a state to look at in the running app and the repo has no verification skill, the plan's first task creates it as `create-verification-skill` says, in the feature's own pull request.
- R77 The plan template says that a repo with no app to run gets no such task.
- R147 The plan template says that this task ends with the check that git sees the folder, as the builder's file says, also when the session builds the work itself.

### The feature skill

- R78 The feature skill says that where the shape of the change is open (its types, signatures or module boundaries), it reads `architect` before the round and sketches two shapes.
- R79 The feature skill says that a shape which is hard to reverse becomes a question of the round, with both sketches as its options. Hard to reverse is what the round's own list names so: the stack, the data model, hosting, identity, a public contract.
- R80 The feature skill says that any other shape is picked, and the pick is a row in `rulings.md`.
- R81 The feature skill says to read `figure-it-out` before the plan when the work fits no playbook of the playbooks rule, and to take its phases A and B for the plan's order.
- R82 The feature skill's one-screen summary names the skills that were read, with the playbooks.
- R131 The feature skill says that the two shapes are sketched in the session and not in a file.

### The reviewer

- R83 The reviewer's file says that a change which only fails to follow a pstack skill is no finding, neither blocking nor a nit.
- R84 The reviewer's docs pass covers the repo's verification skill, when the repo has one and the diff changes what it describes.

### The retro

- R85 The retro agent's file says that of the rules that were missed again, the one that cost Max the most comments and commits may get one check per run, and that this check counts among the three changes.
- R86 The retro agent's file says that a rule that was missed again still opens no rule change.
- R87 The retro agent's file says to read `correct` before it writes the check, and where the names reference is.
- R88 The retro agent's file says that the step of `correct` which reads commits and review comments adds no evidence, and that the evidence list of the file stays the whole of it.
- R89 The retro agent's file says that the check is a test, a lint rule or a hook script in the repo the run was in, and never product code.
- R90 The retro agent's file says that a fix by architecture or by types is a proposal in the report, with the files it would touch, and that the retro builds none of it.
- R91 The retro agent's file says that the mistake needs a pushed commit of the pull request that held it and that Max's own commit or a send-back later corrected.
- R92 The retro agent's file says that the check is built in the folder the agent runs in, on a branch of its own cut from the fetched default branch, and not in a second worktree, because the review gate counts a review only for the folder it ran in.
- R93 The retro agent's file says that the check is proven twice: it fails in a new worktree of the commit that held the mistake, with the check's files copied in and what it needs to run installed, with an output that names the mistake, and it passes in the agent's own folder, which holds the merge.
- R94 The retro agent's file says that the repo's test and lint commands from its agent guide run before the check is staged, and that the `code-review` skill runs on the staged diff before the commit.
- R148 The retro agent's file says that a failure for any other reason than the mistake proves nothing.
- R149 The retro agent's file says that after an edit made for the review both proofs and the test and lint commands run again before the commit.
- R150 The retro agent's file says that the proof worktree is brought back to its commit before it is removed: a file that was there before is restored, a new one is deleted, until `git status --porcelain` prints nothing there.
- R153 The retro agent's file says that when the check was already committed, the commit is taken back first with a soft reset to the commit id the agent noted when it cut the branch, so that no commit holds the check.
- R154 The retro agent's file says that the agent notes the commit id of the check's branch right after it cuts the branch.
- R95 The retro agent's file says that the check has a published pull request of its own, opened through the `pr` skill, and that the rule changes keep theirs.
- R96 The retro agent's file says that the check's commit is of type `test`, or `chore` for a lint rule or a hook script, and that its body holds the evidence and both outputs of the proof.
- R97 The retro agent's report names the check: its pull request with the two outputs of the proof, or the proposal and why it stayed one, or that there is none.
- R98 The retro agent's description says that it opens pull requests for at most three changes, which are rule changes and at most one check.
- R99 The retro skill's description keeps every trigger phrase it had, and says that the agent proposes at most three changes.
- R100 The retro skill passes on the check's part of the agent's report.
- R101 The committed catalogue matches the two changed descriptions.
- R135 The retro agent's file says that a mistake which a fix round removed before the push gets no check and is a proposal.
- R136 The retro agent's file says that a mistake which is still in the merge commit gets no check and is a proposal.
- R137 The retro agent's file says that the check is taken out again, on disk and in the index, and written as a proposal when it cannot be shown to fail on the mistake.
- R138 The retro agent's file says that the check is taken out again, on disk and in the index, and written as a proposal when the test and lint commands are not green after one repair.
- R139 The retro agent's file says that the check is taken out again, on disk and in the index, and written as a proposal when a gate asks or denies.
- R140 The retro skill starts the retro agent with a worktree of its own, so that the review and the commit of a check share one folder.
- R141 The retro skill removes the folder the agent left when a check was committed in it, without force, and says so when that fails.
- R142 A retro that writes no check reads the same evidence and opens the same rule changes as before this change.
- R143 Both descriptions hold no colon followed by a space, so that a strict reader of the frontmatter takes each as one value.

### The pipeline skill

- R102 The pipeline skill says to read `ketchup` and `bro` before it writes its report.
- R103 The pipeline skill says that the report's second line is one sentence that names what waits on Max, or says that nothing does. This holds for a run that ends in a pull request and for a run that stopped.
- R104 The pipeline skill says that each blocker and each open finding that waits on Max is written as an action item: the call, the pick, what it changes for him, the evidence and the risk.
- R105 The pipeline skill says that every line the orchestrator writes itself is in plain words, and that a stage report and a line that is copied as it stands stay as they are.
- R106 The pipeline skill says that the parts of the report keep their order and their content, and that none is cut to save words.
- R132 The pipeline skill says where the names reference is, in the paragraph that sends it to `ketchup` and `bro`.

### The TypeScript rule

- R107 The TypeScript rule names the main file of `typescript-best-practices` and its patterns file by path, to be read before the first edit of a TypeScript file, in a session and in a pipeline run alike.
- R108 The TypeScript rule says that its own bullets, the project's lint and the project's agent guide outrank that skill.
- R109 The TypeScript rule keeps its path filter.

### What a repo keeps

- R110 The docs rule's layout names the verification skill's folder as something a repo with an app keeps in git.
- R111 The global instructions file names the verification skill in its sentence on what a repo keeps in git.
- R112 The README, the repo template's agent guide, the Cowork template and the brain's template for a project note each name the verification skill in their sentence on what a repo keeps.
- R130 The project template of the ignore file, which every new repo copies, lets git see a folder `.claude/skills/verify-<app>/` and its files, and still ignores every other folder under `.claude/skills/` and every other file under `.claude/` but the settings file.

### What stays as it is

- R113 The shipper's file, the `pr` skill and its templates, the bug skill, the model routing table, every hook script, every git hook, the mod, the principles rule and the playbooks rule are unchanged.
- R114 Kitsune's own agent guide keeps its sentence on what this repo keeps, since this repo has no app to run.

### The records

- R115 The NOTICE file names the eighteen files as taken, with the day, and the skills rule as Kitsune's own text.
- R116 The NOTICE file no longer lists the page as not taken.
- R117 The NOTICE file names each skill that was not taken with its reason, and says that `opening-a-pr`, `unslop` and `technical-writing` wait for the follow-up on the pull request text.
- R118 The NOTICE file's steps for a re-sync cover the skills: the test's line per file, the skills rule and the rows of the names reference.
- R119 The README's list of rules names the skills rule.
- R120 The README's paragraph on the references names the copied skills, the page and the skills rule.
- R121 The README's paragraph on the agents names the verifier's blast radius, the builder's verification skill and the retro's check.
- R122 The agent guide's line for the test of the copy script says that it also checks the pointers at pstack's skills.
- R123 The plugin's version is 4.13.0.
- R124 The full suite passes, with the validation of the plugin and of the marketplace run and not skipped.
- R133 The README's sentence on what a merge starts says that the retro opens pull requests for at most three changes, rule changes and at most one check.

## Design

**Whole files, upstream's layout.** The eighteen files are copied whole into the copies folder under the path upstream uses. The pin file gains one line per file. The copy script already copies and checks any path a line of the pin file names. A trial on a scratch copy of the folder showed it for these paths, the new top folder of the page and the deeper folders of the two skills with reference files included: copy, check, a second copy and a second check all exit 0 with the eighteen lines added. So the script does not change.

**The Cursor tree, not the port.** Upstream holds pstack twice: the Cursor tree and a port for Claude Code. The port differs in five of the thirteen skills, by two lines each that point at the page. The other eight are the same file. The copy script reads only the Cursor tree, and the page is the same file in both. So the copies come from the Cursor tree, and the names reference points at the page once for all of them.

**Read, never loaded.** The copies sit under the references folder, not under the plugin's own skills folder, so the engine registers none of them and the catalogue lists none. An agent reads a copy with the Read tool when a rule, a skill or an agent file sends it there. That is how the principles and the playbooks already work.

**Three carriers.** Text loads only where a file already loads. The skills rule reaches every session. A pointer in an agent file, a skill file, the plan template or the TypeScript rule reaches the moment the work is done, and each names the plugin's own path, so it holds before Max's setup step copies the rule into his home folder. A row of the names reference reaches an agent that meets a skill's name inside a playbook or inside another skill. Two skills have the skills rule and a row as their only carriers: `in-your-own-words` and `maintain-verification-skill`. `tdd` and `why` reach the builder through the bug-fix playbook and their rows, `why` also through the investigation playbook, and the feature playbook names `interrogate`.

**Each skill once, where its work is.** The verifier gets `blast-radius`, because it has the Write tool for the proof script and the reviewer does not. The builder gets `create-verification-skill`, because the skill's fourth section is a real run of the app. The retro agent gets `correct`, because a rule that was missed again is exactly the repeat that skill is about. The pipeline skill gets `ketchup` and `bro` for its one message to Max. The feature skill gets `architect` and `figure-it-out`, before the round and before the plan.

**The names reference says little about the new skills.** What an agent does with a skill is said once, in the file that sends it there. The names reference repeats none of it. It has one row for the eight skills that need no translation, and it changes the rows of the names that now have a copy.

**The page second, the table first.** The page maps Cursor's tool names, subagent fields and paths, which the skills use throughout. It also sets up things Kitsune does not have: a models rule, slash commands of the pstack plugin, two pstack agents. So the table of the names reference holds first, the page fills the rest, and one short section lists the parts of the page that do not hold.

**No second vendor.** `arena` is not copied. Three copied skills send work to it. In a pipeline run that step is skipped. In a session it is two or three fresh subagents on Claude's models.

**Blast radius in the full verify only.** The fix check already skips the second look, and a fix is the size of its finding. The proof script is scratch: its text and output go into the report, which the pipeline hands on. It is not kept in the repo, since the boot and smoke step empties the evidence folder at its start.

**A verification skill is a contract, not knowledge.** The docs rule already keeps a file that code or CI reads in the repo. A verification skill is such a file: agents run it. So it lives in the repo under `.claude/skills/`, where the engine also finds it as a project skill, and the sentences that say what a repo keeps name it.

**The ignore file hides the folder today.** The project template of the ignore file ignores everything under `.claude/` but the settings file, and nearly every repo of Max's copied it. A verification skill written there would be in no `git status`, so the reviewer would not see it and the shipper would not commit it. Three more lines let git see `.claude/skills/verify-<app>/` and nothing else: a trial in a scratch repo showed it. The template gains them, and the builder adds them to a repo whose own ignore file hides the folder. An ignore rule from anywhere else that hides the folder is a blocker, since the builder must not force the add. A file inside the folder that another rule still hides is renamed or moved.

**A write under `.claude/` can be refused.** The engine treats that folder as protected: depending on the permission mode a write there is asked, judged or denied. The builder cannot change that and must not route around it. So a denied write is a blocker, the run goes on, and the pull request says so.

**One check per retro, in its own pull request.** A check is code, and rule text is docs. They get separate branches, so a rule change never waits on the review of a check. The check must fail on the run's own mistake, or it is only a proposal. That mistake must be in a commit that was pushed and later corrected, since nothing else is a tree anyone can check out. A mistake that a fix round removed before the push was caught by the pipeline itself, and one that is still in the merge commit would need product code to pass.

**The check is built where the review runs.** The review gate accepts a code commit only when `code-review` ran in the same folder, for the same commit. The retro agent makes its rule changes in a second worktree, which works for docs and never for code. So the retro skill starts the agent with a worktree of its own, and the check is written, reviewed and committed in that folder. A trial showed three things: in such a folder the record of a review skill lands in that folder's git data, the agent may still add and remove a second worktree for its rule changes, and an agent of the plugin gets such a folder like any other. Nobody writes a review record by hand.

**The tests** live in the test of the copy script, the seam that already checks the repo's own copies and the playbook wiring. They pin each new line of the pin file, check both directions between the skills rule and the thirteen names, tie each index line to words of its own description, resolve every skill pointer in Kitsune's own files, and check the words of each new sentence in the file that must hold it.

## Constraint mapping

| Constraint (from intent) | How the design satisfies it |
|---|---|
| Upstream's text is never retyped | Byte copies through the copy script, pinned by blob id (R1, R2, R6). The skills rule and every wired sentence are Kitsune's own words (R15) |
| Nothing from the clone is run | The copy script reads git objects from the clone and runs nothing in it |
| No other vendor's model, no poller, no outside message | `arena` is not copied (R4), and R13, R20, R24, R26 and R27 say what stands for it |
| Max merges, no commit before review, no question in a run | R13 and R19. The builder asks nobody (R69). The retro's check is reviewed before its commit and opened as a pull request (R94, R95) |
| A pull request closes its own nits and small gaps | R19 keeps that fixed point for the skills |
| No less autonomy, no setup nobody calls | Pointers at the place of work (R54 to R109). A denied write is a blocker and the run goes on (R72). Nothing new asks Max |
| The copy script and every gate stay | R5, R113 |

## Out of scope

- The follow-up run "PR text", which starts after this pull request is merged, because it changes the pin file, the NOTICE file, the names reference and the same test. It copies the playbook `opening-a-pr` and the skills `unslop` and `technical-writing`, and it changes the `pr` skill, its five templates, its Azure DevOps page and the shipper. Max decided its shape on 2026-12-26: upstream's six plain headings replace the five templates, the body stays under 40 lines, empty headings are dropped, no emoji in a heading, titles stay as they are, open findings stay on top, and the pipeline's record sits in a folded block, on Azure DevOps in the first comment thread.
- The skills `show-me-your-work` and `reflect`, which Max did not pick, and every other skill the NOTICE file lists as not taken.
- A verification skill for Kitsune itself. This repo has no app to run.
- A change to the pipeline's stages, its bounds, the model routing or any gate.
- Running the machine setup. Max copies the changed rules into his home folder with the setup's config step, from the main checkout.
- The brain's project note. The retro writes it after the merge.

## Areas of concern

- The skills rule costs context in every session. Handling: one line per skill, no upstream text, no examples.
- A verification skill has never been written by a builder, and Kitsune has no app to try it on. Handling: the tests prove the text, and the pull request lists the first real use as not verified.
- The write under `.claude/skills/` may be refused. Handling: R72, and the pull request names the risk.
- The blast radius adds minutes to every full verify. Handling: one fact, one script, about ten minutes (R57).
- A retro check can be noise. Handling: at most one per run, only for a rule missed again, proven on a pushed commit that held the mistake, or else a proposal (R85, R91, R93, R135 to R139, R148 to R150).
- Every retro now runs in a worktree of its own, also one that writes no check. Handling: the agent's steps for rule changes are unchanged (R142), a trial showed its worktree commands still run there, and the pull request lists the first real retro as not verified.
- No agent of this build's own run loads the new paragraphs, since the plugin loads from the main checkout. Handling: the tests prove the text, and the pull request lists the first real use as not verified.

## Open questions

None.

## Acceptance

The seam is the test of the copy script, which the full suite runs, together with the copy script's own check. A requirement on wording is proven by the test where a string can show it, and by a read of the sentence for the rest. This repo has no app, so no state in a running app is named.

- R1, R6: the copy script's check exits 0 on the repo's copies.
- R2, R7: the test's line per file finds each line of the pin file.
- R3: `git diff` of the pin file against the merge base shows added lines only.
- R4: the test finds no folder of the five names in the copies folder.
- R5, R113: `git diff --stat` against the merge base lists none of those files.
- R8, R9, R16, R17: the test finds, for each of the thirteen names, one line of the skills rule that starts with its path and holds the literal words of its work, and counts thirteen lines in all that start with a hyphen after the line `## Index`. A read confirms that the words name the work.
- R10 to R14: the test finds the words of each bullet in the skills rule. A read confirms each sentence.
- R15: the test finds no `pstack:begin` in the skills rule. A read confirms that no sentence is upstream's.
- R18 to R20, R43 to R51: the test finds the words of each sentence in the names reference. A read confirms the rest.
- R21 to R42: the test finds the words in the cell of the row for the case each one names. A read confirms the rest of each cell.
- R52: the test finds no model id in the names reference.
- R53: the test's check of one full row per earlier key still passes.
- R54 to R66, R68 to R75, R76 to R82, R83 to R100, R102 to R108, R135 to R141: the test finds the words of the sentence in the file that must hold it, on a line with its pointer or its anchor. A read confirms the sentence.
- R67: a read of the boot and smoke step against the base branch: nothing but the new sentences on the verification skill and the changed list of places changed.
- R125 to R129, R131, R132, R144 to R154: the test finds the words of the sentence in the file that must hold it, on a line with its pointer or its anchor. A read confirms the sentence.
- R130: the test copies the template into a throwaway repo as its ignore file, with no global git config, and asks git: a file under `.claude/skills/verify-app/` and one in a folder below it are not ignored, a file under `.claude/skills/other/` is. `.claude/settings.local.json`, `.claude/agents/a.md` and `.claude/CLAUDE.md` are ignored too, and `.claude/settings.json` is not.
- R133: a read of the sentence.
- R142: a read of the retro agent's file against the base branch: its evidence list and its steps for a rule change are unchanged but for the words "rule" and the sentence on the exception.
- R143: the test finds no colon followed by a space in the value of either description.
- R101: the catalogue check passes.
- R109: the test finds the path filter in the first lines of the TypeScript rule.
- R110, R111: the test finds the verification skill's folder in the docs rule and in the global instructions file. A read confirms the sentences.
- R112, R114 to R122: a read of each file.
- R123: a read of the plugin's metadata file.
- R124: `bash test.sh` exits 0, and its output shows the two validations as run, with no line that says they were skipped.
