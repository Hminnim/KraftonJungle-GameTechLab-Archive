# EVO-08 | 2026-12-05 | EVO - Expand Enemy Assets, Mob Variety and Skeletal Animations

> Purpose: Completion log for `feature/evo-08`. | Parent: [history/README](../README.md) | Related: [Scripts](../../codemap/Scripts.md), [Evolution](../../design/Evolution.md)

### 2026-12-05: EVO-08 - Enemy Models, Animations, Boss 5-10 Patterns & VFX

- Owner: `김종곤`.
- FBX folder reorganization: consolidated 58 scattered `HitoriProject/Content/FBX/Anim_*` folders into `Content/FBX/Anim/` and hero-exclusive folders (`Hero_Archer`, `Hero_Barbarian`, `Hero_Cleric`, `Hero_WarriorTanker`), updating `jrpg_evo_animset.lua`.
- Boss models & skeletal animations (`jrpg_evo_enemy.lua`):
  - `Boss_Slasher` (Stage 6): bound both chainsaws (`saw1`/`saw2`) to hands, imported `Attack1/2/3`, `StrongAttack`, `Death`, and `saw2.png`.
  - `Boss_Warrok` (Stage 7): replaced `Boss_Spider` with `Idle1/2`, `Swipe`, `JumpAttack`, `Death`, and diffuse/normal textures.
  - `Boss_IceElemental` (Stage 8): replaced `Boss_Lion` with split `Idle`/`Walk`/`Attack1/2/3` clips and new blue-particle scatter death (`PS_IceBossDeath.particle`).
  - `Boss_Dragon` (Stage 9): replaced static dragon with decimated rigged fire dragon (`Idle`/`Walk`/`Attack1/2/3`/`Skill`/`Roar`) and 6 PNG textures.
  - `Boss_Final` (Stage 10): static floating hover (`FloatIdle` + `Tweens.FloatCast` lift-and-slam), permanent blue/black electric aura (`PS_FinalBossAura.particle`), and crimson ground burst (`PS_FinalGroundBurst.particle`).
- Mob models & mapping (`jrpg_evo_enemy.lua`, `jrpg_data_enemy.lua`):
  - Replaced legacy `Mob_Rat` and `Mob_Enemy01` with 5 rigged mobs (`Mob_Spider`, `Mob_Puppet`, `Mob_Beetle`, `Mob_Yellow`, `Mob_Rocky`) and mapped `s4_mob_echo`..`s9_mob_elem` via `Enemy.MobById`.
  - Fixed `FitModel` X/Y center offset compensation (`Mob_Yellow` visibility), `FillTextures` slot matching order, `BattleEnemy_2`/`BattleEnemy_3` slots in `evotest.scene` and `Test_B_EnemyDB.scene`, taunt recast SFX in `jrpg_evo_battlevfx.lua`, and dissolved-boss visibility during Evolution 8 reveal.
- Boss 5-10 combat patterns & global timing sync (`jrpg_battle.lua`, `jrpg_battle_judge.lua`, `jrpg_battle_present.lua`, `jrpg_data_enemy.lua`, `jrpg_evo_battlevfx.lua`, `jrpg_evo_vfx.lua`):
  - Synchronized enemy skeletal attack clips (`DoAttack`/`DoAttack2`/`DoAttack3`/`DoSkill`) to the battle clock right before `hit.timeMs` instead of triggering early on `DodgeWarn`.
  - Added per-pattern narrower skill windows (`windowMult`), sequential party attacks (`targetRule = "seq_allies"`, Boss 9 Dragon Breath sweeping hero 1 -> 2 -> 3 with individual dodge/parry), and Boss 10 basic crimson AoE (`all_allies` shared timing bar) + `VFX.PlayAtWorldPos`.
- Verified: `Tools/Agent/code-rules-check.ps1` (`CODE_RULES=PASSED`, `VIOLATIONS=0`), `verify_fbx_paths.ps1` (`MISSING_COUNT=0`), custom `.particle` JSON/texture validation (`PARTICLES_OK=3`, `MISSING_TEX=0`), and `Tools/Agent/doc-finish-check.ps1`.
