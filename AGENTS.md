# AGENTS.md

## Project

Kitsune is Max Ranger's personal agent OS for Claude Code. It holds the `kitsune` plugin (deterministic gates, SDLC skills, the pipeline agents, the mod, the brain hooks), the global `CLAUDE.md` and rules, the brain, the machine setup, the repo template for new projects, and the autonomous pipeline that turns one shaping conversation into a runnable, reviewed PR. One user, one machine, the Max subscription. Nothing here is symlinked: the live copies sit in `~/.claude`, this repo is the record, and the plugin is read from this checkout through this repo's marketplace.

**Load:** one person, one machine, up to three sessions at once, one per app.

The specs of the features in flight are under `docs/specs/`. A shipped feature's spec moves into the brain after its merge. Everything else about the repo (what it is, its layers, its state, its decisions) is in the brain, in the project note the session brief carries.

## Commands

```bash
bash test.sh                                                   # every suite below plus validate, shellcheck and the mod tests
claude plugin test claude/plugins/kitsune                      # the mod tests, hooks/kitsune.test.tsx
"$(ls -d ~/Library/Application\ Support/Claude/claude-code/*/*/claude.app/Contents/MacOS/claude | sort -V | tail -1)" plugin test claude/plugins/kitsune   # the same tests on the desktop app's own engine, whose version differs from the CLI's
bash claude/plugins/kitsune/tests/git-gates.test.sh      # commit, push and review gates against throwaway repos
bash claude/plugins/kitsune/tests/git-hooks.test.sh      # the git hooks with real commits and pushes, and the installer's git-hooks step
bash claude/plugins/kitsune/tests/verify-gate.test.sh
bash claude/plugins/kitsune/tests/loop-guard.test.sh     # a subagent's repeated call with the same result
bash claude/plugins/kitsune/tests/config-protection.test.sh
bash claude/plugins/kitsune/tests/run-records.test.sh     # the run records and the warning for a muted hook event
bash claude/plugins/kitsune/tests/session-replay.test.sh # the replay of a session transcript, against one written by hand
bash claude/plugins/kitsune/tests/hook-bench.test.sh    # the hook benchmark times the hooks of an ordinary call and leaves nothing behind
bash claude/plugins/kitsune/tests/cleanup-containers.test.sh # the container cleanup after a merge, against a stub docker
bash claude/plugins/kitsune/tests/tree-snapshot.test.sh # the working tree's id for a fix check, against throwaway repos
bash claude/plugins/kitsune/tests/own-send-back.test.sh # the script that rewrites the open findings of a pull request, against a stub gh, and the text that wires the pipeline's own send-back into the skill, the shipper and the docs
bash claude/plugins/kitsune/tests/vendor-pstack.test.sh # the check and the copy of pstack's files, the check on the repo's own copies, and the pointers at pstack's playbooks and skills in the rules, the agents and the skills
bash claude/plugins/kitsune/tests/vendor-gstack.test.sh # the vendoring script on a second source and with several host files, the check on the repo's copies of gstack's texts, and the text that wires the readers into the reviewer and the pipeline and the passages into the rule file, the verifier, the builder and the retro
bash claude/plugins/kitsune/tests/install-dotnet.test.sh # the .NET SDK install against a stub curl and a throwaway HOME
bash claude/plugins/kitsune/tests/format-on-save.test.sh # needs the .NET SDK
bash claude/plugins/kitsune/tests/brain.test.sh          # the brain hooks, the import, the bootstrap dry run; needs bm
bash claude/plugins/kitsune/tests/instruction-load.test.sh # the count of the words that load in every session, the five rules that load with files, and the installer's line after its copy
bash claude/plugins/kitsune/scripts/instruction-load.sh  # the words of the global guide and each rule, always on or with matching files; test.sh runs it with --check 4000
bash claude/plugins/kitsune/tests/catalogue.test.sh     # the catalogue, and the frontmatter of every skill and agent under a strict YAML reader, which needs ruby
bash claude/plugins/kitsune/scripts/catalogue.sh --check # the committed catalogue matches the skills and agents
bash claude/plugins/kitsune/scripts/session-replay.sh ~/.claude/projects/<project>/<session id>.jsonl   # by hand: where a session's time went (model, tools and hooks, compaction, the wait for Max), its permission questions, compactions and tokens
bash claude/plugins/kitsune/scripts/hook-bench.sh        # by hand: the time the hooks hold an ordinary Bash, Edit and Read call, each hook alone and all at once
bash bootstrap/install.sh --dry-run                      # what the machine setup would change, changes nothing
claude plugin validate claude/plugins/kitsune
claude plugin validate .
claude plugin test claude/plugins/kitsune
shellcheck -S warning claude/plugins/kitsune/scripts/*.sh claude/plugins/kitsune/git-hooks/* bootstrap/install.sh bootstrap/scripts/install-dotnet.sh
```

