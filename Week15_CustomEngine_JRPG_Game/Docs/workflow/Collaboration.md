# Collaboration, Backlog & Task ID Rules

> Purpose: Team workflow, per-task backlog schema, Task ID rules, shared file ownership, and `.claude` boundaries. | Parent: [INDEX](../INDEX.md) | Related: [Backlog Stub](../Backlog.md), [Team](../plan/Team.md)

## 1. Backlog Claim & Branch Lifecycle

Active tasks live one file per task under `Docs/backlog/<TASK-ID>.md`. Do **not** edit [Backlog.md](../Backlog.md) (read-only stub), [history/README.md](../history/README.md) (static folder map), or [plan/Status.md](../plan/Status.md) (milestone-gate summary) during routine task claims or completions.

1. List tasks in one call via `Tools/Agent/backlog-list.ps1` (e.g. `-Status Waiting`, `-Area COMBAT`) and open **only** the target `Docs/backlog/<TASK-ID>.md`. Never bulk-read `Docs/backlog/`.
2. Run `Tools/Agent/claim-check.ps1 -TaskId "<TASK-ID>"` (verifies `Docs/backlog/<TASK-ID>.md` lock status and checks `Docs/history/` to prevent reusing completed IDs).
3. On synced `main`, update (or create) **only** `Docs/backlog/<TASK-ID>.md`: set `status: In Progress`, `assignee:` to the human requester's name (never an AI tool name), and `branch: feature/<task-id-lowercase>` (or `fix/<task-id-lowercase>`).
4. **Immediately commit and push** this single task file to shared `main` before writing code so teammates/agents see the claim. If `origin/main` moved forward with another teammate's different task file, `git pull --rebase origin main` merges cleanly without conflicts.
5. Create `feature/<task-id-lowercase>` (or `fix/<task-id-lowercase>`) from that synced `main`.
6. Never take over or edit another assignee's `In Progress` task file. Coordinate before touching another role's owned files ([Team](../plan/Team.md)).
7. Upon completion: update affected `Docs/` leaves and create `Docs/history/<PREFIX>/<TASK-ID>.md`, run `Tools/Agent/doc-finish-check.ps1 -TaskId "<TASK-ID>"`, present verification and manual PIE checks, and obtain explicit user confirmation before removing `Docs/backlog/<TASK-ID>.md` (`git rm`) and committing/pushing the task branch.
8. The user handles `main` merges and remote task-branch deletion after confirmed integration. Retain unmerged branches. General code commits/pushes require explicit user confirmation; immediate backlog claim commit/push in step 4 remains authorized.
9. **Timestamps**: Do **not** add or edit `Last Updated:` header lines on `Docs/` files. Git commit history is the source of truth; record `YYYY-MM-DD` dates only in task frontmatter (`created:`) and immutable `Docs/history/` headers.
10. **Shared Skill / Wrapper Shortcuts**: Claude Code uses `.claude/skills/` (`/brief`, `/claim`, `/verify`, `/finish`, `/sync-summary`); Codex uses `.agents/skills/` (`$brief`, `$claim`, `$verify`, `$finish`, `$sync-summary`). All agents share `Tools/Agent/` PowerShell 5.1 wrappers (`session-brief.ps1`, `backlog-list.ps1`, `backlog-board.ps1` / `backlog-board.bat`, `claim-check.ps1`, `code-rules-check.ps1`, `build-verify.ps1`, `doc-finish-check.ps1`, `sync-summary.ps1`).
11. **Role Subagents (`.claude/agents/`)**:
    - `docs-git` (`haiku`): `Docs/` updates, per-task backlog preparation, history drafts, and user-approved task-branch commits/pushes. Never edits `Source/` or `HitoriProject/`. Leaves `main` pushes/merges to the main session.
    - `qa-verifier` (`sonnet`, read-only): runs `code-rules-check.ps1` / `build-verify.ps1`, audits diffs against `Docs/design/` and `Docs/workflow/Principles.md`, drafts manual verification checklists.
    - `repo-scout` (`haiku`, read-only): fast symbol, Lua export, `WidgetName`, and `Docs/codemap/` lookups.

