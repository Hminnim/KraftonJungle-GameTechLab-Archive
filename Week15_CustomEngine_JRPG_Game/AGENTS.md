# Hitori Team 7 — Evolution Turn-Based RPG (Game Jam 3)

A timing-based turn-based RPG with 9-stage engine/graphics evolution built on the custom C++17 / DirectX 11 / Lua (`sol2`) **Hitori Engine (Week 15)** by KRAFTON Jungle Game Tech Lab Cohort 4, Team 7. Defeating each stage boss unlocks one engine capability (Texture, 3D, Audio, Static Mesh, Skeletal Animation, Lighting + Normal Map, Shadows, Particles, Heightfield Terrain), opening new combat mechanics and hidden field paths up to the final boss (`수료 심사`).

This file is the primary entry point for all agents (`CLAUDE.md` and `GEMINI.md` import this file via `@AGENTS.md`).

## Documents to Read First

Do **not** bulk-read `Docs/` or `Docs/backlog/`. Read only:
1. [Docs/INDEX.md](Docs/INDEX.md) — Routing map from task type to leaf docs.
2. Active backlog summary via **one** script call (all agents — Claude Code, Codex, Antigravity, etc.):
   - `powershell.exe -NoProfile -ExecutionPolicy Bypass -File Tools/Agent/session-brief.ps1` (session bootstrap + `In Progress` locks), or
   - `powershell.exe -NoProfile -ExecutionPolicy Bypass -File Tools/Agent/backlog-list.ps1` (filtered 1-line summary; supports `-Status`, `-Area`, `-Assignee`, `-IncludeHistory`).
   - Open **only** the single target task file `Docs/backlog/<TASK-ID>.md` once chosen ([Docs/Backlog.md](Docs/Backlog.md) is a read-only routing stub; completed tasks live in `Docs/history/<PREFIX>/<TASK-ID>.md`).
3. Only the specific leaf documents under `Docs/design/`, `Docs/plan/`, `Docs/codemap/`, `Docs/workflow/`, or `Docs/history/` required for your task.

Precedence on conflict: `Docs/design/` (game rules) > `Docs/plan/` (roadmap/status/decisions/contracts) > `Docs/workflow/` & `Docs/codemap/` (execution/code map) > `Docs/backlog/` (claims/live status).

## Backlog, Task IDs & Branch Workflow

- **Claim & Sync**: List tasks via `Tools/Agent/backlog-list.ps1`, run `Tools/Agent/claim-check.ps1 -TaskId "<TASK-ID>"`, update or create only `Docs/backlog/<TASK-ID>.md` (`status: In Progress`, human `assignee`, `branch`), and **immediately commit and push to `main`** before coding. Never edit another assignee's `In Progress` task file.
- **Human Task Ownership**: Record the human requester as task assignee/owner, never the AI tool name (such as Codex, Claude, or Antigravity). Preserve existing records and other teammates' ownership unless explicitly asked to correct them.
- **Branch Lifecycle**: From synced `main`, create `feature/<task-id-lowercase>` (or `fix/<task-id-lowercase>`) and record it in `Docs/backlog/<TASK-ID>.md`. General code commits and task-branch pushes require explicit user confirmation after presenting the result. The user handles `main` merges and remote task-branch deletion after confirmed integration. Retain unmerged work branches. Immediate backlog claim commit/push remains the exception authorized above.
- **Task ID Rules**: Allowed characters `A-Z`, `0-9`, `a-z`, `-` only; 1 task = 1 ID (no `~`, `·`, `.`, or ad-hoc suffixes). Feature tasks use `<DOMAIN>-<NN>` (`COMBAT`, `EVO`, `STAGE`, `UI`, `AUDIO`, `STORY`); cross-cutting tasks use `Q-NN`, `BUG-<slug>`, `PERF-<slug>`, `QA-<slug>`, `DOC-<slug>`, `TOOL-<slug>`. Full rules and frontmatter schema in [Docs/workflow/Collaboration.md](Docs/workflow/Collaboration.md).
- **Completion**: Update affected `Docs/` leaves and create `Docs/history/<PREFIX>/<TASK-ID>.md`, present verification results and manual checks, then obtain user confirmation before deleting `Docs/backlog/<TASK-ID>.md` (`git rm`) and committing/pushing the task branch. Do **not** edit `Docs/Backlog.md`, `Docs/history/README.md`, or `Docs/plan/Status.md` on routine task completions (update `Docs/plan/Status.md` only at milestone gates). Follow the shared finish skill; leave `main` merge to the user.

## Shared Workflow Skills & Subagents

