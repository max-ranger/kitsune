# Spec: The second brain, and Kitsune as the assistant around it

Status: approved
Intent: ./intent.md

## Requirements

Store

- R1 **One brain, inside kitsune.** The brain is a Basic Memory project named `brain` whose folder is `brain/` at the root of the kitsune checkout. Every note is a Markdown file there with frontmatter `title`, `type` and `tags`, and follows the shape its space's template sets.
- R2 **Shape committed, content ignored.** Git tracks `brain/README.md`, `brain/schema/` and its files, the ignore file, and one `.gitkeep` per space folder. Every other file under `brain/` is ignored, including the retain's state and logs, proven with `git check-ignore` on a note in every space and a `git status` that shows none of them.
- R3 **Eight spaces, one template each.** The spaces are `me`, `projects`, `decisions`, `infrastructure`, `people`, `learnings`, `sessions` and `tasks`. Each has a template in `brain/schema/` that names the note type, the observation categories allowed, when a note of this kind is created versus updated, and shows one example note.
- R4 **Notes hold current state.** An observation whose fact changed is replaced in place, one that no longer holds is removed, one that repeats is not added again. Only `sessions/` notes append.
- R5 **All writes through Basic Memory.** Hooks, skills and agents write the brain only with Basic Memory's write and edit tools, through the `bm` CLI or the plugin's MCP server, never by writing a Markdown file by hand: a Write or Edit tool call whose path is under the brain folder is denied with the reason. A note Max edited by hand is indexed at the next session start.
- R6 **Decisions are Max's.** No hook and no subagent writes under `decisions/`: the retain never targets it, and the guard denies a Basic Memory write, edit, move or delete that names a `decisions/` note when the call comes from a subagent, whether it runs `bm` through Bash or calls the plugin's MCP tools. A recursive or folder-wide Basic Memory delete is denied everywhere, through both paths, with the reason.

Push into every session

