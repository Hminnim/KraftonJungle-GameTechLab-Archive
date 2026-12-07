# BUG-encounter-height | 2026-12-06 | Stage - Field Encounters Trigger Across Different Heights

## Problem

`jrpg_field.lua` started a field encounter when the player was within the encounter radius in 2D (`Util.Dist2D`). The field strike wave picked its target the same way. An enemy on another floor, or on the ground below a roof, therefore started a battle.

## Result

- `jrpg_field.lua` adds `WithinEncounterHeight`. The height difference must be at most `ENCOUNTER_MAX_HEIGHT` (1.5 m).
  - It compares feet heights. The player position is the capsule center, so `PLAYER_FEET_OFFSET` (0.96 m, the player capsule half height) is subtracted. The `Enc_*` actor root sits at the enemy's feet.
- The check applies in two places:
  - the walk-in encounter loop in `Tick`;
  - the strike-wave target search.
- The 2D radius values are unchanged.

## Verification

- `Tools/Agent/code-rules-check.ps1` passed.
- Not run: a Lua syntax check (no Lua interpreter on the machine) and PIE.

## Review in Editor

1. Open `JRPG_JungleCampus.scene`, start PIE and choose a new game.
2. Walk into a stage-1 enemy on flat ground. The battle starts as before.
3. Stand on a roof or a raised area directly above an enemy. No battle starts.
4. Use the field strike next to an enemy on the same level: it hits. Above an enemy on another level: it misses.
5. Stop PIE to reset.

## Coordination

`jrpg_field.lua` belongs to Role C.
