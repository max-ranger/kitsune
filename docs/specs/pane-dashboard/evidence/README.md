Evidence for pane-dashboard, written by the verifier. Counts and command output only.

- plugin-test.txt: full output of `claude plugin test claude/plugins/kitsune`, 242 pass, 0 fail, exit 0. Proves the drawing seam (R1 to R92).
- test-sh.txt: full output of `bash test.sh`, exit 0. Proves the other suites, shellcheck, validate and the mod tests still pass.
- validate-plugin.txt, validate-root.txt: `claude plugin validate` for the plugin and the marketplace, both passed.
- catalogue-check.txt: `catalogue.sh --check`, empty output, exit 0.
- mutations.txt: 14 deliberate edits to a temp copy of register.tsx (constants and cuts). Each made at least one test fail, which shows the tests can fail on R11 to R13, R31, R35, R42, R43, R46, R52, R59, R60, R68 and R47.
The real look in the desktop app is not covered by any file here.