- Claude Code: `.claude/skills/` (`/brief`, `/claim`, `/verify`, `/finish`, `/sync-summary`). Codex: `.agents/skills/` (`$brief`, `$claim`, `$verify`, `$finish`, `$sync-summary`).
- Codex entrypoints read the matching `.claude/skills/<name>/SKILL.md`; all agents reuse `Tools/Agent/` PowerShell wrappers (`session-brief.ps1`, `backlog-list.ps1`, `backlog-board.ps1`, `claim-check.ps1`, `code-rules-check.ps1`, `build-verify.ps1`, `doc-finish-check.ps1`, `sync-summary.ps1`). Keep workflow logic in those shared sources, not duplicated copies. Skills and subagents do not expand Git authorization.
- Claude Code subagents (`.claude/agents/`): `docs-git` (`haiku`, Docs/Git workflow only), `qa-verifier` (`sonnet`, read-only static/build verification & defect audit), and `repo-scout` (`haiku`, read-only symbol/doc lookup). Main session coordinates implementation, sequential builds/editor runs, and user approval gates ([Collaboration](Docs/workflow/Collaboration.md)).
- **Default delegation (Claude Code)**: This file is the user's standing request to use these subagents; do not wait to be asked. Delegate (1) per-task backlog claim/removal, history/codemap doc updates, and user-approved commits/pushes to `docs-git`; (2) post-implementation verification (code rules, C++ build check, diff audit against design, manual-check draft) to `qa-verifier`; (3) lookups spanning many files or docs to `repo-scout`. Keep in the main session: code edits, design questions to the user, approval gates, `main` merges/pushes (claim pushes included), and small Git/doc steps. Delegation never widens Git authorization; review each subagent report before acting on it. Details: [Collaboration](Docs/workflow/Collaboration.md).

## Working Rules

- Respond to the user in Korean, using clear and concise language.
- Write all `Docs/` documentation in English (preserve exact code identifiers, human assignee names, or verbatim Korean UI/story strings in backticks when citing them).
- **Timestamps**: Git commit history is the source of truth for file modification times. Do **not** add or edit `Last Updated:` header lines in `Docs/`; record explicit `YYYY-MM-DD` dates only in task frontmatter (`created:`) and immutable `Docs/history/` headers.
- Never decide ambiguous design/architecture questions arbitrarily; present options with rationale and ask the user first. Record decisions immediately in `Docs/design/` and `Docs/plan/`.
- Always guide the user on manual verification upon completion (exact scene/file paths, controls, expected results, reset steps). Never stop at automated checks alone.
- Respect role file ownership ([Docs/plan/Team.md](Docs/plan/Team.md)):
  - **Role A** (`박석원`): `jrpg_main.lua`, `jrpg_battle.lua`, `jrpg_data_party.lua`, `jrpg_session.lua`, `jrpg_util.lua`.
  - **Role B** (`김종곤`): Engine C++ (`Source/`), `jrpg_evolution*.lua`, `jrpg_evo_*.lua`, `jrpg_action.lua`, `jrpg_battle_actor.lua`, asset conventions.
  - **Role C** (`고준원`): `jrpg_field.lua`, `jrpg_data_enemy.lua`, shared stage scenes (`HitoriProject/Content/Scenes/`).
  - **Role D** (`황성민`): `HitoriProject/Content/UI/JRPG/*.widget`, `HitoriProject/Content/UI/JRPG/Textures/*`, `jrpg_ui.lua`, `jrpg_text.lua`, `jrpg_fx.lua`, `jrpg_present.lua`, fonts/sounds.
- Coordinate before modifying another owner's files; use isolated test scenes (`Test_<Role>_*.scene`) instead of editing shared stage scenes directly.

## Implementation & Tool Principles

- Keep game numbers (hero stats, enemies, judgment windows, AP, evolution table, score thresholds) in Lua data tables so tuning requires no C++ rebuild ([Docs/workflow/Principles.md](Docs/workflow/Principles.md)).
- Drive battle flow and cutscenes with Lua coroutines (`StartCoroutine`, `wait`, `wait_until`).
- Engine capabilities (evolution toggles, boss exceptions, camera transitions, UI runtime bindings) live in C++ (`Source/Runtime/`) and are exposed to Lua via `sol2`.
- Coordinate convention: **Z-up, meters, character local X = forward, Y = right, Z = up**.
- Timing & font rules: all combat judgments use the battle clock (paused in hitstop/timestop, unaffected by attack slowmo, minimum window `±24ms`). Never place emojis or characters absent from `HitoriProject/Content/Fonts/Galmuri11.json` in UI strings.
- Shared `.claude/settings.json` enforces read/edit exclusions for binary/generated/third-party files. Check [Docs/workflow/BuildCLI.md](Docs/workflow/BuildCLI.md) before running C++ builds.
