# LibBound-1.0: instructions for AI agents

Shared core of the Bound class addons (WoW: Forever). Used by Chronobound, Stormbound, Packbound,
Spiritbound, Felbound, Dreambound, Ragebound and Shadowbound, and by Lightbound. A change here must
keep every embedding addon's scenarios green: run `tools/sync-libbound.sh && wowbench test .` in
each of them. The developer docs (docs/, https://antnsn.github.io/LibBound/) document the API:
update them with an API change.

## Code map

`docs/CODEMAP.md` says what is where: files, functions with their line, events, slash commands, saved
settings, options pages. Read it before searching the code. After changing any `.lua`
file, refresh it from this folder and commit it with the change: `python3 tools/codemap.py`
(`--check` says whether it is out of date). The generator is shared: every addon runs this copy.

## Skills

Shared knowledge lives in Claude Code skills (plugin `wow-addons`, repo antnsn/addon-skills). Load the
one that fits before working here; this file only holds what is specific to this repo.

- `wow-addons:bound-addons`: the Bound family and LibBound: what goes where, MINOR, rolling a change out, tests, style
- `wow-addons:forever-client`: the Forever client API: secret values, missing globals, API lookups, probing in game

## Rules

- Lua 5.1; only API in wowbench's `api/client.txt`; `wowbench check .` 0 errors; luacheck clean.
- Everything per addon goes through `ns` (no shared mutable state between addons).
- Bump `MINOR` in `Core.lua` with every behaviour change: LibStub keeps the newest copy.
- Git: protected main, PRs Claude opens and merges; beads for issues (no Dolt remote).
- `/codex:review` before every commit.


<!-- BEGIN BEADS INTEGRATION v:1 profile:minimal hash:ca08a54f -->
## Beads Issue Tracker

This project uses **bd (beads)** for issue tracking. Run `bd prime` to see full workflow context and commands.

### Quick Reference

```bash
bd ready              # Find available work
bd show <id>          # View issue details
bd update <id> --claim  # Claim work
bd close <id>         # Complete work
```

### Rules

- Use `bd` for ALL task tracking — do NOT use TodoWrite, TaskCreate, or markdown TODO lists
- Run `bd prime` for detailed command reference and session close protocol
- Use `bd remember` for persistent knowledge — do NOT use MEMORY.md files

## Session Completion

**When ending a work session**, you MUST complete ALL steps below. Work is NOT complete until `git push` succeeds.

**MANDATORY WORKFLOW:**

1. **File issues for remaining work** - Create issues for anything that needs follow-up
2. **Run quality gates** (if code changed) - Tests, linters, builds
3. **Update issue status** - Close finished work, update in-progress items
4. **PUSH TO REMOTE** - This is MANDATORY:
   ```bash
   git pull --rebase
   bd dolt push
   git push
   git status  # MUST show "up to date with origin"
   ```
5. **Clean up** - Clear stashes, prune remote branches
6. **Verify** - All changes committed AND pushed
7. **Hand off** - Provide context for next session

**CRITICAL RULES:**
- Work is NOT complete until `git push` succeeds
- NEVER stop before pushing - that leaves work stranded locally
- NEVER say "ready to push when you are" - YOU must push
- If push fails, resolve and retry until it succeeds
<!-- END BEADS INTEGRATION -->
