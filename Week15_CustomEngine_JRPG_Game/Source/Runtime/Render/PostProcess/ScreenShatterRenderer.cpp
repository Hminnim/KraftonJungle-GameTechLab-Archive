#include "EnginePCH.h"
#include "Render/PostProcess/ScreenShatterRenderer.h"
#include "Core/Misc/Paths.h"
#include "Render/RenderCommand.h"
#include "Render/RenderResourceManager.h"

#include <algorithm>
#include <cmath>
#include <random>
#include <vector>

namespace
{
	constexpr uint32 MaxShardVertices = 8192;
	constexpr float Pi = 3.14159265f;
	// 장면을 불러오느라 한 프레임이 길어져도 효과가 건너뛰지 않게 한 프레임에 흐르는 시간을 제한한다.
	constexpr float MaxFrameTime = 0.05f;

	struct alignas(16) FScreenShatterData
	{
		float Impact[2];
		float Aspect;
		float Time;
		float CrackTime;
		float FallTime;
		float MaxDistance;
		float PixelSize;
	};
	static_assert(sizeof(FScreenShatterData) == 32);

	struct FPoint
	{
		float X = 0.0f;
		float Y = 0.0f;
	};

	struct FShard
	{
		std::vector<FPoint> Polygon;
		FPoint Center;
		float Distance = 0.0f;   // 충격 지점에서 무게중심까지
		float Delay = 0.0f;
	};

	// 볼록 다각형에서 점 Origin을 지나고 법선이 Normal인 직선의 뒤쪽만 남긴다.
	std::vector<FPoint> ClipBehind(const std::vector<FPoint>& Polygon, const FPoint& Origin, const FPoint& Normal)
	{
		std::vector<FPoint> Result;
		Result.reserve(Polygon.size() + 1);
		for (size_t Index = 0; Index < Polygon.size(); ++Index)
		{
			const FPoint& P = Polygon[Index];
			const FPoint& Q = Polygon[(Index + 1) % Polygon.size()];
			const float SideP = (P.X - Origin.X) * Normal.X + (P.Y - Origin.Y) * Normal.Y;
			const float SideQ = (Q.X - Origin.X) * Normal.X + (Q.Y - Origin.Y) * Normal.Y;
			if (SideP <= 0.0f) Result.push_back(P);
			if ((SideP < 0.0f && SideQ > 0.0f) || (SideP > 0.0f && SideQ < 0.0f))
			{
				const float T = SideP / (SideP - SideQ);
				Result.push_back({ P.X + (Q.X - P.X) * T, P.Y + (Q.Y - P.Y) * T });
			}
		}
		return Result;
	}

	FPoint Direction(float Angle) { return { std::cos(Angle), std::sin(Angle) }; }
	FPoint Negate(const FPoint& P) { return { -P.X, -P.Y }; }

	// 넓이가 거의 없는 조각이면 false
	bool ComputeCentroid(const std::vector<FPoint>& Polygon, FPoint& OutCenter)
	{
		if (Polygon.size() < 3) return false;

		const FPoint& Origin = Polygon[0];
		float DoubleArea = 0.0f;
		float SumX = 0.0f;
		float SumY = 0.0f;
		for (size_t Index = 1; Index + 1 < Polygon.size(); ++Index)
		{
			const float AX = Polygon[Index].X - Origin.X;
			const float AY = Polygon[Index].Y - Origin.Y;
			const float BX = Polygon[Index + 1].X - Origin.X;
			const float BY = Polygon[Index + 1].Y - Origin.Y;
			const float Cross = AX * BY - AY * BX;
			DoubleArea += Cross;
			SumX += (AX + BX) * Cross;
			SumY += (AY + BY) * Cross;
		}
		if (std::abs(DoubleArea) < 1e-7f) return false;

		OutCenter = { Origin.X + SumX / (3.0f * DoubleArea), Origin.Y + SumY / (3.0f * DoubleArea) };
		return true;
	}
}

