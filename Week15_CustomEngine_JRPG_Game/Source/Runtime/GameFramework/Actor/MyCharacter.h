#pragma once

#include "GameFramework/Character.h"
#include "MyCharacter.generated.h"

class USpringArmComponent;
class UCameraComponent;
struct FHitResult;

UCLASS()
class AMyCharacter : public ACharacter
{
	GENERATED_BODY()

public:
	AMyCharacter();

	// ACharacter는 루트를 직접 돌리지만, 여기서는 PlayerController가 갱신한 ControlRotation을
	// SpringArm/Camera가 읽으므로 몸은 돌리지 않는다
	virtual void AddControllerYawInput(float Value) override {}
	virtual void AddControllerPitchInput(float Value) override {}
	virtual void BeginPlay() override;
	// 필드 걷기/질주 속도를 Shift 상태에 맞춰 MaxWalkSpeed에 넣는다 (SprintSpeed > 0일 때만)
	virtual void Tick(float DeltaTime) override;
	// Super(IA_Move / IA_Look) 위에 IA_Jump(Space), IA_Attack(LMB)을 추가한다
	virtual void SetupPlayerInputComponent(UEnhancedInputComponent* PlayerInputComponent) override;

	virtual FRotator GetMovementInputRotation() const override;

	// Lua AnimGraph를 쓸 때 Attack/SetIsHit가 켜는 Bool 변수 이름
	static constexpr const char* AttackingVariable = "IsAttacking";
	static constexpr const char* JumpingVariable = "IsJumping";
	static constexpr const char* HitVariable = "IsHit";

	void Attack();
	// 바닥에 있을 때만 뛰고 AnimGraph의 IsJumping을 켠다. 착지(Landed)에서 끈다
	virtual void Jump() override;
	virtual void Landed(const FHitResult& Hit) override;
	// 공격 Sweep 결과를 받는다. 맞은 액터가 AMyCharacter면 피격 처리한다
	void DetectedHit(const FHitResult& Hit);
	void SetIsHit();

	// 좌클릭 공격·우클릭 테스트 이동 (데모 씬용). JRPG 필드는 Lua SetDemoActionsEnabled(false)로 끈다
	bool bDemoActionsEnabled = true;
	// 점프 입력을 받을지. JRPG는 대화·전투 중에 Lua SetJumpEnabled(false)로 끈다
	bool bJumpEnabled = true;
	// 필드 이동 속도 (cm/s). 기본은 걷기, Shift를 누르는 동안 질주. SprintSpeed가 0이면 끈다 (MaxWalkSpeed 그대로)
	// JRPG는 Lua SetFieldMoveSpeeds(walk, sprint)로 넣는다 (EVO-07)
	float WalkSpeed = 0.0f;
	float SprintSpeed = 0.0f;
	bool IsSprinting() const { return bSprinting; }

	USpringArmComponent* SpringArmComponent = nullptr;
	UCameraComponent* CameraComponent = nullptr;

	UPROPERTY(EditAnywhere)
	FString CharacterMappingContextPath = "Content/Input/IMC_Character.inputcontext";
	UPROPERTY(EditAnywhere)
	FString JumpActionPath = "Content/Input/IA_Jump.inputaction";
	UPROPERTY(EditAnywhere)
	FString AttackActionPath = "Content/Input/IA_Attack.inputaction";
	UPROPERTY(EditAnywhere)
	FString NavMoveActionPath = "Content/Input/IA_NavMove.inputaction";

protected:
	UInputAction* JumpAction = nullptr;
	UInputAction* AttackAction = nullptr;
	UInputAction* NavMoveAction = nullptr;
	UInputMappingContext* CharacterMappingContext = nullptr;

private:
	void StartTestNavMove();
	bool bSprinting = false;
};
