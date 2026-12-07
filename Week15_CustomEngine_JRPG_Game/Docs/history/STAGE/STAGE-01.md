# STAGE-01 | 2026-12-05 | Stage - Cross-Stage Persistence and Pre-Battle Snapshot Checkpoints

> Related documents [stage flow](../../design/StagesAndFlow.md), [field contract](../../JRPG_Contract.md), and [scene map](../../codemap/Scenes.md).

## Implementation

- `jrpg_checkpoint.lua` stores the party, evolution stage, encounter results, score, and return position in the in-session GameInstance store. Retry restores the pre-battle snapshot and starts the same encounter. Title Continue restores the field position and run state. Elapsed time and the recorded tutorial and story flags carry forward.
- For proximity encounters in the Stage 1 preview, the saved return position is 0.5 m beyond the trigger along the approach direction. A downward physics ray from the player's head height sets the capsule height above the hit surface. An invalid direction or missed trace uses the current scene's player start. The ray returns a position and does not test walkability.
- The paired Stage 1 and Stage 2 checkpoint previews exercise the one-use cross-level snapshot. The preview uses `N` for travel. Wiring this snapshot to the STAGE-06 door and portal remains a separate integration step.

## Verification

- The task owner confirmed Stage 2 travel in PIE and confirmed both Title Continue and Retry after syncing to `df0f26e` with the UI-08 screens.
- Lua simulation exercised the widget callbacks, keyboard retries for a regular encounter and the boss, field placement after Continue, restoration of the party and score state, and clearing the checkpoint on New Game. Static validation passed for the Lua scripts, affected widgets, and both preview scene JSON files.

## Reproduce in PIE

1. Open [Test_C_Stage01_Checkpoint.scene](../../../HitoriProject/Content/Scenes/Test_C_Stage01_Checkpoint.scene), start PIE, and select New Game. The first party slot starts the field with reduced HP.
2. Trigger an encounter and press `L` to force defeat. Use the Retry button or `R` to start the same encounter and check the pre-battle HP.
3. Force defeat again, return to the title, and click Continue. Check the pre-battle HP and confirm the player stands outside the trigger. Move toward the enemy to start the encounter again.
4. Press `N` in the field to open [Test_C_Stage02_Checkpoint.scene](../../../HitoriProject/Content/Scenes/Test_C_Stage02_Checkpoint.scene) and verify the carried run state. To reset the checkpoint, select New Game from the Stage 1 title.