void FScreenShatterRenderer::Start(float ImpactX, float ImpactY, float InCrackTime, float InFallTime)
{
	Impact[0] = std::clamp(ImpactX, 0.0f, 1.0f);
	Impact[1] = std::clamp(ImpactY, 0.0f, 1.0f);
	CrackTime = std::max(InCrackTime, 0.0f);
	FallTime = std::max(InFallTime, 0.05f);
	Time = 0.0f;
	bActive = true;
	bCapturePending = true;
}

void FScreenShatterRenderer::Stop()
{
	bActive = false;
	bCapturePending = false;
	CapturedScreen.reset();
}

void FScreenShatterRenderer::BeginFrame(FTexture2D* ScreenColor, float RealDeltaTime)
{
	if (!bActive) return;

	if (bCapturePending)
	{
		bCapturePending = false;
		if (!ScreenColor || !ScreenColor->GetHeight() || !InitResources() || !CaptureScreen(ScreenColor) ||
			!BuildShards(static_cast<float>(ScreenColor->GetWidth()) / static_cast<float>(ScreenColor->GetHeight())))
		{
			HTR_LOG(Warning, "Screen shatter: failed to prepare resources");
			Stop();
		}
		return;
	}

	Time += std::clamp(RealDeltaTime, 0.0f, MaxFrameTime);
	if (Time >= CrackTime + FallTime) Stop();
}

void FScreenShatterRenderer::Render(FTexture2D* ScreenColor)
{
	if (!bActive || !ScreenColor || !CapturedScreen || !VertexCount) return;
	const uint32 Width = ScreenColor->GetWidth();
	const uint32 Height = ScreenColor->GetHeight();
	if (!Width || !Height) return;

	FScreenShatterData Data{};
	Data.Impact[0] = (Impact[0] - 0.5f) * Aspect;
	Data.Impact[1] = Impact[1] - 0.5f;
	Data.Aspect = Aspect;
	Data.Time = Time;
	Data.CrackTime = CrackTime;
	Data.FallTime = FallTime;
	Data.MaxDistance = MaxDistance;
	Data.PixelSize = 1.0f / static_cast<float>(Height);
	RenderCommand::UpdateBufferData(ConstantBuffer.get(), &Data, sizeof(Data));

	constexpr EShaderBindFlagBits Pixel = EShaderBindFlagBits::Pixel;
	constexpr EShaderBindFlagBits Vertex = EShaderBindFlagBits::Vertex;
	RenderCommand::BindRenderPassNoClear(ScreenColor, nullptr, Width, Height);
	RenderCommand::BindPipelineState(PipelineState);
	RenderCommand::BindVertexBuffer(nullptr);
	RenderCommand::BindSamplerState(0, ESamplerState::LinearClamp, Pixel);
	RenderCommand::BindConstantBuffer(0, ConstantBuffer.get(), Vertex);
	RenderCommand::BindConstantBuffer(0, ConstantBuffer.get(), Pixel);
	RenderCommand::BindShaderResource(0, VertexBuffer.get(), Vertex);
	RenderCommand::BindShaderResource(1, CapturedScreen.get(), Pixel);
	RenderCommand::Draw(VertexCount);
	RenderCommand::UnbindShaderResources(0, 1, Vertex);
	RenderCommand::UnbindShaderResources(1, 1, Pixel);
	RenderCommand::EndRenderPass();
}

bool FScreenShatterRenderer::InitResources()
{
	if (!Shader)
	{
		Shader = FRenderResourceManager::GetShaderProgram(HITORI_ENGINE_SHADER("ScreenShatter.hlsl"));
		PipelineState.Shader = Shader;
		PipelineState.Topology = EPrimitiveTopology::TriangleList;
		PipelineState.RasterizerState = ERasterizerState::SolidNone;   // 도는 파편은 뒷면도 보인다.
		PipelineState.BlendState = EBlendState::AlphaBlend;
		PipelineState.DepthStencilState = EDepthStencilState::Disabled;
	}
	if (!ConstantBuffer)
		ConstantBuffer = RenderCommand::CreateConstantBuffer(sizeof(FScreenShatterData));
	if (!VertexBuffer)
		VertexBuffer = RenderCommand::CreateDynamicStructuredBuffer(MaxShardVertices, sizeof(FScreenShatterVertex));
	return Shader && Shader->VertexShader && Shader->PixelShader && ConstantBuffer && VertexBuffer && VertexBuffer->GetSRV();
}

