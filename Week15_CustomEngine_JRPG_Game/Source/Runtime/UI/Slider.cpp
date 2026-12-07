#include "EnginePCH.h"
#include "UI/Slider.h"

#include <algorithm>
#include <cmath>

USlider::USlider()
{
	Offsets = FVector4(0.0f, 0.0f, 300.0f, 24.0f);
}

void USlider::SetValue(float InValue)
{
	const float Lo = std::min(MinValue, MaxValue);
	const float Hi = std::max(MinValue, MaxValue);
	float V = std::clamp(InValue, Lo, Hi);
	if (StepSize > 0.0f) V = std::clamp(Lo + std::round((V - Lo) / StepSize) * StepSize, Lo, Hi);
	Value = V;
}

void USlider::SetTrailPercent(float InPercent)
{
	TrailPercent = std::clamp(InPercent, 0.0f, 1.0f);
}

void USlider::SetValueFromX(float X)
{
	// 손잡이 중심이 움직이는 구간: 양 끝에서 손잡이 반만큼 안쪽
	const float Half = HandleSize * CachedScale * 0.5f;
	const float Track = std::max(1.0f, CachedRect.W - Half * 2.0f);
	const float T = std::clamp((X - CachedRect.X - Half) / Track, 0.0f, 1.0f);
	const float Old = Value;
	SetValue(MinValue + (MaxValue - MinValue) * T);
	if (Value != Old && OnValueChanged) OnValueChanged(Value);
}

bool USlider::OnMouseButtonDownAt(float X, float Y)
{
	bDragging = true;
	SetValueFromX(X);
	return true;
}

void USlider::OnMouseDrag(float X, float Y)
{
	if (bDragging) SetValueFromX(X);
}

void USlider::Paint(FUIDrawList& DrawList, float ParentOpacity) const
{
	if (!IsVisible()) return;
	const float Opacity = ParentOpacity * RenderOpacity;
	const float S = CachedScale;
	const float Half = HandleSize * S * 0.5f;
	const float MidY = CachedRect.Y + CachedRect.H * 0.5f;
	const float Thick = BarThickness * S;
	const float Range = MaxValue - MinValue;
	const float T = Range != 0.0f ? std::clamp((Value - MinValue) / Range, 0.0f, 1.0f) : 0.0f;
	const float HandleX = CachedRect.X + Half + (CachedRect.W - Half * 2.0f) * T;

	FLinearColor Bar = BarColor;
	Bar.A *= Opacity;
	DrawList.AddRect(FUIRect{ CachedRect.X, MidY - Thick * 0.5f, CachedRect.W, Thick }, Bar);

	// 칩 데미지 잔상 바 (TrailPercent > T일 때 채움 바 뒤쪽에 그린다)
	const float TrailT = std::clamp(TrailPercent, 0.0f, 1.0f);
	if (TrailT > T)
	{
		const float TrailX = CachedRect.X + Half + (CachedRect.W - Half * 2.0f) * TrailT;
		FLinearColor TColor = TrailColor;
		TColor.A *= Opacity;
		DrawList.AddRect(FUIRect{ CachedRect.X, MidY - Thick * 0.5f, TrailX - CachedRect.X, Thick }, TColor);
	}

	FLinearColor Fill = FillColor;
	Fill.A *= Opacity;
	DrawList.AddRect(FUIRect{ CachedRect.X, MidY - Thick * 0.5f, HandleX - CachedRect.X, Thick }, Fill);

	// 손잡이: 올리거나 끄는 동안 조금 밝게
	FLinearColor Handle = HandleColor;
	if (bHovered || bDragging)
	{
		Handle.R = std::min(1.0f, Handle.R + 0.1f);
		Handle.G = std::min(1.0f, Handle.G + 0.1f);
		Handle.B = std::min(1.0f, Handle.B + 0.1f);
	}
	Handle.A *= Opacity;
	DrawList.AddRect(FUIRect{ HandleX - Half, MidY - Half, Half * 2.0f, Half * 2.0f }, Handle);
}
