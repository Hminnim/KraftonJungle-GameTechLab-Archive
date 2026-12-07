# COMBAT-02 | 2026-12-04 | Combat - Battle Clock, Judgment Windows, Lockout & Debug Tools

> Purpose: Completion log for `feat/battle-core-step3-4` (`19f4c6a`). | Parent: [history/README](../README.md) | Related: [Combat](../../design/Combat.md), [JRPG_Contract](../../JRPG_Contract.md)

### 2026-12-04: COMBAT-02 - Battle Clock, Millisecond Judgment & Combat Debug Hooks

- Owner: `박석원` (Role A). Merged to `main` via `19f4c6a` (`84a38de`, `c2b5af1`, `ab15c7e`).
- Added `HitoriProject/Content/Scripts/jrpg_battle_clock.lua` (`NowMs`, `Pause`, `SetManualPause`, `OffsetMs`, `IsInWindow` with `24ms` minimum floor, real-time `GetDeltaTime()` isolated from attack slowmo).
- Added `HitoriProject/Content/Scripts/jrpg_battle_judge.lua` with millisecond attack/defense judgment, `0.3s` spam lockout (`Battle.InputLocked`), same-frame parry priority, and timing-bar visual alignment (`c2b5af1`).
- Implemented combat debug controls in `jrpg_battle.lua` / `jrpg_main.lua`: `Battle.DebugForceWin()` and `Battle.ToggleDebugJudgeWindow()`.
- Verified: Isolated combat testing in `HitoriProject/Content/Scenes/Test_A_Battle.scene`; `code-rules-check.ps1 -All` passed (`0` violations).
- Not verified: Final balance lock across all 9 stages (`COMBAT-08`) and packaged build.
