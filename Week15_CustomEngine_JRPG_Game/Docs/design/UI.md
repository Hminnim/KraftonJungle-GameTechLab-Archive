# UI Art Direction & Screen Architecture

> Purpose: Confirmed visual system, screen-by-screen layout rules, motion guidelines, and engine constraints for the high-contrast diagonal/geometric JRPG UI overhaul. | Parent: [design/README](README.md) | Related: [Evolution](Evolution.md), [Combat](Combat.md), [Principles](../workflow/Principles.md), [UIAndAssets](../codemap/UIAndAssets.md)

## 1. Visual Identity & Core Pillars

The UI targets a high-contrast, painterly-geometric turn-based RPG presentation characterized by asymmetric diagonal silhouettes, generous negative space, crisp typographic hierarchy, and immediate keyboard/mouse readability without copying reference game assets or names.

- **Asymmetry & Geometric Motifs**: Replace heavy opaque rectangular boxes with angled/diagonal cuts, hairline borders (`1-2px`), diamond markers (AP pips, active turn indicator, rank crests), and directional dark-slate alpha gradients.
- **Negative Space First**: Keep the center viewport open so 3D characters, telegraph animations, and the 5-cell dodge grid remain unobstructed. Anchor HUD groups tightly to screen corners and edges.
- **Color Palette**:
  - Base scrim: Deep ink / midnight slate (`#0B0E14` to `#141923` with `0.65-0.88` alpha gradients).
  - Primary accent: Warm antique gold / champagne (`#D8B979`, `#F2DFB0`) for active focus, hairline dividers, and keycap frames.
  - Command menu exception (`UI-12`): the character-side `CommandPanel` uses a green-and-black brush accent (green keycap chips and hover tint) instead of gold; all other HUD groups keep the gold accent.
  - Primary text: Soft ivory (`#F4EFE6`); secondary/muted text: Cool mist gray (`#9AA4B2`).
  - Class identity accents: Follow [Evolution.md](Evolution.md) Section 3 (`Orange`, `Blue`, `Green`, `Purple`, `White`, `Yellow`).
  - **Hard Constraint — Red Reservation**: Red is strictly reserved for danger warnings (attacked cells in the 5-cell dodge grid and critical danger telegraphs). Never use red for hero accents, HP bars, or generic button hover states. This includes the `UI-12` overhead HP bars: remaining HP uses the faction color (hero class color for allies, neutral `M.ENEMY_COLOR` for enemies) and the damage drain trail uses bright gold (decided 2026-12-05).
- **Typography**:
  - Maintain strict hierarchy: Display/Rank/Damage (`40-72pt`) > Section Headers & Active Turn (`22-28pt`) > Command Labels & Dialogue (`18-22pt`) > Micro Labels & Keycaps (`12-15pt`).
  - All visible text must use only glyphs present in `HitoriProject/Content/Fonts/Galmuri11.json` (Tier 0/1) and `EngineResources/Fonts/Pretendard.json` (Tier 2).

## 2. Three-Tier UI Evolution Alignment

Every screen retains a single `.widget` file (`Single-Widget Evolution` rule in [Principles.md](../workflow/Principles.md)) and transitions cleanly across tiers via `UI.ApplyUIEvolution(stage)`:

| Tier | Stages | Visual Expression |
|---|---|---|
| **Tier 0** | `Evo.Stage == 0` | Solid flat monochrome boxes (`TexturePath = ""`), `Galmuri11` pixel font, class-color squares instead of portraits, zero decorative crests, muted UI SFX. |
| **Tier 1** | `Evo.Stage 1..4` | Basic framed `T_UI_*` panels, portraits and gauges enabled, `Galmuri11` retained, UI click/focus/turn SFX active from Stage 3+. |
| **Tier 2** | `Evo.Stage 5..9` | `Pretendard` high-res typography, full diagonal/diamond `T_UI_*` texture kit, hairline gold frames, active-turn elevation, crests, and full motion feedback. |

## 3. Screen-by-Screen Layout Specification

### 3.1 Battle HUD (`JRPG_Battle.widget`)

- **Top-Left — Vertical Turn Timeline**:
  - Vertical stack of 7 portrait cards (`TurnQueueBg/Portrait/Txt/Active<1..7>`), top card = current turn, using diagonal pill textures (`T_UI_TurnPillBg` / `T_UI_TurnPillActive`). Each card shows the hero portrait (`T_Portrait_<heroId>`) and name; enemies show a name card in neutral `M.ENEMY_COLOR` (red stays reserved for danger), or a portrait if their `ENEMY_DB` entry sets `portrait`.
  - Active (top) card is larger with a gold frame (`TurnQueueFrame`, `T_UI_PartyCardActive`) and a bobbing marker (`TurnQueueArrow`); queued cards step down in width, step left, and fade in opacity. Every card has a class-color vertical strip.
  - Motion (decided 2026-12-06): when the turn passes, cards slide up from their previous slot, the finished card slides out to the left and fades (`TurnQueueGhost*`), and a re-sorted card moves from its old slot to its new one; new cards fade in from below. First display staggers in from the left.
