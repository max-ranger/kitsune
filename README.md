<p align="center"><img src="assets/brand/splash-2.webp" width="1254" height="1254" alt="Kitsune"></p>

# Kitsune

> Max Ranger's personal agent OS for [Claude Code](https://claude.com/claude-code): the `kitsune`
> plugin (deterministic gates, SDLC skills, the pipeline agents, the mod), the global rules, the repo template,
> and the autonomous pipeline that turns one shaping conversation into a runnable, reviewed pull request.

One user, one machine, the Max subscription. Nothing hosted, no API key, no cron.
What the repo is and how it is reviewed: [AGENTS.md](AGENTS.md). The specs of features in flight: [docs/specs/](docs/specs/). Everything else about the repo is in the brain.

## Contents

1. [Install](#install)
2. [Setup](#setup)
3. [The `kitsune` plugin](#the-kitsune-plugin)
4. [The brain](#the-brain)
5. [How a change flows](#how-a-change-flows)
6. [Per-project template](#per-project-template)
7. [Cowork template](#cowork-template)
8. [Third-party plugins in use](#third-party-plugins-in-use)
9. [Maintaining this repo](#maintaining-this-repo)
10. [Credits](#credits)

## Install

Install Claude Code, clone this repo to `~/Code/kitsune`, then run the bootstrap. Nothing is symlinked: the repo is the record, and the script copies into `~/.claude` only the files that differ.

```bash
curl -fsSL https://claude.ai/install.sh | bash
git clone git@github.com:max-ranger/kitsune.git ~/Code/kitsune
bash ~/Code/kitsune/bootstrap/install.sh --dry-run   # what it would change
bash ~/Code/kitsune/bootstrap/install.sh
```

It installs the Homebrew packages, `uv` and Basic Memory, adds this checkout as the `ranger` marketplace and installs `kitsune@ranger`, copies `claude/CLAUDE.md`, `claude/rules/` and `claude/docs/` into `~/.claude`, merges `claude/settings.json` into the live settings (the repo's keys win, the allow lists are joined, the live `ranger` marketplace entry stays), installs the kitsune git hooks (see below), and registers `brain/` as the Basic Memory project `brain`. `--only <step>` runs one step. Windows has `bootstrap/install.ps1` with the same steps.

- [`claude/CLAUDE.md`](claude/CLAUDE.md): global instructions, about 30 lines. Everything detailed is a rule.
- [`claude/rules/`](claude/rules): always-on `output.md`, `simplicity.md`, `git.md`, `docs.md`, `brain.md`, `testing.md`, `writing.md`, `principles.md` (pstack's index of its 24 principles), `evidence.md` (gstack's passages on evidence for a claim and on gates), `pstack-playbooks.md` (which of pstack's playbooks fits which work), `pstack-skills.md` (which of pstack's skills fits which work). Path-scoped, loaded only when matching files are touched: `csharp.md`, `dart.md`, `flutter-ui.md`, `shell.md`, `typescript.md`, `vue.md`, `web-interface.md`.
- [`claude/settings.json`](claude/settings.json): model, advisor model (the model the session asks for a second opinion at decision points), output style, `enabledPlugins`, `extraKnownMarketplaces` (this repo as marketplace `ranger`), and the `permissions.allow` list for unattended runs. No hooks: they live in the plugin.
- [`claude/docs/loop-engineering.md`](claude/docs/loop-engineering.md): the rule for unattended loops. [`claude/prompts/`](claude/prompts): paste-in prompt snippets.

## Setup

[`bootstrap/`](bootstrap) holds the machine setup: the Brewfile, the winget manifest, the PowerShell profile, the project `.gitignore` template, the .NET install script, and the two install scripts. [`bootstrap/README.md`](bootstrap/README.md) has the steps for macOS and Windows and the manual ones (git identity, SSH signing, .NET).

A new machine is one clone of kitsune plus a copy of the `brain/` folder from the old one, then `bootstrap/install.sh`.

## The `kitsune` plugin

[`claude/plugins/kitsune/`](claude/plugins/kitsune), published by [`.claude-plugin/marketplace.json`](.claude-plugin/marketplace.json) at the repo root as marketplace `ranger`. `settings.json` declares the marketplace and enables the plugin, so Claude Code installs it on startup. To force it:

```bash
claude plugin marketplace add max-ranger/kitsune      # GitHub (cloud sessions)
claude plugin install kitsune@ranger
# a machine with a checkout (what bootstrap/install.sh does): sessions load the plugin from it
claude plugin marketplace add ~/Code/kitsune
# a machine installed from GitHub, after a release: bump "version" in .claude-plugin/plugin.json, then
claude plugin update kitsune@ranger
```

**Hooks** (`hooks/hooks.json` to `scripts/*.sh`, bash and jq, tested with synthetic input):

| Gate | Event | What it does |
|---|---|---|
| `security-gate` | PreToolUse Bash | deny or ask on force-push, `rm -rf ~`, DROP TABLE, publish, pipe-to-shell. A push with `--force` or `-f`, a `+refspec` or `--mirror` is denied, also next to `--force-with-lease`. `--force-with-lease` alone passes. A push to `main` is asked in repos without a `develop` branch and when a variable or `cd -` hides the repo. In a repo with `develop` the `pre-push` git hook refuses it. `docker run` without `--name` and `docker compose up` or `run` without a project name (`-p`, or `name:` in the file) ask |
| `git-hooks-gate` | PreToolUse `git commit`, `git push`, `git config` | ask when the kitsune git hooks are not in effect in the repo (missing, out of date, or overridden by the repo's own `core.hooksPath`), when the command does not name the repo readably (a variable or `cd -`), when the commit or push stands behind a command the gates do not read through (`sudo git commit`, `timeout 5 git push`, `xargs git push`: the call is still judged by every gate) or has `HOME`, `PATH`, `XDG_CONFIG_HOME` or a `GIT_` variable outside a short pass list set for it (`GIT_DIR=... git commit`, `env -i git push`), on `--no-verify`, on a git command that sets `core.hooksPath` for itself, and on `git config` that writes `core.hooksPath` |
| `commit-hygiene` | PreToolUse `git commit` | ask when junk (`.DS_Store`, logs, scratch) is staged |
| `review-gate` | PreToolUse `git commit` | **deny until `/code-review` ran since the last commit** in the committed repo. Docs-only commits are exempt, shell and PowerShell scripts count as source. Bypass only by launching Claude Code with `RANGER_SKIP_REVIEW=1`, never from a command or a settings file |
| `pre-commit-checks` | PreToolUse `git commit` | eslint and tests (JS), `flutter analyze` and tests (Dart), `dotnet test` in the solution above each staged C# file (.NET), in the session's repo. Failures block |
| `design-pretrigger` | PreToolUse Edit/Write | once per session, the first UI-file edit is denied with "decide whether `emil-design-eng` or `impeccable` runs first" |
| `config-protection` | PreToolUse Edit/Write | **ask before an edit to an existing lint, format or analyzer config** (ESLint, Prettier, Stylelint, Biome, `analysis_options.yaml`, `.editorconfig`, rulesets, Ruff, their ignore files). tsconfigs and `Directory.Build.props` ask only when a check setting changes. Also asks when a code edit adds an inline suppression |
| `format-on-save` | PostToolUse Edit/Write | prettier, rustfmt, gofmt, dart format, `dotnet format whitespace` |
| `track-edits`, `track-skills`, `track-tests` | PostToolUse, PreToolUse Bash | markers under `.git/ranger/` for the gates |
| `verify-gate` | Stop | **block (at most twice) when code was edited and no test ran after the last edit**. A run counts only when a runner ran as a command whose failure would have failed the whole command, after the edit, in the edited file's repo |
| `loop-guard` | PreToolUse, PostToolUse, PostToolUseFailure, every tool | **deny a subagent's call when the same call, or the same round of two or three calls, came back with the same result three times in a row**. Results are compared exactly, so a result that prints a new time is a new result. Only the engine's two timing fields, `durationMs` and `totalDurationMs`, are left out of the comparison. Main sessions are never checked |
| `project-context` | SessionStart | says where knowledge lives (the brain) and what the repo keeps (`AGENTS.md`, the specs), asks a repo whose `AGENTS.md` has no Review section to add one, and says when the kitsune git hooks are not in effect in the repo. Counts the session start and adds one warning line per hook event (SessionStart, UserPromptSubmit, PreToolUse, Stop) whose own scripts left no run record for 7 days and 5 session starts |
| `brain-brief` | SessionStart | the brain brief: the `me/` notes (the ones Max had to repeat a correction for first, then the newest), the repo's project note, the notes per space, the three newest session notes. Before them one line when the newest three or more nested model calls of a model all failed and the last one is under a day old, with the fix for an expired login. Reads files, no model call |
| `brain-prompt` | UserPromptSubmit | up to six brain notes that match a prompt of five words or more, none seen in the last ten prompts. A note is kept when it holds at least half the weight of the prompt's words, rare words weighing more, or has two of them in its title or file name. On twelve words or more, Haiku suggests one skill from the catalogue (`KITSUNE_ROUTER=off` turns it off). `scripts/router-eval.sh` measures its picks against the prompts in `tests/fixtures/router-eval.tsv`, by hand |
| `brain-failure` | PostToolUseFailure | up to three `learnings/` or `projects/` notes that match the error |
| `brain-subagent` | SubagentStart `kitsune:` | the project note and the matching learnings for the plugin's agents |
| `brain-guard` | PreToolUse Bash, Write/Edit, brain MCP tools | **deny a hand-written file in `brain/`, a folder-wide delete, and an agent's write under `decisions/`** |
| `brain-retain` | Stop (background), PreCompact | extracts the facts worth keeping on Sonnet, triages each against the matching notes, and edits them in place. Only what Max said or confirmed and what the work showed reaches a note. A suggestion of the assistant is written to the day's session note as `[proposed]` and waits there until Max confirms it in the same session. Debounced: 40 new transcript lines, or 10 and ten minutes. An append writes observation lines only and a `find_replace` changes one whole line, anything else is dropped and counted. A correction Max had to repeat is counted for the note that already held it, in `brain/.kitsune/repeats.json`, never as a note line |

Every wired script first sources [`scripts/_ran.sh`](claude/plugins/kitsune/scripts/_ran.sh), which leaves a run record, `~/.claude/kitsune/ran/<script>`, with builtins only once the folder exists (`KITSUNE_STATE` names another folder). `project-context` reads the records.

**Git hooks** (`git-hooks/`, installed by `bash bootstrap/install.sh --only git-hooks` to `~/.claude/git-hooks` behind the global `core.hooksPath`). They run for every commit and push in every repo, from the terminal too. Each fails only on a finding, prints the reason with the line `repeat with --no-verify` for a false alarm, and passes when it cannot do its check, unless it already made a finding. Then it runs the repo's own hook of the same name from `.git/hooks`, and a forwarder does the same for the other client hooks and the server-side hooks of a local bare repo. `push-to-checkout` has no forwarder: one there would replace git's own working tree update for `receive.denyCurrentBranch=updateInstead`.

| Hook | What it refuses |
|---|---|
| `pre-commit` | a staged `.env` (not `.env.example` and its kind) or key file, and an added line that looks like a secret (AWS, GitHub, `sk-`, Stripe and Slack keys, a private key block, a connection string with a password, a credential literal). Prints file, line and pattern name, never the secret. A file git treats as binary (a NUL byte, or `-diff` or `binary` in `.gitattributes`) is not scanned and is named in one "not checked" line |
| `pre-push` | an update of an existing `main` or `master` in a repo with a `develop` branch, a rewrite or delete of `main`, `master` or `develop`, and a branch the desktop app named (`claude/<slug>-<six hex>`) until it is renamed `<type>/<slug>` |

All PreToolUse decisions are JSON on stdout with `exit 0`. An `exit 2` would discard the JSON and turn every ask into a silent block. The git gates parse the whole command with [`scripts/_git-cmd.sh`](claude/plugins/kitsune/scripts/_git-cmd.sh) and judge each git invocation in the repo it targets. No gate accepts a bypass or evidence the agent can produce on its own.

**On the menu:** `/kitsune:feature`, `/kitsune:pipeline <feature>`, `/kitsune:queue <feature>`, `/kitsune:brain`, `/kitsune:task <what>` and `/kitsune`. Bare `/feature`, `/pipeline` and `/queue` also run while no other command has the name. Every other skill sets `user-invocable: false`: the model and the agents call it, and asking in words works, such as "open a PR".

**Skills** (`skills/`): `feature` (`/kitsune:feature`, one shaping conversation, one approval, then intent, spec, plan and rulings are written together), `retro` (for the mod after a merge, spawns the retro agent), `pipeline` (`/kitsune:pipeline <feature>`, send-back when the branch has an open PR, otherwise build, one full pass by two reviewers, the verifier and up to five readers of gstack's review texts at the same time, at most two fix rounds and one more for nits alone, each followed by a check of that fix alone, and ship, as subagents. A finding still open after the last check is named at the top of the PR. Ends in a published PR or a report), `intent` (writes `docs/specs/<feature>/intent.md`), `spec` (one grill round, then stops for approval), `grill` (stress-test a plan or stack choice in batched rounds with recommended answers), `adr` (drafts a decision for Max and writes it as a note under the brain's `decisions/`), `diagnosing-bugs` (red-capable loop before any hypothesis), `pr` (opens a published PR), `emil-design-eng` (vendored, see credits), `brain` (`/kitsune:brain`, the brain's state with the most repeated notes, a search, or a consolidation pass over one space that asks Max about each contradiction), `task` (`/kitsune:task <what>`, runs a chore from its playbook under `tasks/` in the brain or drafts one, and confirms every send, post, delete or payment in chat first). [`references/catalogue.md`](claude/plugins/kitsune/references/catalogue.md) lists every skill and agent for the router, generated by `scripts/catalogue.sh`. `scripts/tree-snapshot.sh` prints one id for the working tree as it is, untracked files included, so the pipeline can hand a fix check exactly what a fix round changed.
**Agents** (`agents/`): `builder` (implements the plan with the inner test loop, answers gstack's value bar before it writes a new test, reads the levels and the edit ladder before it writes guidance text, writes the repo's verification skill when a plan step says so, runs `/simplify` on its diff before the final test run, lists the test for every requirement in the plan, then checks the spec, plan, rulings, README and `AGENTS.md` sentences its change touches, and those of the repo's verification skill when it has one, never commits), `reviewer` (four parts, named by its brief: the code part runs `/code-review` and `/security-review` on the diff, the spec part checks every requirement, its test and the docs, the fix part checks what one fix round changed, the reader part reads the change against one of gstack's review texts, returns blocking findings, leaves the brain's project note to the retro), `verifier` (proves the spec's acceptance section with real command output, proves with a run the one fact a change is safe because of, goes through gstack's contract map for a changed surface without a UI and lists the outcomes under `Contracts:`, boots the app, as the repo's verification skill says when it has one, and leaves evidence under `docs/specs/<feature>/evidence/` in a private repo or in the session scratchpad for a public one, checks a fix round with the full test, lint and type-check commands, never edits code), `shipper` (one semantic commit, push, `pr`, or one more commit and a reply on a send-back, with the findings still open named first), `retro` (after a merge, pull requests for at most three changes tied to evidence and put through the edit ladder, which are rule changes and at most one check for a rule that was missed again, and a list of the rules that were missed again), `operator` (runs an unattended playbook and stops before the first outward-facing step). All six run behind the gates, in the permission mode of the session that starts them. The engine ignores `permissionMode` in a plugin's agent file, so an unattended run needs a session in auto mode. Model per stage: [`references/model-routing.md`](claude/plugins/kitsune/references/model-routing.md).
**Mod** (`hooks/register.tsx`, TypeScript, runs inside Claude Code): `/kitsune` opens a pane drawn as a dashboard, one box per section. Its first row is the plugin icon with `running`, `working` or `idle`. The run card shows the latest run with a badge, its time, tokens, fix rounds, blockers and PR, and a stage bar of fixed steps (shape, build, review, verify and ship, or fix, review, verify and ship for a send-back). A run's time is the shaping time, from the start of `/kitsune:feature` to the start of the pipeline in the same session, plus the stage entries of every pass, the first run and each send-back, where entries that ran at the same time count once. A shaping is for the one feature whose `intent.md`, `spec.md` or `plan.md` in `docs/specs/<feature>/` the main conversation wrote first while it was open, and only the first pass of that feature takes it, whoever started that pass. After a run its title row says when it ran in local time (`Nov 24 · 13:11 to 16:51`), and four tiles show the time (`Start to PR` or `Start to stop` when the shaping start is known, `Pipeline` when it is not, `Send-back` for a send-back), the tokens of every kind with the new ones apart, the agents with the shaping ones apart, and the fix rounds. A finished run shows where the time went, with shape and fix as parts of their own. The numbers come from the feature's record, `<git common dir>/ranger/run-logs/<feature>.json`, which the session that runs the pipeline writes and every other session on the same checkout reads, so each shows the same card. A run without a record says `not recorded` for tokens and agents. `Working now` has a card for every live agent of the session, nested as the agents are: type, step, model and effort, state, time, the latest tool call with its target, the first line of its progress summary and its context as a bar. An agent that waits two seconds or more for Max's answer to a permission request says `waits for you`, and the status line counts it too. The mark goes once the call Max allowed starts to run. A press unfolds a card into the detail and the transcript button. `Finished` lists the agents that ended, then come the run's last denials, up to five earlier runs with the queue, and `Brain` with the notes per space, the last retain and the last five writes. In the desktop app the mod draws nothing until a slash command was started in the session, and `/kitsune` then opens the pane. `/kitsune:queue <feature>` lines features up and the mod starts the next pipeline when the session is idle. Every denial during a run is appended to `<git common dir>/ranger/run-logs/<feature>.log`. The pane opens itself, without the keyboard, when an agent starts in a quiet session and once per run. When the engine leaves it undrawn (a terminal narrower than 144 columns, or 110 once Max opened the pane before), a toast says that `/kitsune` opens it, except in a session drawn on the terminal alone while a run is live, since the band draws the run there. It redraws once a second while an agent works or a run is on, and not at all otherwise. The status line shows feature, stage and the working agents, and says that `/kitsune` opens the pane while it is not drawn or sits behind another pane. In the terminal a band above the prompt shows a live pipeline run in at most three rows: the feature, its time, tokens, fix rounds and blockers, who works and who waits for Max (for a run the session owns), then the stage bar, in whole minutes and without a spinner. When a run that was live in the session ends, the band shows its totals and where the time went until Max enters a prompt himself. A prompt the mod submits, such as the retro, leaves them. The band hides while the pane is shown. It is back at once when Max closes the pane and within five seconds when the pane goes behind another pane or the engine drops it. The desktop app, VS Code and mobile get no band. A watcher polls the run's PR every two minutes: an owner comment starts a send-back, at most three per PR, and a merge cleans up the PR's branch (locally and on origin), its worktree and the containers named for it (`scripts/cleanup-containers.sh <project> <branch>`, usable by hand), then starts the retro. It decides no permission, and the gates and skills keep working if it fails to load. Tests: `claude plugin test claude/plugins/kitsune`.
**MCP server** (`.mcp.json`): `brain`, Basic Memory's stdio server for the `brain` project, started through `scripts/bm.sh`, which finds `bm` without the session's `PATH` and refuses to start before the brain project is registered.
**References** (`references/`): vendored, pinned material the skills cite (see credits). `references/pstack/` holds pstack's 24 principle files, the playbooks and the skills taken from it, upstream's page for Claude Code, its benchmark checklist and its licence as byte copies. `rules/principles.md` says when to read which principle, `rules/pstack-playbooks.md` says which playbook fits which work, `rules/pstack-skills.md` says which skill fits which work, and `references/pstack-names.md` says what the names in the playbooks and the skills mean here. `scripts/vendor-pstack.sh check` compares the copies with the ids in its manifest. `references/gstack/` holds gstack's review checklist, eight of its specialist texts and its licence as byte copies, and `references/gstack-names.md` says how they read here. `references/contract-map.md`, `references/guidance-levels.md` and the first section of `references/writing-good-tests.md` each hold one pinned range of gstack's between marker lines, `claude/rules/evidence.md` holds two, as `references/gstack-names.md` does, and `references/gstack/licenses/` holds the licence of skill-diet, which one of them is adapted from. The same script checks the copies and the ranges when it is given that folder and those five files.

## The brain

[`brain/`](brain) is Max's second brain: the Basic Memory project `brain`, one Markdown note per thing in eight spaces (`me`, `projects`, `decisions`, `infrastructure`, `people`, `learnings`, `sessions`, `tasks`). Git tracks only its shape, the README, the templates in `brain/schema/` and one `.gitkeep` per space. The notes stay on the machine. The hooks above push it into every session and write it back. [`scripts/brain-import.sh <file or folder>`](claude/plugins/kitsune/scripts/brain-import.sh) turns Markdown documents into notes on Sonnet, updating a note that already covers the subject. It writes `decisions/` only with `--decisions`, for documents Max wrote himself. With `--shipped` it moves what stays true of a merged feature's spec folder into the repo's project note and nowhere else, first as a plan file to read and cut (`--plan`), then as written (`--apply`). How it is read and written: [`brain/README.md`](brain/README.md).

## How a change flows

Fix or chore: just do it. Commit (review gate), stop (verify gate), say "open a PR".
Feature-sized: `/kitsune:feature` (reads the repo, asks the decisions in one round, writes intent, spec, plan and rulings on "go"), build, verifier agent, `/code-review`, the `pr` skill.
Beside the chain, called by the model and the agents: `grill` before a plan or stack choice costs anything, `diagnosing-bugs` when something is broken and the cause is not obvious, `adr` for decisions a future reader would question. Full rule: [`claude/rules/docs.md`](claude/rules/docs.md).

Unattended: `/kitsune:feature` shapes and, on "go", runs the pipeline in the same turn: build, review, verify and ship without a question to Max, then Max reads the PR, runs it, and merges or comments. Visual work the shaping session designed is the exception: that session builds it itself and opens the PR, with the gates on and without the pipeline's agents. The mod does not watch that PR, so Max's comments are answered in the session and the cleanup and retro run when he says "merged". The session that ran the pipeline watches the PR. A comment starts a send-back on the same PR, one more commit and a reply. A merge removes the PR's branch, its worktree and its containers and starts the retro, which opens pull requests for at most three changes tied to evidence from the run, rule changes and at most one check, and moves the shipped spec into the brain. A closed session watches nothing: `/kitsune:pipeline <feature>` runs a send-back by hand, and asking in words for the cleanup and retro of a feature runs those. `/kitsune:pipeline <feature>` runs it for a feature that already has its spec, `/kitsune:queue <feature>` lines several up.

## Per-project template

[`claude/repo-template/`](claude/repo-template) seeds a new repo: `AGENTS.md` (the agent guide, with the load and the review policy), `CLAUDE.md` (the single line `@AGENTS.md`), `.claude/settings.json` (committed, with `kitsune@ranger` from this marketplace so cloud sessions get the gates too), and `docs/specs/_template/`. The template carries no `.gitignore`: copy [`bootstrap/git/gitignore`](bootstrap/git/gitignore) first.

```bash
cp -R ~/Code/kitsune/claude/repo-template/. .     # inside the new repo
```

Knowledge rule: knowledge lives in the brain, the knowledge of each repo included, through `bm tool write` and `bm tool edit`. A repo keeps only `AGENTS.md`, `docs/specs/<feature>/` for features in flight and, where it has an app to run, its verification skill under `.claude/skills/verify-<app>/` ([`claude/rules/docs.md`](claude/rules/docs.md)). No auto-memory files ([`claude/rules/brain.md`](claude/rules/brain.md)).

## Cowork template

[`claude/cowork-template/project-instructions.md`](claude/cowork-template/project-instructions.md): for a Cowork project whose folder is the repo. Sparring-partner role, Cowork never writes code, and what it writes under `docs/`. The handoff to Claude Code is the spec file. Cowork cannot read the brain, so its cross-repo context is what Max pastes in.

## Third-party plugins in use

From `claude-plugins-official`: `frontend-design`, `claude-md-management`, `claude-code-setup`, `context7`. Marketplace `impeccable` ([pbakaus/impeccable](https://github.com/pbakaus/impeccable)), whose design hook runs next to Kitsune's hooks: `claude/settings.json` sets `IMPECCABLE_HOOK_QUIET`, so the hook adds nothing to the context after a clean edit and speaks only on a finding, and `IMPECCABLE_NO_TELEMETRY`, so it sends no usage data. Marketplace `dart-flutter` ([flutter/agent-plugins](https://github.com/flutter/agent-plugins)): the Dart MCP server plus Flutter and Dart skills, whose stack defaults `rules/dart.md` overrides. Marketplace `vue-skills` ([vuejs-ai/skills](https://github.com/vuejs-ai/skills)): `vue-best-practices`, `vue-pinia-best-practices`, `vue-router-best-practices`, `vue-testing-best-practices`, `vue-debug-guides`, `create-adaptable-composable`. Per project, not global: Supabase's `supabase` and `postgres-best-practices` in Pegasus only.

## Maintaining this repo

1. Make the change in the live location or here.
2. Copy it the other way so both match. From here to the live copy: `bash bootstrap/install.sh --only claude-config` and `--only settings`.
3. Run `bash test.sh`, commit, push.
4. Plugin changes: on this machine the plugin loads from the checkout (`claude plugin list` shows it), so a new session picks up whatever branch is checked out. Keep the checkout on `main` outside builds. Bump `version` in the plugin manifest for each release. A machine that installed from GitHub runs `claude plugin update kitsune@ranger`.
5. Skill changes: check them against [`references/writing-for-baseline-delta.md`](claude/plugins/kitsune/references/writing-for-baseline-delta.md) first. The description decides whether a skill ever loads.

Not tracked here, on purpose: the brain's notes and its `brain/.kitsune/` state, `~/.claude/projects/`, `~/.claude/plugins/` (restored via `enabledPlugins`), `~/.basic-memory/` (Basic Memory's config and its index, rebuilt by `bm reindex`), `.git/ranger/` in every repo (gate markers), `~/.claude/kitsune/` (the run records and the session start count), caches and session state.

## Credits

Pinned copies inside the plugin. Re-sync deliberately against a re-reviewed commit, never auto-fetch.

- `skills/emil-design-eng`: [emilkowalski/skill](https://github.com/emilkowalski/skill) (MIT, pinned `3ee2f06`), its `SKILL.md`, `RECIPES.md` and `TECHNIQUES.md`. Local patch: our own `description`, `user-invocable: false`, the initial-response block and the closing link removed, and the pointers to upstream skills that are not vendored cut or replaced by their rule.
- `claude/rules/web-interface.md`: [vercel-labs/web-interface-guidelines](https://github.com/vercel-labs/web-interface-guidelines) (`command.md`, MIT, pinned `434b7f9`, brand-voice rules pruned).
- `references/`: [addyosmani/agent-skills](https://github.com/addyosmani/agent-skills) (MIT, pinned `702dac3`): definition of done, spec and plan skeletons, interview method, fresh-context review.
- `skills/grill`, `skills/diagnosing-bugs`, `rules/testing.md`, the module tests in `rules/simplicity.md`, the merge-danger section of the PR templates, the line on vertical slices and the wide refactor in `references/plan-template.md`, the sentence on the seam in `skills/spec` and `skills/feature`: [mattpocock/skills](https://github.com/mattpocock/skills) (MIT, pinned `688f28b`), distilled.
- `references/writing-good-tests.md`, the claims-and-evidence table, the plan additions, the builder check, two verifier clauses: [obra/superpowers](https://github.com/obra/superpowers) (MIT, pinned `522986d`), distilled.
- `references/writing-for-baseline-delta.md`: [dotnet/skills](https://github.com/dotnet/skills) (MIT, pinned `33c0c74`), verbatim.
- `references/pstack/` and the two marked blocks of `claude/rules/principles.md`: pstack from [cursor/plugins](https://github.com/cursor/plugins) (MIT, Copyright (c) 2026 Lauren Tan, pinned `6e5454d`), verbatim.
- `references/gstack/` and seven marked blocks in five files (`references/gstack-names.md`, `references/contract-map.md`, `references/writing-good-tests.md`, `references/guidance-levels.md` and `claude/rules/evidence.md`): gstack from [garrytan/gstack](https://github.com/garrytan/gstack) (MIT, Copyright (c) 2026 Garry Tan, pinned `aedf1bd`), verbatim. gstack adapted the levels and the edit ladder in `references/guidance-levels.md` from [nicobailon/skill-diet](https://github.com/nicobailon/skill-diet) (MIT, Copyright (c) 2026 Nico Bailon).
- `rules/simplicity.md`: ladder idea from [DietrichGebert/ponytail](https://github.com/DietrichGebert/ponytail) (MIT), rewritten. The scope paragraph, the marker form and the load pass in the repo template's review policy from Ponytail 5 (pinned `c018488`), distilled, and the reviewer's limits pass.
- `rules/output.md`: ideas from [ayghri/i-have-adhd](https://github.com/ayghri/i-have-adhd) (MIT), rewritten. The not-checked line from Ponytail 5, distilled. The no-idioms clause in `rules/writing.md` is from the same source.
- `rules/writing.md`: patterns from [blader/humanizer](https://github.com/blader/humanizer) (MIT), rewritten.
- `rules/flutter-ui.md`: [expo/skills](https://github.com/expo/skills) (MIT, pinned `759923e`), rewritten for Flutter.
- `prompts/retain-extract.md`, `prompts/retain-triage.md`, `prompts/framing.md` and its short form `prompts/framing-short.md`: the retain and consolidation flow and the injection framing of [vectorize-io/hindsight](https://github.com/vectorize-io/hindsight) (MIT, pinned `fc7ea87`), rewritten for Basic Memory.
- The "Spacing and alignment" section of `claude/rules/web-interface.md`: adapted from [heydamir/unslop](https://github.com/heydamir/unslop) by Damir Sokolovsky (CC BY 4.0, read at `8091f22`), reworded and cut to what a reviewer can check, with two lines from [elayadesign/redesign-skill](https://github.com/elayadesign/redesign-skill) (MIT, read at `7df13f6`).
- The "Native before hand-built" list in the same file: idea from [GoogleChrome/modern-web-guidance](https://github.com/GoogleChrome/modern-web-guidance) (Apache-2.0, guide text CC BY 4.0), rewritten.
- The restatement in the builder check, the reconcile additions in `references/fresh-context-review.md` and the contract-line rule of the pipeline: ideas from [google/elephant-goldfish-model](https://github.com/google/elephant-goldfish-model) (Apache-2.0), rewritten.
- The two-way comparison of spec and plan, the `Requirements:` line of a plan step and the reviewer's `Unrequested` finding: ideas from [github/spec-kit](https://github.com/github/spec-kit) (MIT), rewritten.
- `scripts/config-protection.sh`: idea from [affaan-m/ECC](https://github.com/affaan-m/ECC) (MIT), rewritten in bash.
- Brand art: Max's own.

<p align="center"><img src="assets/brand/icon.webp" width="160" alt="Kitsune"></p>
