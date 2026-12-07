# STAGE-03 | 2026-12-05 | Stage - Enemy Database (9 Mobs, 9 Feature Bosses and Final Boss)

> Purpose: Completion log for `STAGE-03` (`feature/stage-03`). | Parent: [history/README](../README.md) | Related: [Combat](../../design/Combat.md), [Evolution](../../design/Evolution.md), [JRPG_Contract](../../JRPG_Contract.md), [Scripts](../../codemap/Scripts.md)

### 2026-12-05: STAGE-03 - 19 Canonical Enemies & Stage Encounter Table

- Owner: `김종곤` (took over `Waiting` Role C task to unblock `STAGE-04`/`STAGE-05`).
- Replaced prototype enemies (`tutorial` referencing `리나·브람`, `goblin`, `knight`, `boss` `심연의 군주`) and removed deprecated `gold` reward fields in `HitoriProject/Content/Scripts/jrpg_data_enemy.lua`.
- Authored all 19 canonical `ENEMY_DB` definitions using Contract #4 hit-timeline schema (`warnLeadMs >= 500`, consecutive hit gaps `>= 350ms`, no `fire` + `ALL_CELLS` combinations):
  - **9 Mobs** (`s1_mob_wire` .. `s9_mob_elem`, `HP 130-300`, `ATK 14-30`, `SPD 8-14`): progressive gimmick telegraphs (`grid`, `pattern`, `audio`, `weapon`, `feint`, `flash`, `shadow`, `particle` + `fire`/`electric`).
  - **9 Feature Bosses** (`s1_boss_texture` .. `s9_boss_terrain`, `HP 450-800`, `ATK 30-45`, `SPD 10-14`): each carries matching `unlockFeature` and `bossException` (`texture`, `3d`, `audio`, `static_mesh`, `anim`, `light`, `shadow`, `particle`, `terrain`); Stage 2 Boss (`3D 큐브 수호자`) includes a 2D-stage horizontal 2-hit forcing parry; Stage 9 Boss (`대지의 조율자`) uses `hp_phase`.
  - **1 Final Boss** (`final_boss_grad`, `수료 심사`, `HP 1200`, `ATK 48`, `SPD 12`, `kind = "final_boss"`): 3-phase `hp_phase` design (`>65%` review/arch, `30-65%` elemental/AoE freeze, `<=30%` 4-hit gauntlet + AoE verdict).
- Authored `ENCOUNTER_DB` with 28 canonical stage encounters (`s1_mob_1`..`s9_boss`, `final_boss`) wired to `TUTORIAL_LINES` keys (`attack`, `dodge_lr`, `parry`, `swap`, `dodge_3d`, `audio_cue`, `shadow_cue`, `element`), plus 4 temporary `JRPG_Prototype.scene` aliases (`tutorial`, `goblin`, `knight`, `boss`) backed by the new `ENEMY_DB` entries (`boss` maps to `final_boss_grad` so the prototype loop still reaches the ending) to keep the prototype loop unbroken until `STAGE-02`.
- Review fixes (consumers of the new data):
  - `jrpg_evo_enemy.lua`: field enemy actors (`Enemy_Goblin`, `Enemy_Knight`, `Enemy_Boss`) are now found through `ENCOUNTER_DB[].actorName` and dressed as the encounter's lead enemy (boss first). Before this, no `ENEMY_DB` entry had `actorName`, so field enemies lost their primitive/mesh look.
  - `jrpg_battle.lua`: victory reads the field actor name from the encounter, so the defeated field enemy sinks again; unknown encounter ids fall back to `s1_mob_wire` instead of the removed `goblin` (nil crash); duplicate enemies in one encounter get ` A`/` B`/` C` name suffixes for targeting.
  - `Test/test_c_stage_01.lua`: no longer indexes the removed `ENEMY_DB.boss`; the encounter override keeps the new aliases and drops only `boss` so the test boss is used (fixes the four `Test_C_Stage0*` scenes).
  - Added `Test_B_EnemyDB.scene` + `Test/test_b_enemy_db.lua` to fight any `ENCOUNTER_DB` entry on the real game loop.
- Verified: `Tools/Agent/code-rules-check.ps1 -Files HitoriProject/Content/Scripts/jrpg_data_enemy.lua` (`CODE_RULES=PASSED`, `0` missing `Galmuri11.json` glyphs, `0` legacy refs); automated schema/timing script (`19` enemies, `9/9` unlock features, `44` patterns, `108` hits, `32` encounters, `0` errors); `Tools/Agent/doc-finish-check.ps1 -TaskId "STAGE-03"`.
- Debug force-win key moved from `F8` to `F5` in `jrpg_main.lua` (`F8` is the editor Possess/Eject key). The `Test_B_EnemyDB` harness resets first-encounter tutorial flags before each start.
- Manual PIE (`Test_B_EnemyDB.scene`): encounter picker list, duplicate-name suffixes, 2D `W`/`S` lock on `s2_boss`, fire/electric dodge-parry rules on `s8_boss`, and telegraph tags (e.g. `[무늬예고]`) in the timing prompt confirmed by the user.
- Not verified: full playthrough of all 19 enemies, `hp_phase` transitions on `s9_boss`/`final_boss`, the `F5` boss evolution reveal, and the prototype `boss` ending.
