# Stages, Field, Persistence & Controls Design

> Purpose: Core loop, 9-stage structure, field rules, cross-stage persistence, snapshot checkpoints, controls, and non-goals (Sections 1, 2, 4, 8, 9, 14, 20). | Parent: [design/README](README.md)

## 1. Core Loop & Stage Structure

- **Target Playtime**: 30-40 minutes total (3-4 minutes per stage).
- **Stage Layout**: 9 stages + Final Boss hosted in a **Single-World Jungle Campus** `.scene` (`STAGE-08`, migrated from `codex/jungle-campus-survey`) containing both the playable campus field and the exterior `BattleArenaAnchor` (`STAGE-07`). Progression uses live `Evo.SetStage()` transitions (Primitive `_Shape`/`_Tex` for `Stage 0..3` -> Detailed Campus `_Mesh` for `Stage 4..9`, plus `jrpg_evo_*.lua` feature toggles and stage-scoped visibility/collision/trigger groups) so boss-defeat evolution cinematics play without `OpenLevel()` load-time breaks. *(Fallback: 2-scene hybrid splitting `Stage 1..4` Primitive and `Stage 5..9 + Final` Detailed Campus only if single-scene memory/load profiling exceeds acceptable limits.)*
- **Encounters per Stage**: 2-3 mob encounters (1-3 enemies each; 1 new mob type + reused earlier types) + 1 Boss (1 enemy). Defeated mobs stay removed.
- **Tutorials**: Play once on first encounter with a new mechanic (one-line prompt + slow-mo key cue; skipped on retry).
- **Field Rules**:
  - Stages 1-2 (2D): Orthographic top-down following player, fixed angle, mouse cursor visible.
  - Stages 3+ (3D): Spring-arm third-person, mouse rotation, cursor hidden.
  - Recovery Point: Jungle Signature Drink Vending Machine (`정글 시그니처 음료 자판기`) heals all 6 heroes to full (replaces Healing Fountain; treasure chests and save crystals are removed).
  - Stage Gates: Blocked until Boss N is defeated and Feature N unlocks the hidden path.

### Stage Themes (Provisional)

Decided in `Q-01` (2026-12-05). The themes are KRAFTON Jungle campus locations, used for `ZoneTitle` labels and stage props (Role C). They may be revised later.

| Stage | Theme | Scene location (story text) |
|---|---|---|
| 1 | `정글 앞마당` (Jungle front yard) | `정문 로터리` (main gate roundabout) |
| 2 | `주차장` (Parking lot) | `본관 옆길` (road along the main building) |
| 3 | `1층 식당` (1F cafeteria) | `기숙사 정원` (dorm garden) |
| 4 | `1층 강당` (1F auditorium) | `본관 1층 로비` (main building 1F lobby pilotis) |
| 5 | `2층 엘리베이터 앞` (2F elevator lobby) | `지하 중정` (sunken courtyard, about -3.5 m) |
| 6 | `2층 206호` (Room 206) | `B1 공용 식당` (B1 public cafeteria, about -5.2 m) |
| 7 | `3층 엘리베이터 앞` (3F elevator lobby) | `본관 뒤 주차구역` (parking area behind the main building) |
| 8 | `3층 306호` (Room 306) | `정문 위 상층` (upper level above the main gate, about +7.1 m) |
| 9 | `3층 307호` (Room 307, final boss `수료 심사`) | `농구장` (basketball court) |

Story text follows where the `Enc_s<N>_*` markers actually stand in `JRPG_JungleCampus.scene` (decided in `STORY-05`, 2026-12-07), not the Q-01 theme column. The Q-01 themes describe rooms the campus scene does not contain. Stage 1 runs at evolution 0, so a stage's story describes the features still missing there. The final boss has no field marker yet (`Enc_final_boss` is not placed).

## 2. State Persistence & Snapshot Checkpoints

