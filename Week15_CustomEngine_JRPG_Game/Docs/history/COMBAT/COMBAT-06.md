# COMBAT-06 | 2026-12-04 | Combat - Barbarian Rhythm Combo & Archer Precision Shot

> Purpose: Completion log for `feat/battle-core-step3-4` (`19f4c6a`). | Parent: [history/README](../README.md) | Related: [Combat](../../design/Combat.md), [JRPG_Contract](../../JRPG_Contract.md)

### 2026-12-04: COMBAT-06 - Barbarian & Archer Skill Reworks

- Owner: `박석원` (Role A). Merged to `main` via `19f4c6a` (`84a38de`, `160ac72`, `ab15c7e`).
- Implemented Barbarian `광폭 연타` rhythm combo (`Present.OnRhythmBeat`/`OnRhythmEnd`) and Archer `정밀사격` hold-charge narrowing timing zone (`UI.RefreshArcherCharge`), including difficulty tuning in `ab15c7e`.
- Verified: Isolated combat testing in `HitoriProject/Content/Scenes/Test_A_Battle.scene`; `code-rules-check.ps1 -All` passed (`0` violations).
- Not verified: Final audio rhythm beat asset (`AUDIO-01`) and full balance pass (`COMBAT-08`).
