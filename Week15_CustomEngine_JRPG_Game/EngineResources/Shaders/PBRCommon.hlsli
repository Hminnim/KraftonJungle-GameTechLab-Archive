#ifndef PBR_COMMON_HLSLI
#define PBR_COMMON_HLSLI

// 경량 PBR 공용 함수. 디퍼드 라이팅(DeferredLightingShader.hlsl)과 유리 반투명(StaticMeshTranslucentShader.hlsl)이 같이 쓴다.
// 리소스는 인자로 받는다 (셰이더마다 레지스터 슬롯이 다르다)

// Cook-Torrance GGX 정반사 + 광택 표면(자동차 클리어코트) 2차 하이라이트
float3 EvaluateGGXSpecular(float3 Albedo, float Metallic, float Roughness, float3 N, float3 V, float3 L)
{
    const float PI = 3.14159265359f;
    float NoL = saturate(dot(N, L));
    float NoV = max(saturate(dot(N, V)), 1.0e-4f);
    if (NoL <= 0.0f) return 0.0f;

    float3 H = L + V;
    float HLenSq = dot(H, H);
    if (HLenSq <= 1.0e-8f) return 0.0f;
    H *= rsqrt(HLenSq);

    float NoH = saturate(dot(N, H));
    float VoH = saturate(dot(V, H));
    float M = saturate(Metallic);
    float R = clamp(Roughness, 0.04f, 1.0f);

    float3 F0 = lerp(float3(0.04f, 0.04f, 0.04f), Albedo, M);
    float3 F = F0 + (1.0f - F0) * pow(1.0f - VoH, 5.0f);

    float A = R * R;
    float A2 = A * A;
    float Denom = NoH * NoH * (A2 - 1.0f) + 1.0f;
    float D = A2 / max(PI * Denom * Denom, 1.0e-6f);
    float k = (R + 1.0f);
    k = (k * k) * 0.125f;
    float Gv = NoV / (NoV * (1.0f - k) + k);
    float Gl = NoL / (NoL * (1.0f - k) + k);
    float3 Spec = (D * Gv * Gl) / max(4.0f * NoV * NoL, 1.0e-5f) * F * NoL;

    // 2중 클리어코트 레이어 (속층 메탈릭 도장 M in [0.25..0.82], R <= 0.36 위에 유리처럼 매끈한 R=0.042 투명 코팅 광택 덧셈)
    float MetallicCoat = saturate((0.38f - R) / 0.10f) * saturate((M - 0.25f) / 0.18f) * saturate((0.82f - M) / 0.15f);
    float ClearcoatMask = max(MetallicCoat, saturate((0.20f - R) / 0.15f) * (1.0f - M));
    if (ClearcoatMask > 0.0f)
    {
        float CA = 0.042f * 0.042f;
        float CDenom = NoH * NoH * (CA - 1.0f) + 1.0f;
        float CD = CA / max(PI * CDenom * CDenom, 1.0e-6f);
        float CF = 0.04f + 0.96f * pow(1.0f - VoH, 5.0f);
        Spec += float3(1.0f, 1.0f, 1.0f) * (CD * CF * 0.42f * ClearcoatMask * NoL);
    }
    return min(Spec, 6.0f);
}

// 환경 큐브맵 반사 (큐브맵이 없으면 스튜디오 지평선 그라데이션으로 자연스럽게 대체)
float3 SampleEnvironmentReflectionFrom(TextureCube<float4> Cube, SamplerState CubeSampler, bool bHasCube, float3 R, float Roughness)
{
    float3 Result;
    if (bHasCube)
    {
        float Mip = saturate(Roughness) * 5.0f;
        Result = Cube.SampleLevel(CubeSampler, R, Mip).rgb;
    }
    else
    {
        float Up = saturate(R.z);
        float Horizon = pow(1.0f - abs(R.z), 5.0f);
        float3 SkyCol = lerp(float3(0.55f, 0.65f, 0.82f), float3(0.18f, 0.30f, 0.58f), pow(Up, 0.65f));
        float3 GroundCol = float3(0.06f, 0.055f, 0.075f);
        float3 BaseEnv = R.z >= 0.0f ? SkyCol : GroundCol;
        Result = BaseEnv + float3(0.75f, 0.72f, 0.80f) * Horizon * (1.0f - Roughness * 0.7f);
    }
    return Result;
}

#endif // PBR_COMMON_HLSLI
