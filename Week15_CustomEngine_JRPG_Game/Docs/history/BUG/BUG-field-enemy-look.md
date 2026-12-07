# BUG-field-enemy-look | 2026-12-06 | Stage - Field Enemies Look Different from the Battle Arena

## Problem

A field enemy in `HitoriProject/Content/Scenes/JRPG_JungleCampus.scene` did not look like the same enemy in the battle arena.

- **Boss exceptions.** The battle applies a boss's `bossException` only to the arena slot actor (`ApplyBossExceptions` in `jrpg_battle.lua` → `SetBossExceptions` in `jrpg_main.lua`). For example, the stage-4 boss shows its `Boss_Orc` model in the arena before the StaticMesh stage, but its field `Enc_` actor showed the basic shapes.
- **No skeletal mesh.** The [STAGE-12](../STAGE/STAGE-12.md) `Enc_` markers were empty `AActor`s. `jrpg_evo_enemy.lua` puts a rigged model (all mobs, bosses 5-9) on the actor's skeletal mesh component, so from stage 4 those field enemies could not show their models.

## Result

- `jrpg_evo_enemy.lua`:
  - `FieldBossException` applies the template's `bossException` to each field enemy actor once through `Evo.SetAlwaysOn`.
  - The arena slots keep their per-battle exceptions from `jrpg_main.lua`.
- `JRPG_JungleCampus.scene`:
  - The 27 `Enc_*` actors are now `ASkeletalMeshActor`s. Each has the same `USkeletalMeshComponent` as `BattleEnemy`: `UAL1_Standard`, scale 0.011, yaw 180.
  - They have no actor script, and their names and transforms are unchanged.
  - Before stage 4, `jrpg_evo_enemy.lua` hides the skeletal mesh and shows the basic shapes, as it does in the arena.

## Verification

- A semantic comparison with the previous scene showed only the 27 `Enc_*` actors changed. The actor count is still 832.
- `Tools/Agent/code-rules-check.ps1` passed.
- Not run: a Lua syntax check (no Lua interpreter on the machine) and PIE.

## Review in Editor

1. Restart the editor, open `JRPG_JungleCampus.scene`, start PIE and choose a new game.
2. **Stage 1:** field enemies show the basic shapes. The stage-1 boss shows its texture pattern in the field, as in the arena.
3. **Stage 3** (press `PageUp` 3 times): `Enc_s4_boss` shows the orc model in the field.
4. **Stage 4** (`PageUp` once more): the stage-4 mobs stand in the field with the same model as in the arena.
5. Stop PIE to reset.

## Coordination

- `jrpg_evo_enemy.lua` belongs to Role B.
- The shared scene belongs to Role C.
