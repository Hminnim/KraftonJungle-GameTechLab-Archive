# Completed Task History Index (Static)

> Purpose: Static folder map for completed tasks. Do **not** edit this file on routine task completions. Query history via `Tools/Agent/backlog-list.ps1 -IncludeHistory`. | Parent: [INDEX](../INDEX.md)

## Folder Layout

Completed tasks live as one immutable file per task under `Docs/history/<PREFIX>/<TASK-ID>.md`:

- `COMBAT/` — Combat rules, AP, battle clock, dodge grid, parry, class skills
- `EVO/` — 9-stage engine evolution toggles, cinematics, camera, visual assets
- `STAGE/` — Stages 1-9 + Final Boss scenes, enemy database, persistence/checkpoints
- `UI/` — `.widget` layouts, tiered UI evolution, HUD/overlay/FX/presentation
- `AUDIO/` — Audio mute gate, BGM, combat/UI SFX, attack cues
- `STORY/` — Dialogue scenes, credits, tutorial/unlock/join text
- `TOOL/` — Agent workflows, Lua `require`, module split, tooling
- `BUG/`, `QA/`, `Q/`, `DOC/`, `PERF/` — Cross-cutting fixes, QA runs, decisions
