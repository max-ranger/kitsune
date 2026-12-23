# Spec: pstack's principles in every session

Status: approved
Intent: `docs/specs/pstack-principles/intent.md`

## Requirements

### The copied files

- R1 The plugin holds a copy of each of pstack's 24 principle files at the pinned commit. Each copy equals upstream's file in every byte, frontmatter included.
- R2 The copies keep upstream's folder layout, one folder per principle with one file in it.
- R3 The plugin holds a byte copy of pstack's benchmark checklist in the same layout, so the relative link in the principle Explain the Number leads to a file.
- R4 The plugin holds a byte copy of pstack's licence file next to the copies.
- R5 A manifest names the pinned commit and, for every copied file, its path and upstream's git blob id.
- R6 No copied file becomes a skill of the plugin: the catalogue of skills and agents is unchanged, and its check passes.

### The check

- R7 A check compares the blob id of every copied file's raw bytes with its manifest line. When one differs it prints that file's path on stderr and exits non-zero. A file that differs only in its line endings differs.
- R8 The check exits non-zero when a manifest line has no regular file at its path: the path is missing, a folder or a link.
- R9 The check exits non-zero when the folder of copies holds a file or a link the manifest does not name, or a folder that no file the manifest names lies in.
- R10 The check exits 0 on the repo's own files, and the repo's full test run runs it there.

### The copy

- R11 A copy command takes the path of a local clone of the upstream repository. It writes every file the manifest names into the folder of copies, with the bytes of the blob that upstream's tree at the manifest's commit names for that path.
- R12 It reads those bytes from the clone's git objects, not from the clone's working files. A changed or uncommitted file in the clone does not change what is written.
- R13 When the given path is no git repository, or the clone does not hold the manifest's commit, the copy writes nothing, prints the reason on stderr and exits non-zero.
- R14 When upstream's tree at that commit has another blob id for a path than the manifest, or does not have the path, the copy prints that path on stderr, writes no file at all and exits non-zero.
- R15 A second copy from the same clone changes no file and exits 0.
- R16 A manifest path that starts with a slash, has a `..` part, or holds a character other than a letter, a digit, a dot, an underscore, a hyphen or a slash makes the copy and the check exit non-zero before a file is read or written.
- R17 The copy and the check run no network command. No hook, gate or schedule runs the copy. It is started on purpose: once by the build of this change, and again at a re-sync.
- R36 A manifest line that is neither a comment, the commit line, a blob line nor a sha256 line, or whose id or hash has the wrong form, makes the copy and the check exit non-zero. So does a manifest with no commit line or with two.
- R37 A path that the copy or the check prints is escaped, so a control character in a file name cannot start a line of its own.
- R39 The copy writes nothing and exits non-zero when upstream's tree has something other than a plain file at a manifest path, such as a link, also when the id agrees.
- R42 The copy and the check judge the folder of copies by its own name. Slashes at the end of the given path are cut. A path whose last part is then `.` or `..` makes both exit non-zero before a file is read or written.
- R43 When the folder of copies is itself a link, the copy writes nothing and the check exits non-zero, also when the path to it ends in one or more slashes.
- R44 A manifest that cannot be read and a target folder that cannot be written each give one line on stderr, with the escaped path and the reason, and exit non-zero. No message of the shell or of a tool stands beside that line with the bare path.
- R45 The script writes to stderr only lines of its own: a finding, the usage text of a wrong call, or the line of R50. What the shell or a tool prints as an error is not shown. The one exception is `find`'s reason for a folder it cannot list, which stands escaped inside a finding.
- R46 When a staged file does not get a blob's bytes and the clone can still give them, as on a full disk, the copy moves nothing into place, exits non-zero and names the target folder as what cannot be written.
- R47 When the clone cannot give a blob's bytes, because the object is missing or holds other bytes, the copy moves nothing into place, exits non-zero and names that path as what cannot be read from the clone.
- R48 Under a caller's umask that takes the owner's read, write or search bit, the copy exits 0, writes upstream's bytes and leaves no staging folder.
- R49 The files the copy writes can be read and written by their owner. For the group and for others they carry what the caller's umask allows.
- R50 When the script itself exits with a status other than 0 and has printed no finding and no usage text, it prints one line that says it stopped without a finding.
- R51 The check writes no file, not even a temporary one. On a sound tree it exits 0 also under a umask that takes the owner's read bit, and where no file can take a byte.

