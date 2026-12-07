# EVO-09 | 2026-12-06 | EVO - Portable Battle Arena Scene & Evolution 1-9 Showcase Props

> Purpose: Completion log for `feature/evo-09`. | Parent: [history/README](../README.md) | Related: [Scripts](../../codemap/Scripts.md), [Evolution](../../design/Evolution.md)

### 2026-12-06: EVO-09 - Three Portable Battle Arenas Baked Into the Scene

- Owner: `김종곤`.
- Arenas (`jrpg_evo_arena.lua`): three themed arenas 90m apart around one anchor (`mob` flower meadow with ruins and fantasy trees, all-grass floor; `boss` dark temple with archway, altar, columns, torches and braziers; `final` eclipse plain with the rock floor formerly used for the mob path, `Env_Stage10Tree`, dry bushes, floating rocks and `PS_SolarEclipse.particle`). `jrpg_battle.lua` `M.Start` picks the arena from the encounter (final boss / stage boss / mob) and shifts all battle slots to its center.
- Evolution showcase: Stage 0-3 blockout shapes swap to meshes at Stage 4, per-arena point lights, fog, sky and sun at Stage 6, perimeter rocks at Stage 9.
- Scene-resident arenas: the arenas are components of the scene actor `BattleArenaAnchor` in `Test_B_BattleArena.scene` (441 components) instead of being created on PIE start. New Lua global `SaveActorToFile(actor, fileName)` (`LuaBindingsActor.cpp`) writes one actor in scene-file JSON to `<Project>/Saved/`; `Tools/Evo/arena-bake.js` (`anchor` / `merge` / `reset`) merges it into a scene and hides the blockout shapes for the editor. Runtime only indexes components by name, so start-up no longer pops props in.
- Load time: arena props write their color straight into the material, and `Look.RescanActor` (`jrpg_evo_look.lua`) reads the actor once. Calling `Look.AddComponent` per prop repainted the whole actor each time (quadratic in prop count).
- Removed the always-on SubUV fire quads `BattleVFX_Enemy` / `BattleVFX_Hero` from `Test_B_BattleArena.scene` (`jrpg_fx.lua` skips missing VFX actors).
- Assets: `HitoriProject/Content/FBX/Arena/` (dungeon modules, `Env_*` models, textures; `T_ForestRock_BC/N` downscaled 8K to 2K), credits in `HitoriProject/Content/Evo/CREDITS.md` (licenses still to confirm).
- Verified: `Tools/Agent/build-verify.ps1` (`CPP_BUILD=PASSED`, Debug|x64), `Tools/Agent/code-rules-check.ps1` (`CODE_RULES=PASSED`), bake/merge JSON parse checks. Manual PIE checks of all three arenas and stage transitions are left to the user.
