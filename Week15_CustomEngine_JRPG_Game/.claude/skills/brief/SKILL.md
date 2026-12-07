---
name: brief
description: Run a single-call session bootstrap digest (KST time, branch, dirty count, ahead/behind origin/main, and compact In Progress Backlog locks from Docs/backlog/*.md). Use at session start or after /clear.
disable-model-invocation: false
---

# /brief — Session Start Digest

Replace multi-command session warmup with one bounded script call.

## Arguments
- `$ARGUMENTS`: Optional flags passed to the script:
  - `-Fetch`: run `git fetch origin` before computing ahead/behind counts.

## Steps

1. Run the session brief wrapper (single command):
   ```powershell
   powershell.exe -NoProfile -ExecutionPolicy Bypass -File Tools/Agent/session-brief.ps1
   ```
   (Append `-Fetch` if requested.)

2. Act on status lines per `AGENTS.md`:
   - Use `ACTIVE_BACKLOG_TOTAL`, `ACTIVE_WAITING`, and `ACTIVE_IN_PROGRESS` to avoid overlapping another assignee's active task or shared files.
   - To inspect available tasks without bulk-reading `Docs/backlog/`, run `Tools/Agent/backlog-list.ps1` (e.g. `-Status Waiting`, `-Area <PREFIX>`), then open only the single target `Docs/backlog/<TASK-ID>.md`.

3. Report the current branch, sync status vs `origin/main`, and relevant active locks concisely in Korean.
