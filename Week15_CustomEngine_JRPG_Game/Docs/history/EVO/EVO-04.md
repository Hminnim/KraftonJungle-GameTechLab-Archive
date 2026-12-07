# EVO-04 | 2026-12-05 | Evolution - Character Primitives, Enemy Visuals, Particle VFX and External Assets

> Purpose: Completion log for `feature/evo-04`. | Parent: [history/README](../README.md) | Related: [Evolution](../../design/Evolution.md), [Scripts](../../codemap/Scripts.md), [Audio](../../design/Audio.md)

### 2026-12-05: EVO-04 - Hero/Enemy Visuals, Weapons, Particle VFX & External Assets

- Owner: `김종곤` (Role B).
- **C++ Lua Bindings** (`Source/Runtime/Script/LuaBindingsActor.cpp`): Added `actor:AddParticleSystemComponent(name, path, bAutoActivate)`, `comp.ParticleTemplate`, `comp:ActivateParticle(bReset)`, `comp:DeactivateParticle()`, `comp:ResetParticles()`, and `comp:SyncToBone(skeletalComp, boneName, offset, rot, scale)` (normalizing bone axes so weapon scale is unaffected by character mesh scale).
- **Hero Visuals & Weapons** (`jrpg_evo_hero.lua`, `Content/FBX/Weapon_*`):
  - Class-colored primitives before Stage 4 (`StaticMesh`), transitioning to 6 Mixamo hero meshes (`Hero_Barbarian`, `Hero_WarriorTanker`, `Hero_Archer`, `Hero_Mage`, `Hero_Cleric`, `Hero_Paladin`) with shared animation set (`jrpg_evo_animset.lua`, all 11 extra clips + block/dodge/bow clips imported and wired).
  - Normalized and imported 8 weapon/shield FBX static meshes (`Weapon_BarbarianAxe`, `Weapon_TankSword`, `Weapon_TankShield`, `Weapon_MageStaff`, `Weapon_ClericStaff`, `Weapon_PaladinSword`, `Weapon_PaladinShield`, `Weapon_Arrow`) and attached them to hand bones (`mixamorig:RightHandMiddle1` / `RightHandIndex1` with `RightHand` fallback, `mixamorig:LeftHand` for shields) visible from Stage 4 onward.
  - Fixed `Hero_Mage` black-render issue caused by baked `(0, 0, 0, 1)` `BaseColor` in `Hero_Mage.fbx.bin` by restoring material `BaseColor` in `FillTextures` prior to `Look.RescanComponent`.
- **Enemy & Boss Visuals** (`jrpg_evo_enemy.lua`, `Content/Evo/Enemies/Boss01/T_Boss01_Pattern.png`):
  - Added Stage 1 Boss (`boss_tex`) high-contrast rune pattern texture with `Texture` boss exception, Stage 2 Boss (`boss_3d`) tilted 3-tier rotating polyhedron for 3D depth silhouette even in 2D top-view, and Stage 3 Boss (`boss_audio`) combining both.
  - Wired Stage 4-9 & Final Boss (`수료 심사`) models (`Boss_Orc`, `Boss_Phobos`, `Boss_Slasher`, `Boss_Spider`, `Boss_Lion`, `Boss_Dragon`, `Boss_Final`) and mob models (`Mob_Rat` scaled to `4.2m`, `Mob_Spider`, `Mob_Enemy01`).
  - Added Boss 8 (`Boss_Lion`) looping red-and-black swirling aura (`Content/Evo/Effects/BossAura/PS_BossParticleAura.particle`) with `Particle` boss exception and continuous rotation.
- **Particle VFX & Taunt SFX** (`Content/Evo/Effects/`, `jrpg_evo_vfx.lua`, `jrpg_evo_battlevfx.lua`, `Test_B_Particles.scene`):
  - Authored 26 `.particle` assets (fire magic, 4x4 animated SubUV parry vapor cone, dodge speed-line ribbons, 7-layer heal, evolution pillar, taunt aura/anger mark, 6 class weapon ribbons with bone-tracked tip trails, electric beam lightning, hit/dust impacts, field fire/wind gimmicks, dazzle flash, paladin buff/skill, priest projectile/hit, enemy death, boss 8 aura).
  - Added `Content/Sounds/SFX/SFX_TankerTaunt_TakeL.mp3` triggered on `seongmin` taunt buff in `jrpg_evo_battlevfx.lua` (gated by Stage 3 Audio rule).
- **Cross-Role Fixes Included (Approved by User)**:
  - `jrpg_ui.lua` (Role D): Moved `local TEX_DIR` declaration above its first use to prevent nil-concatenation battle start crash.
  - `jrpg_battle.lua` (Role A): Adjusted melee lunge reach (`maxLunge`) and kept Barbarian in melee range during `BERSERK_RHYTHM`.
  - Fixed `package.loaded` nil access in `jrpg_evo_enemy.lua` and `jrpg_evo_battlevfx.lua` (`pcall(require, ...)`).
- **Verified**:
  - `Tools/Agent/build-verify.ps1 -Mode static`: `CODE_RULES=PASSED` (`VIOLATIONS=0`, `MISSING_GALMURI_GLYPHS=0`).
  - `HitoriEditor` Debug x64 C++ build verified after `LuaBindingsActor.cpp` changes.
  - User PIE verification in `evotest.scene` for hero meshes, Mage textures/staff, Paladin/Tank/Barbarian/Cleric weapon grips, and combat flow.
- **Follow-up / Handoff**:
  - Free-license BGM 4 tracks (`BGM_Field`, `BGM_Battle`, `BGM_Boss`, `BGM_Ending`) remain tracked under Role D `AUDIO-01` (all 20 standard SFX + 3 Boss 3 SFX already completed in `AUDIO-03`).