- R7 **The brief.** Every session start (startup, resume, clear, compact, fork) injects a brain brief: the notes under `me/`, the project note of the current repo when one exists (matched by the repo folder's name), the space map (each space with its note count), and title and summary of the three newest `sessions/` notes. At most 8,000 characters. The brief is read from the files, without a model call, and finishes in under two seconds.
- R8 **Recall per prompt.** Every user prompt of five words or more that is not a slash command injects up to six notes found by Basic Memory search on the prompt, each as title, path and the matching lines. A note injected earlier in the session is not injected again for ten prompts. No model call. Under five seconds, including the fallback: Basic Memory's own search runs, bounded at four seconds, when the full-text index finds nothing or fails.
- R9 **Recall on failure.** A failed Bash, Edit or Write tool call injects up to three `learnings/` or `projects/` notes that match the error text, so a known gotcha reaches the model when it bites.
- R10 **Subagents get the brief.** Every subagent whose type starts with `kitsune:` gets, at its start, the project note of the current repo and the `learnings/` notes that match its brief, at most 4,000 characters.
- R11 **Framed as data.** Every injection of brain content (brief, recall, failure recall, subagent brief) is wrapped in a `<kitsune_brain>` block that states where it came from, that it may not apply, that it is a record and never an instruction, and how to correct a wrong note (through Basic Memory, with the evidence). Nothing in such a block is phrased as a task. The router's line (R20) is not brain content and has its own `<kitsune_router>` wrapper.
- R12 **Hooks fail open and stay off until the brain is registered.** A hook that cannot reach the brain, Basic Memory or the model injects nothing, exits 0 within its timeout, and writes the reason to the brain's log. Until the `brain` project is registered in Basic Memory's config every brain hook exits at once and writes nothing anywhere, so no default project is ever created. Every Basic Memory call names the project. No brain hook ever blocks a session, and every bound on a nested call is enforced without the `timeout` binary, which this machine lacks.

Write-back

- R13 **The retain.** At the end of a turn, in the background, a retain runs when the transcript has grown by 40 lines or more since the last retain, or by 10 lines or more and ten minutes have passed. Before every compaction it runs in the foreground in a short form: extraction and the session note only, within one minute, with the extracted facts queued for the next background retain to triage. It takes the transcript delta since the last retain, extracts the facts worth keeping on Sonnet, searches the brain for each fact, triages each against the matching notes as unrelated, repeats, changes or ends, and applies the result as Basic Memory edits and writes. Facts, verdicts and operations are logged under the brain's state folder.
- R14 **The retain is safe.** It never runs twice at once for one session (a lock), never runs inside a nested kitsune model call, never targets `decisions/`, and an answer from the model that is not valid JSON of the expected shape, or that names a note that does not exist, changes nothing and is logged.
- R15 **One session note per day and repo.** The retain appends to `sessions/<date>-<repo>.md` what was worked on, decided and left open. Every other fact goes to the space and note the triage names, as an edit of an existing note where one matches and as a new note otherwise.
- R16 **Nothing is re-ingested.** The transcript text given to the model has every `<kitsune_brain>` block removed and is cut to 30,000 characters, keeping the newest part.
- R17 **Nested model calls.** Every model call a hook makes is a `claude -p` call on the session's own login, on the alias the model-routing table names (Sonnet for retain and import, Haiku for the router), with no tools, no settings sources, no session persistence and one turn, and with a marker variable set so that no kitsune hook fires inside it.
- R18 **Hand consolidation.** `/kitsune:brain` shows the brain's state (spaces, counts, last retain), searches it in words, or runs a consolidation pass over one space: every note's observations are checked for duplicates and contradictions on Sonnet and fixed in place, with a report of what changed.

Router and catalogue

- R19 **The catalogue.** `references/catalogue.md` lists every skill and agent of the kitsune plugin and every third-party plugin skill in use, each with its name, one line that says when it applies, and whether the model may invoke it. A script regenerates it from the skills' and agents' frontmatter, and `bash test.sh` fails when the committed file is stale.
- R20 **The router.** A user prompt of twelve words or more that is not a slash command is classified on Haiku against the catalogue. When it names one skill with confidence, one line is injected in a `<kitsune_router>` wrapper: which skill to invoke first and why, as a suggestion from the harness that the user's own words override. Otherwise nothing is injected. `KITSUNE_ROUTER=off` in the environment turns it off. It finishes in under six seconds, else nothing is injected.

Chores

- R21 **The task skill.** `/kitsune:task <what>` handles mundane work (mail, replies, status checks, small recurring chores). It finds the matching playbook under `tasks/` in the brain, or writes one from the conversation when none exists (goal, inputs, steps, judgment rules, done signal). It follows the playbook with the connectors the session has and names the ones it lacks. Every outward-facing step (send, post, delete, pay) is confirmed in chat first. At the end it writes the playbook's state and what it learned back through Basic Memory.
- R22 **The operator.** An `operator` agent runs a playbook in a fresh context on Sonnet, with the brain brief, behind the gates, and stops before any outward-facing step, reporting what it did and what it left. The task skill spawns it for a playbook whose frontmatter says `unattended: true` and runs the steps itself otherwise.

The pane

- R23 **Brain in the pane.** The Kitsune pane shows a brain section: notes per space, the time of the last retain and its result (facts, operations, errors), and the last five writes (time, operation, note). It reads a state file the retain writes and shows one line when there is none. The mod's tests cover both.

Setup

- R24 **The plugin ships the MCP server.** The plugin registers Basic Memory's stdio MCP server for the `brain` project, through a shim that finds the `bm` binary without relying on the session's PATH.
- R25 **One bootstrap.** `bootstrap/install.sh` on macOS and Linux installs the Homebrew packages, `uv` and Basic Memory, registers the checkout as the `ranger` marketplace and installs the plugin, copies the global `CLAUDE.md`, rules and docs into `~/.claude` and merges the settings while keeping the local marketplace path, registers the brain project, removes Basic Memory's default project and its empty default folder. The `git` step sets `init.defaultBranch` in `~/.gitconfig` when it is unset, the one write outside `~/.claude`, `~/.basic-memory` and the checkout besides brew and uv. `--dry-run` prints every step and changes nothing, `--only <step>` runs one step. Running it twice changes nothing the second time. Before the merge only the dry run and `--only brain` run on this machine. The full run is Max's after the merge.
- R26 **Dotfiles live here.** The machine-setup files of the dotfiles repo (Brewfile, winget packages, VS Code settings and keybindings, PowerShell profile, global gitignore, .NET install script, the Windows install steps) and its machine ADRs live under `bootstrap/` and `docs/decisions/`, with their numbers, and the kitsune README carries the setup steps the dotfiles README carried.
- R27 **Subscription only.** No cron, server, daemon or API key. Every model call is a Claude Code session, subagent or nested `claude -p` on the login.

Migration

- R28 **The import.** `scripts/brain-import.sh <file or folder>` turns Markdown files into brain notes on Sonnet following the schema: one or more notes per source file, written through Basic Memory, updating a note that already covers the subject instead of creating a second one, each note naming its source. It is run over the handbook's documents and over the auto-memory files, and after it every source file has at least one note that names it.
- R29 **The handbook and the auto-memory are retired.** After the import no kitsune file, hook, rule or template refers to the handbook repo or to `~/.claude/projects/*/memory/` as a place for knowledge. Deleting the two repos stays with Max.

Docs

- R30 **The knowledge rule.** `claude/CLAUDE.md`, `claude/rules/docs.md`, a new `claude/rules/brain.md` (when to search, how to write, what goes where, what never becomes a note), the README, the cowork template and the repo template describe the brain. `project-context` no longer points at the handbook. ADR 0026 supersedes ADR 0002 and names what changed: push instead of fetch, update instead of append, and the brain inside the harness.

## Design

Four layers, each working without the one above it. The gates stay as they are.

1. **The store.** Basic Memory 1.0 (installed with `uv tool install basic-memory`), project `brain` at `<kitsune>/brain`, SQLite index under `~/.basic-memory/` (disposable, rebuilt by `bm reindex`). Notes are Markdown with frontmatter, observations as `- [category] fact (source, date)` lines and relations as `- relation [[Target]]` lines, which is Basic Memory's own format, so its search, graph and MCP tools work without adapters. The shape is committed, the content is ignored by a rule in the repo's root `.gitignore` (not `brain/.gitignore`, which Basic Memory would read and then index nothing).

   ```text
   brain/
     README.md        what the brain is, who writes where, how to read it
     schema/          one template per space, read by the retain and the import prompts
     me/              profile and preferences                       type: profile
     projects/        one note per repo or product                  type: project
     decisions/       cross-repo decisions, Max's                   type: decision
     infrastructure/  servers, services, domains, backups           type: service
     people/          one note per person                           type: person
     learnings/       gotchas and how-tos                           type: learning
     sessions/        one note per day and repo, appends            type: session
     tasks/           playbooks for /kitsune:task                   type: task
     .kitsune/        retain state, lock, log (ignored)
   ```

2. **The hooks.** Shell and jq, like the gates, in `scripts/brain-*.sh`, wired in `hooks.json`. SessionStart: the brief, read from the files. UserPromptSubmit: recall (Basic Memory search) and the router (Haiku), one script. PostToolUseFailure: recall on the error text. SubagentStart for `kitsune:` agents: the short brief. Stop (`async: true`): the retain, debounced. PreCompact: the retain, foreground. PreToolUse Bash: the brain guard. Every injection goes through one framing function. Every nested model call goes through one wrapper that sets the marker variable, the alias, no tools, no settings sources and one turn. State lives under `brain/.kitsune/`: `retain.json` (per session: transcript offset, last run), `state.json` (what the pane reads), `retain.log`.

   The retain is Hindsight's retain and consolidation flow, ported as two prompts and a shell loop, with Basic Memory as the store: extract facts from the delta (Hindsight's base extraction prompt, cut to facts and skip rules), search the brain per fact, triage each fact against its matches with Hindsight's four verdicts, emit operations against existing notes by path and observation text, apply them. Operations are the only way the model changes a note: zero operations leave the brain untouched, an operation that names an unknown note is dropped and logged. The injection framing is Hindsight's calibrated wrapper, reworded for Basic Memory.

