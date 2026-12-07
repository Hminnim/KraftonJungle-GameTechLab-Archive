#pragma once

#include "UI/Widget.h"
#include "ProgressBar.generated.h"

// UE EProgressBarFillType과 순서·이름이 같다. 파일에는 항목 이름으로 저장된다.
UENUM()
enum class EProgressBarFillType : uint8
{
	LeftToRight = 0,
	RightToLeft = 1,
	FillFromCenter = 2,             // 가로세로 모두 가운데에서 바깥으로
	FillFromCenterHorizontal = 3,
	FillFromCenterVertical = 4,
	TopToBottom = 5,
	BottomToTop = 6,
	RadialClockwise = 7,            // 도넛: 12시에서 시계방향으로 채운다 (UE에는 없는 확장)
};

// UE UProgressBar의 축소판. 배경 위에 Percent만큼 채움을 그린다.
// 텍스처 스타일(WidgetStyle)과 마퀴는 없고 색만 쓴다.
// 맞았을 때 잔상(trail)은 위젯 기능이 아니다. 바 두 개를 겹치고 뒤쪽 바를 Lua에서 늦게 따라가게 만든다.
UCLASS()
class UProgressBar : public UWidget
{
	GENERATED_BODY()

public:
	UProgressBar();

	// 0~1로 잘라서 넣는다.
	void SetPercent(float InPercent);
	float GetPercent() const { return Percent; }

	// 선택형 칩 데미지 잔상 (기본 0 = 미사용). Lua에서 Percent보다 크게 두면 뒤쪽 잔상 바를 그린다.
	void SetTrailPercent(float InPercent);
	float GetTrailPercent() const { return TrailPercent; }
	void SetTrailColor(const FLinearColor& InColor) { TrailColor = InColor; }

	void SetFillColorAndOpacity(const FLinearColor& InColor) { FillColorAndOpacity = InColor; }

	virtual void Paint(FUIDrawList& DrawList, float ParentOpacity) const override;

private:
	void PaintRadial(FUIDrawList& DrawList, float Opacity) const;

public:
	UPROPERTY(EditAnywhere)
	float Percent = 1.0f;
	UPROPERTY(EditAnywhere)
	EProgressBarFillType BarFillType = EProgressBarFillType::LeftToRight;
	UPROPERTY(EditAnywhere)
	FLinearColor FillColorAndOpacity = FLinearColor(0.20f, 0.85f, 0.35f, 1.0f);
	UPROPERTY(EditAnywhere)
	FLinearColor BackgroundColor = FLinearColor(0.05f, 0.05f, 0.07f, 0.85f);   // UE는 WidgetStyle.BackgroundImage
	// 디자인 해상도 기준 픽셀. 배경 안쪽으로 채움을 줄이는 여백이다.
	UPROPERTY(EditAnywhere)
	FVector2 BorderPadding = FVector2(2.0f, 2.0f);
	// RadialClockwise 전용: 안쪽 반지름 / 바깥 반지름 (0 = 꽉 찬 원, 1에 가까울수록 얇은 링)
	UPROPERTY(EditAnywhere)
	float RadialInnerRatio = 0.62f;

	// 런타임 전용 잔상 상태 (직렬화하지 않음)
	float TrailPercent = 0.0f;
	FLinearColor TrailColor = FLinearColor(0.95f, 0.87f, 0.69f, 0.85f);
};