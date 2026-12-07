# Project Milestone Status

> Purpose: High-level milestone gate snapshot (update at milestone gates only, never on routine task completions). | Parent: [INDEX](../INDEX.md) | Related: [Milestones](Milestones.md), [Team](Team.md)

## Current Phase: M2 Core Systems & Feature Implementation

- **M0 Prototype & Modularization**: Completed (`jrpg_game.lua` split into modules + engine Lua `require` merged on `main`).
- **M1 Core Foundations (Done)**:
  - Role A Battle Core (`COMBAT-01`..`04`, `COMBAT-06`, `COMBAT-07`): Shared AP, battle clock (`jrpg_battle_clock.lua`), ms judgment (`jrpg_battle_judge.lua`), 5-cell dodge grid + `E` parry, multi-enemy encounters, class skill reworks, and `jrpg_battle_present.lua` + `Docs/JRPG_Contract.md` merged on `main` (`19f4c6a`).
  - Role B Evolution Core (`EVO-01`): 9 evolution toggles + boss exceptions + action hooks merged on `main` (`PR #2`).
  - Role D UI / Story / FX / Presentation (`UI-01`, `UI-02`, `STORY-01`): C++ UI Lua bindings, `T_UI_*` rename, `Galmuri11` pixel font atlas, 11 `.widget` files, Tier 0/1/2 UI evolution, `jrpg_fx.lua`, `jrpg_present.lua`, and data-driven story scenes merged on `main` (`PR #3`-`#7`).
- **M2 In Progress / Next**:
  - Role A (`COMBAT-05`, `COMBAT-08`): Boss unlock/exception/tutorial wiring, evolution telegraph gimmicks, balance config lock, hero join hook, judgment debug overlay.
  - Role B (`EVO-02`..`04`): Pre-animation action tweens, 2D/3D battle cameras, 9 reveal cinematics, character/enemy visuals & external assets.
  - Role C (`STAGE-01`..`05`): Cross-stage persistence & snapshot checkpoints, stage template, 19-enemy database, Stages 1-9 + Final Boss scenes.
  - Role D (`UI-03`, `AUDIO-01`): Final Pause/Continue/Evolution/Battle wiring and placeholder sound replacement.
