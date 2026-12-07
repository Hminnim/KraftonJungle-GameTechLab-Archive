#pragma pack_matrix(row_major)
#include "VertexFactory.hlsli"
#include "ColorSpace.hlsli"
#include "PBRCommon.hlsli"

cbuffer Viewconstants : register(b0)
{
    matrix VP;
};

cbuffer Worldconstants : register(b2)
{
    matrix World;
    matrix NormalMatrix; // FPerObjectConstants와 같은 순서
};

cbuffer MaterialParams : register(b1)
{
    float4 BaseColor;
    float2 UVOffset;
    float DecodeSRGB;
    float GlassReflection; // 1이면 유리 반사 (머티리얼 bTranslucentReflection, 알파 블렌드에서만)
    float4 MaskParams;     // y: Unlit이면 1 이상 (빛 진화 전), z: Metallic(유리에서는 반사 바닥값), w: Roughness. FStaticMeshMaterialParams와 같은 순서
};

// 유리 반사용. 디퍼드 라이팅과 같은 해·환경 큐브맵을 쓴다 (FTranslucentLightingConstants, SceneRenderer::BindTranslucentLighting)
// 묶이지 않으면 0으로 읽혀서 반사가 꺼진다
cbuffer TranslucentLightingConstants : register(b4)
{
    float4 TLCameraPosition; // xyz: 카메라 위치, w: 1이면 유효
    float4 TLSunDirection;   // xyz: 해 빛의 진행 방향, w: 1이면 해가 있다
    float4 TLSunRadiance;    // rgb: 해 색 x 세기 (선형 HDR)
    float4 TLSkyParams;      // x: 1이면 환경 큐브맵 있음, y: 스카이라이트 세기
};

TextureCube<float4> TLEnvironmentCube : register(t20);
SamplerState TLEnvSampler : register(s5);

cbuffer TranslucentFogConstants : register(b3)
{
    float4x4 FogInverseViewProjection;
    float4 FogCameraPosition;
    float4 FogColor;
    float4 FogDensityHeight;
    float4 FogDistanceViewport;
};

// 정점 입력은 VertexFactory.hlsli의 FVertexFactoryInput (정점 타입별 변형)

struct PS_INPUT
{
    float4 position : SV_POSITION;
    float3 normal : NORMAL;
    float4 color : COLOR;
    float2 uv : TEXCOORD0;
    float3 worldPosition : TEXCOORD1;
};

Texture2D g_txColor : register(t0);
SamplerState g_Sample : register(s0);

float FogTransmittance(float3 Position)
{
    if (FogDensityHeight.x <= 0.0f || FogDistanceViewport.x <= 0.0f)
        return 1.0f;

    float3 Ray = Position - FogCameraPosition.xyz;
    float Distance = length(Ray);
    float Start = FogDensityHeight.w;
    if (Distance <= Start ||
        (FogDistanceViewport.y > 0.0f && Distance > FogDistanceViewport.y))
        return 1.0f;

    float Length = Distance - Start;
    float StartHeight = FogCameraPosition.z + Ray.z * (Start / Distance);
    float Falloff = FogDensityHeight.y;
    float A = abs(Falloff * (Position.z - StartHeight));
    float HeightExponent = -Falloff *
        (min(StartHeight, Position.z) - FogDensityHeight.z);
    float G;
    if (A < 0.01f)
        G = 1.0f - A * 0.5f + A * A / 6.0f;
    else
        G = (1.0f - exp(-A)) / A;
    float LogTau = log(FogDensityHeight.x) + log(Length) +
        HeightExponent + log(G);
    if (!isfinite(LogTau))
        return 1.0f;

    float T = LogTau >= 4.382026635f ? 0.0f
            : LogTau <= -80.0f ? 1.0f
            : exp(-exp(LogTau));
    return max(saturate(T), 1.0f - FogDistanceViewport.x);
}

PS_INPUT mainVS(FVertexFactoryInput input)
{
    PS_INPUT output;
    const FVFIntermediates VF = VF_GetIntermediates(input, World, NormalMatrix);

    float4 WorldPosition = float4(VF.WorldPosition, 1.0f);
    output.position = mul(WorldPosition, VP);
    output.color = VF.Color;
    output.uv = VF.UV;
    output.normal = VF.WorldNormal;
    output.worldPosition = WorldPosition.xyz;
    return output;
}

