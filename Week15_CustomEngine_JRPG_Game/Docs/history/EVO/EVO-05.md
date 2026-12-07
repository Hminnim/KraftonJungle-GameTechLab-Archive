# EVO-05 | 2026-12-04 | Evolution - Screen Shatter Transition Effect

> Purpose: Completion log for `feature/evo-05`. | Parent: [history/README](../README.md) | Related: [Scripts](../../codemap/Scripts.md), [Scenes](../../codemap/Scenes.md)

### 2026-12-04: EVO-05 - Screen Shatter on Enemy Encounter

- Owner: `박석원`. Touches Role B engine files: `GameViewportClient.*`, `LuaBindingsInput.cpp`, and new `Render/PostProcess/ScreenShatterRenderer.*`, `ScreenShatter.hlsl`.
- Engine effect: copies the previously presented frame (game UI included), splits it into glass shards around an impact point, and drops them over the current frame. The scene can be switched in the same frame as the call. Runs on real time, so hitstop does not slow it.
- Lua API: `StartScreenShatter(x, y, crackTime, fallTime) -> bool` (defaults `0.5, 0.5, 0.4, 1.2`; screen ratio `0..1`, seconds), `StopScreenShatter()`, `IsScreenShattering() -> bool`.
- Game flow: `jrpg_main.lua` plays it in `Field.Flow.StartBattle` (enemy contact and the tutorial battle) with `0.35s` crack and `1.1s` fall, so shards clear before the `1.55s` battle intro ends. Boss retry from GameOver does not play it. Engine builds without the function skip the effect.
- Test scene: `Test_B_Shatter.scene` (`Test/test_screen_shatter.lua`).
- Verified: `HitoriGame` and `HitoriEditor` Debug x64 builds; effect over battle UI and during hitstop in `HitoriGame`; field contact with `Enemy_Goblin` in `evotest.scene` at evolution stage 9.
- Not verified: PIE, restarting or resizing the window during the effect, boss and tutorial encounters, evolution stages 0-8.
