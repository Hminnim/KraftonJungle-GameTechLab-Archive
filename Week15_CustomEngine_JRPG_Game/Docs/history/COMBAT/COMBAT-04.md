# COMBAT-04 | 2026-12-04 | Combat - Multi-Enemy Encounters & Mixed Speed Turn Order

> Purpose: Completion log for `feat/battle-core-step3-4` (`19f4c6a`). | Parent: [history/README](../README.md) | Related: [Combat](../../design/Combat.md), [JRPG_Contract](../../JRPG_Contract.md)

### 2026-12-04: COMBAT-04 - Multi-Enemy & Speed Turn Order

- Owner: `박석원` (Role A). Merged to `main` via `19f4c6a` (`84a38de`, `160ac72`).
- Implemented `1-3` enemy encounters (`ENCOUNTER_DB` + fallback `ENEMY_DB`), `Battle.SelectTarget(enemyIdx)`, `Battle.TargetChanged`, mixed ally/enemy speed-sorted turn queue (`TurnQueueBg1..6`), and `all_allies` party-wide attacks.
- Verified: Isolated combat testing in `HitoriProject/Content/Scenes/Test_A_Battle.scene`; `code-rules-check.ps1 -All` passed (`0` violations).
- Not verified: Integration with Stage 1-9 `ENCOUNTER_DB` roster (`STAGE-03`, `STAGE-04`, `STAGE-05`).
