# STORY-05 | 2026-12-07 | Story - Narrative and Dialogue Rewrite Matched to Campus Placement

> Purpose: Completion log for `STORY-05` (`feature/story-05`). | Parent: [history/README](../README.md) | Related: [StagesAndFlow](../../design/StagesAndFlow.md), [Decisions-Resolved](../../plan/Decisions-Resolved.md)

### 2026-12-07: STORY-05 - Rewrite Stage, Boss, Evolution and Join Dialogue Around Real Encounter Locations

- Owner: `황성민` (Role D).
- Audit findings:
  - Only `INTRO_DIALOGUE`, `evolve_*`, `join_*`, `ENDING_DIALOGUE`, staff roll, NPC lines, tutorials and notices reach the player.
  - `stage_*` never plays because `jrpg_main.lua` calls `Present.OnFieldEnter()` without a stage id.
  - `battle_*` never plays because `jrpg_battle_present.lua` (`Battle.Started`) calls `Present.OnBattleStart` without `storyKey`.
  - `ending_graduation` has no caller (left to `STORY-02`).
  - The dialogue described abstract "week zones" and a mountain path, and contradicted the coach join timing (Priest after Stage 3 boss, Paladin after Stage 5 boss).
- Placement survey: read the 27 `Enc_*` transforms from `JRPG_JungleCampus.scene`, then confirmed the places with an editor top view and PIE `F9` boss warps. The mapping is recorded in [StagesAndFlow](../../design/StagesAndFlow.md#stage-themes-provisional).
  - Stages 1 to 9: main gate roundabout, road along the main building, dorm garden, main building 1F lobby, sunken courtyard, B1 cafeteria, parking area behind the building, upper level above the main gate, basketball court.
  - The final boss has no field marker.
- Decision: story text follows scene placement rather than the Q-01 room themes ([Decisions-Resolved](../../plan/Decisions-Resolved.md)).
- Rewrote these keys in `HitoriProject/Content/Scripts/jrpg_text.lua`:
  - `stage_1`..`stage_9` and `stage_final`: banner names the place; lines give the mood, the missing feature and boss foreshadowing.
  - `battle_s1_boss`..`battle_s9_boss` and `battle_final_boss`: the boss tied to its place, plus one tactical hint.
  - `evolve_1`..`evolve_9` and `MID_DIALOGUE`: character reactions and a lead to the next place. Controls are left to `EVOLUTION_NOTICES` and `TUTORIAL_LINES`.
  - `join_seunghyun` and `join_jeonghwan`: now match the join timing.
  - `EVOLUTION_NOTICES[9]`: no longer mentions a mountain path.
- Coach arc:
  - The Priest is unreachable while there is no sound (Stage 3) and joins when Audio returns.
  - The Paladin stands frozen in the sunken courtyard (Stage 5) and joins when Animation returns.
- Untouched: `INTRO_DIALOGUE` (`STORY-04` scope), `ENDING_DIALOGUE`, `ending_graduation` and the staff roll (`STORY-02` scope), NPC and tutorial lines.
- Found and split off during the survey: the `F9` warp to the Stage 6 boss dropped the player out of the world. Fixed separately in `BUG-boss-warp-floor`.
- Verified: `Tools/Agent/build-verify.ps1 -Mode auto` (`CODE_RULES=PASSED`, `0` missing `Galmuri11.json` glyphs, `CPP_BUILD=SKIPPED`). Longest dialogue line unchanged (59 characters). Brace and quote counts unchanged.
- Not verified: in-editor PIE playback of the rewritten lines. `stage_*` and `battle_*` cannot play until the trigger wiring in Role A files is added.
