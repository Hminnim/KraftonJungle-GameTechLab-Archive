# AUDIO-04 | 2026-12-06 | AUDIO - Battle Sound Upgrade - Weapon Attacks, Bow Draw, Elemental Attacks

> Purpose: Completion log for `AUDIO-04` (`feature/audio-04`). | Parent: [history/README](../README.md) | Related: [Audio](../../design/Audio.md), [Evolution](../../design/Evolution.md)

### 2026-12-06: AUDIO-04 - Battle Sound Upgrade

- Owner: `김종곤` (Role B). Branch: `feature/audio-04`.
- Converter: new `Tools/Audio/sfxconv/` (`sfxconv.cpp`, `build.bat`, public-domain `stb_vorbis.c` v1.25). Uses the repo's miniaudio to decode WAV/MP3/FLAC/OGG and writes 16-bit PCM WAV with trim, cut, fade, mono mixdown and peak normalization. Build outputs (`*.exe`, `*.obj`) are ignored.
- Assets (team-collected free sounds; source sites and licenses still to be recorded in `HitoriProject/Content/Evo/CREDITS.md`):
  - New SFX under `Content/Sounds/SFX/`: `SFX_SwordHit`, `SFX_ArrowHit` (used as the arrow release), `SFX_BowDraw`, `SFX_MageChant_01..10` (0.6s consecutive slices), `SFX_FireballCast`, `SFX_IceMagic`, `SFX_ElectricAttack`, `SFX_BossRoar`, `SFX_EnemyDeath`, `SFX_HeroDeath_Male`, `SFX_HeroDeath_Female`, `SFX_ParryClash`, `SFX_HealChime`, `SFX_BattleStart`, `SFX_HitImpact`, `SFX_JudgePerfect2`, `SFX_FeatureUnlock`.
  - New BGM under `Content/Sounds/BGM/` (kept as MP3): `BGM_BattleTheme.mp3` (mob and boss battles), `BGM_Victory.mp3` (victory pose).
  - The duplicate tank taunt source was skipped (identical to `SFX_TankerTaunt_TakeL.mp3`).
- `jrpg_fx.lua` (Role D file, table entries only):
  - New `FX.SFX` keys: `sword_hit`, `arrow_shot`, `bow_draw`, `fireball_cast`, `ice_magic`, `electric_attack`, `boss_roar`, `enemy_death`, `hero_death_m`, `hero_death_f`.
  - Path swaps: `parry`, `heal`, `hit`, `hit_heavy` (same file at pitch `0.88`), `judge_perfect`, `evolve`, and `battle_shatter` (now the battle-start sound instead of the glass shatter).
  - `FX.BGM_PATHS`: `battle` and `boss` both use `BGM_BattleTheme.mp3`; new `victory`.
- `jrpg_util.lua` (Role A file): `SOUNDS.hit` / `SOUNDS.heavy` point to `SFX_HitImpact.wav` so enemy and ally hits share one sound.
- `jrpg_evo_battlevfx.lua` (`BattleVFX.PlaySfx` with per-key cooldown and ±6% pitch jitter):
  - Arrow release and mage fireball launch are timed to `Battle.actionHitAt`.
  - Mage Skill 1 (`MAGE_QTE` -> `PLAYER_ACTION`) plays the same fireball sound as the basic attack.
  - Mage chant: while the mage is in `TIMING_INPUT` or `MAGE_QTE`, chant slices play every `0.55s` of real time.
  - Melee hit, ice spear (x1.3 volume), lightning and enemy `electric` hits, enemy death, hero death by gender (`seunghyun`, `jonggon` female).
  - Bosses 6-9 roar when they start a non-basic pattern (detected by a new `Battle.rtPattern`).
  - Victory BGM on `Battle.Ended` (`VICTORY`).
- `jrpg_evo_vfx.lua`: `VFX.StartArcherChargeAura` plays the bow draw.
- Scenes: the director `BGM_Audio` volume was `0` in `evotest.scene`, `Test_B_BattleArena.scene` and `Test_B_EnemyDB.scene` (all BGM silent there); restored to `0.22` like the other scenes.
- Docs: `Docs/design/Audio.md` BGM table, Section 3.1 paths, and the new Section 3.1.1 battle action SFX table.
- Verified with `Tools/Agent/code-rules-check.ps1` (`CODE_RULES=PASSED`) and `Tools/Agent/doc-finish-check.ps1 -TaskId "AUDIO-04"`. In-editor listening (PIE) was left to the owner.
