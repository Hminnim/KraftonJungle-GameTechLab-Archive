# EVO-06 | 2026-12-05 | Evolution - Effect Timing, Visual Polish, and Placement Visibility

> Purpose: Completion log for `feature/evo-06`. | Parent: [history/README](../README.md) | Related: [Scripts](../../codemap/Scripts.md), [Evolution](../../design/Evolution.md)

### 2026-12-05: EVO-06 - Painterly Combat VFX Overhaul

- Owner: `김종곤`. Art direction: grounded fantasy with translucent and colored layers mixed in one effect (Clair Obscur: Expedition 33 used as reference).
- Engine (Role B):
  - `ParticleModuleRequired.ScreenAlignment` (`0` camera-facing, `1` velocity-aligned). Velocity-aligned sprites rotate to the screen-space velocity (`ParticleSystemSceneProxy.cpp`, `ParticleEmitterInstances.cpp`).
  - `ParticleSpriteShader.hlsl` now scales the quad before rotating it, so `SizeScaleBySpeed` gives stretched sparks.
- Shared procedural textures: `Content/Evo/Effects/Common/T_VFX_*.png`: spark streak, wisp strands, brush slash, flame/smoke 4x4 flipbooks, impact ring, flake, glow, and the ribbon brush, ink and core textures.
- New particle systems: `HitSlash/PS_HitSlash` (melee and counter hits), `HitPierce/PS_HitPierce` (arrow hits), `FireMagic/PS_FireBall` (mage projectile).
- Rebuilt particle systems:
  - `HitImpact` (ally hit), `FireMagic`, `EnemyDeath` (ink dissolve and soul wisps instead of a large smoke cloud).
  - `Parry`: stacked air-ripple rings marching forward in actor-local space, plus radial shock lines and a star glint. Smoke puffs were removed because they read as a decoy rather than a deflection.
  - Six `WeaponRibbon/PS_Ribbon_*` rebuilt as painterly brush strokes: a class-tinted ink wash, a dry-brush body, a hot core, streak sparks, flakes and faint smoke. Archer ribbons are half width because arrow trails reuse them.
- Patched particle systems:
  - `LightningMagic`: smaller flashes, streak sparks, scorch smoke and ground ring.
  - `ElectricMagic`: streak sparks, raised impact flash, ozone veil.
- Lua:
  - `jrpg_evo_vfx.lua` adds `PlayHitSlash`, `PlayHitPierce` and `PlayFireBall` (0.30s eased arc that explodes on arrival). Arrow trails can aim at a target's chest.
  - `jrpg_evo_battlevfx.lua`:
    - The mage basic attack fires a fireball timed to land on the hit. Lightning skills play lightning only.
    - Melee swings play a single weapon ribbon timed to the swing; they no longer play twice.
    - Hits are weapon-specific: slash for melee and counters, pierce for arrows.
  - `jrpg_battle.lua` (Role A, `박석원`): `SafePlayVFX` is now a no-op, which turns off the legacy 2D SubUV explosions that overlapped the new effects.
- Test scene: `Test_B_Particles.scene` (`Test/test_b_particles.lua`). Keys:
  - `1` fireball, `2` parry, `5`-`0` ribbons.
  - `G` slash, `C` melee combo, `A` arrow combo, `M` lightning, `E` electric, `Q` ally hit, `X` death, `V` archer aura.
- Verified: C++ build (`HitoriHeaderTool` and `HitoriEngine`), code rules check, and JSON parsing of every `.particle` file.
- Look reviewed in the editor by the owner for the parry and ribbons. Not verified: full battle playthrough across all classes and evolution stages, and 2D (pre-3D) stages.
- Teammates must rebuild the engine to get `ScreenAlignment`. Older builds ignore the field and draw the streaks as plain camera-facing sprites.
