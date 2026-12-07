# STAGE-08 | 2026-12-06 | Stage - Single-World Jungle Campus Main Gameplay Integration

## Result

`HitoriProject/Content/Scenes/JRPG_JungleCampus.scene` is the single-world campus scene. `Tools/Stage/build_jungle_campus.py` generates it from the survey commit `ea7d6f83` (`codex/jungle-campus-survey`). Rebuild the scene with `python Tools/Stage/build_jungle_campus.py` and do not hand-edit it. Hand edits are lost on the next build. The script stops if its generated folders have uncommitted changes.

- **Two campus sets**
  - The Primitive campus comes from `Test_C_Campus_Primitive` and its actors use the `CampusPrim_*` prefix.
  - The Detailed campus comes from `Test_C_Campus_Stage09` and its actors use the `CampusDetail_*` prefix.
  - `jrpg_evo_campus.lua` switches the sets as a whole at Evo stage 4 (StaticMesh). The evolution director calls it after the Terrain module.
  - The module toggles only primitive and light components. Root and scene components are left alone because the Lua `Visible` setter propagates to children. Hiding a root also hid the runtime landscape chunks attached to it, which made the grass and floor tiles disappear.
- **Render merge**
  - `Tools/Stage/merge_campus_render.py` merges the static detailed meshes into `Content/Models/CampusMerged/Merged_*` per 32 m cell. Meshes with a translation-only offset are included.
  - Their collision is moved into the merged `.obj.bodysetup` files.
  - Each merged mesh is keyed by material: an override entry when one exists, otherwise the mtl block.
  - This merged 6,771 components and reduced the detailed sections from about 12.3k to 2.1k.
  - Physics props, hidden meshes, rotated or scaled meshes, and the `_Flat`/`_Terrain` actors are kept as they were.
  - Dorm (Nest Camp) chairs are dropped and B1 cafeteria chairs are kept.
- **Landscape**
  - The engine registers, renders and collides only the first `ALandscape` in a level (`UWorld` level-load context, `FLandscapeSubsystem`). A `_Flat`/`_Terrain` landscape pair therefore showed no ground in PIE between stages 4 and 8.
  - The scene now has one landscape, `CampusDetail_Terrain_Heightfield_225mm`, with the unraised heightmap.
  - At stage 9, `jrpg_evo_campus.lua` (`Campus.LandscapeSwaps`) calls the new `actor:SwapLandscapeHeightmap(heightmap, splat)` binding. It wraps `ALandscape::SwapHeightmapForPlay`, which reloads a same-size heightmap and rebuilds the chunk vertex buffers, bounds, shadows and heightfield collision. It keeps the chunk components and reloads the SplatMap.
  - The build script refuses a landscape pair that differs in anything other than `HeightmapPath` and `Material.SplatMap`.
  - The static ground mesh pair `Terrain_StaticMesh_Alternate_Flat` / `_Terrain` stays under `jrpg_evo_terrain.lua`.
- **Battle arenas**: `BattleArenaAnchor` is at `(-0.5, -1500, 0)` (`ARENA_ANCHOR`). Without the anchor, `jrpg_evo_arena.lua` built the three arenas on `EvoDirector` at `(-0.5, -35.8)`, inside the campus.
- **Game loop rig**
  - Copied from `Test_B_BattleArena.scene`: `JRPG_GameDirector`, the game `Player`, the title, cutscene and battle cameras, the 11 battle slot actors (moved to the arena anchor), and `FieldVFX`.
  - The game `Player` uses `jrpg_player_anim.lua` and is placed at `Campus_PlayerStart`.
  - `BGM_Field`, `BGM_Battle`, `BGM_Boss` and `BGM_Ending` each have one AudioComponent with `bAutoActivate` false, looping, volume 0.22, playing `Content/Sounds/BGM/BGM_*.wav`.
  - `Prop_VendingMachine` is a red placeholder cube next to the player start (`VENDING_LOCATION`). `[E]` restores HP and MP for all five party members (`jrpg_field.lua` `VENDING`, looked up in `jrpg_main.lua`).
- **Not done here**
  - Stage groups, mob and boss placement, and game progression moved to [STAGE-09](STAGE-09.md).
  - The prototype village NPCs, enemies and props and the `EvoPath_*` / `EvoReveal_*` reveal actors are not in the campus.

## Verification

- C++ Debug x64 build passed after the engine change and again on `main` after the merge. `Tools/Agent/code-rules-check.ps1` passed.
- The script checks:
  - Merged triangle counts match the source (572,370) with no out-of-range indices.
  - The scene has exactly one `ALandscape`.
  - Both heightmaps and SplatMaps are present.
- User PIE review on the rebuilt scene:
  - Ground stays visible from stage 4.
  - The arena trees no longer appear in the campus.
  - The game rig, BGM and vending machine work.
- Not measured: PIE startup time and runtime FPS for the single-world versus 2-scene decision. Stairs are not checked either: the survey's StepUp engine change is not included, and B1 stairs need a check with the game `Player`.

## Review in Editor

1. Reopen `HitoriProject/Content/Scenes/JRPG_JungleCampus.scene`. Reopening is needed after every rebuild because PIE copies the editor world.
2. Start PIE and start a game. The hero stands at the campus start and the field BGM plays.
3. Press `Home` for stage 0: only the Primitive campus is visible. Press `PageUp` four times for stage 4: the Detailed campus and the exterior grass and tiles are visible and walkable.
4. Press `End` for stage 9. The output log shows `[Terrain] ... loaded 'CampusStage_Raised_CrossingGrade.r16'` and the exterior rises. Press `PageDown` to return to the flat ground.
5. In the log, `[EvoArena] ... via BattleArenaAnchor` shows origin `(-0.5, -1500.0, 0.0)`. Press `F8` (Eject) and fly about 1.5 km south to see the arenas.
6. Walk to the red vending machine and press `[E]`. The heal toast and effect play.
7. Stop PIE to reset.
