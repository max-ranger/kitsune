# Simplicity ladder

Read the code the change touches and trace the real flow first. List every place the change must reach (callers, tests, fixtures, config, exports) and what it could break (data destroyed or exposed, callers that stop working). That is the scope; extra features are not. Then climb this ladder and stop at the first rung that holds:

1. Does this need to exist at all? (YAGNI — delete the requirement before adding code)
2. Is it already in this codebase? Reuse it.
3. Does the standard library / framework do it?
4. Does a native platform feature do it (HTML element, OS API, DB constraint)?
5. Does an already-installed dependency do it? No new dependency for one call.
6. Can it be one line, one function, one file?
7. Only then: the minimum that works, plus one small test if it has logic.

Lazy about the solution, never about the change: finish every part the scope names, including the callers, tests and fixtures the change breaks. A bug fix greps every caller first and fixes the root cause once, in the shared code. Code that is moved or merged keeps its error handling and validation.

Never on the chopping block: trust-boundary validation, data-loss handling, security, accessibility, and the project's design system (a native element never beats an existing component from the project's own system).

A script that writes into or removes from a folder checks the folder and each file for a link first, and never writes or removes through one. A script opens a file only when it is missing or a plain file (`[ -f ]`). A named pipe, a folder or a device counts as a file it cannot read or write, and the script goes on without it, because opening a pipe waits for the other end and holds the script until its timeout. It replaces a file by copying to a temporary name in the same folder and moving that over the old file, so a failed copy leaves the old file in place. Config that points at those files is set only after every copy succeeded.

A check on hostile input fails closed: it names what may pass, and every other character counts against the input. A second bypass found in the same check means the check has the wrong shape. The fix changes the approach, not the list of cases. Failing closed still never denies what a rule or the spec asks agents to do. When a finding can be read two ways, the fix takes the reading that keeps those working, not the stricter one.

Text from outside that a script prints (a file name, a branch name, a model's answer) goes through one helper that shows every control character escaped, so a carriage return cannot draw a line of its own. A stream that carries such text splits it on NUL. It never marks a line break inside the text with a stand-in byte, because the text can hold that byte too.

A check that denies or skips work when two things look the same compares them exactly. It leaves out only the fields measured to vary, by their exact names, never by a pattern over names or text. A pattern also drops content that differs, and the check then blocks real work.

A value the code works out from the order of events (which run a piece of work belongs to, who started what) has the wrong shape once a second review finds a new order of events that breaks it. The fix binds the value to a signal that names it, such as a name or an id the work writes itself. It does not add the new order as one more case.

Three tests for any module or abstraction: the deletion test (delete it; if complexity vanishes it was a pass-through, if it reappears across N callers it earned its keep), the interface is the test surface (needing to test past the interface means the module is the wrong shape), and one adapter is a hypothetical seam, two adapters are a real one (no seam until something actually varies across it).

Deliberate shortcuts get a `// ranger: shortcut — …` marker that names the limit and when to upgrade; a marker without a trigger rots, and `git grep -n 'ranger: shortcut'` is the debt ledger. No speculative abstractions, no "while I'm here" refactors, no config for a single use.
