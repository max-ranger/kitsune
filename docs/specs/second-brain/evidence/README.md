# Verify evidence, second-brain, final run

Taken 2026-11-09 after the third fix round. Each file is real command output. The raw hook blocks, the retain's fact list and the note diffs were removed before the commit: they hold brain content, which never enters git. The lines below keep what each one showed.

- 01-test-sh.txt: `bash test.sh`, every suite. brain tests 299 passed 0 failed, mod tests 104 pass, exit 0.
- 02-validate-mod-catalogue.txt: `claude plugin validate` on the plugin and the marketplace, `claude plugin test` (104 pass, includes the R23 brain-section cases), `catalogue.sh --check` (R19), all exit 0.
- 03-install.txt: `install.sh --dry-run` prints every step and leaves `git status --porcelain` unchanged (R25), `--only brain` prints "nothing to do".
- 04-greps.txt: R27 grep (nothing), R29 grep (nothing in claude/, README, overview), R30 grep (nothing), ADR 0026 supersedes 0002, bootstrap files present (R26).
- Brief (output not kept, it holds note text): SessionStart brief against the real brain (R7), framed, 0.11 s. Before the orchestrator's fix the block was cut at 8,000 characters before the space map and the newest sessions. After it (short parts first, me/ notes 900 characters each and 2,800 together, project note 2,500) the live block carries all four parts under the cap.
- Recall (output not kept): a six-word Supabase prompt returns the Supabase CLI learning and five more hits, 0.09 s (R8). The injected block was not kept.
- Router (output not kept): a long stress-test prompt gets the real Haiku router line for `kitsune:grill` in a `<kitsune_router>` wrapper in three runs, 5.9 to 6.1 s wall (R20). A first run made while the suite loaded the machine got no line, the bound was hit.
- Failure recall (output not kept): failure recall. The bare text "no matches found" returns three project notes, the longer "zsh: no matches found: *.xyz" returns the zsh learning (R9).
- Subagent brief (output not kept): the kitsune:builder brief, 3,952 characters, the project note plus matching learnings (R10). The block was not kept.
- 20-retain-run.txt, 22-state.json: one real retain over a copy of this session's transcript (two Sonnet calls, 59 s), 8 facts, 7 appends plus the session note, 0 errors, and the state file the pane reads. Three of the appended facts were already in the note in other words, which the triage prompt now names as a repeat. The fact list and the note diffs were not kept.
- 30-r28-count.txt: 54 source files (14 handbook, 40 memory), 54 named by a note, 0 misses (R28).
- 32-literal-spotcheck.txt: literal values of the backups note against the handbook source (image tag, bucket, times, dates all present and identical). The note itself was not kept.
- 33-r24-mcp.txt: MCP server started through bm.sh with stdio, initialize and tools/list answered, 12 bm_* tools (R24).
- 40-mutation-check.txt: four mutations on a scratch copy, each caught by named test cases. The R25 failures in that file are an artifact of the copy.
