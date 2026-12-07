# COMBAT-01 | 2026-12-04 | Combat - Shared Party AP System & Legacy Cleanup

> Purpose: Completion log for `feat/battle-core-step3-4` (`19f4c6a`). | Parent: [history/README](../README.md) | Related: [Combat](../../design/Combat.md), [JRPG_Contract](../../JRPG_Contract.md)

### 2026-12-04: COMBAT-01 - Shared Party AP System

- Owner: `박석원` (Role A). Merged to `main` via `19f4c6a` (`84a38de`..`ab15c7e`).
- Replaced per-hero MP with shared party AP (starts at `1`, max `5`, reset per battle) emitting `Battle.ApChanged` (`SharedApPanel` / `SharedApPip1..5_On`).
- Removed Guard and Potion commands from active battle flow; Attack Perfect and Parry award `+1` AP.
- Verification scene: `HitoriProject/Content/Scenes/Test_A_Battle.scene`.
