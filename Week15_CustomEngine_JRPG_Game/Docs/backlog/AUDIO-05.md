---
id: AUDIO-05
title: Three-Tier Audio Evolution (8-bit Chiptune to Full Arrangement)
status: Waiting
assignee: Unassigned
branch:
area: AUDIO
depends_on: []
created: 2026-12-06
---

# AUDIO-05 - Three-Tier Audio Evolution (8-bit Chiptune to Full Arrangement)

## Scope & Completion Criteria

Implement 3-tier audio evolution so both BGM (5 tracks) and standard SFX (21 cues) progress from 8-bit chiptune upon Stage 3 Audio unlock to completed full-fidelity music and sound by Stage 9 / Final Boss & Ending, per [Audio](../design/Audio.md#6-three-tier-audio-evolution-audio-05) and [Evolution](../design/Evolution.md).

### Tier Mapping

- **Tier 0 (`Evo.Stage 0..2`)**: Muted via `SetAudioGate(0)` (unchanged; Boss 3 exception SFX under `Content/Sounds/Boss3/` remain isolated).
- **Tier 1 (`Evo.Stage 3..5`)**: 8-bit chiptune BGM (`Content/Sounds/BGM/T1/`) and 8-bit retro SFX (`Content/Sounds/SFX/T1/`).
- **Tier 2 (`Evo.Stage 6..8`)**: 16-bit / FM-synth BGM (`Content/Sounds/BGM/T2/`) and fuller synthesized SFX (`Content/Sounds/SFX/T2/`).
- **Tier 3 (`Evo.Stage 9+` / Final Boss & Ending)**: Completed full arrangement BGM (`Content/Sounds/BGM/`) and full-fidelity SFX (`Content/Sounds/SFX/`).

### Deliverables

1. **Audio Asset Generation / Sourcing (Role D)**:
   - Extend `Tools/Audio/gen_jrpg_bgm.py` (or add a tier-aware generator / verified CC0/original tracks) to produce matching-melody, seamless-loop WAV variants for all 5 BGM keys (`title`, `field`, `battle`, `boss`, `ending`) across Tier 1 (8-bit chiptune), Tier 2 (16-bit/FM synth), and Tier 3 (completed full arrangement).
   - Generate or source Tier 1 (8-bit chiptune) and Tier 2 (16-bit/synth) WAV variants for the 21 standard SFX cues in `FX.SFX`, keeping Tier 3 / canonical full SFX polished.
   - Maintain strict free-license compliance (team-original or CC0 / CC-BY 4.0 with credits in `jrpg_text.lua` `STAFF_ROLL_PAGES`).
2. **Runtime Tier Routing in `jrpg_fx.lua` (Role D)**:
   - Add `FX.GetAudioTier(evoStage)` (`0` for `< 3`, `1` for `3..5`, `2` for `6..8`, `3` for `>= 9`).
   - Update `FX.PlayBgm(key)` and `FX.PlaySfx(key, opts)` to resolve the active tier's WAV path with automatic fallback to the base path if a tier asset is absent.
   - Use `SetAudioSound(resolvedPath)` before `PlayAudio()` so existing scene BGM actors (`BGM_Field`, `BGM_Battle`, `BGM_Boss`, `BGM_Ending`) switch tiers without duplicating scene actors.
   - Add `FX.OnAudioTierChanged(newStage)` and wire it from `jrpg_present.lua` / evolution callbacks so crossing a tier boundary (`2 -> 3`, `5 -> 6`, `8 -> 9`, or `F7`/`F8` debug jumps) immediately updates the currently playing BGM.
   - Keep `boss3Only` keys (`FX.BOSS3_KEYS`) strictly pinned to `Content/Sounds/Boss3/` (bypassing tier resolution to guarantee zero pre-Audio mute leaks).
3. **Documentation & Verification**:
   - Update [Audio](../design/Audio.md) asset tables and [Scripts](../codemap/Scripts.md) with the finalized tier paths and `FX` API.
   - Pass `Tools/Agent/code-rules-check.ps1` and verify in PIE across Stages `0..2` (silent), `3..5` (8-bit), `6..8` (16-bit/synth), and `9+` (full arrangement) for both BGM and SFX, plus volume sliders (`UI-13`).

### Ownership & Constraints

- **Primary Owner**: Role D (`황성민`) — `jrpg_fx.lua`, `jrpg_present.lua`, `Tools/Audio/`, `HitoriProject/Content/Sounds/`.
- **No C++ Engine Changes Required**: Reuses existing `SetAudioSound` (`AUDIO-01`) and `SetAudioGate` / `SetSoundAllowed` (`EVO-04`). Coordinate with Role B (`김종곤`) only if an optional crossfade binding is desired later.
