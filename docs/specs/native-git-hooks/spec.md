# Spec: Native git hooks for the secret scan and the push check

Status: approved
Intent: ./intent.md

## Requirements

### Secret scan, a git `pre-commit` hook

- R1 A commit that stages a file named `.env` or `.env.<suffix>` fails and names the file.
- R2 A commit that stages `.env.example`, `.env.sample`, `.env.template` or `.env.dist` (also with a further suffix) passes. The exception reads the file name only, the last part of the path: a `.env` file is excepted when one of the four words is a dot-separated part of its own name after `.env` (`.env.example`, `.env.sample.local`, `app/.env.template`). A folder name does not count: `deploy.example.d/.env` and `a.sample/b.dist/.env.local` fail. A line break in a name is part of that name, so `.env.example<line break>x` fails too.
- R3 A commit that stages a key file fails and names the file. Key files are `*.pem`, `*.pfx`, `*.p12`, `*.keystore`, `*.jks`, `id_rsa` and `id_ed25519`.
- R4 A commit that only deletes a `.env` file or a key file passes.
- R5 A commit that adds a line matching a secret pattern fails. For each match it prints the file, the line number in the new file and the pattern's name.
- R6 The hook never prints the matched text.
- R7 The patterns are the ones the Claude-side scan uses today, with the two corrections in R9 and R56: AWS key id, AWS secret, GitHub token, `sk-` API key, Stripe key, Slack token, private key block, connection string with credentials, and a hardcoded credential literal.
- R8 The hardcoded credential literal is not a finding when an added line of the same commit reads the environment (`process.env`, `os.environ`, `getenv`, `${`, `env(`, `ENV[`, `import.meta.env`), as today.
- R9 The `sk-` pattern only matches at the start of a word. `task-management-system-design` is not a finding.
- R10 A line the commit does not add is not scanned: an unchanged line of a changed file, and a removed line.
- R11 The scan reads what the commit takes when it was staged with `git add`.
- R12 The scan reads what the commit takes with `git commit -a`.
- R13 The scan reads what the commit takes with `git commit <path>`: a secret in another, uncommitted file does not fail it.
- R14 A commit without a finding and without a file git treats as binary passes and the hook prints nothing.
- R78 A staged file git treats as binary (one with a NUL byte, or marked `-diff` or `binary` in `.gitattributes`) is not scanned for secret patterns. The hook names it in a "not checked" line, and with no finding elsewhere the commit passes. The `.env` and key file name checks still run on it.
- R79 All such files of a commit share one line: `<count> file(s) not checked, git treats them as binary: ` and at most five names, then `and <n> more` for the rest. A tab or a line break in a name is shown as `\t` or `\n` in this line, in the findings and in the `.env` and key file lines. A raw 0x01 byte in a name is not a line break: it is shown as `?`, and such a name is still read as one name by the `.env` and key file checks. Every other control character (below 0x20, and 0x7f) in any line the hook prints, the `.env` and key file lines included, is shown as `?`, so a name cannot print a line of its own or draw over one.
- R80 A commit with such a file and a finding elsewhere still fails. The hook prints the findings, then the not-checked line of R79, then the `--no-verify` line last.
- R15 Every failure ends with one line that says the commit can be repeated with `--no-verify` when the finding is a false alarm.
- R16 When the hook cannot do its scan (a tool it needs fails) and has made no finding yet, it prints one line that names the reason and says the commit was not checked, and the commit passes.
- R74 A finding made before a tool failed still fails the commit. The hook prints the finding, then one line that names the reason and says the rest of the commit was not checked, then the `--no-verify` line last.
- R75 The scan reads the staged bytes whatever the user's locale: under `LC_ALL=en_US.UTF-8` a byte that is not valid UTF-8 anywhere in the staged diff (on the line of a finding, in another file, on a removed line) does not stop the scan, and a UTF-8 file name and UTF-8 text are still reported as `file:line  <name>`. The `pre-push` hook reads branch names the same way. The staged diff is read without the user's `GIT_DIFF_OPTS`, which would add context lines and shift the line numbers. The repo's own hooks run with the user's locale and the user's `GIT_DIFF_OPTS`, and with the variable unset when the user had none set: a value inherited under another name (`USER_LC_ALL`, `USER_GIT_DIFF_OPTS`) is never passed on as the user's.
- R17 On a staged diff of 2,000 added lines the hook finishes within 2 seconds.
- R71 The patterns read the added text only, not the file name: a clean file named `docs/sk-learn-integration-guide.md` passes, and a key in its text still fails with `file:line  <name>`.
- R72 The line number of R5 holds when the user's config sets `diff.interHunkContext`.
- R56 The hardcoded credential literal matches a value of 12 or more bytes in single or in double quotes, whatever letters and digits it holds. The scan runs under `LC_ALL=C` (R75), so a letter that takes two bytes in UTF-8 counts twice. Today's pattern has a typo in its bracket: it misses single quotes and every value that holds `x`, `2` or `7` among its first 12 characters.

