# COMBAT-08 | 2026-12-04 | Combat - Balance Config Lock, Hitstop Sync, Action Wiring & Hero Join Hook

> Purpose: Completion log for `feature/combat-08`. | Parent: [history/README](../README.md) | Related: [Combat](../../design/Combat.md), [Evolution](../../design/Evolution.md), [JRPG_Contract](../../JRPG_Contract.md)

### 2026-12-04: COMBAT-08 - Action Wiring, Balance Lock & Hero Join Hook

- Owner: `박석원` (Role A).
- Action wiring (Contract #9): `jrpg_battle.lua` now requires `jrpg_action.lua` and routes combat actions (`Attack`, `Skill`, `Shoot`, `Support`, `Hit`, `Dodge`/`Jump`/`Crouch` + `Recenter`, `Death`/`Revive`, `Cast`, `Guard`, `Run`, `Land`, `Victory`) through `Action.PlayAction`, with `Action.Reset` / `Action.SetHome` on battle start, enemy sync, and battle exit. Removed duplicate manual `StartHitStop` calls in attack timing so `FX.SetAttackTimingSlowMo` owns timing slow-mo cleanly.
- Balance config lock: locked the 8 undecided combat tuning items in `jrpg_data_party.lua` (`JUDGE_CONFIG`, `SKILL_CONFIG`) and `jrpg_battle_judge.lua` (`DEFAULT_CONFIG`): `clampWindowToHalfInterval = true`, `confirmDamageAtWindowClose = true`, `parryAoeApPerInput = true`, `abortOnEnemyDeath = true`, `abortOnTargetDeath = true`, `skillPerfectGrantsAp = false`, Paladin buff `aoePrimaryMult = 1.0` / `aoeSplashMult = 0.6`, Mage `apCost = 2` (single-target `isAoe = false`), and `tauntRounds = 2`.
- Hitstop/timestop sync: synchronized `JUDGE_CONFIG` and `DEFAULT_CONFIG` durations with `jrpg_fx.lua` (Role D): `dodgeTimestopMs = 140`, `parryTimestopMs = 220`, `perfectHitstopMs = 120`, `goodHitstopMs = 60`.
- Hero join hook: wired `S.EvoBridge.OnHeroJoined = Present.OnHeroJoined` in `jrpg_main.lua`, and added one-shot join notifications in `jrpg_session.lua` (`SetEvoStage` / `JoinHero`) so Priest (`seunghyun`, Stage 3) and Paladin (`jeonghwan`, Stage 5) trigger `Present.OnHeroJoined` once when unlocked.
- Verified: static Lua syntax/balance/cycle check passed across all modified modules; `Tools/Agent/code-rules-check.ps1` passed (`CODE_RULES=PASSED`, `VIOLATIONS=0`, `OWNERSHIP_NOTES=0`); `Tools/Agent/doc-finish-check.ps1` passed.
- Not verified: Hitori Editor / PIE playtest run.
