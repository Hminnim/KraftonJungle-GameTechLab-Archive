# Build & Verification CLI Guide

> Purpose: Standard commands for static validation, Hitori C++ MSBuild verification, and manual PIE checks. | Parent: [INDEX](../INDEX.md) | Related: [Principles](Principles.md), [Scenes](../codemap/Scenes.md)

## 1. Static Rules & Asset Verification (Lua / Widget / Glyph / Ownership)

Run before every commit or when editing Lua scripts and `.widget` files:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File Tools/Agent/code-rules-check.ps1
```

Checks performed on changed files (pass `-All` to scan all JRPG widgets and scripts):
- Valid JSON, unique `WidgetName`s, and existing `TexturePath` / `FontPath` on `HitoriProject/Content/UI/JRPG/*.widget`.
- `Galmuri11.json` glyph coverage on widget texts and `jrpg_text.lua` / `jrpg_ui.lua` / `jrpg_present.lua`.
- Forbidden legacy strings (`T_E33_`, `Team 8`).
- Ownership reminders when `Source/` (Role B) or shared `HitoriProject/Content/Scenes/` (Role C) files are modified.

## 2. Combined Verification Wrapper (`build-verify.ps1`)

```powershell
# Auto mode: runs static rules; triggers C++ MSBuild only if Source/ changed
powershell.exe -NoProfile -ExecutionPolicy Bypass -File Tools/Agent/build-verify.ps1 -Mode auto

# Force C++ build (HitoriHeaderTool -> HitoriEngine, Debug|x64)
powershell.exe -NoProfile -ExecutionPolicy Bypass -File Tools/Agent/build-verify.ps1 -Mode all
```

### Build Order Requirement
`Source/Runtime/HitoriEngine.vcxproj` invokes `HitoriHeaderTool.exe` during pre-build reflection generation. Always build `Source/Programs/HitoriHeaderTool/HitoriHeaderTool.vcxproj` before `Source/Runtime/HitoriEngine.vcxproj` (handled automatically by `build-verify.ps1`).

## 3. Documentation & Backlog Checks

```powershell
# Active backlog listing
powershell.exe -NoProfile -ExecutionPolicy Bypass -File Tools/Agent/backlog-list.ps1

# Pre-finish doc, link, frontmatter, and English-only check
powershell.exe -NoProfile -ExecutionPolicy Bypass -File Tools/Agent/doc-finish-check.ps1 -TaskId "<TASK-ID>" -StrictDocs

# Open interactive HTML backlog board (reads origin/main via Git objects)
Tools\Agent\backlog-board.bat
```

## 4. Manual Editor / PIE Verification
Automated scripts do not launch the Hitori Editor. After Lua, widget, or C++ changes:
1. Open `HitoriEditor` (build `HitoriEditor` in Visual Studio if `Source/` changed).
2. Inspect modified `.widget` files in the UI Editor (`1920x1080`) for overlap or clipping.
3. Run PIE on the relevant test scene (`Test_D_UI.scene`, `Test_B_BattleSandbox.scene`, or `JRPG_Prototype.scene`) and check Output Log for Lua or asset load errors.
4. Exiting PIE: in-game `Esc` opens the pause menu during Field and Battle (it is forwarded to the game via `SetEscapeHandledByGame`). Outside Title and Boot, `Shift+Esc` ends PIE or standalone play. On Title and Boot, `Esc` ends play as before.