A session isolated in a worktree, as every pipeline agent is, cannot run the desktop engine's line as a command. Bash refuses it for the `$(...)`, and refuses even a plain `ls` of the engine's folder, since the path is outside the worktree. Write the line into a script in the session scratchpad with the Write tool, then run `bash <script>` from the worktree.

Test a single hook by piping synthetic input. `KITSUNE_STATE` points the run record at a throwaway folder, so a hand run does not refresh the real one:

```bash
printf '{"tool_input":{"command":"git commit -m x"},"cwd":"."}' | KITSUNE_STATE=$(mktemp -d) bash claude/plugins/kitsune/scripts/review-gate.sh
```

## Architecture

Hooks are wired in `claude/plugins/kitsune/hooks/hooks.json` and implemented in `scripts/`. The git hooks (the secret scan and the push check) are in `git-hooks/`, installed by the bootstrap to `~/.claude/git-hooks` behind the global `core.hooksPath`. Skills and agents are markdown under `skills/` and `agents/`, the mod is `hooks/register.tsx`, the brain MCP server is registered in `.mcp.json`. The layers and the data flow are in the brain's project note.

## Knowledge

Knowledge lives in the brain, the Basic Memory project `brain` in `brain/` of this checkout: the hooks bring the project note into the session, more comes from `bm tool search`, and new facts go there through `bm tool write` and `bm tool edit`. This repo keeps only `AGENTS.md` and `docs/specs/<feature>/` for features in flight. Nothing else is written under `docs/`.

## Review

What `/code-review`, the verifier agent and a human reviewer check on every change in this repo.
Findings are **Blocking** (must fix before merge) or **Nit**. A nit that is small and makes the feature more complete,
or its UI and UX better, is fixed in the same PR too. Only a nit that is a task of its own leaves, named in the PR.

### Passes

1. **Hook scripts**: `shellcheck -S warning` clean. Every PreToolUse decision is JSON on stdout with `exit 0`. An `exit 2` discards the JSON.
2. **Gates**: each gate has a pass path and a deny path exercised with synthetic input in a temp git repo (`tests/`). A changed gate changes its test.
3. **Plugin**: `claude plugin validate` passes for the plugin and for the marketplace. A change to the mod (`hooks/register.tsx`, its tests or its types) passes `plugin test` and `plugin validate` on both engines, the terminal CLI and the desktop app's own. They differ in version, so a test, a type or an event name can fail on one alone.
4. **Correctness against the spec**: every requirement in `docs/specs/<feature>/spec.md` is met. Departures from `plan.md` are reflected in the plan.
5. **Simplicity**: the ladder was climbed. No speculative abstraction, no drive-by refactor, no new dependency for one call.
6. **Agents and skills**: a new or changed skill was checked against `references/writing-for-baseline-delta.md`. The description decides whether it ever loads. When a rewording can change which cases an agent acts on, a model read the same cases on the text of `main` and on the new text before the commit, and every answer that differs is a wanted change.
7. **Git hooks** (`git-hooks/`): a hook fails only on a finding, prints the reason and the `--no-verify` line, and passes with a "not checked" line when it cannot do its check, unless it already made a finding, which still fails. It never prints the matched secret. It runs the repo's own hook of the same name after its own check passed. A changed hook changes `tests/git-hooks.test.sh`.
8. **Docs**: `spec.md` and `plan.md` reflect the change. A change to a boundary or a decision reaches the brain (the project note or a decision note), never a new file under `docs/`. In a pipeline run the retro writes the project note after the merge, so that run's review does not check it. The README reflects an install or usage change.

### Exclusions

- Formatting. Vendored text under `references/` is reviewed at sync time, not per change.
- A crafted input against a gate's shell parsing, one a model would not write in daily work: a hidden spelling of the word git, an option or a variable name, or an input built to make the parse slow. It is a Nit the PR lists as a known gap, not a bypass that blocks, also when it decides weaker than on `main`. A daily command that decides weaker than on `main` still blocks.

