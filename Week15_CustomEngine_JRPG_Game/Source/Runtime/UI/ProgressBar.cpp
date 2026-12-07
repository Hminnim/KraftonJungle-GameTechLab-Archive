#include "EnginePCH.h"
#include "UI/ProgressBar.h"

UProgressBar::UProgressBar()
{
	Offsets = FVector4(0.0f, 0.0f, 300.0f, 24.0f);
}

void UProgressBar::SetPercent(float InPercent)
{
	Percent = FMath::Clamp(InPercent, 0.0f, 1.0f);
}

void UProgressBar::SetTrailPercent(float InPercent)
{
	TrailPercent = FMath::Clamp(InPercent, 0.0f, 1.0f);
}

void UProgressBar::Paint(FUIDrawList& DrawList, float ParentOpacity) const
{
	if (!IsVisible()) return;

	const float Opacity = ParentOpacity * RenderOpacity;

	if (BarFillType == EProgressBarFillType::RadialClockwise)
	{
		PaintRadial(DrawList, Opacity);
		return;
	}

	FLinearColor Background = BackgroundColor;
	Background.A *= Opacity;
	DrawList.AddRect(CachedRect, Background);

	const float Ratio = FMath::Clamp(Percent, 0.0f, 1.0f);
	const float TrailRatio = FMath::Clamp(TrailPercent, 0.0f, 1.0f);
	if (Ratio <= 0.0f && TrailRatio <= 0.0f) return;

	// 여백만큼 안쪽으로 줄인 영역
	const float PadX = FMath::Max(0.0f, BorderPadding.X * CachedScale);
	const float PadY = FMath::Max(0.0f, BorderPadding.Y * CachedScale);
	FUIRect Inner = CachedRect;
	Inner.X += PadX;
	Inner.Y += PadY;
	Inner.W = FMath::Max(0.0f, Inner.W - PadX * 2.0f);
	Inner.H = FMath::Max(0.0f, Inner.H - PadY * 2.0f);

	auto MakeFillRect = [&](float R) -> FUIRect
	{
		FUIRect Fill = Inner;
		switch (BarFillType)
		{
		case EProgressBarFillType::RightToLeft:
			Fill.W = Inner.W * R;
			Fill.X = Inner.X + Inner.W - Fill.W;
			break;
		case EProgressBarFillType::FillFromCenter:
			Fill.W = Inner.W * R;
			Fill.H = Inner.H * R;
			Fill.X = Inner.X + (Inner.W - Fill.W) * 0.5f;
			Fill.Y = Inner.Y + (Inner.H - Fill.H) * 0.5f;
			break;
		case EProgressBarFillType::FillFromCenterHorizontal:
			Fill.W = Inner.W * R;
			Fill.X = Inner.X + (Inner.W - Fill.W) * 0.5f;
			break;
		case EProgressBarFillType::FillFromCenterVertical:
			Fill.H = Inner.H * R;
			Fill.Y = Inner.Y + (Inner.H - Fill.H) * 0.5f;
			break;
		case EProgressBarFillType::TopToBottom:
			Fill.H = Inner.H * R;
			break;
		case EProgressBarFillType::BottomToTop:
			Fill.H = Inner.H * R;
			Fill.Y = Inner.Y + Inner.H - Fill.H;
			break;
		case EProgressBarFillType::LeftToRight:
		default:
			Fill.W = Inner.W * R;
			break;
		}
		return Fill;
	};

	// 칩 데미지 잔상 바 (Percent보다 클 때만 뒤쪽에 그린다)
	if (TrailRatio > Ratio)
	{
		FLinearColor TColor = TrailColor;
		TColor.A *= Opacity;
		DrawList.AddRect(MakeFillRect(TrailRatio), TColor);
	}

	if (Ratio > 0.0f)
	{
		FLinearColor FillColor = FillColorAndOpacity;
		FillColor.A *= Opacity;
		DrawList.AddRect(MakeFillRect(Ratio), FillColor);
	}
}

void UProgressBar::PaintRadial(FUIDrawList& DrawList, float Opacity) const
{
	// 화면 좌표는 Y가 아래로 향하므로 각도가 커지면 시계방향이다. -π/2 = 12시.
	constexpr float Pi = 3.14159265359f;
	constexpr float Start = -Pi * 0.5f;
	constexpr int32 FullSegments = 64;

	const FVector2 Center(CachedRect.X + CachedRect.W * 0.5f, CachedRect.Y + CachedRect.H * 0.5f);
	const float OuterR = FMath::Min(CachedRect.W, CachedRect.H) * 0.5f;
	if (OuterR <= 0.0f) return;
	const float InnerR = OuterR * FMath::Clamp(RadialInnerRatio, 0.0f, 0.98f);

	// 테두리 여백은 링 두께 방향으로만 적용한다.
	const float Pad = FMath::Max(0.0f, BorderPadding.X * CachedScale);
	const float FillOuter = FMath::Max(InnerR, OuterR - Pad);
	const float FillInner = FMath::Min(FillOuter, InnerR + Pad);

	FLinearColor Background = BackgroundColor;
	Background.A *= Opacity;
	DrawList.AddArcBand(Center, InnerR, OuterR, Start, Start + Pi * 2.0f, Background, FullSegments);

	auto DrawFill = [&](float R, FLinearColor Color)
	{
		if (R <= 0.0f || FillOuter <= FillInner) return;
		Color.A *= Opacity;
		const int32 Segments = FMath::Max(2, static_cast<int32>(FullSegments * R + 0.5f));
		DrawList.AddArcBand(Center, FillInner, FillOuter, Start, Start + Pi * 2.0f * R, Color, Segments);
	};

	const float Ratio = FMath::Clamp(Percent, 0.0f, 1.0f);
	const float TrailRatio = FMath::Clamp(TrailPercent, 0.0f, 1.0f);
	if (TrailRatio > Ratio) DrawFill(TrailRatio, TrailColor);
	DrawFill(Ratio, FillColorAndOpacity);
}