### Per-Task File Schema (`Docs/backlog/<TASK-ID>.md`)

Keep YAML frontmatter within the first 12 lines so `Tools/Agent/` scripts parse only headers without loading prose:

```markdown
---
id: <TASK-ID>
title: Short English Task Title
status: Waiting
assignee: Unassigned
branch:
area: <PREFIX>
depends_on: []
created: YYYY-MM-DD
---

# <TASK-ID> - Short English Task Title

## Scope & Completion Criteria

Concise English scope, prerequisites, and open decisions (relative links use `../design/...`, `../plan/...`, `../codemap/...`).
```

- `id` must match the filename (`<TASK-ID>.md`) exactly.
- Leave `branch:` empty (no trailing space) until claimed.
- `assignee:` accepts Korean or English human names and is exempt from the English-only `Docs/` check; cite verbatim Korean UI/story text in inline backticks.

### Status Conventions

`Waiting` -> `In Progress` -> `Waiting for Link` / `Waiting for Verification` -> removed on completion (`Docs/history/<PREFIX>/<TASK-ID>.md`).
- `Pending Decision`: Blocked on undecided design questions (`Docs/plan/Decisions-Pending.md`).
- `Waiting for Prerequisite`: Blocked on upstream task completion (`depends_on`).

## 2. Task ID Naming Convention

- **Allowed Characters**: `A-Z`, `0-9`, `a-z`, and `-` only (no spaces, `~`, `·`, `.`, or non-ASCII).
- **One Task = One ID**: Never bundle IDs or append ad-hoc suffixes.
- **Domain Prefixes (`<DOMAIN>-<NN>`)**:
  - `COMBAT-NN`: Turn-based battle rules, AP, battle clock, dodge grid, parry, class skills, enemy pattern execution (Role A).
  - `EVO-NN`: 9-stage engine evolution toggles, boss exceptions, action tweens, battle camera, reveal cinematics, character/enemy visuals & external assets (Role B).
  - `STAGE-NN`: Stages 1-9 + final boss scenes, field movement/camera, hidden paths, enemy database, cross-stage persistence & snapshot checkpoints (Role C).
  - `UI-NN`: `.widget` layouts, tiered UI evolution, HUD/overlay/pause/notice binding, texture cleanup (Role D).
  - `AUDIO-NN`: Audio mute gate, BGM, combat/UI SFX, attack sound cues, rhythm beats (Role D + B).
  - `STORY-NN`: Dialogue scenes (opening/mid/ending), credits, tutorial/unlock/join text (Role D).
- **Cross-Cutting IDs**: `Q-NN` (design decision), `BUG-<slug>`, `PERF-<slug>`, `QA-<slug>`, `DOC-<slug>`, `TOOL-<slug>`.

## 3. File Ownership & Integration Rule

Keep the main flow (`Title -> Field -> Battle -> Evolution -> Return -> Next Stage`) working at all times. Whoever breaks the main loop fixes it first.

- **Shared Scenes**: Only Role C (`고준원`) edits shared stage scenes (`JRPG_Prototype.scene`, Stage 1-9, Final). Other roles use isolated scenes (`Test_A_*.scene`, `Test_D_UI.scene`, `Test_B_*.scene`).
- **Widgets**: Only Role D (`황성민`) edits `HitoriProject/Content/UI/JRPG/*.widget`.
- **Engine C++**: Role B (`김종곤`) owns `Source/`. Coordinate with B before editing C++ files.
- **Assets**: Follow B's folder/naming conventions; route new external assets through B.
- **Read/Edit Boundaries (`.claude/settings.json`)**: Binary models/animations/textures/audio, `Build/`, and `Source/ThirdParty/` are excluded from reads.
