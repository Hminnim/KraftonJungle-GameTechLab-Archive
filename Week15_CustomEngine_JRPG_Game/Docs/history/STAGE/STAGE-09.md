# STAGE-09 | 2026-12-07 | Stage - Jungle Campus Stage Groups, Mob and Boss Placement and Game Progression

## Result

The user confirmed the task complete. The work landed in commit `a3f52f82` and in the follow-up tasks below.

- **Encounter markers** (`a3f52f82`):
  - An empty actor `Enc_<encounter id>` in the editor marks where an encounter stands. In `jrpg_data_enemy.lua`, an encounter without `actorName` maps to `Enc_<id>`.
  - `jrpg_field.lua` keeps only the current stage's (Evo stage + 1) living encounters in place. Other stages and defeated encounters move below ground with their battle triggers off.
  - `F9` warps to the current stage boss.
- **Robustness** (`a3f52f82`):
  - Field entry and battle cleanup no longer stop on a `GetAnimGraph` error for actors without a skeletal mesh.
  - `Tools/Stage/build_jungle_campus.py` keeps `Enc_*` actors and the `Stages` folder on rebuild.
- **Moved to other tasks:**
  - Marker placement (27 markers `Enc_s1_mob_1` … `Enc_s9_boss`) and walls: [STAGE-12](STAGE-12.md).
  - Stage gates and hidden paths: [STAGE-10](STAGE-10.md).
  - Boss warp landing spots: [BUG-boss-warp-floor](../BUG/BUG-boss-warp-floor.md).
  - Field enemy models: [BUG-field-enemy-look](../BUG/BUG-field-enemy-look.md).
  - Stage story text tied to marker locations: [STORY-05](../STORY/STORY-05.md).
- **Progression:**
  - The campus runs Title -> Stage 1 ... Stage 9 -> Ending without `OpenLevel()`.
  - Boss defeat advances `Evo`.
  - The ally join timing (Stage 3 `백승현 코치님`, Stage 5 `임정환 코치님`) comes from `joinStage` in `jrpg_data_party.lua` through `IsHeroJoined` in `jrpg_session.lua`.
- **Known gaps:**
  - `Enc_final_boss` is not placed (see STAGE-12).
  - The `stage_*` and `battle_*` story keys in `jrpg_text.lua` are not yet triggered by the field and battle code (Role A files).

## Verification

- `Tools/Agent/code-rules-check.ps1` passed in each linked task.
- PIE checks are recorded in STAGE-12, BUG-boss-warp-floor and STORY-05: each stage's markers, `PageUp` stage changes and `F9` warps for stages 1-9.

## Review in Editor

1. Open `HitoriProject/Content/Scenes/JRPG_JungleCampus.scene`, press `Alt+P` and choose a new game.
2. Stage 1 mobs and boss stand at the main gate roundabout. `F9` warps next to the stage 1 boss.
3. Press `PageUp` to advance a stage. Only that stage's encounters stay in place. Repeat through stage 9.
