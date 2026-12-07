# STAGE-12 | 2026-12-06 | Stage - Jungle Campus Encounter and Gate Actor Placement

## Result

The per-stage actors are placed by hand in `HitoriProject/Content/Scenes/JRPG_JungleCampus.scene`. The code that drives them comes from STAGE-09 (encounter markers, `jrpg_field.lua`) and STAGE-10 (gates, `jrpg_field_gates.lua`).

- **Encounter markers**
  - 27 empty actors `Enc_s1_mob_1` … `Enc_s9_boss` mark spawn transforms for stages 1-9. A marker's name maps to an `ENCOUNTER_DB` id (`jrpg_data_enemy.lua`).
  - `Enc_final_boss` is not placed. The final-boss path is meant to open with the stage-9 terrain rise.
- **Walls and gates** (Box Components with `bBlockComponent` on)
  - `Stage00_Wall_0`-`3` always block.
  - Gates: `Stage01_Gate_1`-`4`, `Stage02_Gate_1`-`5`, `Stage03_Gate_1`. Each blocks until that stage's boss falls (`Evo` stage >= NN), then `jrpg_field_gates.lua` moves it below ground.
  - No further gates are planned because they restrict free movement. The gate feature stays available.
- **Engine** (`Source/Runtime/Physics/CollisionQueryFilterCallback.cpp`)
  - Before: character movement and non-blocking-only queries skipped every shape component.
  - Now: a shape component with `bBlockComponent` on blocks even while hidden, so a Box Component is an editor-visible, in-game-invisible wall. Shapes with `bBlockComponent` off (triggers) are still skipped.
  - Before this change, scenes had only two shapes with `bBlockComponent` on: each scene's player capsule, which the query ignores as its own actor, and one Box in `Test_C_Stage01.scene`, which now blocks.
- **Scene save fix**: The scene had been saved with the Primitive campus hidden in the editor (1,075 components with `bVisible` false). `jrpg_evo_campus.lua` treats the saved value as each component's original state, so those values were restored before the commit. Hide-for-editing must be undone before saving this scene.
- **Rebuild safety**: `Tools/Stage/build_jungle_campus.py` keeps actors named `Enc_*` or `StageNN_*` and actors in the outliner `Stages` folder.

## Verification

- The C++ Debug x64 build passed after the collision-filter change, before `main` was merged. `Tools/Agent/code-rules-check.ps1` passed.
- A script compared the scene with its previous commit:
  - The 41 added actors are the markers, walls and gates listed above. No actors were removed.
  - Apart from the restored visibility, the remaining differences are path spelling (`Content/` prefix) and float rounding from the editor save.
- The user placed the actors in the editor and checked the box collision. A full stage 1-10 PIE run after the `main` merge is still open.

## Review in Editor

1. Rebuild the engine (`main` brought in other C++ changes), restart the editor and open `JRPG_JungleCampus.scene`.
2. Start PIE and a new game. At stage 0 the Primitive campus is visible and the stage-1 mob and boss stand at their `Enc_` markers.
3. Walk into a `Stage00_Wall` box: it blocks and nothing is drawn. Walk into a `Stage01_Gate`: it blocks.
4. Press `F7` (Evo +1): the `Stage01_Gate_*` boxes open and the stage-2 enemies appear. Press `F6` to close them again.
5. Stop PIE to reset.