### Blocking by default

- A hook that can block without printing a reason.
- A Stop hook without a bound.
- A gate that accepts a bypass or evidence the agent can produce on its own.
- Secrets or machine-local paths in tracked files.
- A mod hook that approves what a deny gate refused.
- A brain hook that can block a session: every `brain-*.sh` but the guard exits 0 on every path and prints nothing or one well-formed injection.
- A hook or script that writes a note file in `brain/` by hand instead of through `bm tool write` or `bm tool edit`.
- A nested model call without `KITSUNE_INNER=1` and `--setting-sources ""`.
- A script that uses a nested model's answer without checking the type of each field, or writes its text into a note without turning line breaks into spaces. A `null` becomes the line `- [proposed] null`, and a line break lets the model write a line or a heading of its own.

## Conventions & Gotchas

- Never add `Co-Authored-By` lines to commits.
- Every PreToolUse decision is JSON on stdout with `exit 0`. An `exit 2` discards the JSON and turns an ask into a silent block.
- `claude plugin list` shows `Read from: ~/Code/kitsune/claude/plugins/kitsune`: the marketplace source is this directory, and the plugin loads from the checkout, not from the cache folder. So the checkout's branch is what every new session on the machine loads, with no version bump and no `claude plugin update`. Keep this checkout on `main` outside builds.
- Gate markers live in `.git/ranger/` of the repo being worked on, never in this repo. The mod's run logs live in `<git common dir>/ranger/run-logs/`.
- The mod can act without a prompt: it submits send-back and retro sentences and deletes the PR's branch after a merge. A change there gets a test in `hooks/kitsune.test.tsx` for what must not happen.
- Live config in `~/.claude` and the copies under `claude/` drift unless copied by hand. Change one, copy to the other, commit here.
- Vendored third-party text under `references/` and in some skills is pinned. Re-sync deliberately against a re-reviewed commit, never auto-fetch. The files in the `blob` lines of `references/pstack/manifest.txt` are byte copies pinned by it. They are never edited by hand: `scripts/vendor-pstack.sh copy` writes them from a clone that holds the re-reviewed commit, and a copy whose line left the manifest is deleted by hand, its folder too when the manifest names no other file in it. The same holds for gstack's review texts and `references/gstack/manifest.txt`, with `references/gstack` as the last argument of `copy`. gstack's pinned ranges stand between marker lines in five host files, which the notice (`references/NOTICE.md`) names, and `check` gets all five after the folder. Credits are in the README.
- Models are named by alias (`opus`, `sonnet`, `haiku`, `fable`) everywhere, never by full id, so a new generation lands without an edit. The byte copies under `references/pstack/` keep upstream's text, a model id included, and `references/pstack-names.md` says what stands for it.
- The engine ignores `permissionMode`, `hooks` and `mcpServers` in a plugin's agent file, on the CLI and in the desktop app. The agents run in the permission mode of the session that spawns them, so an agent file never carries those three fields, and every agent file names its `effort`, since a file without one takes the session's level when it runs on the session's own model, and on another model that level does not apply.
- A git command that an agent or skill file tells an agent to run is tried in a throwaway repo before its sentence is written, also when a review suggested it or a fix brief dictates it. Try it in each state the text can lead to, such as a file edited after it was staged, a commit already made, or a remote branch that another session's fetch moved. The wiring tests only prove that the sentence is there.
- Files written for people outside this chat follow `claude/rules/writing.md`: no semicolons, no em dashes, no arrows.
- The brain's content is never committed. Git tracks only `brain/README.md`, `brain/schema/` and the `.gitkeep` files, by the rule in the root `.gitignore`. Tests use a throwaway brain with its own `BASIC_MEMORY_CONFIG_DIR`.
- The git hooks are not live from this checkout: every repo runs the copy in `~/.claude/git-hooks`. After a change under `claude/plugins/kitsune/git-hooks/` is merged, Max runs `bash bootstrap/install.sh --only git-hooks` from the main checkout, and `bash bootstrap/install.sh --only claude-config` for the live copies of `claude/CLAUDE.md` and `claude/rules/` in `~/.claude`. Until then the git-hooks gate asks on every Claude commit and push. Never run it from a build worktree, and in tests only with a throwaway `HOME` and `GIT_CONFIG_GLOBAL`.
- The plugin's hooks are live from this checkout, the brain hooks included: a broken brain script reaches every new session on the machine. They fail open and stay off until the `brain` project is registered.
