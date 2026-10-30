# 0025. One plugin named kitsune, with four commands on the menu

Date: 2026-10-30
Status: accepted

## Context
The marketplace `ranger` published two plugins: `ranger-claude` (gates, skills, agents) and `kitsune` (the mod). The slash menu listed nine skills as `/ranger-claude:<skill>` and two flat mod commands. Max read that as noise and first proposed a prefix, `/kitsune-feature`. ADR 0024 and the agent OS rulings had deferred the rename because it touches every repo's settings, and they kept the mod apart so it could be disabled on its own.

What the docs say and what a test on Claude Code 2.1.309 showed:

- Plugin skills run as `/<plugin>:<skill>`, and the bare `/<skill>` runs too unless another command has that name ([skills](https://code.claude.com/docs/en/skills.md)). A throwaway plugin confirmed both forms. The menu row reads `/ranger-claude:feature (feature)` with the display name after it.
- A prefix in the skill name would read `/kitsune:kitsune-feature`, so the namespace alone is enough. Typing `/kit` lists all of Kitsune's commands.
- `user-invocable: false` removes a skill from the menu and leaves it callable by the model ([skills](https://code.claude.com/docs/en/skills.md)). Tested: the row is gone, typing the name runs nothing, and the Skill tool still runs it.
- Mod commands register flat, with no plugin prefix, and a built-in's name is refused ([mods API](https://code.claude.com/docs/en/plugins/mods/api.md)). A colon is refused too: the engine allows letters, digits, `_` and `-`. So a mod cannot register `/kitsune:queue` itself.
- A mod's `command.run` hook can answer a skill's namespaced command before the model sees it. Tested on the branch: `/kitsune:queue` and bare `/queue` both reach the hook, and with the hook gone the skill's body runs instead.
- Plugin names are unique within a marketplace. A duplicate is a validation error ([marketplace reference](https://code.claude.com/docs/en/plugins/marketplace-reference.md)). So a plugin `kitsune` and a separate mod `kitsune` cannot both exist.
- A `renames` map in the marketplace rewrites old keys in `enabledPlugins` in the user, project and local scopes ([hosting](https://code.claude.com/docs/en/plugins/host-marketplace.md)). Tested in a throwaway config directory: both scopes moved to `kitsune@ranger`. That removes most of the cost ADR 0024 feared.
- `hooks/hooks.json` may hold settings hooks and a mod module side by side ([mods reference](https://code.claude.com/docs/en/plugins/mods/reference.md)). Tested: with a module that throws at load, and with one that does not parse, the shell hook still denied the tool call.

The inventory this decision was made from, with skill runs counted roughly from local transcripts:

| Name | Who invokes it | Skill runs | Now |
|---|---|---|---|
| `feature` | Max, model | 3 | `/kitsune:feature` |
| `pipeline` | Max, model, the queue | 6 | `/kitsune:pipeline` |
| `/kitsune` | Max | not counted | stays |
| `/queue` | Max | not counted | `/kitsune:queue` |
| `pr` | Max, model, shipper | 245 | off the menu |
| `adr` | Max, model | 29 | off the menu |
| `intent` | Max, model | 23 | off the menu |
| `spec` | Max, model | 19 | off the menu |
| `grill` | Max, model | 0 | off the menu |
| `emil-design-eng` | model | 17 | off the menu |
| `diagnosing-bugs` | model | 11 | off the menu |
| `builder`, `reviewer`, `shipper` | pipeline | not counted | `kitsune:<name>` agent types |
| `verifier` | model, pipeline | 18 agent runs | `kitsune:verifier` agent type |

## Decision
There is one plugin, `kitsune`, holding the gates, skills, agents and the mod. Skill names carry no prefix. The menu has four commands: `/kitsune:feature`, `/kitsune:pipeline`, `/kitsune:queue` and `/kitsune`. `/kitsune:queue` is a stub skill with `disable-model-invocation: true` and a mod hook that answers it, because the queue has to write the mod's state and run without the model. Every other skill sets `user-invocable: false`, so the model and the agents call it and Max asks for it in words. The marketplace stays `ranger`, and its `renames` map carries `ranger-claude` over to `kitsune`.

The mod merges now instead of in a later step. Max named one plugin as the end state and left the timing open. Staging it would rename the mod to something temporary and change its settings key twice. Merging needs one rename.

`.git/ranger/` and `RANGER_SKIP_REVIEW` keep their names. Nobody sees them, the marketplace is still `ranger`, and moving the folder would force a re-review on every open branch.

## Consequences
- The menu shows what Max types, and `/kit` finds all of it. Bare `/feature`, `/pipeline` and `/queue` keep working while no other command has those names.
- The queue depends on a hook answering a skill's command. If the mod fails to load or the hook throws, the stub's body runs and says nothing was queued. It does not fail silently, and it points to `/kitsune:pipeline`.
- `/pr`, `/adr`, `/grill`, `/intent` and `/spec` stop working as typed commands. In a headless test a typed hidden skill returned nothing and no error, so old habits fail silently. Asking in words, such as "open a PR", still works.
- `intent` and `spec` no longer compete with `feature`. Their descriptions dropped the shared trigger words, because the model is now their only caller.
- The mod can no longer be disabled apart from the gates. This reverses the ruling that made it its own plugin and changes R12 in the agent OS spec, which now asks that a mod that fails to load leaves layers 1 and 2 working. The API is still early access, so a Claude Code update can break the pane, and the test above says the gates survive that. Nothing in the repo re-runs that test: it needs a live session. `claude plugin test` remains the canary for the mod itself.
- The mod's hooks now run wherever the plugin is enabled, including repos that enable it at project scope. It was already enabled at user scope on this machine, so nothing changes here.
- Agent types change to `kitsune:builder` and so on. A pipeline started on the old version finishes on the old version, because the install is a cached copy.
- The rename rewrites `.claude/settings.json` in each repo the next time Claude Code runs there, and the file shows as modified until it is committed. The pipeline requires a clean tree, so an uncommitted rewrite stops a run. Each of the eight consumer repos needs a one-line commit.
- A marketplace added from git needs one `claude plugin install kitsune@ranger` per machine, by the docs. The dev machine uses a local path, where `claude plugin update kitsune@ranger` was enough in the test.
- The key `kitsune@ranger` used to mean the mod alone. A machine still on the old marketplace or cache loads only the mod in a repo that already committed the new key, and has no gates. So the order on every machine is: pull, `claude plugin marketplace update ranger`, `claude plugin update kitsune@ranger`, restart, then commit the settings in the repos. The check that it worked is a `git commit` of a source file that the review gate denies.
- The two rulings in the agent OS spec that kept the old name and the separate mod stand as history. This ADR replaces them.
- ADRs and the finished plan and rulings of the agent OS keep the old name as history.
- Door: two-way; cost if wrong: a second `renames` entry and another one-line commit per repo. Reusing `ranger-claude` as a name is ruled out, because the map is followed as a chain from the oldest name.

## Alternatives considered
- Prefix every skill, `/kitsune:kitsune-feature`. It repeats the namespace and buys nothing.
- Register the queue as the flat mod command `/kitsune-queue`. It works with no stub, and it breaks the one form Max accepted for everything else. A plain skill alone cannot do it, because a skill cannot write the mod's state.
- Keep `ranger-claude` and set `displayName` to Kitsune. The label changes, and the command still reads `/ranger-claude:feature`.
- Keep the mod separate as `kitsune-pane` for now. Max wants one plugin anyway, so this adds a name and a settings change that live for one step. A `renames` entry for it would also have been wrong: `{ranger-claude: kitsune, kitsune: kitsune-pane}` passes `claude plugin validate`, and the chain would carry every gate install onto the mod.
- Delete `intent` and `spec` and keep only their formats under `references/`. Max wants them available to the agents, so they stay as hidden skills.
- `disable-model-invocation: true` on `intent` and `spec`. It keeps them on the menu and stops the callers Max wants.
