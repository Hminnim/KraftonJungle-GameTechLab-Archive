# STAGE-11 | 2026-12-06 | Stage - Jungle Campus Static Mesh Textures and Lighting Lookdev

> Purpose: Completion log for `feature/stage-11`. | Parent: [history/README](../README.md) | Related: [Evolution](../../design/Evolution.md), [Scenes](../../codemap/Scenes.md)

### 2026-12-06: STAGE-11 - Jungle Campus PBR Lookdev, Prop Replacement & Lighting Polish

- Owner: `김종곤` (Role B).
- Isolated lookdev scene: duplicated `HitoriProject/Content/Scenes/JRPG_JungleCampus.scene` into `HitoriProject/Content/Scenes/Test_B_JungleCampus.scene` (keeping the shared original `JRPG_JungleCampus.scene` untouched while `STAGE-09` / `STAGE-10` remain active).
- Lighting & PBR shader/material upgrades:
  - Rebalanced `Campus_Daylight` (`Intensity 2.45`, warm afternoon sun, `200m` shadow cascades, `ShadowResolutionScale 1.5`), `Campus_Sky` (`Intensity 0.34`, cool blue fill, `DaySkyHDRI066B_2K_TONEMAPPED.jpg` panorama), and 116 campus point lights.
  - Added shared PBR lookdev materials (`Content/Materials/CampusLookdev/M_Lookdev_*`) using `Concrete034`, `Plaster001`, `Metal050A`, `Leather038` (courtyard orange balcony), `PavingStones152`, `Wood066`, `Grass005`, and `Road008A` (Albedo + NormalDX), plus `CampusDetail_Terrain_Heightfield_225mm` layer textures and `Materials/Glazing/Glass_*.mat` / `PBRCommon.hlsli` / `DeferredLightingShader.hlsl` / `StaticMeshTranslucentShader.hlsl` rendering upgrades.
- Static mesh props & foliage replacement:
  - Imported 7 Z-up/Y-up normalized static mesh props (`SM_Campus_RealisticTree`, `SM_Campus_JungleTree`, `SM_Campus_BeechTree`, `SM_Campus_Bush`, `SM_Campus_WoodenBench`, `SM_Campus_StreetLamp`, `SM_Campus_AirConditioner`) under `Content/Models/CampusProps/` with `Masked` (`OpacityMaskClipValue: 0.35`, `bTwoSided: true`) leaf cutout materials.
  - Physically stripped low-poly trees (`72,572` faces) and low-poly dome bushes (`27,856` faces) into `Content/Models/CampusLookdevMerged/` and replaced them with 154 randomized 3-species trees, 148 bushes, 8 wooden benches, 9 street lamps, and 25 interior ceiling cassette air conditioners (all prefixed `CampusDetail_Prop_*` for Stage 4 evolution gating).
  - Aligned all `OverrideMaterials` arrays on `CampusDetail_Merged_*` (75 components) and `CampusDetail_Prop_*` (344 components) to `ObjImporter.cpp` slot indexing (`Slot[0] = Default {}`, `Slot[1..N]` matching `.mtl` `newmtl` order, 0 mismatches).
- Follow-up planning: added `Docs/backlog/EVO-10.md` and recorded Stage 6-8 world atmosphere progression in `Docs/design/Evolution.md` and `Docs/plan/Decisions-Resolved.md`.
- Verified: `Test_B_JungleCampus.scene` JSON valid; `Tools/Agent/doc-finish-check.ps1 -TaskId "STAGE-11"` passed (`HISTORY_EXISTS=True`, `ACTIVE_BACKLOG_EXISTS=False`, `BROKEN_LINKS=0`, `KOREAN_IN_DOCS=0`, `GIT_DIFF_CHECK_OK=True`); editor viewport lookdev verified by user.
