# STAGE-13 | 2026-12-06 | Stage - Apply STAGE-11 Lookdev to the Main Jungle Campus Scene

## Result

`HitoriProject/Content/Scenes/JRPG_JungleCampus.scene` is rebuilt from the [STAGE-11](STAGE-11.md) lookdev copy `Test_B_JungleCampus.scene`, which was cloned from the game scene at STAGE-10 (`67b9e6f1`). It has 832 actors in total.

- **From the lookdev copy** (767 actors whose names start with `CampusPrim_`, `CampusDetail_` or `Campus_`):
  - the `Campus_Daylight` / `Campus_Sky` lighting and the 116 rebalanced point lights;
  - the PBR `M_Lookdev_*` material overrides and the `Models/CampusLookdevMerged/` meshes;
  - the `CampusDetail_Prop_*` trees, bushes, benches, lamps and air conditioners (325 actors);
  - the landscape layer textures.
  The props share the `CampusDetail_` prefix, so `jrpg_evo_campus.lua` shows them from stage 4 like the rest of the Detailed campus.
- **From the game scene**:
  - 24 game actors: `JRPG_GameDirector`, `Player`, cameras, battle slots, `BGM_*`, `Prop_VendingMachine`, `FieldVFX`, `EvoDirector`, `BattleArenaAnchor` and the like;
  - the 41 [STAGE-12](STAGE-12.md) placements (`Enc_*`, `Stage00_Wall_*`, `StageNN_Gate_*`).
  The lookdev copy had stale versions of the game actors: battle hero slots saved visible, and `BattleEnemy_3` moved to `(755, -1295, -363)`.
- **Visibility**:
  - The lookdev copy was saved with the Primitive campus hidden in the editor. The 912 `bVisible` values on `CampusPrim_*` components were restored from the game scene.
  - `jrpg_evo_campus.lua` treats saved visibility as each component's original state, so a hidden save would leave stages 0-3 empty.
- **Dropped**: 5 `CampusDetail_Merged_*` actors that the lookdev removed together with the stripped low-poly trees.
- **Workflow**:
  - The scene is now edited in the editor.
  - `Tools/Stage/build_jungle_campus.py` exits if the current scene has `CampusDetail_Prop_*` actors, unless `--overwrite-lookdev` is given, because it cannot reproduce the lookdev.
  - [Scenes codemap](../../codemap/Scenes.md) records this.
- `Test_B_JungleCampus.scene` stays as STAGE-11 left it (Role B).
- **Collision** (`Tools/Stage/fix_lookdev_collision.py`):
  - STAGE-11 shipped `Models/CampusLookdevMerged/*.obj` and `Models/CampusProps/*.obj` without `.obj.bodysetup` files. Without that file, `UStaticMesh::GetBodySetup` uses one box around the whole mesh.
  - At stage 4 each 32 m cell therefore became one solid box. The player walked on air over its top, and the spring-arm camera hit it and pulled in close.
  - The 47 merged meshes now reuse the boxes of the matching `Models/CampusMerged/<name>.obj.bodysetup`. The 2,596 boxes that no longer contain lookdev geometry (the stripped low-poly trees and bushes) are dropped, and 14,164 remain.
  - Props:
    - Trees and street lamps get one 2.5 m trunk box.
    - `SM_Campus_Bush` gets an empty body setup, so it does not block.
    - Benches and air conditioners keep the whole-mesh box.

## Verification

- The scene JSON loads.
- All 367 referenced content paths exist. The only missing paths are the engine editor icons (`Engine/Icons/*.png`), which the previous scene also referenced.
- The build script refused to overwrite the scene when run without the flag.
- `Tools/Agent/code-rules-check.ps1` and `Tools/Agent/doc-finish-check.ps1` passed.
- Not run: an engine rebuild after the `main` merge and a PIE pass on the merged scene.

## Review in Editor

1. Rebuild the engine, restart the editor and open `JRPG_JungleCampus.scene`. The viewport matches `Test_B_JungleCampus.scene`.
2. Start PIE and a new game. At stage 0 only the Primitive campus is visible, with no props.
3. Press `PageUp` four times (stage 4). The lookdev campus, props and lighting appear.
4. At stage 4, walk off a roof or a raised area: the player falls to the ground instead of walking on air. The camera stays at its normal distance in open areas. Trees block at the trunk only, and bushes do not block.
5. The stage-1 enemies stand at their `Enc_` markers. `Stage00_Wall_*` and `Stage01_Gate_*` block.
6. Enter one battle: the arena and battle slots look as before.
7. Stop PIE to reset.
