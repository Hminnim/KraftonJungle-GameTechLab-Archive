# STAGE-10 | 2026-12-06 | Stage - Jungle Campus Stage Gates and Hidden-Path Unlocks

## Result

- **Gates and hidden paths**: `HitoriProject/Content/Scripts/jrpg_field_gates.lua` drives actors placed in the editor, matched by name `^Stage(%d%d)_(%a+)_`.
  - `StageNN_Gate_*` stays in place while `Evo` stage < NN and blocks the way. It is moved below ground (`(0, 0, -60)`) once the stage NN boss falls.
  - `StageNN_Path_*` does the opposite: it is below ground until then and appears afterwards.
  - Other kinds, such as `Stage00_Wall_*`, are left alone and always block.
- **Sync and checkpoints**:
  - `jrpg_field.lua` calls `Gates.Sync()` on `M.Enter` and every field `Tick`, so gates follow boss defeats and the debug stage keys (`F6`/`F7`) in both directions.
  - `RestoreContinueCheckpoint` and `M.Enter` call `Gates.Invalidate()` so that positions are re-applied after a battle or continue.
- **Blocking**:
  - A gate blocks through its own collision.
  - An invisible wall is a Box Component with `bBlockComponent` on. This needs the STAGE-12 engine change in `CollisionQueryFilterCallback.cpp`.
  - A visible wall is a static mesh with collision.
- **2D field view**: `jrpg_evo_view.lua` `View.DefaultWidth` 16 → 20 m (1.25× wider). `View.InitScene` applies it from the first frame.
- **Campus floor fixes** (found while testing, commit `67b9e6f1`):
  - `Tools/Stage/build_jungle_campus.py` drops `Terrain_StaticMesh_Alternate`. That static-mesh copy of the whole landscape rendered in PIE although it was saved hidden, and it z-fought with the landscape across the exterior.
  - The landscape is 4 cm lower (`LANDSCAPE_Z_OFFSET`) and `LODDistanceScale` is 1.2 → 2.5, because paving and walk meshes sit only 0-30 mm above it.
  - The build script also keeps `StageNN_*` actors on rebuild.
- **Stale bake caches**:
  - `FObjImporter::LoadStaticMeshData` reuses `<mesh>.obj.bin` without checking whether the `.obj` is newer.
  - After the merged campus meshes were regenerated, the stale caches gave wrong building colors and a missing floor at the stage-4 switch.
  - Deleting the stale `.obj.bin` files fixed it. The engine was not changed.
- **Placement**: Moved to [STAGE-12](STAGE-12.md), which placed the walls and the stage 1-3 gates.

## Verification

- `Tools/Agent/code-rules-check.ps1` passed. Lua syntax is checked only in PIE (no local interpreter).
- User PIE review:
  - The floor stays at the stage 3 → 4 switch after the caches were cleared.
  - The exterior z-fighting stopped once the alternate mesh was gone and the scene was reopened.
  - The box walls block.

## Review in Editor

1. Open `HitoriProject/Content/Scenes/JRPG_JungleCampus.scene` and start PIE and a new game.
2. The output log shows `[Field] stage gates/paths placed: N`.
3. Walk into a `Stage01_Gate_*` box: it blocks. Press `F7`: it opens. Press `F6`: it closes again.
4. At stage 0-1 the 2D top view shows a 20 m wide field.
5. Press `PageUp` to stage 4 outside a building: the floor stays and the ground does not flicker.