- **Top-Center — Slim Enemy / Boss Header**:
  - Single Boss mode: Ultra-slim full-width HP bar (`T_UI_BossBarFrame`) with serif-feel/clean uppercase title above and numeric HP / phase tag right-aligned.
  - Multi-Enemy mode (`MultiEnemyPanel`): Compact horizontal strip of slim cards with clear active-target diamond marker.
- **Bottom-Right — Party Status Cards** (moved from bottom-left in `UI-09`):
  - 3-slot horizontal row of translucent dark-gradient cards (`T_UI_PartyCardBg` / `T_UI_PartyCardActive`).
  - **Active Actor Hierarchy**: Currently acting hero's card shifts upward (or displays an elevated gold frame + higher opacity), while inactive teammates dim slightly (`Opacity ~0.78`).
  - Each card shows portrait crop, class color strip, slim HP gauge, and status tag.
  - Shared AP (`SharedApPanel`): Positioned directly beside/above the active card with a central diamond numeral (`T_UI_ApDiamond`) and 5 diamond pips (`T_UI_ApPipOn` / `T_UI_ApPipOff`).
- **Character-Side Command Menu** (`UI-12`):
  - Diagonal/stepped vertical stack of primary actions (Attack, Skill, Guard/Swap, Item) in `CommandPanel`, which follows the active hero each frame: placed to the hero's right (the `EVO-02` shoulder-view open space), flipped to the left when there is no room, and clamped so it never covers the bottom-right party HUD (`M.COMMAND_FOLLOW`, `M.HUD_SAFE` in `jrpg_ui.lua`).
  - Each action row pairs a slanted green-and-black brush plate (`T_UI_CmdBrushPlate`) with a green keycap chip, an explicit keycap badge (`[1]`-`[4]` or `[Q]/[W]/[E]/[R]` per final keymap), and high-contrast label; a black brush swash with green splatter (`CmdBrushSwash` / `T_UI_CmdBrushSwash`) sits behind the stack. Tier 0 keeps flat solid plates and hides the swash; the brush textures apply from Tier 1 (texture unlock).
- **Overhead HP Bars & Damage Numbers** (`UI-12`):
  - Every living ally and enemy shows a slim world-anchored HP plate (`Overhead_<Ally|Enemy><N>`: bar + remaining HP number) above its head, in both the 2D side view (Stages 0-1) and 3D battles. The bottom party HUD stays unchanged.
  - Hits keep a bright gold trail that holds briefly and drains to the new value; `DamageNum_*` pops above the same plate and follows the unit.
  - Selecting Skill or Swap expands a clean secondary panel with AP cost diamonds and brief 1-line description without covering the active character.
- **Center / Contextual Overlays**:
  - Timing bar (`TimingPanel`) and QTE prompts (`QtePanel`) float near the action focus with thin high-contrast markers and zero heavy background boxes.
  - Judgment popups (`JudgePopupText`: `PERFECT`, `GOOD`, `PARRY`, `DODGE`) and damage numbers (`DamageNum_*`) use bold display sizing with rapid pop-in and smooth fade-out.
  - 5-cell Dodge Grid (`DodgeGridPanel`) retains strict red danger indicators and unobstructed center readability.
  - Defense success burst (decided 2026-12-06): on `DODGE` / `PARRY`, two copies of the timing ring and a core flash (`DefenseBurstRing1/2`, `DefenseBurstCore`, root canvas at the grid position because the grid hides on judgment) expand from the hit-moment ring size and fade out over `~0.5s`, tinted with the judge popup color (dodge cyan, parry gold). Timing table `M.DEFENSE_BURST` in `jrpg_ui.lua`, triggered from `Present.OnDefenseJudge`.
  - Attack success burst (decided 2026-12-06): on an attack `PERFECT` / `GOOD` judged by input (`Battle.AttackJudge` with `offsetMs`), the same burst plays at the judge spot, tinted with the judge popup color (perfect gold, good blue): centered on the diamond ring (`DiamondTimingPanel` position, ring scale `240px`) while the diamond is up, or on the horizontal bar needle (scale `0.42`) for Snipe. `MISS` plays nothing. Entry `UI.PlayAttackBurst(grade, onBar)`; state and constants live in the `TimingBurst` table in `jrpg_ui.lua` because that file is at Lua's 200-local limit for its main chunk.

### 3.2 Title & Boot (`JRPG_Title.widget`, `JRPG_Boot.widget`)

