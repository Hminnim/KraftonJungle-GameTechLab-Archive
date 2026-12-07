# AUDIO-02 | 2026-12-04 | AUDIO - Audio Spec Sheet, Boss 3 Exception Key Separation and Scene BGM Actor Guide

> Purpose: Completion log for `AUDIO-02` (`feature/audio-02`). | Parent: [history/README](../README.md) | Related: [Audio](../../design/Audio.md), [Evolution](../../design/Evolution.md)

### 2026-12-04: AUDIO-02 - Audio Spec Sheet, Boss 3 Exception Key Separation and Scene BGM Actor Guide

- Owner: `황성민` (Role D). Branch: `feature/audio-02`.
- Generated 3 dedicated original WAV assets under `HitoriProject/Content/Sounds/Boss3/` (`SFX_Boss3_Telegraph.wav`, `SFX_Boss3_Hit.wav`, `SFX_Boss3_Roar.wav`) isolated from all shared SFX paths.
- `HitoriProject/Content/Scripts/jrpg_fx.lua`: Added `boss3_telegraph`, `boss3_hit`, `boss3_roar` (`boss3Only = true`), `FX.BOSS3_KEYS`, `SharedSoundPaths` path-leak guard inside `AllowBoss3Entry` / `FX.AllowBoss3Sounds` / `FX.PlaySfx`, plus `FX.AllowDefaultBoss3Sounds()` and `FX.ClearBoss3Sounds()`.
- Created `Docs/design/Audio.md` (linked from `Docs/design/README.md` and `Docs/INDEX.md`) documenting the 4-track BGM spec, 23-key SFX cue table, free-license sourcing boundaries, Boss 3 path-isolation rules, and the Role C (`STAGE-02`) scene BGM actor setup guide (`BGM_Field`, `BGM_Battle`, `BGM_Boss`, `BGM_Ending`, `bAutoPlay = false`, `bLooping = true`).
- Verified with `Tools/Agent/code-rules-check.ps1` (`CODE_RULES=PASSED`, 0 violations) and `Tools/Agent/doc-finish-check.ps1 -TaskId "AUDIO-02"`.
