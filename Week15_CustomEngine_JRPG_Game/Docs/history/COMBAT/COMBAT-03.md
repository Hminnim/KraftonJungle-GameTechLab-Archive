# COMBAT-03 | 2026-12-04 | Combat - Five-Cell Dodge Grid & E Parry Counter

> Purpose: Completion log for `feat/battle-core-step3-4` (`19f4c6a`). | Parent: [history/README](../README.md) | Related: [Combat](../../design/Combat.md), [JRPG_Contract](../../JRPG_Contract.md)

### 2026-12-04: COMBAT-03 - Dodge Grid & Parry Counterattack

- Owner: `박석원` (Role A). Merged to `main` via `19f4c6a` (`84a38de`, `160ac72`, `ab15c7e`).
- Replaced enemy-turn Space timing bar with 5-cell dodge grid (`SINGLE`, `HORIZONTAL`, `VERTICAL`, `ALL_CELLS`) and `E` parry counterattack.
- Connected 2D stage guard (`Battle.InputBlocked2D`) disabling `W/S` jump/crouch before 3D unlock; wired `Battle.DodgeWarn` and `Battle.DefenseJudge` events.
- Verified: Isolated combat testing in `HitoriProject/Content/Scenes/Test_A_Battle.scene`; `code-rules-check.ps1 -All` passed (`0` violations).
- Not verified: `jrpg_action.lua` visual dodge/jump/crouch movement hook (`COMBAT-05`) and full 9-stage playthrough.
