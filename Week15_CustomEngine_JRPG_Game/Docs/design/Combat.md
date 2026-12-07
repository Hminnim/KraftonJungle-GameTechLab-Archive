# Combat & Class Design

> Purpose: Confirmed rules for party roster, turn order, shared AP, battle clock, dodge grid, class skills, enemies, HP/KO, and scoring (Sections 5, 6, 7, 10). | Parent: [design/README](README.md)

## 1. Party Roster, Join Timing & Swap Rules

6 heroes total; 3 active in battle, remaining joined heroes in reserve.

| Class | Character | Role | HP | ATK | SPD | Range | Join Timing |
|---|---|---|---|---|---|---|---|
| Barbarian | `고준원` | Physical DPS | 145 | 25 | 11 | Melee | Start (Active) |
| Dodge Tank | `황성민` | Tank | 185 | 19 | 10 | Melee | Start (Active) |
| Archer | `김종곤` | Ranged DPS | 110 | 22 | 15 | Ranged | Start (Active) |
| Mage | `박석원` | Magic DPS | 105 | 22 | 12 | Ranged | Start (Reserve) |
| Priest | `백승현 코치님` | Support | 125 | 16 | 13 | Ranged | After Stage 3 Boss |
| Paladin | `임정환 코치님` | Support | 115 | 18 | 11 | Melee | After Stage 5 Boss |

- **Voluntary Swap (`5` / `Q`)**: Consumes current turn; incoming hero acts starting next round.
- **KO & Wipe Tag-In** (decided 2026-12-06): A single KO'd active hero stays down in its slot (no automatic replacement) until revived with an item. Only when all active heroes are KO'd do living, joined reserve heroes step in automatically (no turn consumed). Defeat if no reserve can step in.
- **Buff Persistence**: Personal buffs clear when swapped out; party-wide effects (`소프트 스킬`, enemy blind) persist.
- **Field Swap**: `1/2/3` + `Q` changes active formation carried into the next battle.
- **Defeat**: All active heroes KO with no living reserve to tag in. No fleeing.

## 2. Turn Order, Actions & Shared AP

- **Turn Order**: Each round sorts all living active allies (up to 3) + all enemies (1-3) by `SPD` descending; ties favor allies, then lower slot index. Displayed in the top-left turn queue (**7 slots**, decided 2026-12-06): slot 1 is the unit acting now, followed by the rest of this round in its fixed order, then predicted next rounds (all living units re-sorted by their current `SPD`, same tie rule) repeated until the 7 slots are full, so a unit can appear more than once. A unit that finishes its turn leaves the top and reappears at its predicted next-round position; KO units are removed. Acting units are not dimmed or marked done.
- **Actions**: `[1]` Attack (pick target -> ~1s timing bar -> `Space`), `[2]` Class Skill (consumes AP), `[3]` Priest 2nd Skill, `[5 / Q]` Swap. Melee moves to target and returns; ranged attacks in place.
- **Per-Hero AP** (COMBAT-09; turn gain added 2026-12-07): each hero has their own AP, starting at **2** every battle (not carried across battles), max **9** (`AP_CONFIG` in `jrpg_data_party.lua`). A hero gains `+1` at the start of each of their own turns (`turnStartGain`, once per turn) and `+1` for a basic attack regardless of grade (`basicAttackGain`). Parry gives `+1`, and a preemptive strike gives every ally `+1`. No per-hero MP and no Guard command.

## 3. Battle Clock & Judgment Table

- Battle clock runs in real time, **pauses during hitstop and timestop**, and ignores attack-bar slow-motion. No slow-motion during enemy attacks (timestop on defense success only). Minimum window `±24ms`.
- **Spam Lockout**: Pressing dodge/parry outside the window locks defense input for `0.3s`.
- **Same-Frame Priority**: Parry (`E`) overrides Dodge (`A/D/W/S`).
- **Follow-up Input Gap**: When a skill chains into a second input UI (Barbarian first hit -> rhythm diamond, command menu -> Mage casting panel, Archer charge -> aim diamond), the next UI appears `0.2s` after the previous UI is gone (the judged diamond fades for `0.36s` first). Input and the skill timer/beat clock wait during the gap. Only the diamond ring is shown; the legacy timing bar appears only with the debug judgment window.
- **Window Multipliers** (multiplicative): Tank dodge `x1.5`, Priest Soft Skill `x1.3`, Paladin Light blind `x1.2`.

