# STORY-06 | 2026-12-07 | Story - Coach Story Framing and Dialogue Content Polish

## Problem

[STORY-05](STORY-05.md) wrote the coaches as lost and later found: unreachable at Stage 3 and frozen alone below the Stage 5 stairs. The opening already traps Team 7 and both coaches together, so the user found this awkward. Some lines also claimed things the screen does not show:

- a vending machine logo in `evolve_1`;
- the Stage 1 boss pattern matching the paving stones in `battle_s1_boss`;
- "behind the main building" in the Stage 7 banner.

## Result

All changes are in `HitoriProject/Content/Scripts/jrpg_text.lua`. The coaches travel with the team from the start but cannot fight until a feature returns. Battle join timing is unchanged: the Priest joins after the Stage 3 boss and the Paladin after the Stage 5 boss (`joinStage` in `jrpg_data_party.lua`).

- **Priest (`백승현`)**: in `stage_3` she keeps praying but without sound nothing reaches the team. `evolve_3` hears her voice again. `join_seunghyun` says her prayers now reach and she joins combat.
- **Paladin (`임정환`)**: in `evolve_4` he freezes the moment static meshes appear. `stage_5` points at the boss that moves its limbs alone as the key to freeing him. `MID_DIALOGUE[1]` (`evolve_5`) has him moving again. `join_jeonghwan` adds only small wording changes.
- **Screen-matching fixes**:
  - `evolve_1` says the roundabout and vending machine regained their colors.
  - `battle_s1_boss` calls the boss the thief of the world's patterns.
  - The `stage_7` banner reads `본관 옆 주차구역`.

## Verification

- `Tools/Agent/build-verify.ps1 -Mode auto`: `CODE_RULES=PASSED`, `MISSING_GALMURI_GLYPHS=0`, `CPP_BUILD=SKIPPED` (no C++ changes).
- PIE dialogue playback was not run.
- `stage_*` and `battle_*` keys only show in game once their triggers are wired (Role A files). Until then those lines can only be reviewed as text.

## Review in Editor

1. Open `JRPG_JungleCampus.scene`, press `Alt+P` and choose a new game.
2. Press `PageUp` twice (Stage 3), then `F9` and win the boss fight. Check `evolve_3` and `join_seunghyun`.
3. Press `PageUp` once (Stage 4) and check `evolve_4`.
4. Press `PageUp` again (Stage 5) and win its boss fight. Check `MID_DIALOGUE` and `join_jeonghwan`.
5. Press `Shift+Esc` to stop.
