#pragma once

#include "GameFramework/PlayerController.h"
#include "TopDownPlayerController.generated.h"

class UInputMappingContext;
struct FHitResult;
struct FInputActionValue;

// 우클릭한 지점으로 NavMesh 경로를 따라 이동한다. 휠클릭 드래그로 카메라 Yaw를 돌린다
UCLASS()
class ATopDownPlayerController : public APlayerController
{
	GENERATED_BODY()
public:
	ATopDownPlayerController();

	UPROPERTY(EditAnywhere)
	FString ClickMoveMappingContextPath = "Content/Input/IMC_ClickMove.inputcontext";
	UPROPERTY(EditAnywhere)
	FString SetDestinationActionPath = "Content/Input/IA_SetDestination.inputaction";
	UPROPERTY(EditAnywhere)
	FString CameraRotateActionPath = "Content/Input/IA_CameraRotate.inputaction";

	// 우클릭 지점 이동을 켜고 끈다. JRPG는 Lua SetClickMoveEnabled(false)로 끈다 (EVO-02)
	bool bClickMoveEnabled = true;

	// 마우스 시점 회전(휠 드래그·JRPG 숄더뷰 자유 시점)을 켜고 끈다. JRPG는 대화·도움말·진화 연출 중 Lua SetCameraLookEnabled(false) (EVO-03)
	bool bCameraLookEnabled = true;

	// 마우스 시점 회전 배율 (1 = 기본). JRPG 설정 메뉴가 Lua SetCameraLookSensitivity로 정한다 (UI-13)
	float CameraLookSensitivity = 1.0f;

protected:
	void SetupInputComponent() override;

private:
	void OnSetDestination();
	void OnCameraRotate(const FInputActionValue& Value);
	bool GetHitResultUnderCursor(FHitResult& OutHit) const;

	UInputMappingContext* ClickMoveMappingContext = nullptr;
};
