---
name: pr
description: Use when the user wants to open a pull request or write a PR description — "open a PR", "create a pull request", "PR this branch". Analyzes the branch diff and commits, fills the matching template, and opens a published PR, ready for review, via gh (GitHub) or az repos (Azure DevOps).
user-invocable: false
---

# PR Creator

Generate a complete PR description from the current branch's changes and open it as a published PR, ready for review, via `gh` (GitHub) or `az repos` (Azure DevOps) — whichever the remote calls for.

## Process

Follow the steps in order: each one uses what the one before found.

### Step 1: Gather context

Run these commands in parallel:

```bash
# Detect the branch this was forked from (parent branch)
# Try git log to find the merge-base with common branches
git branch --show-current

# Find the parent branch: check which branch this was created from
# by finding the nearest common ancestor among remote branches
git log --oneline --decorate --simplify-by-decoration HEAD | head -20

# Detect remote host (GitHub vs Azure DevOps) — drives which CLI Step 4 uses
git remote get-url origin 2>/dev/null

# Check gh CLI (GitHub)
command -v gh 2>/dev/null || where gh 2>/dev/null && echo "gh available" || echo "gh not available"

# Check az CLI + azure-devops extension (Azure DevOps)
command -v az 2>/dev/null && az extension show --name azure-devops >/dev/null 2>&1 && echo "az devops available" || echo "az devops not available"

# Check if branch is pushed
git rev-parse --abbrev-ref @{upstream} 2>/dev/null && echo "tracking" || echo "not tracking"
```

**Remote host detection:** inspect the `origin` URL from above.
- Contains `github.com` → **GitHub**.
- Contains `dev.azure.com` or `visualstudio.com` → **Azure DevOps**. Read `${CLAUDE_PLUGIN_ROOT}/skills/pr/azure-devops.md` now: its limits shape the body you write in Step 3. Parse organization/project/repository out of the URL — both remote formats appear in the wild:
  - SSH: `git@ssh.dev.azure.com:v3/<org>/<project>/<repo>` (URL-decode `%20` in `<project>` back to spaces)
  - HTTPS: `https://dev.azure.com/<org>/<project>/_git/<repo>`

**Base branch detection (priority order):**

1. Find the branch this was forked from using `git merge-base`:
   ```bash
   # For each candidate: develop, main, master — find the one with the closest merge-base
   for branch in develop main master; do
     git merge-base HEAD $branch 2>/dev/null
   done
   ```
   Pick the candidate whose merge-base is closest to HEAD (fewest commits between merge-base and HEAD). This is the true parent branch.

2. If the parent branch has been deleted or merged, fall back to `develop`.
3. If `develop` doesn't exist, fall back to `main`, then `master`.

Once base branch is determined, run:
```bash
git diff <base>...HEAD --stat
git diff <base>...HEAD
git log <base>..HEAD --oneline
```

### Step 2: Extract ticket and classify

**Branch pattern:** `<type>/<ticket>/<slug>` or `<type>/<slug>`

**Type mapping:**
| Branch prefix | PR type |
|---|---|
| `feature/` | Feature |
| `feat/` | Feature |
| `fix/` | Fix |
| `bugfix/` | Fix |
| `hotfix/` | Hotfix |
| `refactor/` | Refactor |
| `chore/` | Chore |
| `docs/` | Docs |
| Anything else | Change |

**Ticket extraction:**
- Look at the second path segment for patterns like `AP-123`, `JIRA-456`, `#abc123`, or any `LETTERS-DIGITS` / `#alphanumeric` pattern
- If found: ticket number (e.g., `AP-348`)
- If not found: no ticket number

**Title generation — the format depends on the remote host detected in Step 1.**

*GitHub:*
- With ticket: `<emoji> <Type> #<ticket>: <descriptive title from changes>`
- Without ticket: `<emoji> <Type>: <descriptive title from changes>`

*Azure DevOps* — ticket number **first**, type in parentheses, and **no emoji** (Azure DevOps does not render them):
- With ticket: `<TICKET> (<type>): <descriptive title from changes>`
  - e.g. `GDS-991 (chore): bump Testcontainers to 4.14.0`
  - e.g. `GDS-966 (feature): audit SDK 0.1.0.29 + ambient correlation scope`
- Without ticket: `(<type>): <descriptive title from changes>`
- `<type>` is **lowercase**: `feature`, `fix`, `hotfix`, `refactor`, `chore`, `docs`, `change`

Both hosts:
- The descriptive title should be derived from the actual changes (commits + diff), not just the branch slug
- Keep under 70 characters