- **Title**: Asymmetric left-aligned editorial menu stack over the live 3D/artwork backdrop, separated from the right side by generous negative space. Hairline gold divider beneath the title mark, angled hover highlight on menu items, compact best-score badge in the lower-left corner.
- **Boot**: Minimal centered typography with hairline progress/skip footer, zero boxed cards.

### 3.3 Field HUD (`JRPG_FieldHUD.widget`)

- **Top-Left**: Zone title in display font over a thin gold underline, with 1-line current objective directly underneath.
- **Top-Right**: Minimal inline status strip (Evolution stage count, run timer, checkpoint indicator) on a subtle translucent gradient.
- **Bottom-Left**: Compact 3-hero HP bar strip matching the battle card color language (collapsible/low-opacity during exploration).
- **Toast (`ToastPanel`)**: Slim top-center banner with hairline top/bottom strokes and fade-in/out.

### 3.4 Dialogue, Result & System Overlays

- **Dialogue (`JRPG_Dialogue.widget`)**: Full-width lower gradient scrim (no hard rectangular box), gold speaker plate above a hairline rule, 2 clean dialogue lines, right-aligned keycap prompts (`[Space]`, `[Esc]`).
- **Result (`JRPG_Result.widget`)**: Asymmetric two-column layout — left column displays itemized battle/run metrics (`StatTime`, `StatParry`, `StatDodge`, `StatDamage`, `StatPerfect`, `TotalScore`) with hairline row separators; right column showcases a large diamond-framed `RankLetter` and `RankTitle`.
- **Pause, GameOver, Help, Credits, Notice**: Shared dark-slate full-screen scrim (`Opacity ~0.75`), centered or left-weighted frameless typographic cards with hairline gold accents and consistent keycap navigation footers.

## 4. Motion, Feedback & Engine Support

- **Immediate Lua-Side Feedback (No C++ Changes Required)**:
  - Hover/focus opacity and color transitions (`Opacity`, `SetColor`, `SetBackgroundColor`).
  - Active/inactive texture swapping (`SetTexture`) for cards, turn pills, and AP pips.
  - Timed alpha fade curves for judgment popups, damage numbers, notices, and toasts in `jrpg_ui.lua`.
- **Extended C++ UI Motion Bindings (Tracked in `UI-09`)**:
  - Expose runtime offset/anchor or render-transform setters (`SetOffsets`, `SetAnchors`, or `SetRenderOffset` / `SetRenderScale`) in `Source/Runtime/UI/Widget.h` and `Source/Runtime/Script/LuaBindings.cpp`.
  - Enables signature kinetic polish: brush-stroke command draw-in on turn start (decided 2026-12-06: each `RibbonBg_*` stroke paints left-to-right with its left edge pinned, rows staggered `0.06s`, labels fade in behind the stroke, and `CmdBrushSwash` spreads in diagonally; the command key sits in a keycap box `KeyCap_<Row>` / `KeyCapTxt_<Row>` (`T_UI_KeycapFrame`) that stamps in with a small pop instead of a `[1]` text prefix: `SetCommandLabel` splits `"[key]  label"` strings. Rows use a slanted brush stroke (`T_UI_CmdBrushPlateSlant`, drawn `16px` below the button so horizontal labels stay inside the stroke; Tier 0 flat boxes stay button-height) since the UI has no rotation; labels and keycaps stay horizontal. Visible rows are re-spaced evenly after every refresh (`CmdLayout.ArrangeRows`: up to 4 rows step `0.20`, 5 rows step `0.18` from `0.20` so slanted strokes do not pile up), long labels shrink to fit the stroke (`CmdLayout.FitLabel`, minimum `12pt`), and the flat button hover/press tint is off on Tier 1+ because it cannot follow the slant. Choosing a command (`Battle.TriggerCommand` -> `UI.PlayCommandInk`) bursts an ink splash (`CmdInkSplash`, `T_UI_CmdInkSplash`, root canvas `ZOrder 3` just behind `CommandPanel`) from that row in `0.16s`, fading over `0.34s`, and pops the row keycap; constants `CMD_*` in `jrpg_ui.lua`), active party card vertical lift, floating damage rise, and delayed HP chip-damage bar drain.

## 5. Asset & Rule Compliance Checklist

- All UI textures live under `HitoriProject/Content/UI/JRPG/Textures/` with `T_UI_*` prefix (`T_E33_*` or reference game names are forbidden).
- Preserve all existing `WidgetName` contracts referenced by `jrpg_ui.lua`, `jrpg_main.lua`, and `jrpg_present.lua` (see [UIAndAssets.md](../codemap/UIAndAssets.md)).
- Validate every widget/script change with `Tools/Agent/code-rules-check.ps1` (widget JSON schema, `Galmuri11` glyph coverage, legacy string ban, ownership).