### Push check, a git `pre-push` hook

- R18 A push that updates an existing `main` or `master` on the remote fails in a repo with a `develop` branch, local or on any remote.
- R76 A push that creates `main` or `master` on a remote that does not have it yet passes, also in a repo with a `develop` branch.
- R19 A fast-forward push to `main` or `master` passes in a repo without a `develop` branch.
- R20 A push that rewrites the history of `main`, `master` or `develop` on the remote fails in every repo. `--force` and `--force-with-lease` are treated alike, because the hook cannot tell them apart.
- R21 A push that deletes `main`, `master` or `develop` on the remote fails in every repo.
- R22 A push that rewrites or deletes any other branch passes.
- R23 A push that creates or updates a remote branch named `claude/<slug>-<six hex digits>` fails and says to rename the branch to `<type>/<slug>`.
- R24 A push that deletes such a branch passes.
- R25 A fast-forward push to `develop` passes.
- R26 A push of a tag passes.
- R27 Every failure names the remote ref and the reason, and ends with the `--no-verify` line.

### Both hooks and the repo's own hooks

- R28 After its own check passed, the kitsune `pre-commit` hook runs the repo's own `pre-commit` from the repo's hooks folder (the shared one in a linked worktree), with the same arguments, and that hook's exit code decides.
- R29 The same holds for `pre-push`, and the repo's hook receives the same lines on stdin.
- R30 When kitsune's own check fails, the repo's hook does not run.
- R31 For every other client hook name in the list under Design, the installed folder holds a forwarder that runs the repo's own hook of that name with the same arguments and stdin.
- R32 A forwarder passes silently when the repo has no hook of that name.
- R88 When `_forward` is missing from the installed folder or not executable, `pre-commit` and `pre-push` print, after their own check passed, one line that says the repo's own hook was not run because `_forward` is missing and that `bash bootstrap/install.sh --only git-hooks` from the main kitsune checkout repairs it, and pass. A finding still fails the commit or push first, without that line. The forwarding files stay a shebang and an `exec` of `_forward`, so a forwarded hook that runs then (`prepare-commit-msg` on every commit) fails with git's own message.

### Install

- R33 The bootstrap step `git-hooks` copies the hook files to `~/.claude/git-hooks`, executable, and sets the global `core.hooksPath` to `~/.claude/git-hooks`.
- R34 A second run of the step prints "nothing to do" and changes nothing.
- R35 With `--dry-run` the step prints what it would do and changes nothing. It says what the real run does: a folder in the place of a hook file counts as the failed copy of R87, so it names the file and prints no "would set the global core.hooksPath" line.
- R36 When the global `core.hooksPath` already points somewhere else, the step leaves it, says that kitsune's hooks do not run, and the installer exits non-zero.
- R37 When an installed hook file differs from the checkout's, the step copies it again.
- R77 The step removes each file in `~/.claude/git-hooks` that the plugin's `git-hooks/` folder does not have, and prints the name of each file it removes. With `--dry-run` it prints what it would remove and removes nothing.
- R73 The step accepts `~/.claude/git-hooks/` and the absolute path of the folder, each with or without a trailing slash, as kitsune's value.
- R81 When `~/.claude/git-hooks` is itself a symlink, the step names the link, changes nothing (no copy, no removal, no config) and the installer exits non-zero.
- R82 When an installed hook file is a symlink, the step replaces the link with a copy of the plugin's file and leaves the link's target as it was, also when the target has the plugin's bytes.
- R87 When a hook file cannot be copied, the step does not set the global `core.hooksPath`, names the file it could not copy, and the installer exits non-zero. Its message says the value was not set when it was unset, and that it was left as it was, with the value, when it was already set. When the value is another folder's (R36), the message names it and says that kitsune's hooks do not run. The copy goes to a temp file in the hooks folder and is moved over the old file, so a failed copy leaves the old file, and no temp file stays. A folder in a hook file's place prints no raw tool error.
- R38 `install.ps1` has the same step for Windows.