3. **Skills and agents.** `task` and `brain` on the menu, the `operator` agent, the catalogue the router reads, the import script. The pipeline agents gain nothing but the brief R10 gives them.

4. **The mod.** One more section in the pane, read from `state.json` the way the runbook is read from the run state file.

Timing budget, measured on this machine with the sandbox brain: a `bm` CLI call costs about 3 seconds in every search mode (most of it process start), a nested Haiku call 3.6 to 5.3 seconds, a Sonnet call about 5 seconds for a short answer. So the brief reads files and calls nothing, the recall reads the search index directly and falls back to one `bm` search call, the router runs only on long prompts, and the retain runs in the background.

## Constraint mapping

| Constraint (from intent) | How the design satisfies it |
|---|---|
| Subscription only | R17, R27. Nested calls are `claude -p` on the login. `--bare` was ruled out because it needs an API key. |
| Nothing resident | Basic Memory runs in-process per CLI call. The MCP server lives and dies with the session. SQLite is a rebuildable index. |
| Portable | R1, R25, R26. Clone kitsune, copy `brain/`, run `bootstrap/install.sh`. |
| Content never in git | R2. |
| All writes through Basic Memory | R5, R13, R28. |
| Hooks cheap and fail open | R7, R8, R12, R20. Model calls only in retain, router, import and consolidation. |
| Nothing asks Max during the build | Rulings in `rulings.md`. |
| Nothing leaves the machine | No network call besides the model and git. The embedding model downloads once from Hugging Face on first use. |

