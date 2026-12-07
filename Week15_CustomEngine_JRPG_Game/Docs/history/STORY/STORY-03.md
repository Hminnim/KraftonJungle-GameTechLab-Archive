# STORY-03 | 2026-12-04 | Story - Credits Role Fix, Duplicate Key Cleanup and Story Key Scaffolding

> Purpose: Completion log for `STORY-03` (`feature/story-03`). | Parent: [history/README](../README.md) | Related: [StagesAndFlow](../../design/StagesAndFlow.md), [Scripts](../../codemap/Scripts.md)

### 2026-12-04: STORY-03 - Fix Credits Role Swap, Clean Duplicate Key and Draft Stage/Evolution Story Keys

- Owner: `황성민` (Role D).
- Fixed swapped role descriptions for `김종곤` (Role B: evolution/rendering/camera/assets) and `고준원` (Role C: stages 1-9/terrain/enemies/persistence) in `TEAM_CREDITS.members` inside `HitoriProject/Content/Scripts/jrpg_text.lua` to match [Team](../../plan/Team.md).
- Removed the duplicate `MID_DIALOGUE` key in the `jrpg_text.lua` return table and exported `ENDING_GRADUATION_BEATS`.
- Populated `STORY` with 32 canonical trigger keys (`evolve_1`..`evolve_9`, `stage_1`..`stage_9`, `stage_final`, `battle_s1_boss`..`battle_s9_boss`, `battle_final_boss`, `join_seunghyun`, `join_jeonghwan`, `ending_graduation`) so Roles A, B, and C can wire triggers ahead of final `STORY-02` polish.
- Documented canonical story trigger keys and the 5-beat ending graduation ceremony outline (`panorama` -> `ceremony_victory` -> `ceremony_speech` -> `staff_roll` -> `final_result`) in [StagesAndFlow](../../design/StagesAndFlow.md).
- Verified: `Tools/Agent/code-rules-check.ps1` (`CODE_RULES=PASSED`, `0` missing `Galmuri11.json` glyphs, `0` legacy refs), `Pretendard.json` check (`0` missing glyphs across newly added strings), and `Tools/Agent/doc-finish-check.ps1 -TaskId "STORY-03"`.
- Not verified: In-engine PIE playback of all 32 story triggers and final `Q-01` title/graduation camera integration (`STORY-02`).