// 유리: 텍스처 색은 비쳐 보이는 몸체(투과)로 두고, 디퍼드와 같은 방식으로 반사를 얹는다.
//   환경 반사 = 환경 큐브맵(거칠기별 밉) x Schlick 프레넬 (정면은 약 4%, 비스듬할수록 거울처럼)
//   해 하이라이트 = Cook-Torrance GGX (+ 매끈한 면의 클리어코트 광택)
// 알파 블렌드 결과가 "뒤쪽 x 투과율 + 몸체 + 반사"가 되도록 알파와 색을 다시 맞춘다.
//   투과율 = (1 - 알파) x (1 - 프레넬). 비스듬히 볼수록 뒤가 덜 보이고 하늘이 더 비친다
// 주변 가림: 환경 큐브맵에는 하늘만 있어서 수평·아래쪽 반사가 밝은 지평선으로 하얗게 뜬다.
// 실제로는 그 방향에 맞은편 건물·나무가 있으므로 반사 방향이 낮을수록 어둡게(그늘진 주변 색) 바꾼다.
//   반사 방향 높이(R.z)가 GlassSurroundLow 이하면 주변 색만, GlassSurroundHigh 이상이면 하늘 그대로
static const float GlassSurroundLow = -0.05f;
static const float GlassSurroundHigh = 0.45f;
static const float GlassSurroundDim = 0.16f;   // 주변 색 = 하늘 반사 x 이 값 (하늘 색조를 띤 그늘)

float4 ApplyGlassReflection(float4 Body, PS_INPUT input)
{
    // 몸체 색·불투명도는 머티리얼 BaseColor로 조절한다 (rgb: 색 배율, a: 불투명도 배율)
    //   실제 건물 유리는 실내가 어두워서 거의 검은 남색으로 보인다. 몸체를 어둡게, 덜 비치게 하는 손잡이다
    Body.rgb *= BaseColor.rgb;
    Body.a = saturate(Body.a * BaseColor.a);

    float3 N = normalize(input.normal);
    float3 V = normalize(TLCameraPosition.xyz - input.worldPosition);
    if (dot(N, V) < 0.0f) N = -N; // 양면 유리의 뒷면

    float Roughness = clamp(MaskParams.w, 0.02f, 1.0f);
    float Gloss = 1.0f - Roughness;
    float NoV = saturate(dot(N, V));
    float Fresnel = 0.04f + (max(Gloss, 0.04f) - 0.04f) * pow(1.0f - NoV, 5.0f);
    // 반사 바닥값: 물리값(정면 4%)만으로는 밝은 실내가 비칠 때 반사가 묻힌다.
    // 건물 유리(코팅·복층)처럼 보이게 머티리얼 Metallic만큼 정면 반사를 끌어올린다 (0이면 물리값 그대로)
    Fresnel = lerp(Fresnel, 1.0f, saturate(MaskParams.z));

    float SkyBoost = TLSkyParams.y > 0.0f ? clamp(TLSkyParams.y, 0.6f, 1.6f) : 1.0f;
    float3 R = reflect(-V, N);
    float3 Sky = SampleEnvironmentReflectionFrom(TLEnvironmentCube, TLEnvSampler, TLSkyParams.x > 0.5f, R, Roughness);
    float SkyVisible = smoothstep(GlassSurroundLow, GlassSurroundHigh, R.z);
    float3 Reflection = Sky * lerp(GlassSurroundDim, 1.0f, SkyVisible) * (Fresnel * SkyBoost);

    if (TLSunDirection.w > 0.5f)
    {
        float3 L = normalize(-TLSunDirection.xyz);
        Reflection += EvaluateGGXSpecular(Body.rgb, 0.0f, Roughness, N, V, L) * TLSunRadiance.rgb;
    }

    float Alpha = 1.0f - (1.0f - Body.a) * (1.0f - Fresnel);
    float3 Premultiplied = Body.rgb * Body.a * (1.0f - Fresnel) + Reflection;
    return float4(Premultiplied / max(Alpha, 1.0e-3f), Alpha);
}

float4 mainPS(PS_INPUT input) : SV_TARGET
{
    float4 texColor = g_txColor.Sample(g_Sample, input.uv + UVOffset);
    if (DecodeSRGB > 0.5f)
    {
        texColor.rgb = SRGBToLinear(texColor.rgb);
    }
    // Unlit(빛 진화 전)이면 예전처럼 색만 그린다
    if (GlassReflection > 0.5f && MaskParams.y < 0.5f && TLCameraPosition.w > 0.5f)
    {
        texColor = ApplyGlassReflection(texColor, input);
    }
    texColor.a *= FogTransmittance(input.worldPosition);
    return texColor;
}