No disk save/load. "Continue" (`이어하기`) works until the application closes.
Within a stage, Lua session state suffices; across stage level loads, persist via `SetGameValue` / `GetGameValue`:
- `Evo.Stage` (`0..9`)
- `Field.Level`, `Field.Return`
- `Party.Joined.<class>`, `Party.Active`, `Party.HP.<class>`
- `Enemy.Defeated.<ID>`
- `Battle.Encounter`
- `Tutorial.Seen.<ID>`
- `Score.*` (parries, dodges, damage taken, elapsed time)
- `Checkpoint.*` (automatic pre-battle snapshot of all keys above; restored on retry or Title Continue). AP is not persisted.

## 3. Controls (Section 14)

| Context | Key | Action |
|---|---|---|
| Field | `WASD` | Move |
| Field (3D+) | Mouse Move | Rotate camera |
| Field | `F` | Interact (boss dialogue, vending machine) |
| Field | `1/2/3`, `Q` | Select party slot, swap with reserve |
| Battle Menu | Left Click | Select command / enemy target |
| Player Turn | `1 / 2 / 3 / 5 (Q)` | Attack / Skill / Priest 2nd Skill / Swap |
| Player Turn | `Space` (or Click) | Attack timing (incl. Archer hold charge) |
| Mage Skill | `W/A/S/D` | 10-key sequence input |
| Enemy Turn | `A / D` | Left / Right dodge |
| Enemy Turn (3D+) | `W / S` | Jump / Crouch dodge |
| Enemy Turn | `E` | Parry |
| Dialogue / Cutscene | `Space` / `Enter` / `Tab` | Advance / Skip |
| Global | `F1` / `H`, `Esc` | Help / Pause |
| Debug | `F9` + extra debug keys | Boss warp, evolution skip, stage jump, instant win, judgment window overlay |

## 4. Non-Goals (Section 20)

Explicitly out of scope: items, inventory, shops, equipment, level-ups, file save/load, branching dialogue, multiple endings, cars/vehicles, fleeing, ambush/preemptive strikes, in-battle resurrection, key rebinding. (A minimal settings menu for volume and mouse sensitivity is in scope since UI-13; see [Decisions-Resolved](../plan/Decisions-Resolved.md).)

## 5. Story Trigger Keys & Ending Graduation Sequence

All story beats live in `HitoriProject/Content/Scripts/jrpg_text.lua` (`STORY` table, `ENDING_GRADUATION_BEATS`) and play once per run via `jrpg_present.lua` (`Present.PlayStory` / `Present.QueueStory`, skippable with `Tab`).

| Key Pattern | Trigger Point | Caller |
|---|---|---|
| `evolve_1`..`evolve_9` | Immediately after Evolution Stage `1..9` unlock | Automatic (`Evo.OnChanged` in `jrpg_present.lua`) |
| `stage_1`..`stage_9`, `stage_final` | Entering Stage `1..9` or Final Boss field | Role C (`Present.OnFieldEnter(stageId)`) |
| `battle_s1_boss`..`battle_s9_boss`, `battle_final_boss` | Boss encounter start | Role A / C (`Present.OnBattleStart({ isBoss = true, storyKey = encounterId })`) |
| `join_seunghyun`, `join_jeonghwan` | Coach ally join event | Role A / C (`Present.OnHeroJoined(heroId)`) |
| `ending_graduation` | Graduation ceremony speech after Final Boss (`수료 심사`) defeat | Role A / B / D (`Present.PlayStory("ending_graduation", ...)`) |

### Ending Graduation Ceremony Sequence (`ENDING_GRADUATION_BEATS`)

Target flow coordinated across Roles B (camera/reveal), C (Final Boss arena staging), and D (`STORY-02` final wiring):

1. `panorama` (`4.0s`): Wide pan across the completed Stage 9 / Final arena showcasing terrain, lighting, shadows, and particles.
2. `ceremony_victory` (`ENDING_DIALOGUE`): Medium group shot of all 6 heroes (4 Team 7 members + 2 coaches) celebrating Final Boss defeat.
3. `ceremony_speech` (`ending_graduation`): Close-up on the 2 coaches delivering graduation remarks, pulling back to a full-party celebration shot.
4. `staff_roll` (`STAFF_ROLL_PAGES`): Slow orbit over the completed world behind sequential `JRPG_Credits.widget` pages.
5. `final_result`: Transition to `JRPG_Result.widget` displaying run score breakdown and rank (`S`/`A`/`B`/`C`).