bool FScreenShatterRenderer::CaptureScreen(FTexture2D* ScreenColor)
{
	if (!CapturedScreen || CapturedScreen->GetWidth() != ScreenColor->GetWidth() ||
		CapturedScreen->GetHeight() != ScreenColor->GetHeight() || CapturedScreen->GetFormat() != ScreenColor->GetFormat())
	{
		FTextureDesc Desc{};
		Desc.Width = ScreenColor->GetWidth();
		Desc.Height = ScreenColor->GetHeight();
		Desc.Format = ScreenColor->GetTextureFormat();
		Desc.BindFlags = ETextureBindFlags::ShaderResource;
		CapturedScreen = RenderCommand::CreateTexture2D(Desc);
	}
	if (!CapturedScreen || !CapturedScreen->GetRawPtr() || !CapturedScreen->GetSRV()) return false;

	RenderCommand::CopyTexture(CapturedScreen.get(), ScreenColor);
	return true;
}

bool FScreenShatterRenderer::BuildShards(float InAspect)
{
	Aspect = InAspect;
	const float HalfWidth = 0.5f * Aspect;
	const FPoint Hit{ (Impact[0] - 0.5f) * Aspect, Impact[1] - 0.5f };
	MaxDistance = std::hypot(std::abs(Hit.X) + HalfWidth, std::abs(Hit.Y) + 0.5f);

	std::mt19937 Random(RandomSeed++);
	std::uniform_real_distribution<float> Unit(0.0f, 1.0f);
	std::uniform_real_distribution<float> Signed(-1.0f, 1.0f);

	std::vector<FShard> Shards;
	const auto AddShard = [&](std::vector<FPoint> Polygon)
	{
		FShard Shard;
		if (!ComputeCentroid(Polygon, Shard.Center)) return;
		Shard.Polygon = std::move(Polygon);
		Shard.Distance = std::hypot(Shard.Center.X - Hit.X, Shard.Center.Y - Hit.Y);
		Shard.Delay = std::clamp(0.75f * Shard.Distance / MaxDistance + 0.25f * Unit(Random), 0.0f, 1.0f);
		Shards.push_back(std::move(Shard));
	};

	// 충격 지점에서 뻗는 금으로 화면을 쐐기로 나누고, 쐐기마다 가로지르는 금을 바깥으로 갈수록 드물게 넣는다.
	constexpr int32 WedgeCount = 15;
	const std::vector<FPoint> Screen = { { -HalfWidth, -0.5f }, { HalfWidth, -0.5f }, { HalfWidth, 0.5f }, { -HalfWidth, 0.5f } };
	const float Phase = Unit(Random) * 2.0f * Pi;
	float Angles[WedgeCount + 1];
	for (int32 Index = 0; Index < WedgeCount; ++Index)
		Angles[Index] = Phase + (Index + 0.38f * Signed(Random)) * 2.0f * Pi / WedgeCount;
	Angles[WedgeCount] = Angles[0] + 2.0f * Pi;

	for (int32 Index = 0; Index < WedgeCount; ++Index)
	{
		const float Begin = Angles[Index];
		const float End = Angles[Index + 1];
		std::vector<FPoint> Rest = ClipBehind(Screen, Hit, Direction(Begin - 0.5f * Pi));
		Rest = ClipBehind(Rest, Hit, Direction(End + 0.5f * Pi));

		const float Middle = 0.5f * (Begin + End);
		float Radius = 0.03f + 0.04f * Unit(Random);
		while (Radius < MaxDistance && Rest.size() >= 3)
		{
			const FPoint Cut{ Hit.X + std::cos(Middle) * Radius, Hit.Y + std::sin(Middle) * Radius };
			const FPoint Normal = Direction(Middle + 0.6f * Signed(Random));
			std::vector<FPoint> Piece = ClipBehind(Rest, Cut, Normal);
			Rest = ClipBehind(Rest, Cut, Negate(Normal));

			// 큰 조각은 바깥쪽으로 비스듬히 한 번 더 갈라진다.
			FPoint Center;
			if (Radius > 0.16f && Unit(Random) < 0.7f && ComputeCentroid(Piece, Center))
			{
				const FPoint Side = Direction(Middle + 0.5f * Pi + 0.5f * Signed(Random));
				AddShard(ClipBehind(Piece, Center, Side));
				AddShard(ClipBehind(Piece, Center, Negate(Side)));
			}
			else
			{
				AddShard(std::move(Piece));
			}
			Radius *= 1.5f + 0.6f * Unit(Random);
		}
		AddShard(std::move(Rest));
	}

	// 먼저 떨어지는 조각이 카메라에 더 가까우므로 나중에 그린다.
	std::sort(Shards.begin(), Shards.end(), [](const FShard& A, const FShard& B) { return A.Delay > B.Delay; });

	std::vector<FScreenShatterVertex> Vertices;
	for (const FShard& Shard : Shards)
	{
		if (Vertices.size() + Shard.Polygon.size() * 3 > MaxShardVertices) return false;

		FScreenShatterVertex Base{};
		Base.Center[0] = Shard.Center.X;
		Base.Center[1] = Shard.Center.Y;
		Base.Delay = Shard.Delay;

		// 충격 지점에서 바깥으로 밀려나며 흩어진다. 가까울수록 세게 튄다.
		const float Push = 0.45f * std::exp(-2.0f * Shard.Distance) + 0.08f;
		const float InvDistance = 1.0f / std::max(Shard.Distance, 1e-3f);
		Base.Drift[0] = (Shard.Center.X - Hit.X) * InvDistance * Push + 0.06f * Signed(Random);
		Base.Drift[1] = (Shard.Center.Y - Hit.Y) * InvDistance * Push * 0.5f - 0.12f * Unit(Random);
		Base.Toward = 0.15f + 0.45f * Unit(Random);

		const float AxisAngle = Unit(Random) * 2.0f * Pi;
		const float AxisZ = 0.5f * Signed(Random);
		const float AxisXY = std::sqrt(1.0f - AxisZ * AxisZ);
		Base.SpinAxis[0] = std::cos(AxisAngle) * AxisXY;
		Base.SpinAxis[1] = std::sin(AxisAngle) * AxisXY;
		Base.SpinAxis[2] = AxisZ;
		Base.Spin = 1.5f + 3.5f * Unit(Random);
		for (float& Value : Base.Seed) Value = Signed(Random);

		for (size_t Index = 0; Index < Shard.Polygon.size(); ++Index)
		{
			const FPoint& P = Shard.Polygon[Index];
			const FPoint& Q = Shard.Polygon[(Index + 1) % Shard.Polygon.size()];
			const float EdgeX = Q.X - P.X;
			const float EdgeY = Q.Y - P.Y;
			const float Length = std::hypot(EdgeX, EdgeY);
			if (Length < 1e-6f) continue;

			FScreenShatterVertex Center = Base;
			Center.Position[0] = Shard.Center.X;
			Center.Position[1] = Shard.Center.Y;
			Center.EdgeDistance = std::abs(EdgeX * (Shard.Center.Y - P.Y) - EdgeY * (Shard.Center.X - P.X)) / Length;
			Vertices.push_back(Center);

			FScreenShatterVertex Corner = Base;
			Corner.Position[0] = P.X;
			Corner.Position[1] = P.Y;
			Vertices.push_back(Corner);
			Corner.Position[0] = Q.X;
			Corner.Position[1] = Q.Y;
			Vertices.push_back(Corner);
		}
	}

	VertexCount = static_cast<uint32>(Vertices.size());
	if (!VertexCount) return false;
	RenderCommand::UpdateBufferData(VertexBuffer.get(), Vertices.data(), VertexCount * static_cast<uint32>(sizeof(FScreenShatterVertex)));
	return true;
}
