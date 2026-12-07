# COMBAT-05 | 2026-12-04 | Combat - Evolution Telegraph Gimmicks, Tutorial Hook & Boss Unlock Wiring

> Purpose: Completion log for `feature/combat-05`. | Parent: [history/README](../README.md) | Related: [Combat](../../design/Combat.md), [Evolution](../../design/Evolution.md), [JRPG_Contract](../../JRPG_Contract.md)

### 2026-12-04: COMBAT-05 - Evolution Combat Wiring

- Owner: `박석원` (Role A). Commits `528b199`, `41d4259`, `715d3d5`, `65100a8`.
- Boss unlock: after a victory returns to the field, `jrpg_main.lua` raises the evolution stage to the one named by the enemy's `unlockFeature`. It sets that stage instead of calling `Evo.Advance()`, so beating the same boss again does not advance twice. `final_boss` goes to the ending and never advances.
- Boss exception: battle start applies each enemy's `bossException` to its own battle actor through `Evo.SetAlwaysOn` (`particle` also covers `BattleVFX_Enemy`). The next battle start clears the previous set because battle actors are shared.
- Tutorial: `tutorialId` (a `TUTORIAL_LINES` key) shows one line at battle start, once per mechanic. `Tutorial.Seen.<ID>` persists across retries and level loads; a new game resets it.
- Gimmicks: fire/electric rules and telegraph labels now require the matching feature or boss exception. Enemy motion, audio cue and dazzle flash follow the battle clock, so short multi-hit gaps no longer delay them. Fire prompts list only safe keys.
- Verified: scripted Lua runs of the battle and main modules with stubbed engine functions (not in the repository): stages 1-9 unlock, defeat and rematch, exception set/clear, tutorial once per mechanic, element rules, motion continuity at `350-900ms` gaps, boot-to-ending flow. `code-rules-check.ps1` passed (`0` violations).
- Not verified: Hitori Editor / PIE run and packaged build. Visual boss exceptions need a scene with both `EvoDirector` and battle actors.
- Remaining content: enemy `unlockFeature` / `bossException` / `tutorialId` data (`STAGE-03`), scaling ground shadow for drop attacks (Role B), pattern and weapon telegraph assets (Roles B/C).
