---
id: STAGE-11
title: Jungle Campus Static Mesh Textures and Lighting Lookdev
status: In Progress
assignee: 김종곤
branch: feature/stage-11
area: STAGE
depends_on: []
created: 2026-12-06
---

# STAGE-11 - Jungle Campus Static Mesh Textures and Lighting Lookdev

## Scope & Completion Criteria

Improve visual quality of the Jungle Campus scene on an isolated copy (`HitoriProject/Content/Scenes/Test_B_JungleCampus.scene`), keeping the shared original `HitoriProject/Content/Scenes/JRPG_JungleCampus.scene` untouched during lookdev:

- **Isolated Scene Copy**: Duplicate `JRPG_JungleCampus.scene` into `Test_B_JungleCampus.scene` for safe iteration without conflicting with active `STAGE-09` / `STAGE-10` edits.
- **Static Mesh Materials & Textures (Stage 4 / Stage 6)**: Upgrade flat/blockout campus surfaces (rooftop concrete, walls, glazing, walkways, courtyard ramps, orange balcony accent, parking lot) with higher-quality diffuse textures, normal maps, and tuned roughness/specular values so Stage 4 (Static Mesh) and Stage 6 (Lighting + Normal Map) unlocks deliver a clear visual leap.
- **Lighting & Atmosphere Placement (Stage 6)**: Place and tune directional sun light, sky/ambient fill, courtyard/balcony/pathway accent point and spot lights, and evolution-aware lighting lookdev so depth, contrast, and readability improve across the campus.
- **Verification**: Validate scene JSON integrity, verify `Evo.SetStage(4)` / `Evo.SetStage(6)` / `Evo.SetStage(9)` visual transitions in PIE on `Test_B_JungleCampus.scene`, and prepare clean merge/handoff notes for integration into `JRPG_JungleCampus.scene` after `STAGE-09` / `STAGE-10`.

### Lookdev Decisions (2026-12-06)

- **Low-poly set hidden in the test scene**: In `Test_B_JungleCampus.scene` every `CampusPrim_*` mesh component is saved with `bVisible: false` (not deleted) to stop z-fighting with the `CampusDetail_*` set while working on stage 6+. Stages 0-3 therefore show no buildings in this test scene; restore `bVisible: true` before merging into `JRPG_JungleCampus.scene`.
- **Glass reflection (lightweight PBR reuse)**: The deferred path's `EvaluateGGXSpecular` and environment cube sampling moved to `EngineResources/Shaders/PBRCommon.hlsli`, shared by `DeferredLightingShader.hlsl` and `StaticMeshTranslucentShader.hlsl`. Translucent materials with `Properties.bTranslucentReflection = true` (Material Editor: `Glass Reflection`) add a Schlick Fresnel sky-light environment reflection plus a GGX sun highlight, and lower transmission at grazing angles. Bindings: `b4` `TranslucentLightingConstants`, `t20` environment cube, `s5` sampler (`FSceneRenderer::BindTranslucentLighting`). It is off while the material is Unlit, so it follows the stage 6 `Light` unlock. For glass, `Metallic` is reused as a reflection floor (`Fresnel = lerp(Schlick, 1, Metallic)`), because physical 4% reflectance is lost against bright interiors. In the glass path `BaseColor` scales the body (`rgb` color, `a` opacity) so real-glass darkness can be tuned per material, and reflections pointing at or below the horizon fade to a dim surround color (`GlassSurround*` constants) because the sky-only environment cube would otherwise turn them white. All 14 `Materials/Glazing/Glass_*.mat` enable it with `Roughness` `0.06` and `Metallic` `0.12`; each `BaseColor` is the per-material ratio that maps its survey color/alpha (file-name hex) to one shared body color `(0.085, 0.105, 0.12)` at opacity `0.85`, so every facade reads as the same dark glass.
- **Dark window frames**: The survey's dark metal family (`M_Lookdev_Metal_404040` to `M_Lookdev_Metal_607070`, 11 materials, mostly window frames and mullions) now uses the survey hex color converted to linear x1.25 (charcoal), `Metallic` `0.35` and `Roughness` `0.5`, so the frames stop mirroring the bright sky and read dark like the reference photo.
- **Survey restores**: Balcony slots whose survey `.mtl` uses `Base_Balcony_Orange_Paint.png` / `Base_Balcony_Folded_Metal.png` are back to the survey material (empty override). The landscape road layer and `M_Lookdev_Asphalt` use the original `Content/Terrain/black-tarmac_1k_*` (the `Road008A` texture has painted lane lines that tiled across roads and parking), and landscape `Normal3` is empty again (it paired a brick normal with `Garden_Paving.png`).
- **Stone and prop cleanup**: The 16 scene overrides that used `M_Prop_BrightStone` (an arena rock atlas on a black background, `T_ForestRock_BC.png`) now use the wall concrete `M_Lookdev_Concrete_E0E0E0` as a placeholder until the user picks final surfaces. All 25 `CampusDetail_Prop_AC_*` air conditioner actors are removed. The 9 `CampusDetail_Prop_Lamp_*` street lamps are removed too: they overlapped the survey lamps, whose geometry is baked into the merged chunk meshes, so the survey lamps stay. `M_Prop_Lamp_Body` is tinted charcoal (`BaseColor` `(0.11, 0.125, 0.14)`, `Metallic` `0.35`, `Roughness` `0.5`) in case the prop lamp is reused.
- **Brick removal**: The landscape brick layer (`Albedo3` `Garden_Paving.png`, drawn large by the shared `TileScale`) in front of the buildings now uses the wall concrete `Concrete034` color/normal. The 9 mesh overrides that used `M_Lookdev_Paving_*` (`PavingStones152` brick, mostly interior floors) now use the new `M_Lookdev_SquarePaving`, which is the original map's grid concrete `Content/Models/CampusSurvey/B1_Square_Paving.png`.
- **Arrival island planting**: Following the reference photo, the round lawn at (-78, 11) has one large bush in the center (`CampusDetail_Prop_Bush_Island_01`, scale `2.6`) and a ring of 15 bushes at 5.4 m (`CampusDetail_Prop_Bush_68` moved onto the ring plus `Island_02` to `Island_15`, scale `0.9` to `1.0`).
a
## Coordination Notes

- Do **not** modify `HitoriProject/Content/Scenes/JRPG_JungleCampus.scene` directly while `STAGE-09` / `STAGE-10` (`황성민`) are `In Progress`.
- Record new scene entry in `Docs/codemap/Scenes.md` on completion if retained.
