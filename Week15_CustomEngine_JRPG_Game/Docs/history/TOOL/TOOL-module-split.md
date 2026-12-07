# TOOL-module-split | 2026-12-04 | Tooling - Lua Require & JRPG Module Split

> Purpose: Completion log for engine Lua `require` and modularizing `jrpg_game.lua`. | Parent: [history/README](../README.md) | Related: [Scripts](../../codemap/Scripts.md)

### 2026-12-04: TOOL-module-split - Engine Require & Script Modularization

- Owners: `김종곤` (B: engine Lua `require` in `7d8c6ff`, PR #1), `박석원` (A: script split in `d664109`, `16ce629`, `d8108a4`).
- Added `require()` support and `FScopedOwner` in `Source/Runtime/Script/LuaScriptManager.cpp` and `LuaBindings.cpp` (verified with `Test_B_Require.scene`).
- Replaced monolithic `jrpg_game.lua` (~3,100 lines) with role-owned modules: `jrpg_main.lua`, `jrpg_battle.lua`, `jrpg_field.lua`, `jrpg_session.lua`, `jrpg_util.lua`, `jrpg_data_party.lua`, `jrpg_data_enemy.lua`, `jrpg_ui.lua`, and `jrpg_text.lua`.
- Merged to `main` prior to backlog bootstrap.
