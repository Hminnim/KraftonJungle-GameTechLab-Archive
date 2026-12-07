---
id: EVO-10
title: World Atmosphere Progression for Stages 6-9
status: In Progress
assignee: 김종곤
branch: feature/evo-10
area: EVO
depends_on: [STAGE-11]
created: 2026-12-06
---

# EVO-10 - World Atmosphere Progression for Stages 6-9

## Scope & Completion Criteria

Build the per-stage field environment from [Evolution](../design/Evolution.md#6-world-atmosphere-progression-stages-6-9):

- **Shared atmosphere owner**: `jrpg_evo_atmosphere.lua` alone sets the sun, sky light panorama, and height fog for the field and the battle arenas, and restores the field after a battle.
- **Stage presets with blending**: Stage 6 golden-hour haze, Stage 7 overcast dusk plus lightning and thunder, Stage 8 red-moon night plus rain, Stage 9 dark slate-blue void vortex sky plus violet dimensional rift, floating rocks/pillars, and ruined boss approach (`X≈-14, Y=53..98m`, hidden before Stage 9). Sun, sky light, and fog blend over `Atmo.BlendTime`.
- **Lookdev follow-up**: Re-check the `STAGE-11` glass, frames, and material brightness under each stage sky.
- **Verification**: In `Test_B_Atmosphere.scene`, stepping stages 5 to 9 shows each environment blending in, the arena keeps its own atmosphere in battle, and the field atmosphere returns afterwards.

## Assets

User-provided sources are converted into `HitoriProject/Content/Effects/Atmosphere/` and `HitoriProject/Content/Sounds/Atmosphere/`:

- `Sky_06_GoldenHaze.hdr`, `Sky_07_Storm.hdr`: user HDRIs, copied as is.
- `Sky_08_NightRed.hdr`: ambientCG `NightSkyHDRI008` EXR converted to Radiance HDR, exposure x1.6 with a warm red cast.
- `Sky_09_VoidVortex.hdr`: generated from `Sky_07_Storm.hdr` with zenith vortex swirl warp, dark slate-blue void grading, and pale-cyan/violet zenith break (replaces `Sky_09_RedDawn.hdr` for Stage 9).
- `T_VoidRift.png` + `PS_AtmoVoidRift.particle`: 1024x1024 additive violet dimensional rift core positioned above the boss approach end (`(-14, 122, 56)`), encircled by 8 orbiting rocks/pillars.
- `T_VoidDust.png` + `PS_AtmoVoidDust.particle`: 512x512 additive rising void dust particles along the Stage 9 boss approach.
- `T_Moon.png`: user 8K moon texture downscaled to 2048x1024 (the moon is an unlit engine `Sphere` mesh, not the 29 MB moon FBX). It must be `.png`: the asset list only registers `.png` / `.dds` / `.hdr`, so a `.jpg` path set from Lua was not found.
- `Sky_00_DayNoSun.hdr`: a copy of the engine default `EngineResources/SkySphere/Sky.hdr` with the baked sun star inpainted away; the field uses it for Stages 0-5 when the scene sets no sky panorama.
- `T_RainStreaks.png`: 1024x1024 multi-layered diagonal rain streaks with organic edge fade, used additively by `PS_AtmoRain.particle`.
- `Rain_Loop.wav` (24-bit 48 kHz, 43 s) and thunder `Thunder_01.wav` (5 s), `Thunder_02.wav` (9 s), `Thunder_03.wav` (23 s); each lightning picks one at random, never the same twice in a row.
- Stage 9 boss approach & floating ruins reuse arena meshes (`Env_RockBoulder`, `Env_ForestRock`, `MOD_Gateway_Arc_01`, `MOD_Column_01_*`, `MOD_Wall_01_O_straight_large`, `MOD_Floor_01_O_straight_med`, `SM_PROP_debris_stones_dungeon_01/02`, `SM_PROP_brazier_dungeon_01`) with `CollisionMode = "None"` and only appear when `Evo.Has("Terrain")` (Stage 9).

## Progress

- **Shared atmosphere module**: Sky and fog Lua bindings already existed from `EVO-09` (`SetSkyPanorama`, `SetFog`, `Intensity`, `SetLightColor`). The real gap was ownership: `Arena.ApplyAtmosphere` overwrote the shared sun/sky/fog for the whole world at scene start, battle start, and every stage change, and nothing restored the field afterwards. `jrpg_evo_atmosphere.lua` now owns them (field vs arena context, field restore by watching `S.State`). The arena only passes its presets, and the director initializes the module before the arena. Added read bindings `GetLightColor`, `GetSkyPanorama`, and `GetFog` so scene values can be restored.
- **Field presets and extras**: The Stage 6-9 presets set the sun intensity, color, and pitch, the sky light, and the fog, and blend over 4 s. Lightning flashes the sun and sky light, and thunder plays after a short delay. Rain is a camera-following particle plus the `Atmo_Root` looping audio. The red moon is an unlit sphere. Twelve floating rocks bob and spin around the campus. Extras run only in the field context.
- **Scenes**: `Test_B_JungleCampus.scene` has a `Campus_HeightFog` actor (density `0`). `Test_B_Atmosphere.scene` is a copy plus the `Atmo_Root` actor (runtime component host at the origin, `Rain_Audio` loop). It shows the `CampusPrim_*` set again (hidden only in the lookdev copy), because without it Stages 0-3 have no ground and the player falls when a new game starts.

## Coordination Notes

- Thunder and rain are played directly by the atmosphere module (`PlaySound2D`, `Atmo_Root` AudioComponent), not through `jrpg_fx.lua`; tell `황성민` (Role D) since they bypass the SFX tables.
- The rain streak source image (`SL-042221-42420-03`) looks like a stock asset; confirm its license allows use in the game before release.
- Do not edit `JRPG_JungleCampus.scene` while `STAGE-09` / `STAGE-10` are `In Progress`; merge `Campus_HeightFog` and `Atmo_Root` later.
- **Fixes after the first test**: `SetSkyPanorama` now looks the path up in the asset list (`GetAssetByPath`) before `LoadTexture`, which read Content-relative paths from the working folder and silently failed, so no stage sky (and likely no arena `SkyBlue` sky) ever loaded. The moon texture moved to `.png`, and the baked sun was removed from the Stage 0-5 field sky.
- **Stair climbing (side fix, `CharacterMovementComponent`)**: PhysX sweep hits on a tread edge return the contact normal, tilted toward the capsule, not the tread's face normal. So `StepUp` rejected the landing as unwalkable, and a capsule perched on an edge fell. New `IsWalkableFloor` runs a short down raycast 2 cm inside the edge, and accepts the edge if the face there is walkable; `FindFloor`, falling landings and the `StepUp` down sweep use it. The stage 9 raised terrain ramp to the boss (`CampusStage_Raised_CrossingGrade.r16`, about 12 degrees, sides up to 24 degrees) is walkable by slope; only its far back edge (about 48 degrees) is a cliff.
