# Hitori Team 7 Documentation Index

> Purpose: Route agents to only the leaf docs needed for a task. | Parent: [AGENTS.md](../AGENTS.md) | Related: [Backlog Stub](Backlog.md), [Collaboration](workflow/Collaboration.md)

**Reading Rule:** Open this file first, list active tasks via `Tools/Agent/backlog-list.ps1` (or `session-brief.ps1`), then open **only** the single `Docs/backlog/<TASK-ID>.md` and leaf docs matching your task. Never bulk-read `Docs/`, `Docs/backlog/`, or `Docs/history/`.

Shared workflow skills: Claude Code uses `/brief`, `/claim`, `/verify`, `/finish`, `/sync-summary` (and `.claude/agents/` subagents `docs-git`, `qa-verifier`, `repo-scout`); Codex uses `$brief`, `$claim`, `$verify`, `$finish`, `$sync-summary` from `.agents/skills/`, delegating to the same `.claude/skills/` instructions and `Tools/Agent/` wrappers. Details: [Collaboration](workflow/Collaboration.md).

## Task Routing

| Task Type | Read / Run These |
|---|---|
| List or pick active tasks | Run `Tools/Agent/backlog-list.ps1` -> open only `Docs/backlog/<TASK-ID>.md` |
| Open interactive HTML backlog board | Run `Tools/Agent/backlog-board.bat` (or `backlog-board.ps1`) |
| Claim / branch / finish / Task ID rules | [workflow/Collaboration.md](workflow/Collaboration.md) (or `/claim`, `/finish`, `/sync-summary`) |
| Check high-level milestone state | [plan/Status.md](plan/Status.md) (updated at milestone gates only) |
| Check team ownership / 13 cross-role contracts | [plan/Team.md](plan/Team.md) -> [JRPG_Contract.md](JRPG_Contract.md) -> [workflow/Collaboration.md](workflow/Collaboration.md) |
| Static checks / C++ MSBuild verification | [workflow/BuildCLI.md](workflow/BuildCLI.md) (or `/verify` / `Tools/Agent/build-verify.ps1`) |
| Engine, Lua, timing, UI & font principles | [workflow/Principles.md](workflow/Principles.md) |
| Find Lua scripts, UI widgets, or scenes | [codemap/README.md](codemap/README.md) -> target module leaf |
| Check pending or resolved design decisions | [plan/Decisions-Pending.md](plan/Decisions-Pending.md) / [plan/Decisions-Resolved.md](plan/Decisions-Resolved.md) |
| Check game rules (evolution / combat / stages) | [design/README.md](design/README.md) -> target design leaf |
| Check completed task records | Run `Tools/Agent/backlog-list.ps1 -IncludeHistory` or see [history/README.md](history/README.md) |

## Directory Tree

- `backlog/` — Active tasks, one file per task (`<TASK-ID>.md` with YAML frontmatter). Query via `Tools/Agent/backlog-list.ps1`.
- [Backlog.md](Backlog.md) — Read-only routing stub (do not edit).
- `workflow/` — [Collaboration.md](workflow/Collaboration.md), [Principles.md](workflow/Principles.md), [BuildCLI.md](workflow/BuildCLI.md).
- `design/` — [README.md](design/README.md), [Evolution.md](design/Evolution.md), [Combat.md](design/Combat.md), [StagesAndFlow.md](design/StagesAndFlow.md), [UI.md](design/UI.md), [Audio.md](design/Audio.md).
- `plan/` — [Goal.md](plan/Goal.md), [Status.md](plan/Status.md), [Team.md](plan/Team.md), [Milestones.md](plan/Milestones.md), [Decisions-Pending.md](plan/Decisions-Pending.md), [Decisions-Resolved.md](plan/Decisions-Resolved.md).
- `codemap/` — [README.md](codemap/README.md), [Scripts.md](codemap/Scripts.md), [UIAndAssets.md](codemap/UIAndAssets.md), [Scenes.md](codemap/Scenes.md).
- `history/` — [README.md](history/README.md) (static folder map) + single source of truth for completed tasks under `<PREFIX>/<TASK-ID>.md`.
