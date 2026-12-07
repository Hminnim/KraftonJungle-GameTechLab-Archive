---
id: STAGE-07
title: Integrate the Baked Battle Arenas Into the Finished Stage Scenes
status: Waiting for Prerequisite
assignee: Unassigned
branch:
area: STAGE
depends_on: [EVO-09, STAGE-02, STAGE-04, STAGE-05]
created: 2026-12-06
---

# STAGE-07 - Integrate the Baked Battle Arenas Into the Finished Stage Scenes

## Scope & Completion Criteria

Once the stage scenes are complete, place the battle arenas from `HitoriProject/Content/Scenes/Test_B_BattleSandbox.scene` into every stage scene that hosts battles, and wire them to the battle flow. Background: [EVO-09 history](../history/EVO/EVO-09.md), [Scripts](../codemap/Scripts.md), [StagesAndFlow](../design/StagesAndFlow.md).

- What exists (EVO-09): the three arenas (`mob` meadow, `boss` temple, `final` eclipse plain, 90m apart) are components of one scene actor, `BattleArenaAnchor`. `jrpg_evo_arena.lua` indexes them by name; `jrpg_battle.lua` `M.Start` picks the arena from the encounter and shifts the battle slots to its center (`Arena.SetActiveTheme`).
- Per stage scene:
  - Copy the `BattleArenaAnchor` actor from `Test_B_BattleSandbox.scene`, PIE once so the runtime build writes `Saved/EvoArenaBake.json`, then merge those components into the anchor, and place the anchor in an empty area outside the playable field, with the full 3 x 90m layout clear of field geometry.
  - Remove or hide the scene's legacy battle placeholders (`Battle_Floor`, `Battle_Ring`, `Battle_Pillar_1..4`) and the always-on SubUV quads `BattleVFX_Enemy` / `BattleVFX_Hero` if present.
  - Check that the battle camera, `BattleHero_*` / `BattleEnemy*` actors, turn marker and lights follow the arena center for all three themes (mob, Stage 1-9 boss, final boss).
  - Check that the arena fog, sky and sun presets switch back to the field look when a battle ends.
- Evolution: blockout shapes in Stages 0-3, meshes from Stage 4, lights/fog from Stage 6, particles from Stage 8, perimeter rocks from Stage 9, matching the stage the scene is played at.

Done when every finished stage scene enters and exits mob, boss and (Stage 10) final-boss battles on the baked arenas without pop-in or misplaced actors, and `Tools/Agent/code-rules-check.ps1` passes.