### Claude side

- R39 The Claude-side secret scan is gone. A `git commit` in a command is no longer scanned by a Claude hook.
- R40 For every `git commit` and `git push` in a command, a Claude hook checks that the kitsune git hooks are in effect in the repo the invocation targets: the folder git reads hooks from there holds each of the plugin's hook files, byte for byte. In effect: no decision.
- R41 Not in effect: ask. The reason names the repo, says whether the hooks are missing, out of date or overridden by a `core.hooksPath` from a scope other than global (the repo's local or worktree config, an include there, the system config, named with its scope and value), and says that Max runs the bootstrap step from the main kitsune checkout. It does not tell the agent to run it.
- R85 A `git commit` or `git push` whose repo the gate cannot read from the command (a variable or `cd -` on the way to it, as in `cd "$X" && git commit -m x` or `git -C "$X" push origin feat`) asks. The reason says the repo could not be read from the command, so the gate cannot tell whether the kitsune hooks run there. The session's repo is not judged in its place. The `--no-verify` and `core.hooksPath` asks of R42 to R45 take the reason: when another call in the same command asks for one of them, their reason replaces this one, whatever the order of the calls, so the reason names the stronger cause. Every command that asked before still asks.
- R42 `git commit --no-verify` and `git commit -n` ask, and the reason says the git hooks are skipped.
- R43 `git push --no-verify` asks.
- R44 `git push -n` (a dry run) does not ask.
- R63 The `--no-verify` check of R42, R43 and R60 reads every argument of the subcommand and does not stop at `--`: `git commit -m -- --no-verify`, `git commit -m -- -n` and `git push -o -- --no-verify origin main` ask.
- R64 The `--no-verify` check skips the value of an option that always takes a separate value (for commit `-m`, `-F`, `-C`, `-c`, `-t`, `-U` and their long names, `--author`, `--date`, `--fixup`, `--squash`, `--cleanup`, `--trailer`, `--pathspec-from-file`, `--inter-hunk-context`, for push `-o`, `--push-option`, `--repo`, `--receive-pack`, `--exec`): `git commit -m --no-verify` does not ask.
- R65 In a short cluster the check reads the letters left to right and stops at the first letter that takes a value: `git commit -mfun`, `git commit -Sn -m x` and `git commit -uno -m x` do not ask, `git commit -nm x` and `git commit -an -m x` ask.
- R45 Any git invocation that sets `core.hooksPath` for itself (`-c core.hooksPath=…` in any letter case, `--config-env core.hooksPath=…`) asks.
- R46 `git config` that names `core.hooksPath` (section and key in any letter case) asks unless it is a read.
- R47 A read has one shape and nothing else: the key is the last argument, and every argument before it is an option from the read-only list of R66, spelled exactly, with its value where it takes one, or the subcommand word `get`. Any word after the key asks, whatever it is, because old-style `git config` stops reading options at the key and takes every word after it as the value: `git config --global core.hooksPath --list` writes the value `--list`. So `git config core.hooksPath`, `git config get core.hooksPath` and `git config --global --show-origin --get core.hooksPath` pass, and `git config core.hooksPath list`, `git config core.hooksPath --get` and `git config get core.hooksPath --show-origin` ask (the last one is a read, a needless ask).
- R66 A `git config` that names `core.hooksPath` and holds an option outside a named list of options that never write (the scope and file options, `--get`, `--get-all`, `--get-regexp`, `--get-urlmatch`, `--list`, `-l`, `--show-origin`, `--show-scope`, `--name-only`, `--type` and `--default` with their values, `-z`, `--null`, `--includes`, `--no-includes`, `--all`, `--regexp`, `--fixed-value` and the type shortcuts) asks, whatever its shape. An option spelled as a prefix asks too: `git config --global --unset-a core.hooksPath` and `git config --global --unse core.hooksPath` ask.
- R48 Text that only mentions these (a commit message, an `echo`) does not ask.
- R49 A push with `--force` or `-f`, a `+refspec` or `--mirror` is still denied by the Claude-side security gate, whatever else it holds, `--force-with-lease` included: git overwrites without the lease check then. `--force-with-lease` alone, also with `--force-if-includes`, passes it.
- R67 The force check of R49 reads every argument and skips option values as R63 and R64 do: `git push -o -- --force origin main` is denied. `--force-with-lease` never lifts the deny: `git push --force-with-lease --force origin feat`, `git push --force-with-lease --no-force-with-lease -f origin feat` and `git push -o --force-with-lease --force origin main` are denied.
- R50 A push to `main` or `master` still asks at the Claude-side security gate in a repo without a `develop` branch, by refspec, by `--all` or `--branches`, or as the current branch.
- R51 A push to `main` or `master` in a repo with a `develop` branch, local or on any remote (the lookup of R18), gets no decision from the security gate. The `pre-push` hook refuses it.
- R52 A push whose repo the parser cannot resolve still asks when it may reach `main`.
- R53 The security gate no longer judges app-generated branch names. The `pre-push` hook does.
- R54 At session start, a session in a repo where the hooks are not in effect gets one sentence that says so, with the same wording as R41.
- R55 At session start, a session in a repo where the hooks are in effect, or outside a repo, gets no such sentence.
- R70 A hook file that has the plugin's bytes but not the executable bit counts as out of date for R40, R41 and R57, because git skips it.
- R57 A `git commit` or `git push` whose repo does not exist yet when the gate runs (the same command runs `git init` or `git clone`, or `-C` or `cd` names a folder that is not a repo) is judged by the global `core.hooksPath`. The same compare as R40 decides: the folder it names holds each of the plugin's hook files, byte for byte. In effect: no decision. Not in effect, or no global value: ask, with the reason of R41 for a missing or out of date install.
- R58 `git config` with an option that is a prefix of `--remove-section` or `--rename-section` (`--rem`, `--ren`, and an ambiguous `--re` too), and a word `core` in any letter case, asks, because it can remove `core.hooksPath` without naming it.
- R68 `git config` with the subcommand `remove-section` or `rename-section` and a word `core` in any letter case asks.
- R69 The same forms on another section (`--remove-section branch.x`, `--rem branch.x`) do not ask, and `git config --global --replace-all user.name x` does not ask.
- R59 `git config` with an option that is a prefix of `--edit` (`--ed`, `--e`), with `-e` alone or in a short cluster, or with the subcommand `edit`, asks, because the editor can change `core.hooksPath`.
- R60 `git commit` and `git push` with an argument that is a prefix of `--no-verify` (`--no-verif`, `--no-veri`, `--no-v`) ask like R42 and R43. Git accepts any unique prefix, and an ambiguous one is treated as the flag too. `--no-edit` and `--no-verbose` do not ask.
- R61 The ask of the git-hooks gate is valid JSON when the repo path or the repo's own `core.hooksPath` holds a tab or a line break.
- R83 Where `jq` is missing or fails, the git-hooks gate still asks, with a constant valid JSON ask whose reason says the exact reason is not shown.
- R62 The hooks folder also forwards the server-side hook names (see Design), so a local bare repo that reads the global `core.hooksPath` still runs its own `post-receive`.
- R84 The hooks folder has no `push-to-checkout` file: a push into a repo with `receive.denyCurrentBranch=updateInstead` updates its working tree, and `git status --porcelain` there is empty afterwards.
- R86 The review gate and the verify gate count a file in a folder named `git-hooks` as code, though it has no extension: a staged `claude/plugins/kitsune/git-hooks/pre-commit` needs a `/code-review`, and an edit to it needs a test run. Other files without an extension stay outside both gates, as before.

## Design

Two layers with one job each. The git hooks decide on facts: the staged bytes, the refs a push updates. The Claude hooks decide what needs Max: skipping the hooks, a push to `main` in a personal repo, and a repo where the hooks are not in effect.

**Hook files.** They ship in the plugin in one folder: `pre-commit`, `pre-push`, one shared forwarder, and one two-line file per other hook name that calls the forwarder. The bootstrap copies the folder to `~/.claude/git-hooks`. Nothing is generated at install time, so the installed folder can be compared with the plugin's file by file.

**Forwarded hook names.** `applypatch-msg`, `pre-applypatch`, `post-applypatch`, `pre-merge-commit`, `prepare-commit-msg`, `commit-msg`, `post-commit`, `pre-rebase`, `post-checkout`, `post-merge`, `post-rewrite`, `pre-auto-gc`, `sendemail-validate`, and the server-side `pre-receive`, `update`, `post-receive` and `post-update`, seventeen names. The server-side names are in because a local bare repo on this machine reads the global `core.hooksPath` too, so without a forwarder its own `post-receive` would silently stop running. Left out on purpose: `push-to-checkout`, because git hands the working tree update for `updateInstead` to that hook whenever the file exists, so a forwarder there replaces git's own update (R84). `reference-transaction` and `post-index-change` run on almost every git command and a forwarder there costs time on each, and `fsmonitor-watchman` is not found through the hooks folder in practice.

**The forwarder** resolves the repo's own hooks folder as `<git common dir>/hooks`, runs the hook of the given name when it is an executable file, and exits with its code. It does not run a file that is the kitsune hook itself.

**pre-commit.** It lists the staged files without deletions and checks the names. It reads `git diff --cached --numstat -z` for the files git treats as binary, whose lines the line diff does not show, and names them in one not-checked line (R78 to R80). It reads the staged diff with no context lines and turns each added line into file, line number and text. It matches each pattern against the text of those lines and collects file, line and pattern name. Findings print to stderr and the hook exits 1. A failing tool leads to the "not checked" line and to the forwarder, unless a finding was already made, which still exits 1 (R74). The hook runs its tools under `LC_ALL=C`, so they read bytes, and gives the user's locale back before the forwarder runs (R75).

**pre-push.** It reads git's lines `<local ref> <local sha> <remote ref> <remote sha>` and keeps them for the repo's own hook. Per line under `refs/heads/`: a delete is a local sha of zeros. A rewrite is a remote sha that is not zeros and not an ancestor of the local sha. Git does not call the hook for a non-fast-forward push it rejects itself, so a rewrite the hook sees was forced. A remote sha the local repo does not have counts as a rewrite too, and the message says the remote may hold commits that were not fetched.

**In effect.** One shared shell function answers for a repo whether the folder git reads hooks from (`git rev-parse --git-path hooks`) holds every file of the plugin's hook folder with the same bytes and the executable bit. The Claude-side gate and the session start both use it. It tells three cases apart for the message: no kitsune hooks there, files that differ, and a `core.hooksPath` in effect from a scope other than global (`git config --show-scope`).

**Claude-side gate.** `secure-commits.sh` is replaced by a gate for the hook layer: in effect, `--no-verify`, and overrides of `core.hooksPath`. It uses the existing command parser, and asks where the parser marks a commit's or push's repo as not known (`gc_known`), as the security gate does for a push. The parser gains one field per invocation: whether it sets `core.hooksPath` for itself. `security-gate.sh` keeps the bare force deny and the ask for `main`, and loses the `develop` deny and the generated-name deny.

## Constraint mapping

| Constraint (from intent) | How the design satisfies it |
|---|---|
| A false alarm is cheap in the terminal | Same patterns as today, one narrowed (R9). Every finding has file and line (R5). One flag repeats the commit (R15). |
| A broken hook does not stop every repo | The hook fails only on a finding (R16). The repo's own hooks still run (R28 to R32). |
| Commits do not get slower | Three `git diff` calls (names, binary files, lines), one pass to number the lines, one grep per pattern (R17). |
| No repo is silently unprotected | The Claude-side gate asks (R41) and the session start says so (R54). |
| The agent cannot skip the hooks alone | R42, R43, R45 and R46 ask. In an unattended agent an ask ends as a deny, as for every gate. |
| bash 3.2 and Git Bash | bash, git, grep, sed, awk, cut, cmp. No arrays of arrays, no `mapfile`. |
| No secret text is printed | R6. |

## Out of scope

- Commit hygiene, the review gate and the lint and tests gate stay Claude hooks, unchanged but for what counts as code (R86).
- The command parser stays. The review gate, hygiene, the lint and tests gate and the test tracking read it.
- Commits git creates without `pre-commit` (cherry-pick, revert, rebase, a merge without conflicts) are not scanned. Their content was committed before.
- A repo that sets its own `core.hooksPath` (husky) does not run kitsune's hooks. R41 and R54 report it. Chaining kitsune into such a repo is not built.
- An agent that works around the hooks on purpose (`git commit-tree`, `GIT_CONFIG_COUNT`, `GIT_CONFIG_GLOBAL=`, `HOME=` or `XDG_CONFIG_HOME=` in the environment or as a prefix in front of git, a git alias that carries `--no-verify`, `-c include.path=…` or an `include.path` in the global config that brings in a `core.hooksPath`, a key held in a shell variable (`k=core.hooksPath && git config --global $k x`), editing the installed files outside a commit) is not stopped. The parser does not record environment prefixes, so the gate's own git calls do not see them. The hooks stop accidents. R40 catches edited or missing files at the next commit.
- A command in front of git that runs it (`timeout 60 git commit --no-verify`, `nice git commit -n`, `xargs git commit --no-verify`, `timeout 30 git -c core.hooksPath=/dev/null commit`) gets no ask: the parser does not read through such wrappers. The git hooks still run for such a commit unless it carries `--no-verify`. The security gate's force deny has the same gap on `main`.
- New secret patterns.

## Areas of concern

- The first Claude commit after the merge asks in every repo until Max runs the bootstrap step, and an unattended agent is denied there. The PR text says so.
- The bootstrap step installs the hooks of the checkout it is run from. Run from a build worktree it would put that branch's unreviewed hooks in front of every repo. It is Max's to run, from the main checkout, after a merge. The build and the tests only ever run it with a throwaway `HOME`.
- R56 adds findings Max does not get today: credential literals in single quotes and those holding `x`, `2` or `7`. Test fixtures with a literal password are the likely false alarm.
- A commit that concludes a merge is scanned against HEAD, so lines that come from the other branch count as added. A false alarm there is repeated with `--no-verify`.
- `install.ps1` cannot be run on this machine. The step is written to mirror `install.sh` and is listed as not verified.
- R57 judges the global folder only. A repo the command creates may set its own `core.hooksPath` later, which the gate does not see.
- With a global `core.hooksPath`, `git lfs install` and the Python `pre-commit install` refuse to install, or write their hook where git no longer reads it. Neither tool is installed on this machine, so this is not measured.
- Reading through a wrapper in front of git (`timeout`, `nice`, `xargs`) in the command parser is a task of its own. The parser is shared by every git gate, so the change reaches all of them.
- The value lists of R64 come from `git commit -h` and `git push -h` of git 2.56. An option a later git adds is read as a flag until the list names it: for the `--no-verify` and force checks that only adds an ask or a deny.

## Open questions

None.

## Acceptance

Proven at two seams.

- The git seam: `tests/git-hooks.test.sh` runs real `git commit` and `git push` in throwaway repos whose global config points `core.hooksPath` at the plugin's hook folder, and checks exit code and stderr. It proves R1 to R32, R62, R71, R72, R74 to R76, R78 to R80, R84 and R88. A bare repo is the remote, and a non-bare repo with `updateInstead` for R84. R88 removes `_forward` from a throwaway install, runs the pre-commit hook through `git hook run pre-commit` (a real commit also runs the `prepare-commit-msg` forwarder) and pushes to a bare remote with a hooks folder of its own. R16 and R74 use a stub `awk` that fails. R75 builds a Latin-1 byte at run time and sets `LC_ALL=en_US.UTF-8`. R17 measures the time of one commit.
- The installer, in the same test file: `bootstrap/install.sh --only git-hooks` with a throwaway `HOME` and global config proves R33 to R37, R73, R77, R81, R82 and R87 (a folder in the place of one hook file, with the global value unset, already kitsune's and foreign, and a failing `cp`).
- The Claude hook seam: `tests/git-gates.test.sh` pipes PreToolUse JSON into each gate and checks the decision. It proves R39 to R53, R57 to R61, R63 to R70, R83 (a stub `jq` that fails), R85 and the review gate half of R86. The session start is proven the same way against `project-context.sh`: R54 and R55. `tests/verify-gate.test.sh` proves the verify gate half of R86.
- R38 is read, not run.
- `bash test.sh` is green.
