#pragma once
#include "Render/RealtimeGPUProfiler.h"

namespace GPUStats
{
    DECLARE_GPU_STAT("GPU: Shadow Depths", STAT_GPU_ShadowDepths);
    DECLARE_GPU_STAT("GPU: Depth Prepass", STAT_GPU_DepthPrepass);
    DECLARE_GPU_STAT("GPU: Forward Opaque", STAT_GPU_ForwardOpaque);
    DECLARE_GPU_STAT("GPU: Decal", STAT_GPU_Decal);
    DECLARE_GPU_STAT("GPU: Depth of Field", STAT_GPU_DepthOfField);
    // 디퍼드 경로의 주요 패스 (stat profile의 GPU Profile 목록)
    DECLARE_GPU_STAT("GPU: GBuffer (Base Pass)", STAT_GPU_GBuffer);
    DECLARE_GPU_STAT("GPU: Deferred Lights", STAT_GPU_DeferredLights);
    DECLARE_GPU_STAT("GPU: Shadow Projection", STAT_GPU_ShadowProjection);
    DECLARE_GPU_STAT("GPU: Light Grid", STAT_GPU_LightGrid);
    DECLARE_GPU_STAT("GPU: Skybox", STAT_GPU_Skybox);
    DECLARE_GPU_STAT("GPU: Height Fog", STAT_GPU_Fog);
    DECLARE_GPU_STAT("GPU: Translucency", STAT_GPU_Translucency);
    DECLARE_GPU_STAT("GPU: World Normal", STAT_GPU_WorldNormal);
    DECLARE_GPU_STAT("GPU: Tonemap / Exposure", STAT_GPU_PostProcess);
    DECLARE_GPU_STAT("GPU: Lens Flare", STAT_GPU_LensFlare);
}