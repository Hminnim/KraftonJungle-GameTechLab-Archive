#include "EnginePCH.h"
#include "UI/Border.h"

#include "Asset/AssetManager.h"

#include <algorithm>

UBorder::UBorder()
{
	Offsets = FVector4(0.0f, 0.0f, 300.0f, 200.0f);
}

void UBorder::ResolveTexture()
{
	Texture = TexturePath.empty() ? nullptr : UAssetManager::Get().LoadTexture(TexturePath, false);
}

void UBorder::PostEditChangeProperty(const FProperty& Property)
{
	if (Property.Name == "TexturePath")
		ResolveTexture();
}

void UBorder::SetGeometry(const FUIRect& InRect, float InScale)
{
	UWidget::SetGeometry(InRect, InScale);   // 자식은 Padding 안쪽 영역 기준으로 배치한다
	const float S = CachedScale;
	FUIRect Inner;
	Inner.X = CachedRect.X + Padding.X * S;
	Inner.Y = CachedRect.Y + Padding.Y * S;
	Inner.W = std::max(0.0f, CachedRect.W - (Padding.X + Padding.Z) * S);
	Inner.H = std::max(0.0f, CachedRect.H - (Padding.Y + Padding.W) * S);
	const FUIGeometry Content{ Inner, S };
	for (UWidget* Child : Children)
		if (!Child->IsCollapsed())
			Child->Arrange(Content);
}

void UBorder::Paint(FUIDrawList& DrawList, float ParentOpacity) const
{
	if (!IsVisible()) return;
	FLinearColor Color = BrushColor;
	Color.A *= ParentOpacity * RenderOpacity;
	if (Texture) DrawList.AddImage(CachedRect, Texture, Color);
	else DrawList.AddRect(CachedRect, Color);
	Super::Paint(DrawList, ParentOpacity);
}
