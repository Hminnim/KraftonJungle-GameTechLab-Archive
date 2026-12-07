# Team Ownership & Cross-Role Contracts

> Purpose: Role boundaries, exclusive file ownership, and the 13 cross-role interfaces from Planning Doc Sections 16-18. | Parent: [INDEX](../INDEX.md) | Related: [Collaboration](../workflow/Collaboration.md)

## Role Matrix

| Role | Member | Scope | Owned Files |
|---|---|---|---|
| **A** | `박석원` | Combat rules, class skills, main state machine | `jrpg_main.lua`, `jrpg_battle.lua`, `jrpg_data_party.lua`, `jrpg_session.lua`, `jrpg_util.lua` |
| **B** | `김종곤` | Evolution system (incl. C++), reveal cinematics, battle camera, external assets | `Source/` (C++), `jrpg_evolution.lua`, `jrpg_evolution_director.lua`, `jrpg_evo_*.lua`, `jrpg_action.lua`, `jrpg_battle_actor.lua` |
| **C** | `고준원` | Stages 1-9 + Final scenes, persistence/checkpoints, enemy content, terrain | `jrpg_field.lua`, `jrpg_data_enemy.lua`, shared stage scenes (`HitoriProject/Content/Scenes/`) |
| **D** | `황성민` | Tiered UI, text/story, audio, combat presentation | `HitoriProject/Content/UI/JRPG/*.widget`, `HitoriProject/Content/UI/JRPG/Textures/*`, `HitoriProject/Content/Fonts/Galmuri11.*`, `jrpg_ui.lua`, `jrpg_text.lua`, `jrpg_fx.lua`, `jrpg_present.lua` |

## 13 Cross-Role Contracts (Section 18)

| # | Contract | Provider | Consumers |
|---|---|---|---|
| 1 | Evolution stage (`0..9`) definition, query, change event | B | All |
| 2 | Battle start / end payload (`StartBattle(encounterId)` -> result) | A <-> C | A, C |
| 3 | Cross-stage persistence & checkpoint key list | C | All |
| 4 | Enemy data & hit-timeline pattern schema | A | C |
| 5 | Judgment events (attack grade, dodge/parry ok/fail, hit, defeat, battle end) | A | B, D |
| 6 | UI component API (timing bar, dodge grid cells, judgment popup, overlays) | D | A |
| 7 | Asset folder, naming, and evolution-variant conventions | B | All |
| 8 | Dodge grid local axes (X forward, Y right, Z up, meters) | A | B, D |
| 9 | Action playback request (`attack`, `hit`, `dodge`, `jump`, `crouch`, `ko`) | B | A |
| 10 | Boss per-object exception registration API | B | C |
| 11 | Battle clock query (shared between judgment & presentation) | A | D |
| 12 | Script / scene / widget / C++ file ownership boundaries | All | All |
| 13 | Inter-module exported function list | A | All |
