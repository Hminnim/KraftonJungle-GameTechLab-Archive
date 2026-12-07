# BUG-boss-warp-floor | 2026-12-07 | Stage - F9 Boss Warp Drops the Player Off Indoor Floors

## Problem

In `HitoriProject/Content/Scenes/JRPG_JungleCampus.scene`, the `F9` debug warp did not reach two indoor bosses:

- **Stage 6.** After a new game and `PageUp` x5, `F9` dropped the player into the void. The boss `Enc_s6_boss` stands in the B1 cafeteria (X -51.9, Y 14.4, Z -5.15).
- **Stage 8.** `F9` dropped the player to the ground-floor main entrance. The `Enc_s8_*` actors stand on 3F (Z 7.1).

## Cause

`M.WarpToBoss` in `HitoriProject/Content/Scripts/jrpg_field.lua` always placed the player `radius + 1.5` m (6.7 m) in -X of the boss, at boss feet + 1.2 m.

- **B1 (stage 6).** The B1 floor ends at about X -55.5 along Y 14.4. The warp point (X -58.6) is under the ground-floor slab with no floor below it.
- **3F (stage 8).** The 3F floor ends at about X -56.5 along Y 8.7. The warp point (X -56.4) is just outside it.

Floor collision was not missing.

- **Method.** A coarse walkability flood fill over the `Models/CampusLookdevMerged/*.obj.bodysetup` boxes (0.45 m step, 1.8 m headroom) starts outside the main entrance.
- **Result.** It reaches `Enc_s6_boss`, `Enc_s6_mob_2`, `Enc_s8_boss`, `Enc_s8_mob_1` and `Enc_s8_mob_2`, so normal play can reach both levels.

## Result

- `FindBossWarpPos` (local in `jrpg_field.lua`) tries 8 directions around the boss at the same 6.7 m distance:
  - order: -X first, then +X, +Y, -Y, then the diagonals;
  - it casts `PhysicsRaycast` down 3 m from boss feet + 1.5 m;
  - it takes the first floor hit within 0.6 m of the boss feet height;
  - it places the player at floor + `PLAYER_FEET_OFFSET` + 0.05 m.
- If no direction finds floor, the old -X position is used.
- Expected spots from the static bodysetup check:
  - stage 6 warps to +X and stage 8 to +Y, with no wall between the spot and the boss;
  - stages 1, 4, 7 and 9 keep -X;
  - stages 2, 3 and 5 are outdoor (landscape), so the runtime raycast picks the spot.
- `jrpg_field.lua` is owned by Role C (`고준원`); this fix was made at the user's request, so C should review it.

## Verification

- `Tools/Agent/code-rules-check.ps1` passed. No Lua compiler was available for a syntax check.
- The user ran PIE and confirmed the warp.

## Review in Editor

1. Open `JRPG_JungleCampus.scene`, start PIE and choose a new game.
2. Press `PageUp` five times (Return clears dialogues), then `F9`. The player lands in the B1 cafeteria, east (+X) of `Enc_s6_boss`, and walking to it starts the battle.
3. Press `PageUp` twice more, then `F9`. The player lands on 3F, north (+Y) of `Enc_s8_boss`.
4. Press `F9` at other stages (for example 0, 2, 4). The player lands next to that stage's boss as before.
5. Press Shift+Esc to stop PIE and reset.