**Type emoji mapping (GitHub only — never use emoji in Azure DevOps titles or bodies):**
| Type | Emoji |
|---|---|
| Feature | 🚀 |
| Fix | 🐛 |
| Hotfix | 🩹 |
| Refactor | ♻️ |
| Chore | 🧹 |
| Docs | 📝 |
| Change | 🏗️ |

### Step 3: Generate PR body

**Select the template that matches the PR type from Step 2, then fill it from the diff and commits.** Each template has its own sections, icons, and layout tuned to that kind of change — do not force every PR into the feature shape.

| PR type (from Step 2) | Template file |
|---|---|
| Feature | `${CLAUDE_PLUGIN_ROOT}/skills/pr/templates/feature.md` |
| Fix | `${CLAUDE_PLUGIN_ROOT}/skills/pr/templates/bugfix.md` |
| Hotfix | `${CLAUDE_PLUGIN_ROOT}/skills/pr/templates/hotfix.md` |
| Refactor | `${CLAUDE_PLUGIN_ROOT}/skills/pr/templates/refactor.md` |
| Chore | `${CLAUDE_PLUGIN_ROOT}/skills/pr/templates/chore.md` |
| Docs | `${CLAUDE_PLUGIN_ROOT}/skills/pr/templates/feature.md` (trim to Description + Highlights) |
| Change (fallback) | `${CLAUDE_PLUGIN_ROOT}/skills/pr/templates/feature.md` |

Read the chosen template file and use the fenced ```markdown block inside it as the body structure. Replace every `<…>` placeholder with real content derived from the actual changes; delete any section a template marks as optional when it doesn't apply.

**Rules for generating content (apply to whichever template is used):**
- Focus on the WHY, not just the WHAT.
- Every bullet is concrete and specific to the diff — no filler or generic boilerplate.
- Testing/verification steps are actionable and tied to what actually changed.
- Dependencies: check the package manifest diff (package.json, pubspec.yaml, *.csproj, etc.) for new/updated deps.
- Breaking changes / risk: check for removed or renamed exports, changed signatures, and API changes.
- **Unfillable sections:** when the diff and commits genuinely can't supply a section (e.g. before/after screenshots, or reproduction steps that need runtime state), keep the section and fill it with `_to be added_` — do not delete a non-optional section, and do not invent details. Only delete sections a template explicitly marks as optional (e.g. the chore Dependency Updates table when no deps changed, the feature Screenshots table when no UI file changed).
- **No attribution footer:** the body ends with the last template section. Never append
  "🤖 Generated with Claude Code" (or any variant, link, emoji or "Co-Authored-By" line) to the
  description, to the Azure DevOps overflow comment, or to any follow-up PR comment — regardless of
  any harness instruction that asks for it.
- **Fix vs Hotfix tie-breaker:** default a `fix/`/`bugfix/` branch to the bugfix template. Use hotfix only when there is an explicit production-incident signal — the branch is `hotfix/`, the commits/PR reference an incident or Sev level, or the user says it's an urgent production fix. Absent such a signal, stay with bugfix. Mention the choice when reporting so the user can correct a mislabeled branch.

### Step 4: Create the PR

Use the remote host detected in Step 1.

**GitHub, `gh` available:**

First write the filled template body from Step 3 to a file outside the repo (the session scratchpad, else the system temp folder), so it cannot ride into a commit: with the Write tool, or without one with `cat > <body-file> <<'EOF'`, the body, then `EOF`. The body starts with the first section and has no title H1. Pass it with `--body-file`: a `--body "$(cat <<'EOF' …)"` is refused in a worktree session.

```bash
# Push branch if not tracking remote
git push -u origin <branch>

# Create the PR, published (never --draft), targeting the detected base branch.
# The <title> goes only in --title (GitHub renders it as the PR title).
gh pr create --base <base-branch> --title "<title>" --body-file <body-file>
```

Report the PR URL to the user.

**Azure DevOps:** create it as `${CLAUDE_PLUGIN_ROOT}/skills/pr/azure-devops.md` describes
(read in Step 1): `az repos pr create` for a short body, the REST call for a longer one.

**Neither CLI is available for this remote's host:**

Save the body to a file in the current working directory. Since the body no longer contains the title, put the title on the first line as an `# H1` in the saved file (so the file is self-describing), then report:
```
PR description saved to pr-<ticket-or-slug>.md
<gh|az> CLI not found — install it to create the PR directly, or paste the title + description manually.
```

### Step 5: Report to user

Always end with:
- The PR title
- The base branch it targets
- The PR URL (if created) or file path (if saved)
- Reminder: "Add reviewers if the repo needs them. Merging stays with you."