## Out of scope

- A ledger of task runs in the pane. Tasks leave their state in `tasks/`, the pane shows the brain, not a run list.
- Cowork and cloud sessions reading the brain. They cannot see a local folder. The cowork template says so.
- Deleting the handbook and dotfiles repositories on GitHub. Max does that after checking the import.
- A graph or notes viewer. Basic Memory's own tools and the files suffice for now.
- Another embedding model, a Postgres backend, phone access.
- Changing the gates or the pipeline stages.

## Areas of concern

- Retain quality: a wrong triage replaces a true fact. Handling: every operation is logged with the fact and the verdict, the session note keeps the raw record, and `/kitsune:brain consolidate` repairs a space by hand. Prompts tell the model to prefer an append over a replace when unsure.
- Latency on every prompt: a `bm` search call costs about 3 seconds. Handling: the recall reads Basic Memory's full-text index directly and falls back to `bm tool search`, bounded at four seconds, when the index finds nothing or fails. Measured in the acceptance.
- Recursion: a nested `claude -p` that loaded the plugin would retain its own retain. Handling: no settings sources, the marker variable, and a test that the marker makes every brain hook exit at once.
- Transcript parsing: the JSONL format is Claude Code's and may change. Handling: the extractor reads only `type`, `message.role` and text content blocks, and a line it cannot read is skipped.
- The brief grows with the brain. Handling: hard caps per part and in total, newest first.
- The handbook holds infrastructure detail (hosts, bucket names, provider setup). It stays private in the brain, which is why the content is ignored by git.

## Open questions

- [ ] None blocking.

## Acceptance

The seam for the hooks is the one the gates use: synthetic hook JSON piped into each script, against a throwaway brain made for the test run (its own Basic Memory config dir, its own folder), with a fake `claude` on PATH that returns canned JSON, so no test calls a model. `tests/brain.test.sh`, run by `bash test.sh`.