| Result | Input | Base Window | Outcome |
|---|---|---|---|
| Attack Perfect | `Space` | `±50ms` | Damage `x1.5`, `AP +1`, hitstop |
| Attack Good | `Space` | `±120ms` | Damage `x1.2` |
| Attack Miss | `Space` / none | Outside Good | Damage `x1.0` |
| Dodge | `A/D/W/S` | `±150ms` + valid direction | Negate damage |
| Parry | `E` | `±70ms` (any direction) | Negate damage, counter (`ATK x0.5`), `AP +1` |

## 4. Five-Cell Dodge Grid

5 cells around target in local axes (`1m` left/right, `1m` jump height, crouch half height; dodge move `0.15s`, return to center `0.2s` after each hit):
- **Single-cell** (Center): any dodge or parry.
- **Horizontal Slash** (Left/Center/Right): Jump/Crouch (`W/S`) or parry (`E`). In 2D stages (1-2), `W/S` is disabled so Stage 2 Boss horizontal slashes require parry.
- **Vertical Slam** (Up/Center/Down): Left/Right (`A/D`) or parry (`E`).
- **All-Cell** (all 5): Parry (`E`) only.
- Attacked cells highlight in **red** at least `0.5s` before hit; multi-hit gap at least `0.35s`.

## 5. Class Passives & Skills

- **Barbarian**: Passive `벼랑 끝` (HP `<= 50%`: ATK/SPD `+20%`, HP `<= 25%`: `+40%`). Skill `광폭 연타` (AP 2): normal first hit, then up to 5 extra beats every `0.4s` (`±80ms`, `ATK x0.6` each); stops on first miss. Visual beat pre-Audio, sound beat post-Audio.
- **Dodge Tank**: Passive `철벽` (high HP, dodge window `x1.5`). Skill `L을 가져가~` (AP 1): 2-round taunt forcing all enemies onto Tank.
- **Archer**: Skill `정밀사격` (AP 2): hold `Space` to charge (`0s -> 100% ±120ms x2.0`, `0.5s -> 60% ±72ms x2.5`, `1.0s -> 35% ±42ms x3.5`, `1.5s -> 20% ±24ms x5.0`), release to start needle, press `Space` again; miss = `0` damage.
- **Mage**: Skill `주문 캐스팅` (AP 3): 10 random `W/A/S/D` keys in `3.0s`; each correct key adds `ATK x0.4`; wrong key stalls time without advancing.
- **Priest**: `[2]` `소프트 스킬` (AP 2): 2-round party judgment window `x1.3`. `[3]` `상점 제출하세요` (AP 3): heals all **living** allies for `40%` max HP (no revive).
- **Paladin**: Skill `강화` (AP 2): 2-round buff on 1 ally stacking unlocked features: **3D** (attacks hit all enemies at `x0.6`), **Skeletal+Anim** (extra basic attack on same turn with re-judgment), **Light** (blinds all enemies 2 rounds -> party defense window `x1.2`), **Particles** (buffed ally damage `x1.3`).

## 6. Damage, HP Persistence, Enemies & Score

- **Damage**: `ATK * JudgmentMult * BuffMult` (no defense stat). Parry counter = `ATK * 0.5` (each active hero counters on party-wide parry). Show floating damage numbers.
- **HP Persistence**: Carries across battles; KO'd allies revive at `1 HP` after battle; Boss defeat (evolution) or Vending Machine fully heals all 6 heroes.
- **Enemy Baselines** (+10% per stage): Mobs `HP 130-300`, `DMG 14-30`, `SPD 8-14`; Bosses `HP 450-800`, `DMG 30-45`, `SPD 10-14`; Final Boss `HP 1000-1300`, `DMG 40-55`, `SPD 12`. 9 mob types + 9 bosses + 1 final boss = 19 enemy definitions.
- **Score & Rank**: `Parry * 3 + Dodge * 1 - floor(DamageTaken / 10)` -> S/A/B/C rank (clear time shown separately). Retry reverts battle score to checkpoint but does not revert elapsed time.
