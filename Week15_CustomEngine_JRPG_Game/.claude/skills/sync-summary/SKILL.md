---
name: sync-summary
description: Summarize remote origin/main changes, Docs/backlog/ task updates, and JRPG Lua / Runtime C++ API diffs since HEAD in bounded output. Use before resuming work or running /sync-summary.
disable-model-invocation: false
---

# /sync-summary — Remote Change Digest

Summarize teammate/upstream changes on `origin/main` without reading full files or long diffs.

## Arguments
- `$ARGUMENTS`: Optional `-NoFetch` or `-BaseRef <ref>` (defaults to `origin/main`).

## Steps

1. Run the summary wrapper:
   ```powershell
   powershell.exe -NoProfile -ExecutionPolicy Bypass -File Tools/Agent/sync-summary.ps1
   ```
2. Read the bounded sections:
   - `BASE_REF`, `COMMITS_BEHIND`, `COMMITS_AHEAD`, `UP_TO_DATE`
   - `CHANGED FILES` list
   - `BACKLOG DIFF` entries (added/modified/removed `Docs/backlog/<TASK-ID>.md` summaries)
   - `LUA MODULE API CHANGES` (`HitoriProject/Content/Scripts/jrpg_*.lua` exported `function M.*` / `return` lines)
   - `RUNTIME C++ BINDING CHANGES` (`Source/Runtime/Script/` diffs)
3. Report concisely in Korean: whether rebase/merge is needed, any shared-file or contract conflicts with current work, and whether `Docs/plan/Team.md` coordination is affected.