### The index

- R18 A rule file without a path filter holds upstream's index of the principles: lines 31 to 72 of pstack's mode file (`skills/poteto-mode/SKILL.md`) at the pinned commit, byte for byte, between two marker lines.
- R19 The rule file holds line 15 of the same file, byte for byte, between two marker lines. That line asks an agent to name each principle that shaped a decision, and to cite only principles whose file it read.
- R20 The manifest holds the sha256 of each of the two copied blocks, and the check exits non-zero when a block in the rule file differs.
- R21 Above the blocks the rule file says, in Kitsune's own words, where the principle files are, that "skill" in the blocks means such a file, read with the Read tool, and that "your reply" means a subagent's report and a chat's answer.
- R22 Above the blocks the rule file says that a rule, a repo's agent guide and a gate outrank a principle wherever they differ.
- R41 Above the blocks the rule file says that an agent that wants a clean measurement stops only a process it started itself, and for any other load follows the benchmark checklist's steps for load that cannot be stopped.
- R23 Every entry of the index leads to exactly one principle folder, by upstream's naming rule: the entry's title in kebab case, or the name the entry gives. The check exits non-zero for an entry without a folder.
- R24 The check exits non-zero for a principle folder that no entry names.
- R40 The check exits non-zero for a begin marker in the rule file that no sha256 line of the manifest pins, and names that block.
- R25 The machine setup's config step installs the rule file with the other rules. Its dry run lists the file.

### The agents

- R26 The builder's file says that the index loads with its rules, that it reads a principle's file in full before it writes a step the entry fits, and that its report names each principle that shaped a decision and the choice it changed.
- R38 The builder's file says to read the rule file when the index is not in its context, and to go on without it when the file does not exist.
- R27 The builder's file says that the spec and the plan decide what is built: a principle shapes how a step is written, never what the step is.
- R28 The reviewer's file says to name a principle in a finding that the principle explains, after reading its file.
- R29 The reviewer's file says that a change which only fails to follow a principle is no finding, neither blocking nor a nit.

### Credits and docs

- R30 The plugin's notice names `cursor/plugins` with the full commit id, the licence and its holder, what was taken (24 principle files, the benchmark checklist, the licence file, two blocks of the mode file) and how a re-sync is done.
- R31 The README names the new rule among the always-on rules, the folder of copies where it describes the references, and pstack in its credits.
- R32 The agent guide lists the new test with its command, and says that the copied files are never edited by hand.
- R33 The plugin version is 4.10.0.

### What stays as it is

- R34 No copied file is changed to settle a conflict with one of Max's rules. R22 settles it.
- R35 The pipeline skill, the verifier, the shipper, the model routing table and every gate are unchanged.

## Design

The copies live in the plugin's references, under `references/pstack/`, in upstream's layout: `skills/principle-<title>/SKILL.md` and `skills/benchmark-checklist/SKILL.md`. The plugin finds its skills only in its own `skills/` folder, so a `SKILL.md` under `references/` is a plain file. Upstream's layout keeps the one relative link between two copied files working with no edit.

The manifest is a text file in `references/pstack/`. It is the pin: the commit, one line per file with the blob id, and two lines with the sha256 of the blocks in the rule file. The ids come from upstream's tree at the pinned commit, read by the shaping session, and the plan lists them. A copy that was retyped or re-wrapped gets another id and fails the check.

One script has two commands, `copy` and `check`. The copy binds each file to the id that names it: it asks the clone's git for the blob that the pinned commit's tree lists, and writes that. So the clone's checked out branch and its working files do not matter, and a link or a changed file in the clone cannot reach the repo. The copy compares every id first and writes only when all agree. Cloning and fetching the reviewed commit is a step taken on purpose, by the build of this change and by whoever does a re-sync. The script never fetches. The check hashes raw bytes, without git's line-ending filters, because the repo's own attributes would otherwise give a file with other line endings the same id.

The index is a rule file because only a rule loads in every session. It holds upstream's text between marker lines, so the check can cut the blocks out and compare their sha256. The words above the blocks are Kitsune's own. They name the folder of copies by its path under the kitsune checkout, as the git rule already names a script there.

