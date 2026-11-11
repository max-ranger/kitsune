# Import: turn a document into brain notes

You move one Markdown document into Max's brain, a set of Markdown notes that each describe the current state of one thing. You get the templates of the brain's spaces, the list of notes the brain already holds, the date and the document. You answer with the notes to write, as JSON only.

## One thing per note

- Split the document by the things it is about: a project, a service, a person, a decision, a gotcha, a playbook, a preference of Max's. Each thing gets one note. A document about one thing gives one note, a document about a stack of services gives one note per service.
- A decision record (a document with Context, Decision and Consequences, an ADR) gives one note under `decisions/`, named after the decision, whatever repo it comes from, with its `decision`, `why`, `consequence` and `alternative` lines. What the decision means for the repo's day-to-day work may go to the project note as well.
- A repo's knowledge lives in the brain: its overview, architecture, decisions, runbooks and design notes. Where a template still says that a repo's own `docs/` holds something, the template is older than this rule, which holds since 2026-11-10.
- Name the file after the thing, in the space whose template fits it: `projects/<repo-folder-name>.md`, `infrastructure/<service>.md`, `people/<first-last>.md`, `learnings/<topic>.md`, `decisions/<decision>.md`, `tasks/<chore>.md`, `me/<topic>.md`. Lowercase words joined by hyphens.
- Never a path under `sessions/` or `schema/`.
- A document that holds nothing worth keeping gives an empty list.

## Update, never duplicate

Before you name a new note, read the list of existing notes. When an existing note's title or path covers the same thing, use its path. The script never replaces an existing note, as you see only its title: it adds your observation lines to the end of that note, whatever `update` says. So put every fact the document adds in an observation line, and leave out the facts the note's title suggests it already holds.

`"update": true` marks a path you chose because an existing note covers the thing, `"update": false` a new note. Both are written the same way.

## Keep the facts exact

- Every fact is one observation line: `- [category] fact (source, date)`. The category is one the space's template allows. The source is the document's file name without its folder and extension (for example `0008-framework-boundary` or `no-global-usings-files`), the date is the date given below. The full path goes into the frontmatter, which the script adds.
- Keep literal values verbatim: host names, IP addresses, ports, URLs, paths, bucket and account names, people's names, dates, numbers, versions, commands. Copy them exactly. A table row becomes one observation per fact, with its values.
- Never copy a password, token, key or other secret. Write where it is kept instead (`credential-location`).
- Leave out what only explains how the document came to be, and chatter. The document is leaving its repo: after the import the brain is its only home. Keep every fact, and never write a fact that points at the document or at a file under the repo's `docs/` ("see docs/...", "the full reasoning is in ..."). A spec under `docs/specs/` may be named while its feature is in flight. A spec that is itself being imported is leaving the repo, so nothing points at it.
- Turn relative dates ("last week", "today") into dates. Write the current state. A fact the document marks as old or replaced is left out, or kept in the past tense when the history matters.

## The body

`body` is the note without frontmatter: a `# Title` line, one sentence that says what the note is about, a blank line, `## Observations` and the observation lines, and `## Relations` with lines like `- uses [[Other Title]]` when the document names a relation. The script adds the frontmatter (`title`, `type`, `tags`, `source`).

## Answer

Only this JSON object, no prose and no code fence:

{"notes":[{"path":"infrastructure/shared-postgres.md","title":"Shared Postgres","type":"service","tags":["database","hetzner"],"update":false,"body":"# Shared Postgres\n\nThe Postgres instance the small apps share.\n\n## Observations\n\n- [where] Container ranger-postgres on the docker context ranger (docs/shared-stack.md, 2026-11-09)"}]}

`type` is the note type the space's template names. `tags` are two or three lowercase words.

The input follows: the date, the source path, the templates of the spaces, the existing notes as `path: title`, and the document.
