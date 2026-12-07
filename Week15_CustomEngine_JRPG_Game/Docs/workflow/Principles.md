# Engineering & Implementation Principles

> Purpose: Confirmed architecture rules for Hitori Engine C++, Lua modules, UI widgets, timing, and fonts (from Planning Doc Section 15). | Parent: [INDEX](../INDEX.md) | Related: [Collaboration](Collaboration.md), [BuildCLI](BuildCLI.md)

## 1. Data & Scripting Boundaries

- **Lua Data Tables**: Hero stats, class skills, enemy rosters/patterns, judgment windows, AP costs, evolution tables, and score thresholds live in Lua data modules (`jrpg_data_party.lua`, `jrpg_data_enemy.lua`, `jrpg_text.lua`) so designers can tune values without rebuilding C++.
- **Coroutines for Flow**: Battle turn sequencing, multi-hit enemy timelines, and evolution reveal cinematics run as Lua coroutines (`StartCoroutine`, `wait`, `wait_frame`, `wait_until`).
- **C++ for Engine Capabilities**: Evolution rendering toggles, boss per-object overrides, camera mode switching, Lua `require`, and runtime UI property setters live in `Source/Runtime/` and are exposed to Lua via `sol2` (`Source/Runtime/Script/LuaBindings*.cpp`).
- **No Circular `require`**: Modules communicate upward through `jrpg_main.lua` or shared session/facade modules (`jrpg_session.lua`, `jrpg_present.lua`).
- **Keep Debug Shortcuts**: Preserve debug shortcuts (`F9` boss warp plus stage skip, evolution jump, instant win, judgment window display) in showcase builds for live presentation demos.

## 2. Coordinates, Timing & Combat Determinism

- **Coordinate System**: **Z-up**, unit **meters (`m`)**, character local **+X forward, +Y right, +Z up**. Dodge grid cells (left/right `1m`, jump `1m`, crouch half-height) are defined in the target character's local axes.
- **Battle Clock**: All attack/defense judgment windows use a dedicated battle clock that runs in real time, **pauses during hitstop and timestop**, and is **unaffected by attack timing-bar slow-motion**.
- **Minimum Window Floor**: Input is sampled per frame; no judgment window may be narrower than **`±24ms`** (~3 frames at 60 fps).
- **Timeline Drives Animation**: Combat hit timing is authoritative from enemy pattern data; animations sync to the data timeline so stages 1-5 (pre-animation) evaluate identically.

## 3. UI, Color & Font Atlas Rules

- **Widget Visibility Enum** (`Source/Runtime/UI/Widget.h`):
  - `0 = Visible` (drawn + clickable; required on `UButton` and its ancestor panels).
  - `1 = Hidden` (not drawn; `w.Visible = false`).
  - `2 = Collapsed` (excluded from layout).
  - `3 = HitTestInvisible` (drawn, click pass-through for HUD/overlays).
- **Single-Widget Evolution**: Use one `.widget` per screen and switch Tier 0 / Tier 1 / Tier 2 styles at runtime via `SetFontAll`, `SetTexture` (`""` renders a solid box), `SetColor`, `SetBackgroundColor`, and `Visible` toggles.
- **Color Reservation**: **Red is exclusively reserved for danger warnings (dodge grid attacked cells)**. Never assign red as a hero class color or generic UI accent.
- **Font Atlas Coverage**: `EngineResources/Fonts/Pretendard.json` and `HitoriProject/Content/Fonts/Galmuri11.json` are MTSDF atlases (`pxrange=4`, `size=32`, `yOrigin=bottom`). Characters absent from an atlas render invisibly. Never put emojis (`✨🛡👻⚡🔥`) or unsupported punctuation in UI/dialogue strings; verify with `Tools/Agent/code-rules-check.ps1`.
- **No Reference Assets**: Do not use reference game names, characters, UI textures (`T_E33_*` is forbidden; use `T_UI_*`), or copyrighted audio.