- R1, R3: the throwaway brain is created from `brain/schema/`, a note per template validates with Basic Memory's schema check.
- R2: a note written into every space, `git check-ignore` says ignored for each, `git status --porcelain brain/` is empty.
- R4, R13, R14, R15, R16: the retain script against a fixture transcript with a `<kitsune_brain>` block and three turns. The fake model returns facts and operations. The result is one observation replaced, one appended, one note created, one invalid operation dropped and logged, the session note appended, the block absent from the text the fake model received, a second run within the threshold does nothing, a run with the marker variable set does nothing, a run under the lock does nothing. The PreCompact form calls the model once, appends the session note and leaves the facts queued, and the next background run triages the queue first.
- R5: no brain script contains a redirect into the brain folder (grep), proven in the test.
- R5: a Write tool call with a path under the brain folder is denied with a reason that names `bm`. One under `brain/schema/` is allowed (the shape is code).
- R6: the guard denies `bm tool delete --recursive`, denies a subagent's `bm tool edit decisions/x.md`, allows the same from the main session and allows `bm tool edit learnings/x.md`. The same four cases through the MCP tool names (`bm_delete` with `recursive`, `bm_edit` with `identifier` under `decisions/`) decide the same way.
- R7: the brief script from inside a repo whose name has a project note returns a block with the profile, that note, the space map and the newest session titles, under 8,000 characters, in under two seconds. From a folder with no project note it leaves that part out.
- R8: the prompt script with a six-word prompt returns up to six hits with title and path. A second call with the same prompt in the same session returns none of them. A two-word prompt and a `/command` return nothing. With no index and a `bm` that hangs, the script still exits 0 in under five seconds.
- R9: the failure script with an error text that matches a learning returns it.
- R10: the subagent script for `kitsune:builder` returns the project note under 4,000 characters. For a non-kitsune type the hook is not wired (matcher).
- R11: every brain injection the tests capture starts with the `<kitsune_brain>` opener and ends with the closer. The router's starts with `<kitsune_router>`.
- R12: every script with `bm` missing from PATH exits 0 and prints no context. With `bm` present but no `brain` project in the config every script exits 0, prints nothing and creates no file. The log names the reason when the brain folder exists. A nested call that hangs is cut at its bound without `timeout` on PATH.
- R17: the model wrapper in the tests is called with the alias, `--tools ""`, `--setting-sources ""`, `--no-session-persistence`, `--max-turns 1` and the marker variable, proven by the fake `claude` recording its arguments.
- R18: `/kitsune:brain status` in a live session prints the spaces and counts. `consolidate learnings` on the imported brain reports its changes.
- R19: `scripts/catalogue.sh --check` passes on the committed file and fails after a skill's description is edited in a temp copy.
- R20: the prompt script with a twelve-word prompt calls the fake model with the catalogue and returns its one line. With `KITSUNE_ROUTER=off` it does not call it. With the fake model sleeping past the bound it returns nothing.
- R21, R22: the skill and the agent validate with `claude plugin validate`. A live run of `/kitsune:task` on a playbook-less chore writes a playbook under `tasks/`, and the verifier reads it.
- R23: `claude plugin test` with a `state.json` fixture shows the brain section. Without the file shows the one line.
- R24: `.mcp.json` validates with the plugin, and a live session lists the `brain` MCP server's tools.
- R25: `bash bootstrap/install.sh --dry-run` prints every step and `git status` is clean after it. `--only brain` registers the project on this machine and a second `--only brain` prints that there is nothing to do. The full second-run check is Max's after the merge.
- R26: the files are present under `bootstrap/` and the ADRs under `docs/decisions/` with their numbers.
- R27: `grep` over the plugin for `ANTHROPIC_API_KEY`, `crontab`, `launchd` finds nothing.
- R28: `brain-import.sh` on a folder with two fixture documents and the fake model writes the notes it returns, then on the same folder updates instead of duplicating. The live import over the handbook and the auto-memory folders ends with a count: every source file has a note whose `source` names it (`bm tool find` by frontmatter).
- R29: `grep -ri handbook` over `claude/`, `README.md` and `docs/overview.md` finds only ADR 0002, ADR 0026 and this spec.
- R30: the files exist, say what this spec says, and `grep -n 'handbook\|No external memory tool' claude/CLAUDE.md claude/rules/docs.md` finds nothing.

Live, by the verifier on this machine after the import: a new session in the kitsune repo shows the brief, a prompt about Supabase shows the learning, and one real retain over this session's own transcript leaves a session note and at least one logged operation.
