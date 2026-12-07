// 화면 깨짐 효과. 저장해 둔 화면을 유리 파편 메시에 입혀 그린다.
// 파편 좌표는 화면 높이를 1로 하고 화면 중앙이 원점이며, X는 오른쪽, Y는 아래, Z는 화면 안쪽이다.

cbuffer ScreenShatterConstants : register(b0)
{
    float2 Impact; // 충격 지점 (파편 좌표)
    float Aspect; // 화면 폭 / 높이
    float Time; // 시작 후 지난 시간(초)
    float CrackTime; // 금이 퍼지고 버티는 시간(초)
    float FallTime; // 파편이 모두 떨어지는 시간(초)
    float MaxDistance; // 충격 지점에서 가장 먼 모서리까지의 거리
    float PixelSize; // 1 / 화면 높이
};

// FScreenShatterVertex와 같은 배치
struct FShardVertex
{
    float2 Position;
    float2 Center; // 파편의 무게중심
    float EdgeDistance; // 파편 바깥 변까지의 거리
    float Delay; // 0~1, 떨어지기 시작하는 순서
    float2 Drift; // 옆으로 흩어지는 속도
    float3 SpinAxis;
    float Spin; // 다 떨어질 때까지 도는 각도(라디안)
    float Toward; // 카메라 쪽으로 다가오는 정도
    float3 Seed; // -1~1 난수
};

StructuredBuffer<FShardVertex> Vertices : register(t0);
Texture2D<float4> CapturedScreen : register(t1);
SamplerState LinearClampSampler : register(s0);

static const float CameraDistance = 1.4f;
static const float DelaySpan = 0.35f; // FallTime 중 마지막 파편이 출발하기까지의 비율

struct VSOutput
{
    float4 Position : SV_Position;
    float2 RestPosition : TEXCOORD0;
    float EdgeDistance : TEXCOORD1;
    nointerpolation float3 Normal : TEXCOORD2;
    nointerpolation float3 Seed : TEXCOORD3;
    nointerpolation float Progress : TEXCOORD4;
};

float3 RotateAxis(float3 V, float3 Axis, float Angle)
{
    float S, C;
    sincos(Angle, S, C);
    return V * C + cross(Axis, V) * S + Axis * dot(Axis, V) * (1.0f - C);
}

VSOutput mainVS(uint VertexID : SV_VertexID)
{
    const FShardVertex V = Vertices[VertexID];

    // 파편마다 0(붙어 있음)에서 1(화면 밖)까지 진행한다.
    const float FallElapsed = (Time - CrackTime) / FallTime;
    const float T = saturate((FallElapsed - V.Delay * DelaySpan) / (1.0f - DelaySpan));

    const float Angle = V.Spin * T;
    // 붙어 있는 동안에는 조금 키워 이웃 조각과의 이음매에 틈이 생기지 않게 한다.
    const float Scale = T > 0.0f ? 1.0f : 1.003f;
    const float3 Local = RotateAxis(float3((V.Position - V.Center) * Scale, 0.0f), V.SpinAxis, Angle);
    float3 World = float3(V.Center, 0.0f) + Local;
    World.xy += V.Drift * T;
    World.y += 1.9f * T * T;
    World.z -= V.Toward * T;

    const float W = max((CameraDistance + World.z) / CameraDistance, 0.05f);

    VSOutput Output;
    Output.Position = float4(World.x * 2.0f / Aspect, -World.y * 2.0f, 0.5f * W, W);
    Output.RestPosition = V.Position;
    Output.EdgeDistance = V.EdgeDistance;
    Output.Normal = RotateAxis(float3(0.0f, 0.0f, -1.0f), V.SpinAxis, Angle);
    Output.Seed = V.Seed;
    Output.Progress = T;
    return Output;
}

float4 mainPS(VSOutput Input) : SV_Target
{
    // 금은 충격 지점에서 바깥으로 퍼진다. CrackTime의 60%에서 화면 끝에 닿고 나머지는 버틴다.
    const float Spread = saturate(Time / max(CrackTime * 0.6f, 1e-4f));
    const float CrackRadius = MaxDistance * 1.1f * (1.0f - (1.0f - Spread) * (1.0f - Spread));
    const float FromImpact = length(Input.RestPosition - Impact);
    const float Cracked = Input.Progress > 0.0f ? 1.0f : smoothstep(0.0f, 0.06f, CrackRadius - FromImpact);

    // 금이 간 조각은 살짝 다른 각도로 굴절되어 보인다.
    float2 UV = Input.RestPosition / float2(Aspect, 1.0f) + 0.5f;
    UV += Input.Seed.xy * 0.010f * Cracked;
    float3 Color = CapturedScreen.SampleLevel(LinearClampSampler, UV, 0).rgb;

    // 조각의 밝기 차이와, 도는 동안 빛을 받는 순간의 반짝임
    Color *= 1.0f + Input.Seed.z * 0.10f * Cracked;
    const float Facing = abs(Input.Normal.z);
    Color *= lerp(0.45f, 1.0f, Facing);
    const float3 HalfVector = normalize(float3(-0.35f, -0.5f, -0.8f));
    const float Glint = pow(saturate(abs(dot(Input.Normal, HalfVector))), 48.0f);
    Color += Glint * 0.45f * saturate(Input.Progress * 8.0f) * float3(0.85f, 0.95f, 1.0f);

    // 깨진 단면. 바로 옆의 밝은 선과 안쪽의 옅은 그림자로 두께를 낸다.
    const float EdgePixels = Input.EdgeDistance / PixelSize;
    const float LineScale = max(1.0f, 1.0f / (PixelSize * 1080.0f));
    const float Bright = 1.0f - smoothstep(0.3f * LineScale, 1.3f * LineScale, EdgePixels);
    const float Shade = 1.0f - smoothstep(1.5f * LineScale, 7.0f * LineScale, EdgePixels);
    const float LineStrength = Cracked * (0.65f + 0.35f * Input.Seed.x);
    Color *= 1.0f - 0.35f * Shade * LineStrength;
    Color = lerp(Color, float3(0.88f, 0.95f, 1.0f), Bright * LineStrength * 0.8f);

    // 맞는 순간 충격 지점 주변만 짧게 번쩍인다.
    Color += exp(-Time * 14.0f) * exp(-FromImpact * 7.0f) * 0.8f;

    // 떨어지는 조각은 가장자리를 부드럽게 하고, 마지막에는 투명해진다.
    const float EdgeAlpha = Input.Progress > 0.0f
        ? saturate(Input.EdgeDistance / max(fwidth(Input.EdgeDistance), 1e-6f)) : 1.0f;
    const float Alpha = EdgeAlpha * (1.0f - smoothstep(0.85f, 1.0f, Input.Progress));
    return float4(saturate(Color), Alpha);
}