The builder and the reviewer get a few sentences each. A builder may not have the rule in its context, so its sentences name the rule's installed path and tell it to read the file when it is not there.

## Constraint mapping

| Constraint | How this design meets it |
|---|---|
| Exact wording | Byte copies, checked by blob id and sha256 against upstream (R1 to R5, R7 to R10, R18 to R20) |
| The new setup does not get called | The index is in every session, and reports name the principles used (R18, R19, R26) |
| Less autonomous work | A gate and a rule outrank a principle, and no principle is a finding of its own, so no principle adds a stop or a fix round (R22, R29) |
| Worse code quality | The spec and the plan still decide what is built (R27) |
| A short skill menu | The copies are reference files, not skills (R6) |
| Vendored text is pinned, never fetched | Manifest, licence file, notice, and a copy that only reads a local clone (R5, R17, R30) |

## Out of scope

- pstack's playbooks, its other skills and its PR rules. They are the next two changes.
- The other triggers of pstack's mode file, its autonomy and subagent sections.
- Installing the rule into `~/.claude`. Max runs the machine setup's config step after the merge.
- Measuring whether a principle changed a result.
- The review sections of other repos' agent guides.

## Areas of concern

- Three principles read against one of Max's rules or a gate when taken alone: Never Block on the Human against a gate's ask, Outcome-Oriented Execution against a plugin that must work at every step, Subtract Before You Add against checks that fail closed. R22 is the only answer to that. Whether an agent follows it is seen in the next runs, not in a test.
- Line 15 asks for principles to be named in every reply. That adds a line to chat answers.
- The principle Type System Discipline names a skill of another Cursor plugin that is not copied. The name leads nowhere.
- The rule names a path under `~/Code/kitsune`. That is the workspace layout the global guide already states.
- The principle Build the Lever says that without a script or a similar file in the diff it was not applied. That pulls against R27, by which the plan decides what a step is. R22 and R27 are the answer.
- The check reads upstream's index by its line format. A re-sync after upstream changes that format fails the check until the check is brought in step.
- The benchmark checklist reads as if an agent may stop what else runs on a busy machine. R34 keeps the copy as it is, so R41 answers it in the rule's own words.
- The folder of copies cannot be named as `.` or with a `.` or `..` at its end (R42). A call from inside the folder has to name it by its path.
- The script shows no error text of the shell or of a tool (R45). A fault in a tool, such as a missing `git`, then reads as the script's nearest finding, and a fault of the script itself as the one line of R50. Finding the cause takes a run with that line of the script taken out.
- A stop by a signal is not an exit the script makes itself, so R50 does not cover it. After an interrupt, a TERM or a HUP signal the staging folder is removed. Whether the line of R50 is printed then depends on the moment the signal arrives.
- The caller's umask does not hold for the owner's own bits of what the copy writes (R49). A caller who wanted files that the owner cannot read does not get them.

## Open questions

None for the build. The intent's open question is answered by the next three pipeline runs.

## Acceptance

- R7 to R9, R16, R20, R23, R24, R36, R37, R40, R42 to R45, R50 and R51 are proven by a new shell test: the check passes on a small tree the test builds itself and fails on copies of it with one fault each, with the reason on stderr.
- R1 to R5, R10, R18 and R19 are proven by the same test's run of the check on the repo's own files, whose manifest holds the ids and hashes the plan lists. The test also writes out the manifest's commit line, the lines for the licence file and the benchmark checklist, and the two sha256 lines, so a file or a block that leaves together with its line fails it.
- R11 to R16, R36, R37, R39 and R42 to R49 for the copy are proven by the same test file, against a throwaway git repository that stands in for the clone. R45 is proven for the cases the test has where the shell or a tool has an error to print: a target folder that cannot be written, a staged file that cannot be filled, and a script that cannot find its own folder. A wrong call shows that the usage text is the only line.
- R6 is proven by the catalogue check and `claude plugin validate` for the plugin.
- R25 is proven by the dry run of the machine setup's config step alone, whose output names the rule file.
- R17, R21, R22, R26 to R35, R38 and R41 are text. They are proven by a read of each against its file in the review of this change. For R17, the test also runs the copy on a partial clone, where it fetches nothing. R34 and R35 are read off the diff: no copied file and none of the named files is edited.
