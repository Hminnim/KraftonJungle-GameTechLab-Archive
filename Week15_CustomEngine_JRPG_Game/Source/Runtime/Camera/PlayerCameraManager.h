#pragma once
#include "GameFramework/Actor.h"

#include "CameraModifier_CameraShake.h"
#include "Camera/DepthOfFieldSettings.h"
#include "Engine/PostProcessSettings.h"

#include "PlayerCameraManager.generated.h"

struct FMinimalViewInfo
{
	FVector Location;
	FRotator Rotation;
	float FOV = 60.0f;
	float AspectRatio = 16.0f / 9.0f;
	float OrthoWidth = 16.0f;
	float NearClip = 0.1f;
	float FarClip = 10000.0f;
	bool bIsOrthogonal = false;
	FDepthOfFieldSettings DepthOfField;
	FPostProcessSettings PostProcessSettings;
	float PostProcessBlendWeight = 0.0f;

	void BlendViewInfo(const FMinimalViewInfo& Other, float Alpha);
	FMatrix CalculateViewMatrix() const;
	FMatrix CalculateProjectionMatrix() const;
};

struct FViewTarget
{
	AActor* Target = nullptr;
	uint32 TargetUUID = 0; // 파괴감지용
	FMinimalViewInfo POV;

	void SetTarget(AActor* InTarget)
	{
		Target = InTarget;
		TargetUUID = InTarget ? InTarget->GetUUID() : 0;
	}
};

enum class EViewTargetBlendFunction : uint8
{
	Linear,// alpha = t
	Cubic, // alpha = 3t^2 - 2t^3
	EaseIn, // alpha = t^e
	EaseOut, // 1- (1-t)^e
	EaseInOut,
	SmoothStep,
};

struct FViewTargetTransitionParams
{
	float BlendTime = 0.0f;
	float BlendExp = 2.0f;
	EViewTargetBlendFunction BlendFunction = EViewTargetBlendFunction::Cubic;
	bool bLockOutgoing = false;
	float GetBlendAlpha(float TimePct) const;

};
class UCameraModifier;
class APlayerController;

// [GameJam3 B] 진화 "3D 이전" 단계의 직교 탑뷰. 뷰 타깃이 무엇이든 최종 시점을 위에서 내려다보는 직교로 바꾼다.
//   Mix 1 = 직교 탑뷰, 0 = 원래 카메라, 그 사이 = 돌리 줌 (아주 좁은 FOV 원근을 멀리 두고 화면 폭을 유지하며 FOV를 키우며 다가간다).
//   투영 행렬을 직접 섞으면 BlendViewInfo가 α 0.5에서 직교↔원근을 끊어 바꾸므로 이 방식으로 이어 붙인다.
struct FTopDownViewSettings
{
	float Mix = 0.0f;
	// 화면 가운데에 둘 지점. 액터 > 위치 > 플레이어 폰 > 원래 카메라 앞 10m 순서로 정한다
	AActor* FocusActor = nullptr;
	uint32 FocusActorUUID = 0;
	bool bHasFocusLocation = false;
	FVector FocusLocation;
	// 화면 위쪽이 가리킬 방향(도). 없으면 원래 카메라의 Yaw
	bool bHasYaw = false;
	float Yaw = 0.0f;
	float Width = 16.0f;     // 직교일 때 화면 가로 폭 (m)
	float Height = 60.0f;    // 직교 카메라 높이 (초점 위, m)
	float MinFOV = 2.0f;     // 돌리 줌이 시작하는 FOV (도). 작을수록 직교에 가깝다
	float ViewportAspect = 0.0f;  // 실제 화면 비율 (GameViewportClient가 채운다. 0이면 POV 값)
	float LastYaw = 0.0f;         // 마지막 프레임에 실제로 쓴 화면 위쪽 방향(도). 2D 도형을 화면 축에 맞출 때 Lua가 읽는다
};

UCLASS()
class APlayerCameraManager : public AActor
{
	GENERATED_BODY()
public:
	APlayerCameraManager() {};
	~APlayerCameraManager() override;

	void AddCameraModifier(UCameraModifier* Modifier);
	void RemoveCameraModifier(UCameraModifier* Modifier);
	UCameraModifier* FindCameraModifierByClass(UClass* ModifierClass) const;

	const FViewTarget& GetViewTarget() const { return ViewTarget; }
	const FMinimalViewInfo& GetCameraCachePOV() const { return CameraCachePOV; }
	
	bool HasCameraCache() const { return bCameraCacheValid; }
	bool IsActorAlive(AActor* Actor, uint32 UUID) const;
	bool IsBlending() const { return PendingViewTarget.Target != nullptr; }
	// 이 액터의 눈으로 카메라를 보겠다.
	void SetViewTarget(AActor* NewTarget, const FViewTargetTransitionParams& Params = {});
	void UpdateViewTarget(FViewTarget& OutVT, float DeltaTime);
	void UpdateCamera(float DeltaTime);
	void InitializeFor(APlayerController* PC);
	void CheckViewTarget(FViewTarget& VT);
	void ApplyCameraModifiers(float DeltaTime, FMinimalViewInfo& InOutPOV);

	// [GameJam3 B] 진화 2D 단계 탑뷰 (FTopDownViewSettings 참고). Lua SetTopDownView로 바꾼다
	FTopDownViewSettings TopDownView;
	void ApplyTopDownView(FMinimalViewInfo& InOutPOV);

	APlayerController* GetOwningPlayerController() const { return PlayerControllerOwner; }

	void StartCameraFade(float FromAlpha, float ToAlpha, float Duration, FLinearColor Color, bool bHoldWhenFinished);
	void UpdateFade(float DeltaTime);
	void StopCameraFade();

	UCameraShakeBase* StartCameraShake(UClass* ShakeClass, float Scale = 1.0f);
	void StopCameraShake(UCameraShakeBase* ShakeInstance, bool bImmediately = false);
	void StopAllCameraShakes(bool bImmediately = false);



	void SetLetterbox(float TargetAspect, float BlendTime);
	void UpdateLetterbox(float DeltaTime);

public:
	FLinearColor FadeColor{ 0, 0, 0, 1 };   // 지금은 초기값이 없음
	float FadeAmount = 0.0f;
	bool  bEnableFading = false;            // UE APlayerCameraManager::bEnableFading
	float LetterboxAmount = 0.0f;
	float LetterboxAspect = 2.39f;
	float LetterboxTarget = 0.0f;       // 추가
	float LetterboxBlendSpeed = 0.0f;   // 추가
	float VignetteIntensity = 0.0f;

	FVector2 FadeAlpha;
	float FadeTime;
	float FadeTimeRemaining;
	bool bHoldFadeWhenFinished;
	bool bAutoAnimateFade;       // false = SetManualCameraFade로 FadeAmount 직접 지정


	FName CameraStyle;
	FViewTarget ViewTarget;

protected:
	TArray<UCameraModifier*> ModifierList;
	APlayerController* PlayerControllerOwner = nullptr;
	FMinimalViewInfo CameraCachePOV;
	bool bCameraCacheValid = false;

	FViewTarget PendingViewTarget;
	FViewTargetTransitionParams BlendParams;
	float BlendTimeToGo = 0.0f;
	bool  bFreezeOutgoing = false;
};
