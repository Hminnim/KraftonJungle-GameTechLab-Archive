#pragma once

#include "Containers/Array.h"
#include "Core/Types.h"
#include "Math/Vector.h"
#include "Render/Buffer.h"
#include "Render/PipelineState.h"
#include "Render/Texture2D.h"

// 파편 메시의 정점. ScreenShatter.hlsl의 FShardVertex와 배치가 같아야 한다.
// 좌표는 화면 높이를 1로 하고 화면 중앙이 원점이며 Y는 아래쪽이다.
struct FScreenShatterVertex
{
	float Position[2];
	float Center[2];
	float EdgeDistance;
	float Delay;
	float Drift[2];
	float SpinAxis[3];
	float Spin;
	float Toward;
	float Seed[3];
};
static_assert(sizeof(FScreenShatterVertex) == 64);

// 화면 깨짐 효과. 직전 프레임의 화면(게임 UI 포함)을 저장해 유리처럼 금이 가고 떨어지게 그린다.
// 파편이 떨어진 자리에는 그 아래의 현재 화면이 보인다.
// 그래서 Start와 같은 프레임에 장면을 바꿔도 깨지는 것은 바꾸기 전 화면이다.
// 시간은 실제 시간으로 흐르므로 히트스톱과 시간 배율의 영향을 받지 않는다.
class FScreenShatterRenderer
{
public:
	// ImpactX, ImpactY는 충격 지점의 화면 비율 좌표(왼쪽 위 0,0 / 오른쪽 아래 1,1)이다.
	// 재생 중에 다시 부르면 지금 보이는 화면(떨어지는 파편 포함)을 새로 깬다.
	void Start(float ImpactX, float ImpactY, float InCrackTime, float InFallTime);
	void Stop();
	bool IsActive() const { return bActive; }

	// 이번 프레임을 그리기 전에 부른다. ScreenColor에 아직 직전 프레임이 남아 있을 때 저장한다.
	void BeginFrame(FTexture2D* ScreenColor, float RealDeltaTime);
	// 씬과 게임 UI를 모두 그린 뒤 ScreenColor 위에 파편을 그린다.
	void Render(FTexture2D* ScreenColor);

private:
	bool InitResources();
	bool CaptureScreen(FTexture2D* ScreenColor);
	// 충격 지점에서 뻗는 금을 따라 화면을 조각으로 나눠 정점 버퍼를 채운다.
	bool BuildShards(float InAspect);

	FShaderProgram* Shader = nullptr;
	FPipelineState PipelineState;
	TUniquePtr<FConstantBuffer> ConstantBuffer;
	TUniquePtr<FStructuredBuffer> VertexBuffer;
	TUniquePtr<FTexture2D> CapturedScreen;

	uint32 VertexCount = 0;
	uint32 RandomSeed = 1;
	float Impact[2] = { 0.5f, 0.5f };   // 화면 비율 좌표
	float Aspect = 1.0f;
	float MaxDistance = 1.0f;
	float Time = 0.0f;
	float CrackTime = 0.0f;
	float FallTime = 1.0f;
	bool bActive = false;
	bool bCapturePending = false;
};
