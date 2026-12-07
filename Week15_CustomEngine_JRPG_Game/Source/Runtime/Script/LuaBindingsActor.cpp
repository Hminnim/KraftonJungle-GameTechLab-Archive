#include "EnginePCH.h"
#include "LuaBindingsInternal.h"

#include "Components/MovementComponent.h"
#include "Components/PrimitiveComponent.h"
#include "Components/SceneComponent.h"
#include "Components/ParticleSubUVComponent.h"
#include "Components/ParticleSystemComponent.h"
#include "Components/SkeletalMeshComponent.h"
#include "Components/AudioComponent.h"
#include "Components/MeshComponent.h"
#include "Components/StaticMeshComponent.h"
#include "Render/Mesh.h"
#include "Render/SkeletalMesh.h"
#include "Components/LightComponentBase.h"
#include "Components/PointLightComponent.h"
#include "Components/SkyLightComponent.h"
#include "Components/ExponentialHeightFogComponent.h"
#include "Render/MaterialInstanceDynamic.h"
#include "Render/Texture2D.h"
#include "GameFramework/Actor.h"
#include "GameFramework/SpringArmComponent.h"
#include "GameFramework/PlayerController.h"
#include "GameFramework/Character.h"
#include "GameFramework/Actor/MyCharacter.h"
#include "Script/LuaActorRef.h"
#include "Engine/World.h"
#include "Engine/Level.h"
#include "Asset/AssetManager.h"
#include "Engine/Classes/Sound/SoundWave.h"
#include "Core/Misc/Paths.h"
#include "Serialization/MemoryWriter.h"
#include "Serialization/StructuredArchive.h"
#include "Serialization/StructuredArchiveSlots.h"
#include "Serialization/Formatter/JsonArchiveOutputFormatter.h"
#include <fstream>
#include "Animation/AnimSequence.h"
#include "Collision/HitResult.h"
#include "Collision/Ray.h"
#include "Physics/PhysicsScene.h"
#include "Camera/PlayerCameraManager.h"
#include "Landscape/Landscape.h"
#include "Camera/CameraComponent.h"
#include "LevelSequence/LevelSequenceActor.h"
#include "LevelSequence/LevelSequencePlayer.h"

// FVector/FRotator, Actor, Component 바인딩

namespace
{
	static ULevelSequencePlayer* SequencePlayerOf(const FLuaActorRef& Ref)
	{
		ALevelSequenceActor* SeqActor = Cast<ALevelSequenceActor>(&Deref(Ref));
		if (!SeqActor) throw sol::error("Actor is not a LevelSequenceActor.");
		if (!SeqActor->GetSequencePlayer()) SeqActor->InitializePlayer();
		return SeqActor->GetSequencePlayer();
	}

	UMovementComponent* FindFirstMovement(AActor& Actor)
	{
		for (UActorComponent* Comp : Actor.GetComponents())
		{
			if (UMovementComponent* MoveComp = Cast<UMovementComponent>(Comp))
			{
				return MoveComp;
			}
		}
		return nullptr;
	}

	UPrimitiveComponent& PrimitiveOf(const FLuaComponentRef& Ref)
	{
		if (auto* Primitive = Cast<UPrimitiveComponent>(&Deref(Ref))) return *Primitive;
		throw sol::error("Component is not a primitive component.");
	}

	UMeshComponent& MeshOf(const FLuaComponentRef& Ref)
	{
		if (auto* Mesh = Cast<UMeshComponent>(&Deref(Ref))) return *Mesh;
		throw sol::error("Component is not a mesh component.");
	}

	// 슬롯을 이 컴포넌트 전용 MID로 (이미 MID면 그대로)
	UMaterialInstanceDynamic& DynamicMaterialOf(const FLuaComponentRef& Ref, int32 Slot)
	{
		UMeshComponent& Mesh = MeshOf(Ref);
		if (Slot < 0 || Slot >= Mesh.GetNumMaterials())
			throw sol::error("Material slot out of range: " + std::to_string(Slot));
		UMaterialInstanceDynamic* Instance = Mesh.CreateDynamicMaterialInstance(Slot);
		if (!Instance)
			throw sol::error("Could not create a dynamic material instance.");
		return *Instance;
	}

	UParticleSubUVComponent& ParticleComponent(const FLuaActorRef& Ref)
	{
		for (UActorComponent* Comp : Deref(Ref).GetComponents())
			if (auto* Particle = Cast<UParticleSubUVComponent>(Comp)) return *Particle;
		throw sol::error("Actor does not have a ParticleSubUVComponent.");
	}

	// "Cube"·"Capsule" 같은 기본 도형 이름 또는 Content 경로
	UStaticMesh& StaticMeshByPath(const FString& Path)
	{
		UStaticMesh* Mesh = UAssetManager::GetAssetByPath<UStaticMesh>(Path);
		if (!Mesh) throw sol::error("Static mesh not found: " + Path);
		return *Mesh;
	}

	USpringArmComponent& CameraArm(const FLuaActorRef& Ref)
	{
		for (UActorComponent* Comp : Deref(Ref).GetComponents())
			if (auto* Arm = Cast<USpringArmComponent>(Comp)) return *Arm;
		throw sol::error("Actor does not have a SpringArmComponent.");
	}

}

namespace LuaBindingsDetail
{
	// FVector, FRotator
	void RegisterMath(sol::state& Lua)
	{
		Lua.new_usertype<FVector>("FVector",
			sol::call_constructor,
			sol::constructors<FVector(), FVector(float, float, float)>(),
			"x", &FVector::X,
			"y", &FVector::Y,
			"z", &FVector::Z,
			sol::meta_function::addition, [](const FVector& A, const FVector& B) { return A + B; },
			sol::meta_function::subtraction, [](const FVector& A, const FVector& B) { return A - B; },
			sol::meta_function::unary_minus, [](const FVector& A) { return -A; },

			sol::meta_function::multiplication, sol::overload(
				[](const FVector& V, float Scalar) { return V * Scalar; },
				[](const float Scalar, const FVector& V) { return V * Scalar; }
			),
			sol::meta_function::division, [](const FVector& V, float Scalar) { return V / Scalar; },
			sol::meta_function::equal_to, [](const FVector& A, const FVector& B) { return A == B; },
			sol::meta_function::to_string, [](const FVector& V)
			{ return std::format("({:.2f}, {:.2f}, {:.2f})", V.X, V.Y, V.Z); },

			"Length", &FVector::Length,
			"Normalize", [](const FVector& V) { return V.GetSafeNormal(); },
			"Dot", [](const FVector& A, const FVector& B) { return A.Dot(B); },
			"Cross", [](const FVector& A, const FVector& B) { return A.Cross(B); }
		);

		Lua.new_usertype<FRotator>("FRotator",
			sol::call_constructor,
			sol::constructors<FRotator(), FRotator(float, float, float)>(),
			"pitch", &FRotator::Pitch,
			"yaw", &FRotator::Yaw,
			"roll", &FRotator::Roll,

			"LookDirection", &FRotator::LookDirection,
			sol::meta_function::to_string, [](const FRotator& R)
			{ return std::format("(P={:.1f}, Y={:.1f}, R={:.1f})", R.Pitch, R.Yaw, R.Roll); }
		);
	}

	void RegisterActor(sol::state& Lua)
	{
		Lua.new_usertype<FLuaActorRef>("Actor",
			sol::no_constructor, // 액터는 Lua에서 생성할 수 없음

			"PlaySequence", [](const FLuaActorRef& Ref) { if (ULevelSequencePlayer* P = SequencePlayerOf(Ref)) P->Play(); },
			"PauseSequence", [](const FLuaActorRef& Ref) { if (ULevelSequencePlayer* P = SequencePlayerOf(Ref)) P->Pause(); },
			"StopSequence", [](const FLuaActorRef& Ref) { if (ULevelSequencePlayer* P = SequencePlayerOf(Ref)) P->Stop(); },
			"IsSequencePlaying", [](const FLuaActorRef& Ref)
			{
				ULevelSequencePlayer* P = SequencePlayerOf(Ref);
				return P && P->IsPlaying();
			},
			"PlayAudio", [](const FLuaActorRef& Ref)
			{
				for (UActorComponent* Component : Deref(Ref).GetComponents())
					if (UAudioComponent* Audio = Cast<UAudioComponent>(Component)) { Audio->Play(); return; }
			},
			"StopAudio", [](const FLuaActorRef& Ref)
			{
				for (UActorComponent* Component : Deref(Ref).GetComponents())
					if (UAudioComponent* Audio = Cast<UAudioComponent>(Component)) { Audio->Stop(); return; }
			},
			// [GameJam3 D] 첫 AudioComponent의 소리를 바꾼다 (BGM 전환, AUDIO-01). 재생 중이면 멈추므로 PlayAudio를 다시 부른다.
			// 경로는 PlaySound2D와 같다. 소리를 못 찾거나 AudioComponent가 없으면 false
			"SetAudioSound", [](const FLuaActorRef& Ref, const FString& Path) -> bool
			{
				USoundWave* Sound = UAssetManager::Get().LoadSound(Path);
				if (!Sound) return false;
				for (UActorComponent* Component : Deref(Ref).GetComponents())
					if (UAudioComponent* Audio = Cast<UAudioComponent>(Component))
					{
						Audio->Stop();
						Audio->SetSound(Sound);
						return true;
					}
				return false;
			},
			"UUID", sol::property([](const FLuaActorRef& Ref) { return Ref.UUID; }),
			"IsValid", [](const FLuaActorRef& Ref) { return Ref.Get() != nullptr; },
			"Name", sol::property([](const FLuaActorRef& Ref) { return Deref(Ref).GetName(); }),
			"HasComponent", [](const FLuaActorRef& Ref, const FString& ClassName)
			{
				for (UActorComponent* Component : Deref(Ref).GetComponents())
				{
					if (!Component || !Component->IsRegistered()) continue;
					for (UClass* Class = Component->GetClass(); Class; Class = Class->Super)
						if (Class->Name == ClassName) return true;
				}
				return false;
			},
			"GetComponentRelativeScale", [](const FLuaActorRef& Ref, const FString& Name) -> sol::optional<FVector>
			{
				for (UActorComponent* Component : Deref(Ref).GetComponents())
					if (Component && Component->GetName() == Name)
						if (USceneComponent* SceneComponent = Cast<USceneComponent>(Component))
							return SceneComponent->GetRelativeScale3D();
				return sol::nullopt;
			},
			"SetComponentRelativeScale", [](const FLuaActorRef& Ref, const FString& Name, const FVector& Scale)
			{
				for (UActorComponent* Component : Deref(Ref).GetComponents())
					if (Component && Component->GetName() == Name)
						if (USceneComponent* SceneComponent = Cast<USceneComponent>(Component))
						{
							SceneComponent->SetRelativeScale3D(Scale);
							return true;
						}
				return false;
			},
			// 이 액터의 컴포넌트를 이름으로 찾는다 (전역 GetComponentByName은 스크립트 주인 액터만 본다)
			"GetComponent", [](const FLuaActorRef& Ref, const FString& Name) -> sol::optional<FLuaComponentRef>
			{
				for (UActorComponent* Component : Deref(Ref).GetComponents())
					if (Component && Component->GetName() == Name)
						return FLuaComponentRef::Make(Component);
				return sol::nullopt;
			},
			// 실행 중에 스태틱 메시 컴포넌트를 붙인다 (진화 도형 캐릭터처럼 씬을 고치지 않고 모양을 더할 때).
			// 루트 컴포넌트에 붙고 충돌은 없다. 같은 이름이 이미 있으면 새로 만들지 않고 그것을 돌려준다
			"AddStaticMeshComponent", [](const FLuaActorRef& Ref, const FString& Name, const FString& MeshPath) -> FLuaComponentRef
			{
				AActor& Actor = Deref(Ref);
				if (Name.empty()) throw sol::error("AddStaticMeshComponent: name is empty.");
				for (UActorComponent* Component : Actor.GetComponents())
					if (Component && Component->GetName() == Name)
						return FLuaComponentRef::Make(Component);

				UStaticMesh& Mesh = StaticMeshByPath(MeshPath);
				auto* MeshComponent = Cast<UStaticMeshComponent>(Actor.AddComponent(UStaticMeshComponent::StaticClass(), FName(Name)));
				if (!MeshComponent) throw sol::error("AddStaticMeshComponent: could not create the component.");
				MeshComponent->SetStaticMesh(&Mesh);
				MeshComponent->BodyInstance.CollisionEnabled = ECollisionEnabled::NoCollision;
				MeshComponent->UpdateCollisionSettings();
				return FLuaComponentRef::Make(MeshComponent);
			},
			// 실행 중에 파티클 시스템 컴포넌트를 붙인다 (EVO-04 전투·진화·무기 리본 VFX).
			// 같은 이름이 이미 있으면 새로 만들지 않고 템플릿만 갱신해 돌려준다
			"AddParticleSystemComponent", [](const FLuaActorRef& Ref, const FString& Name, const FString& TemplatePath, sol::optional<bool> bAutoActivate) -> FLuaComponentRef
			{
				AActor& Actor = Deref(Ref);
				if (Name.empty()) throw sol::error("AddParticleSystemComponent: name is empty.");
				UParticleSystem* System = TemplatePath.empty() ? nullptr : UAssetManager::LoadParticleSystem(TemplatePath);
				if (!TemplatePath.empty() && !System)
					throw sol::error("AddParticleSystemComponent: particle system not found: " + TemplatePath);

				UParticleSystemComponent* ParticleComp = nullptr;
				for (UActorComponent* Component : Actor.GetComponents())
				{
					if (Component && Component->GetName() == Name)
					{
						ParticleComp = Cast<UParticleSystemComponent>(Component);
						if (!ParticleComp) throw sol::error("AddParticleSystemComponent: existing component is not UParticleSystemComponent: " + Name);
						break;
					}
				}
				if (!ParticleComp)
				{
					ParticleComp = Cast<UParticleSystemComponent>(Actor.AddComponent(UParticleSystemComponent::StaticClass(), FName(Name)));
					if (!ParticleComp) throw sol::error("AddParticleSystemComponent: could not create the component.");
				}
				if (System && ParticleComp->Template != System)
				{
					ParticleComp->SetTemplate(System);
				}
				if (bAutoActivate.value_or(false) && ParticleComp->Template)
				{
					ParticleComp->Activate(true);
				}
				else if (!bAutoActivate.value_or(false))
				{
					ParticleComp->Deactivate();
				}
				return FLuaComponentRef::Make(ParticleComp);
			},
			// 실행 중에 포인트 라이트 컴포넌트를 붙인다 (EVO-09 전투 아레나 화로/신전 조명 이식용)
			"AddPointLightComponent", [](const FLuaActorRef& Ref, const FString& Name,
				sol::optional<float> Intensity, sol::optional<float> Radius,
				sol::optional<float> R, sol::optional<float> G, sol::optional<float> B) -> FLuaComponentRef
			{
				AActor& Actor = Deref(Ref);
				if (Name.empty()) throw sol::error("AddPointLightComponent: name is empty.");
				UPointLightComponent* LightComp = nullptr;
				for (UActorComponent* Component : Actor.GetComponents())
				{
					if (Component && Component->GetName() == Name)
					{
						LightComp = Cast<UPointLightComponent>(Component);
						if (!LightComp) throw sol::error("AddPointLightComponent: existing component is not UPointLightComponent: " + Name);
						break;
					}
				}
				if (!LightComp)
				{
					LightComp = Cast<UPointLightComponent>(Actor.AddComponent(UPointLightComponent::StaticClass(), FName(Name)));
					if (!LightComp) throw sol::error("AddPointLightComponent: could not create the component.");
				}
				if (Intensity) LightComp->SetIntensity(std::max(*Intensity, 0.0f));
				if (Radius) LightComp->SetAttenuationRadius(std::max(*Radius, 0.1f));
				if (R && G && B)
				{
					auto ToByte = [](float V) -> uint8 { return static_cast<uint8>(std::clamp(V, 0.0f, 1.0f) * 255.0f + 0.5f); };
					LightComp->SetLightColor(FColor(ToByte(*R), ToByte(*G), ToByte(*B), 255));
				}
				return FLuaComponentRef::Make(LightComp);
			},
			// [STAGE-08] 지형 액터의 높이맵·SplatMap을 같은 크기의 다른 파일로 바꾼다 (진화 9단계 지형 솟기).
			// 지형이 아니거나, 렌더 자원이 없거나(레벨의 두 번째 지형), 크기가 다르면 false
			"SwapLandscapeHeightmap", [](const FLuaActorRef& Ref, const FString& HeightmapPath, const FString& SplatMap)
			{
				ALandscape* Landscape = Cast<ALandscape>(Ref.Get());
				return Landscape && Landscape->SwapHeightmapForPlay(HeightmapPath, SplatMap);
			},
			// 컴포넌트 이름 목록 (씬에 적힌 이름)
			"GetComponentNames", [](const FLuaActorRef& Ref, sol::this_state State)
			{
				sol::state_view Lua(State);
				sol::table Result = Lua.create_table();
				int32 Index = 1;
				for (UActorComponent* Component : Deref(Ref).GetComponents())
					if (Component)
						Result[Index++] = Component->GetName();
				return Result;
			},
			"GetOverlappingActors", [](const FLuaActorRef& Ref, sol::this_state State)
			{
				TArray<AActor*> Actors;
				Deref(Ref).GetOverlappingActors(Actors);
				sol::state_view Lua(State);
				sol::table Result = Lua.create_table();
				for (int32 Index = 0; Index < Actors.Num(); ++Index)
					Result[Index + 1] = FLuaActorRef::Make(Actors[Index]);
				return Result;
			},
			"SetParticleTexture", [](const FLuaActorRef& Ref, const FString& Path) { return ParticleComponent(Ref).SetParticleTexture(Path); },
			"SetSubUVSize", [](const FLuaActorRef& Ref, int32 Cols, int32 Rows)
			{
				if (Cols < 1 || Rows < 1 || Cols > 4096 || Rows > 4096)
					throw sol::error("SubUV columns and rows must be between 1 and 4096.");
				ParticleComponent(Ref).SetSubUVSize(Cols, Rows);
			},
			"SetParticleFrameRate", [](const FLuaActorRef& Ref, float FPS) { ParticleComponent(Ref).SetFrameRate(FPS); },
			"PlayParticle", [](const FLuaActorRef& Ref, sol::optional<float> Scale) { ParticleComponent(Ref).PlayOnce(Scale.value_or(1.0f)); },

			"Location", sol::property(
				// Getter
				[](const FLuaActorRef& Ref) { return Deref(Ref).GetActorLocation(); },
				// Setter
				[](const FLuaActorRef& Ref, const FVector& V)
				{
					if (USceneComponent* RootComp = Deref(Ref).GetRootComponent())
					{
						RootComp->SetWorldLocation(V, false);
					}
				}),
			"Rotation", sol::property(
				// Getter
				[](const FLuaActorRef& Ref) { return Deref(Ref).GetActorRotation(); },
				// Setter
				[](const FLuaActorRef& Ref, const FRotator& R)
				{
					if (USceneComponent* RootComp = Deref(Ref).GetRootComponent())
					{
						RootComp->SetWorldRotation(R, false);
					}
				}),
			// 액터 전체 크기 (루트 컴포넌트의 월드 스케일). 동작 트윈(숙이기 납작하게 등)용
			"Scale", sol::property(
				[](const FLuaActorRef& Ref) { return Deref(Ref).GetActorScale3D(); },
				[](const FLuaActorRef& Ref, const FVector& S)
				{
					if (USceneComponent* RootComp = Deref(Ref).GetRootComponent())
					{
						RootComp->SetWorldScale3D(S);
					}
				}),
			// Velocity는 MovementComponent가 있는 경우에만 제공
			"Velocity", sol::property(
				// Getter
				[](const FLuaActorRef& Ref)
				{
					if (UMovementComponent* MoveComp = FindFirstMovement(Deref(Ref)))
					{
						return MoveComp->Velocity;
					}
					return FVector::ZeroVector;
				},
				// Setter
				[](const FLuaActorRef& Ref, const FVector& V)
				{
					if (UMovementComponent* MoveComp = FindFirstMovement(Deref(Ref)))
					{
						MoveComp->Velocity = V;
					}
					else
					{
						throw sol::error("Actor does not have a MovementComponent to set Velocity.");
					}
				}),
			"PrintLocation", [](const FLuaActorRef& Ref)
			{
				const FVector Location = Deref(Ref).GetActorLocation();
				HTR_LOG(Info, "[Lua] {} ({:.2f}, {:.2f}, {:.2f})", Deref(Ref).GetName(), Location.X, Location.Y, Location.Z);
			},

			"Destroy", [](const FLuaActorRef& Ref)
			{
				// 이미 파괴되지 않은 액터만 삭제 대기 목록에 추가
				if (Ref.Get())
				{
					AddPendingDestroy(Ref);
				}
			},

			sol::meta_function::equal_to, [](const FLuaActorRef& A, const FLuaActorRef& B)
			{
				return A.UUID == B.UUID;
			},
			sol::meta_function::to_string, [](const FLuaActorRef& Ref)
			{
				return std::format("Actor#{}", Ref.UUID);
			},

			"CameraLagEnabled", sol::property(
				[](const FLuaActorRef& Ref)
				{
					return CameraArm(Ref).bEnableCameraLag;
				},
				[](const FLuaActorRef& Ref, bool b)
				{
					CameraArm(Ref).bEnableCameraLag = b;
				}
			),
			"ResetCameraLag", [](const FLuaActorRef& Ref)
			{
				CameraArm(Ref).ResetCameraLag();
			},
			// 스프링암 설정 (필드 3D 숄더뷰 등, EVO-02)
			"SetCameraArm", [](const FLuaActorRef& Ref, sol::table Opts) -> bool
			{
				USpringArmComponent* Arm = nullptr;
				for (UActorComponent* Comp : Deref(Ref).GetComponents())
				{
					if (auto* Found = Cast<USpringArmComponent>(Comp)) { Arm = Found; break; }
				}
				if (!Arm) return false;
				if (sol::optional<float> Len = Opts["Length"])               Arm->TargetArmLength = *Len;
				if (sol::optional<FVector> Sock = Opts["SocketOffset"])      Arm->SocketOffset = *Sock;
				if (sol::optional<FVector> Targ = Opts["TargetOffset"])      Arm->TargetOffset = *Targ;
				if (sol::optional<float> Pitch = Opts["Pitch"])
				{
					FRotator R = Arm->GetRelativeRotation();
					R.Pitch = *Pitch;
					Arm->SetRelativeRotation(R);
				}
				if (sol::optional<bool> bCtrl = Opts["UseControlRot"])       Arm->bUsePawnControlRotation = *bCtrl;
				if (sol::optional<bool> bYaw = Opts["InheritYaw"])           Arm->bInheritYaw = *bYaw;
				if (sol::optional<bool> bPit = Opts["InheritPitch"])         Arm->bInheritPitch = *bPit;
				if (sol::optional<bool> bCol = Opts["CollisionTest"])        Arm->bDoCollisionTest = *bCol;
				if (sol::optional<bool> bLag = Opts["Lag"])                  Arm->bEnableCameraLag = *bLag;
				if (sol::optional<float> LagSpd = Opts["LagSpeed"])          Arm->CameraLagSpeed = *LagSpd;
				if (sol::optional<bool> bRLag = Opts["RotLag"])              Arm->bEnableCameraRotationLag = *bRLag;
				if (sol::optional<float> RLagSpd = Opts["RotLagSpeed"])      Arm->CameraRotationLagSpeed = *RLagSpd;
				return true;
			},
			// AMyCharacter의 데모 입력(좌클릭 공격·우클릭 테스트 이동)을 켜고 끈다. JRPG 필드는 끈다 (EVO-02)
			"SetDemoActionsEnabled", [](const FLuaActorRef& Ref, bool bEnable) -> bool
			{
				if (auto* MyChar = Cast<AMyCharacter>(&Deref(Ref)))
				{
					MyChar->bDemoActionsEnabled = bEnable;
					return true;
				}
				return false;
			},
			// AMyCharacter 점프 입력을 켜고 끈다. JRPG는 필드 이동 중에만 켠다 (EVO-02)
			"SetJumpEnabled", [](const FLuaActorRef& Ref, bool bEnable) -> bool
			{
				if (auto* MyChar = Cast<AMyCharacter>(&Deref(Ref)))
				{
					MyChar->bJumpEnabled = bEnable;
					return true;
				}
				return false;
			},
			// AMyCharacter 필드 이동 속도 (cm/s): 기본 걷기, Shift 동안 질주. sprint <= 0이면 끈다 (EVO-07)
			"SetFieldMoveSpeeds", [](const FLuaActorRef& Ref, float Walk, float Sprint) -> bool
			{
				if (auto* MyChar = Cast<AMyCharacter>(&Deref(Ref)))
				{
					MyChar->WalkSpeed = Walk;
					MyChar->SprintSpeed = Sprint;
					return true;
				}
				return false;
			},
			"IsSprinting", [](const FLuaActorRef& Ref) -> bool
			{
				auto* MyChar = Cast<AMyCharacter>(&Deref(Ref));
				return MyChar && MyChar->IsSprinting();
			},
			"RequestMoveTo", [](const FLuaActorRef& Ref, const FVector& Goal) -> bool
			{
				auto* Character = Cast<ACharacter>(&Deref(Ref));
				return Character && Character->RequestMoveTo(Goal);
			},
			"StopPathFollowing", [](const FLuaActorRef& Ref)
			{
				if (auto* Character = Cast<ACharacter>(&Deref(Ref)))
					Character->StopPathFollowing();
			},
			"DisableMovement", [](const FLuaActorRef& Ref)
			{
				if (auto* Character = Cast<ACharacter>(&Deref(Ref)))
					Character->DisableMovement();
			},
			"PlayAnimation", [](const FLuaActorRef& Ref, const FString& Path)
			{
				auto* Character = Cast<ACharacter>(&Deref(Ref));
				if (!Character || !Character->SkeletalMeshComponent)
					return false;
				UAnimSequence* Sequence = UAssetManager::LoadAnimSequence(Path);
				if (!Sequence)
					return false;
				Character->SkeletalMeshComponent->PlayAnimation(Sequence, false);
				return true;
			},
			"HasLineOfSightTo", [](const FLuaActorRef& Ref, const FLuaActorRef& TargetRef)
			{
				AActor& Actor = Deref(Ref);
				AActor& Target = Deref(TargetRef);
				UWorld* World = Actor.GetWorld();
				FPhysicsScene* Physics = World && Target.GetWorld() == World ? World->GetPhysicsScene() : nullptr;
				if (!Physics)
					return false;

				const FVector Origin = Actor.GetActorLocation();
				const FVector Delta = Target.GetActorLocation() - Origin;
				const float Distance = Delta.Size();
				if (Distance <= 0.0001f)
					return true;

				const FRay Ray{ Origin, Delta.GetSafeNormal() };
				FHitResult Hit;
				return !Physics->Raycast(Ray, Distance, Hit, &Actor, true)
					|| (Hit.HitComponent && Hit.HitComponent->GetOwner() == &Target);
			}
		);

		Lua.set_function("GetActorByName", [](sol::this_environment Env, const std::string& Name) -> sol::optional<FLuaActorRef>
			{
				AActor* Owner = OwnerFromEnv(Env);
				if (!Owner) throw sol::error("GetActorByName needs an Actor script context.");
				UWorld* World = Owner->GetWorld();
				if (!World) throw sol::error("GetActorByName needs an Actor script context.");
				for (AActor* Actor : World->GetCurrentLevel()->GetActors())
				{
					if (Actor && Actor->GetName() == Name)
					{
						return FLuaActorRef::Make(Actor);
					}
				}
				return sol::nullopt;
			});
		// 엔진 전체 GPU 스키닝 (기본 꺼짐). JRPG 씬처럼 스켈레탈 캐릭터가 많은 게임 씬에서만 켠다 (EVO-02)
		Lua.set_function("SetGPUSkinningEnabled", [](bool bEnable) { USkinnedMeshComponent::SetGPUSkinningEnabled(bEnable); });
		Lua.set_function("IsGPUSkinningEnabled", []() { return USkinnedMeshComponent::bUseGPUSkinning; });
		// 현재 레벨의 모든 액터 (진화 대응 오브젝트를 찾을 때 한 번씩 쓴다. 매 프레임 부르지 말 것)
		// 텍스처 평균색 { r, g, b, a } (0~1). 계산 못 한 텍스처(BC 압축 DDS 등)나 없는 경로면 nil
		Lua.set_function("GetTextureAverageColor", [](const FString& Path, sol::this_state State) -> sol::object
			{
				sol::state_view Lua(State);
				UTexture2D* Texture = UAssetManager::Get().LoadTexture(Path);
				if (!Texture || !Texture->bHasAverageColor)
					return sol::make_object(Lua, sol::lua_nil);
				const FVector4& C = Texture->AverageColor;
				return sol::make_object(Lua, Lua.create_table_with(1, C.X, 2, C.Y, 3, C.Z, 4, C.W));
			});
		// 액터 하나를 씬 파일의 액터 항목과 같은 JSON으로 <Project>/Saved/<FileName>에 쓴다 (EVO-09 아레나 굽기).
		// 실행 중에 붙인 컴포넌트·머티리얼 덮어쓰기까지 씬 저장과 같은 직렬화로 남는다. FileName은 파일 이름만 받는다
		Lua.set_function("SaveActorToFile", [](const FLuaActorRef& Ref, const FString& FileName) -> bool
			{
				AActor& Actor = Deref(Ref);
				if (FileName.empty() || FileName.find_first_of("/\\:") != FString::npos || FileName.find("..") != FString::npos)
					throw sol::error("SaveActorToFile: give a plain file name (no folders): " + FileName);

				TArray<uint8> Bytes;
				FMemoryWriter Writer(Bytes);
				Writer.SetIsPersistent(true);   // 씬 저장과 같게 Transient는 빼고 쓴다
				{
					FJsonArchiveOutputFormatter Formatter(Writer);
					FStructuredArchive Ar(Formatter);
					FStructuredArchive::FRecord Record = Ar.Open().EnterRecord();
					FString ClassName = Actor.GetClass()->Name;
					FString ActorName = Actor.GetName();
					Record << SA_VALUE("Class", ClassName) << SA_VALUE("Name", ActorName);
					Actor.Serialize(Record);
					Ar.Close();
				}
				if (Writer.IsError()) return false;

				const std::filesystem::path Dir = FPaths::ProjectDir() / "Saved";
				std::error_code Ec;
				std::filesystem::create_directories(Dir, Ec);
				std::ofstream File(Dir / std::filesystem::u8path(FileName), std::ios::binary);
				if (!File.is_open()) return false;
				File.write(reinterpret_cast<const char*>(Bytes.GetData()), Bytes.Num());
				return !File.fail();
			});
		Lua.set_function("GetAllActors", [](sol::this_environment Env, sol::this_state State)
			{
				UWorld* World = WorldFromEnv(Env, "GetAllActors");
				sol::state_view Lua(State);
				sol::table Result = Lua.create_table();
				int32 Index = 1;
				for (AActor* Actor : World->GetCurrentLevel()->GetActors())
					if (Actor)
						Result[Index++] = FLuaActorRef::Make(Actor);
				return Result;
			});
		Lua.set_function("GetComponentByName", [](sol::this_environment Env, const std::string& Name) -> sol::optional<FLuaComponentRef>
			{
				AActor* Owner = OwnerFromEnv(Env);
				if (!Owner) throw sol::error("GetComponentByName needs an Actor script context.");
				for (UActorComponent* Component : Owner->GetComponents())
				{
					if (Component && Component->GetName() == Name)
					{
						return FLuaComponentRef::Make(Component);
					}
				}
				return sol::nullopt;
			});

		Lua.set_function("SetViewTargetWithBlend",
			[](sol::this_environment Env,
				const FLuaActorRef& Target,
				sol::optional<float> Time,
				sol::optional<std::string> Function,
				sol::optional<float> Exp) -> bool
			{
				AActor* Owner = OwnerFromEnv(Env);
				UWorld* World = Owner ? Owner->GetWorld() : nullptr;
				APlayerController* PC = World ? World->GetPlayerController() : nullptr;
				APlayerCameraManager* PCM = PC ? PC->GetCameraManager() : nullptr;

				AActor* TargetActor = Target.Get();
				if (!PCM || !TargetActor || TargetActor->GetWorld() != World)
					return false;

				FViewTargetTransitionParams Params;
				Params.BlendTime = Time.value_or(0.0f);
				Params.BlendExp = Exp.value_or(2.0f);

				const std::string Mode = Function.value_or("Cubic");

				if (Mode == "Linear")
					Params.BlendFunction = EViewTargetBlendFunction::Linear;
				else if (Mode == "EaseIn")
					Params.BlendFunction = EViewTargetBlendFunction::EaseIn;
				else if (Mode == "EaseOut")
					Params.BlendFunction = EViewTargetBlendFunction::EaseOut;
				else if (Mode == "EaseInOut")
					Params.BlendFunction = EViewTargetBlendFunction::EaseInOut;
				else if (Mode != "Cubic")
					return false;

				PCM->SetViewTarget(TargetActor, Params);
				return true;
			});

		Lua.set_function("IsCameraBlending",
			[](sol::this_environment Env) -> bool
			{
				AActor* Owner = OwnerFromEnv(Env);
				UWorld* World = Owner ? Owner->GetWorld() : nullptr;
				APlayerController* PC = World ? World->GetPlayerController() : nullptr;
				APlayerCameraManager* PCM = PC ? PC->GetCameraManager() : nullptr;

				if (!PCM)
					throw sol::error("IsCameraBlending: camera manager is unavailable.");

				return PCM->IsBlending();
			});
		Lua.set_function("SetCameraRelativeTransform",
			[](const FLuaActorRef& Ref,
				const FVector& RelativeLocation,
				const FRotator& RelativeRotation)
			{
				AActor& Actor = Deref(Ref);

				for (UActorComponent* Component : Actor.GetComponents())
				{
					if (UCameraComponent* Camera = Cast<UCameraComponent>(Component))
					{
						Camera->SetRelativeLocationAndRotation(
							RelativeLocation,
							RelativeRotation
						);
						return;
					}
				}

				throw sol::error(
					"SetCameraRelativeTransform: Actor has no camera component."
				);
			});
	}

	void RegisterComponent(sol::state& Lua)
	{
		Lua.new_usertype<FLuaComponentRef>("Component",
			sol::no_constructor,
			"IsValid", [](const FLuaComponentRef& R) { return R.Get() != nullptr; },
			"Name", sol::property([](const FLuaComponentRef& R) { return Deref(R).GetName(); }),
			"Owner", sol::property([](const FLuaComponentRef& R) { return FLuaActorRef::Make(Deref(R).GetOwner()); }),
			"Location", sol::property(
				// Getter
				[](const FLuaComponentRef& Ref)
				{
					if (auto* SceneComp = Cast<USceneComponent>(&Deref(Ref)))
					{
						return SceneComp->GetRelativeLocation();
					}
					else
					{
						throw sol::error("Component is not a scene component.");
					}
				},
				// Setter
				[](const FLuaComponentRef& Ref, const FVector& V)
				{
					if (auto* SceneComp = Cast<USceneComponent>(&Deref(Ref)))
					{
						SceneComp->SetRelativeLocation(V);
					}
					else
					{
						throw sol::error("Component is not a scene component.");
					}
				}),
			"Rotation", sol::property(
				// Getter
				[](const FLuaComponentRef& Ref) {
					if (auto* SceneComp = Cast<USceneComponent>(&Deref(Ref)))
					{
						return SceneComp->GetRelativeRotation();
					}
					else
					{
						throw sol::error("Component is not a scene component.");
					}
				},
				// Setter
				[](const FLuaComponentRef& Ref, const FRotator& R)
				{
					if (auto* SceneComp = Cast<USceneComponent>(&Deref(Ref)))
					{
						SceneComp->SetRelativeRotation(R);
					}
					else
					{
						throw sol::error("Component is not a scene component.");
					}
				}),
			// 보이기. 자식 컴포넌트까지 같이 바꾼다 (진화 대응 오브젝트의 버전 전환용)
			"Visible", sol::property(
				[](const FLuaComponentRef& Ref) { return Deref(Ref).IsVisible(); },
				[](const FLuaComponentRef& Ref, bool bVisible)
				{
					if (auto* SceneComp = Cast<USceneComponent>(&Deref(Ref)))
						SceneComp->SetVisibility(bVisible, true);
					else
						throw sol::error("Component is not a scene component.");
				}),
			// 게임에서 숨김 (씬의 bHiddenInGame). 자식에게 퍼뜨리지 않는다.
			// 이 엔진은 부모 중 하나라도 숨김이면 자식도 안 그린다 → 캐릭터 캡슐이 숨김이면 붙인 메시도 안 보인다
			"HiddenInGame", sol::property(
				[](const FLuaComponentRef& Ref) { return Deref(Ref).IsHiddenInGame(); },
				[](const FLuaComponentRef& Ref, bool bHidden)
				{
					if (auto* SceneComp = Cast<USceneComponent>(&Deref(Ref)))
						SceneComp->SetHiddenInGame(bHidden, USceneComponent::EVisibilityPropagation::NoPropagation);
					else
						Deref(Ref).SetHiddenInGame(bHidden);
				}),
			// 충돌 방식: "None" / "QueryOnly" / "PhysicsOnly" / "QueryAndPhysics". 끄기 전 값을 Lua가 기억했다가 되돌린다
			"CollisionMode", sol::property(
				[](const FLuaComponentRef& Ref) -> std::string
				{
					switch (PrimitiveOf(Ref).BodyInstance.CollisionEnabled)
					{
					case ECollisionEnabled::NoCollision: return "None";
					case ECollisionEnabled::QueryOnly: return "QueryOnly";
					case ECollisionEnabled::PhysicsOnly: return "PhysicsOnly";
					default: return "QueryAndPhysics";
					}
				},
				[](const FLuaComponentRef& Ref, const std::string& Mode)
				{
					ECollisionEnabled Value;
					if (Mode == "None") Value = ECollisionEnabled::NoCollision;
					else if (Mode == "QueryOnly") Value = ECollisionEnabled::QueryOnly;
					else if (Mode == "PhysicsOnly") Value = ECollisionEnabled::PhysicsOnly;
					else if (Mode == "QueryAndPhysics") Value = ECollisionEnabled::QueryAndPhysics;
					else throw sol::error("CollisionMode must be None, QueryOnly, PhysicsOnly or QueryAndPhysics.");
					UPrimitiveComponent& Primitive = PrimitiveOf(Ref);
					if (Value != ECollisionEnabled::NoCollision)
					{
						if (AActor* Owner = Primitive.GetOwner(); Owner && !Owner->GetActorEnableCollision())
							Owner->SetActorEnableCollision(true);
					}
					Primitive.BodyInstance.CollisionEnabled = Value;
					if (Value != ECollisionEnabled::NoCollision && !Primitive.BodyInstance.IsValidBodyInstance())
						Primitive.RecreatePhysicsState();
					else
						Primitive.UpdateCollisionSettings();
				}),
			"IsPrimitive", [](const FLuaComponentRef& Ref) { return Cast<UPrimitiveComponent>(&Deref(Ref)) != nullptr; },
			// 스태틱 메시 (스태틱 메시 컴포넌트만). 기본 도형 이름("Cube"·"Sphere"·"Cylinder"·"Cone"·"Capsule") 또는 Content 경로.
			// 바꾸면 머티리얼 덮어쓰기는 지워진다 (색은 다시 칠해야 한다)
			"StaticMesh", sol::property(
				[](const FLuaComponentRef& Ref) -> FString
				{
					auto* MeshComponent = Cast<UStaticMeshComponent>(&Deref(Ref));
					if (!MeshComponent) throw sol::error("StaticMesh requires a static mesh component.");
					UStaticMesh* Mesh = MeshComponent->GetStaticMesh();
					return Mesh ? Mesh->GetPath() : FString();
				},
				[](const FLuaComponentRef& Ref, const FString& Path)
				{
					auto* MeshComponent = Cast<UStaticMeshComponent>(&Deref(Ref));
					if (!MeshComponent) throw sol::error("StaticMesh requires a static mesh component.");
					MeshComponent->SetStaticMesh(&StaticMeshByPath(Path));
				}),
			// 스켈레탈 메시 (스켈레탈 메시 컴포넌트만). Content 기준 경로 (예: "FBX/Hero_Cleric/Hero_Cleric.fbx.bin").
			// 바꾸면 머티리얼 덮어쓰기는 지워지고 본은 새 메시의 기본 포즈로 돌아간다. 애님 그래프는 Lua에서 다시 만든다
			"SkeletalMesh", sol::property(
				[](const FLuaComponentRef& Ref) -> FString
				{
					auto* Skeletal = Cast<USkeletalMeshComponent>(&Deref(Ref));
					if (!Skeletal) throw sol::error("SkeletalMesh requires a skeletal mesh component.");
					USkeletalMesh* Mesh = Skeletal->GetSkeletalMesh();
					return Mesh ? Mesh->GetPath() : FString();
				},
				[](const FLuaComponentRef& Ref, const FString& Path)
				{
					auto* Skeletal = Cast<USkeletalMeshComponent>(&Deref(Ref));
					if (!Skeletal) throw sol::error("SkeletalMesh requires a skeletal mesh component.");
					USkeletalMesh* Mesh = UAssetManager::GetAssetByPath<USkeletalMesh>(Path);
					if (!Mesh) throw sol::error("Skeletal mesh not found: " + Path);
					if (Skeletal->GetSkeletalMesh() == Mesh) return;
					Skeletal->SetSkeletalMesh(Mesh);
					Skeletal->ResetPose();
				}),
			// 그림자 드리우기 (진화 그림자 토글). 바꾸면 그림자 캐시도 무효화된다
			"CastShadow", sol::property(
				[](const FLuaComponentRef& Ref) { return PrimitiveOf(Ref).bCastShadow; },
				[](const FLuaComponentRef& Ref, bool bCast) { PrimitiveOf(Ref).SetCastShadow(bCast); }),
			// 숨겨져 있어도 그림자는 드리운다 (진화 그림자 연출: 그림자로만 보이는 다리)
			"CastHiddenShadow", sol::property(
				[](const FLuaComponentRef& Ref) { return PrimitiveOf(Ref).bCastHiddenShadow; },
				[](const FLuaComponentRef& Ref, bool bCast) { PrimitiveOf(Ref).SetCastHiddenShadow(bCast); }),
			// 광원 밝기 (광원 컴포넌트만). 렌더러가 매 프레임 컴포넌트 값을 읽는다
			"IsLight", [](const FLuaComponentRef& Ref) { return Cast<ULightComponentBase>(&Deref(Ref)) != nullptr; },
			"ClassName", sol::property([](const FLuaComponentRef& Ref) { return FString(Deref(Ref).GetClass()->Name); }),
			"Intensity", sol::property(
				[](const FLuaComponentRef& Ref)
				{
					ULightComponentBase* Light = Cast<ULightComponentBase>(&Deref(Ref));
					if (!Light) throw sol::error("Intensity requires a light component.");
					return Light->GetIntensity();
				},
				[](const FLuaComponentRef& Ref, float Value)
				{
					ULightComponentBase* Light = Cast<ULightComponentBase>(&Deref(Ref));
					if (!Light) throw sol::error("Intensity requires a light component.");
					Light->SetIntensity(std::max(Value, 0.0f));
				}),
			"SetLightColor", [](const FLuaComponentRef& Ref, float R, float G, float B)
			{
				ULightComponentBase* Light = Cast<ULightComponentBase>(&Deref(Ref));
				if (!Light) return false;
				auto ToByte = [](float V) -> uint8 { return static_cast<uint8>(std::clamp(V, 0.0f, 1.0f) * 255.0f + 0.5f); };
				Light->SetLightColor(FColor(ToByte(R), ToByte(G), ToByte(B), 255));
				return true;
			},
			// 광원 색 읽기 (0~1). 광원이 아니면 nil. 분위기 모듈이 씬에 저장된 원래 색을 기억할 때 쓴다 (EVO-10)
			"GetLightColor", [](const FLuaComponentRef& Ref, sol::this_state S) -> sol::variadic_results
			{
				sol::variadic_results Out;
				ULightComponentBase* Light = Cast<ULightComponentBase>(&Deref(Ref));
				if (!Light) { Out.push_back(sol::make_object(S, sol::lua_nil)); return Out; }
				const FColor C = Light->GetLightColor();
				Out.push_back(sol::make_object(S, C.R / 255.0f));
				Out.push_back(sol::make_object(S, C.G / 255.0f));
				Out.push_back(sol::make_object(S, C.B / 255.0f));
				return Out;
			},
			"SetAttenuationRadius", [](const FLuaComponentRef& Ref, float Radius)
			{
				ULocalLightComponent* Light = Cast<ULocalLightComponent>(&Deref(Ref));
				if (!Light) return false;
				Light->SetAttenuationRadius(std::max(Radius, 0.1f));
				return true;
			},
			"SetFog", [](const FLuaComponentRef& Ref, float Density, float R, float G, float B, sol::optional<float> MaxOpacity)
			{
				UExponentialHeightFogComponent* Fog = Cast<UExponentialHeightFogComponent>(&Deref(Ref));
				if (!Fog) return false;
				Fog->SetFogDensity(std::max(Density, 0.0f));
				Fog->SetFogColor(FVector4(R, G, B, 1.0f));
				if (MaxOpacity) Fog->SetFogMaxOpacity(std::clamp(*MaxOpacity, 0.0f, 1.0f));
				return true;
			},
			// 안개 읽기: density, r, g, b, maxOpacity. 안개 컴포넌트가 아니면 nil (EVO-10)
			"GetFog", [](const FLuaComponentRef& Ref, sol::this_state S) -> sol::variadic_results
			{
				sol::variadic_results Out;
				UExponentialHeightFogComponent* Fog = Cast<UExponentialHeightFogComponent>(&Deref(Ref));
				if (!Fog) { Out.push_back(sol::make_object(S, sol::lua_nil)); return Out; }
				const FVector4& C = Fog->GetFogColor();
				Out.push_back(sol::make_object(S, Fog->GetFogDensity()));
				Out.push_back(sol::make_object(S, C.X));
				Out.push_back(sol::make_object(S, C.Y));
				Out.push_back(sol::make_object(S, C.Z));
				Out.push_back(sol::make_object(S, Fog->GetFogMaxOpacity()));
				return Out;
			},
			// 하늘 파노라마 경로 읽기. 비어 있으면 "" (기본 하늘), 스카이라이트가 아니면 nil (EVO-10)
			"GetSkyPanorama", [](const FLuaComponentRef& Ref) -> sol::optional<FString>
			{
				USkyLightComponent* Sky = Cast<USkyLightComponent>(&Deref(Ref));
				if (!Sky) return sol::nullopt;
				return Sky->SkyPanorama ? Sky->SkyPanorama->GetPath() : FString();
			},
			"SetSkyPanorama", [](const FLuaComponentRef& Ref, const FString& Path)
			{
				USkyLightComponent* Sky = Cast<USkyLightComponent>(&Deref(Ref));
				if (!Sky) return false;
				if (Path.empty()) { Sky->SkyPanorama = nullptr; return true; }
				// Content 기준 경로("Effects/...")는 에셋 목록에서 먼저 찾는다. LoadTexture만 쓰면 작업 폴더 기준으로 읽어 못 찾았다 (EVO-10)
				UTexture2D* Tex = UAssetManager::GetAssetByPath<UTexture2D>(Path);
				if (!Tex) Tex = UAssetManager::Get().LoadTexture(Path);
				if (!Tex) return false;
				Sky->SkyPanorama = Tex;
				return true;
			},

			// ── 머티리얼 (메시 컴포넌트만. 슬롯 번호는 0부터) ──
			// 값을 바꾸는 함수는 그 슬롯을 이 컴포넌트 전용 머티리얼 인스턴스(MID)로 바꾼 뒤 쓴다. 에셋은 바뀌지 않는다.
			// 파라미터 이름: Scalar Metallic/Roughness/EmissiveIntensity…, Vector BaseColor…, Texture BaseColorTexture/NormalTexture…
			"GetNumMaterials", [](const FLuaComponentRef& Ref)
			{
				auto* Mesh = Cast<UMeshComponent>(&Deref(Ref));
				return Mesh ? Mesh->GetNumMaterials() : 0;
			},
			// 슬롯 이름 (FBX 머티리얼 이름). 텍스처가 빠진 슬롯을 이름으로 골라 채울 때 쓴다
			"GetMaterialSlotName", [](const FLuaComponentRef& Ref, int32 Slot) -> FString
			{
				auto* Mesh = Cast<UMeshComponent>(&Deref(Ref));
				return Mesh ? Mesh->GetMaterialSlotName(Slot) : FString();
			},
			// 스켈레탈 메시의 머티리얼 슬롯 하나를 숨긴다/보인다 (메시에 붙은 활·화살 같은 소품용, EVO-07)
			"SetMaterialSlotHidden", [](const FLuaComponentRef& Ref, int32 Slot, bool bHidden) -> bool
			{
				auto* Skinned = Cast<USkinnedMeshComponent>(&Deref(Ref));
				if (!Skinned) return false;
				Skinned->SetMaterialSlotHidden(Slot, bHidden);
				return true;
			},
			// 본 자세 보정 (EVO-07): comp:SetBoneLean("mixamorig:Spine", 앞으로 숙임 도, 오른쪽 기울임 도). 0, 0이면 지운다
			"SetBoneLean", [](const FLuaComponentRef& Ref, const FString& BoneName, float Forward, sol::optional<float> Side) -> bool
			{
				auto* Skeletal = Cast<USkeletalMeshComponent>(&Deref(Ref));
				if (!Skeletal) return false;
				Skeletal->SetBoneLean(BoneName, Forward, Side.value_or(0.0f));
				return Skeletal->FindBoneIndex(BoneName) >= 0;
			},
			// 본의 현재 월드 위치 (EVO-08: 드래곤 입에서 브레스 시작). 본이 없으면 nil
			"GetBoneWorldLocation", [](const FLuaComponentRef& Ref, const FString& BoneName) -> sol::optional<FVector>
			{
				auto* Skeletal = Cast<USkeletalMeshComponent>(&Deref(Ref));
				if (!Skeletal) return sol::nullopt;
				const int32 BoneIdx = Skeletal->FindBoneIndex(BoneName);
				if (BoneIdx < 0) return sol::nullopt;
				const FMatrix World = Skeletal->GetBoneWorldMatrix(BoneIdx);
				return FVector(World.M[3][0], World.M[3][1], World.M[3][2]);
			},
			// 지금 애니메이션 포즈에서 가장 낮은 본의 Z (메시 공간, 컴포넌트 스케일 적용 전). 본이 없으면 nil
			// 대기 클립이 공중에 뜬 자세인 보스를 바닥에 내려놓을 때 쓴다
			"GetLowestBoneComponentZ", [](const FLuaComponentRef& Ref) -> sol::optional<float>
			{
				auto* Skinned = Cast<USkinnedMeshComponent>(&Deref(Ref));
				if (!Skinned) return sol::nullopt;
				const TArray<FMatrix>& Pose = Skinned->GetComponentSpaceTransform();
				if (Pose.Num() == 0) return sol::nullopt;
				float Lowest = Pose[0].M[3][2];
				for (const FMatrix& Bone : Pose)
					Lowest = std::min(Lowest, Bone.M[3][2]);
				return Lowest;
			},
			"ClearBoneLeans", [](const FLuaComponentRef& Ref)
			{
				if (auto* Skeletal = Cast<USkeletalMeshComponent>(&Deref(Ref)))
					Skeletal->ClearBoneLeans();
			},
			"GetMaterialTexture", [](const FLuaComponentRef& Ref, int32 Slot, const FString& Name) -> sol::optional<FString>
			{
				UTexture2D* Texture = nullptr;
				UMaterialInterface* Material = MeshOf(Ref).GetMaterial(Slot);
				if (!Material || !Material->GetTextureParameterValue(Name, Texture) || !Texture)
					return sol::nullopt;
				return Texture->GetPath();
			},
			// 슬롯에 .mat 머티리얼 에셋을 지정한다 (Masked/TwoSided 등 블렌드 모드가 필요한 경우)
			"SetMaterial", [](const FLuaComponentRef& Ref, int32 Slot, const FString& Path)
			{
				UMaterialInterface* Mat = UAssetManager::GetAssetByPath<UMaterialInterface>(Path);
				if (!Mat)
					Mat = UAssetManager::Get().LoadMaterial(Path);
				if (!Mat)
					throw sol::error("SetMaterial: material not found: " + Path);
				MeshOf(Ref).SetMaterial(Slot, Mat);
			},
			// Path: 텍스처 경로 또는 "WhiteTexture" / "FlatNormalTexture"
			"SetMaterialTexture", [](const FLuaComponentRef& Ref, int32 Slot, const FString& Name, const FString& Path)
			{
				UTexture2D* Texture = UAssetManager::GetAssetByPath<UTexture2D>(Path);
				if (!Texture)
					Texture = UAssetManager::Get().LoadTexture(Path);
				if (!Texture)
					throw sol::error("SetMaterialTexture: texture not found: " + Path);
				DynamicMaterialOf(Ref, Slot).SetTextureParameterValue(Name, Texture);
			},
			"GetMaterialVector", [](const FLuaComponentRef& Ref, int32 Slot, const FString& Name)
			{
				FVector4 Value(1, 1, 1, 1);
				if (UMaterialInterface* Material = MeshOf(Ref).GetMaterial(Slot))
					Material->GetVectorParameterValue(Name, Value);
				return std::make_tuple(Value.X, Value.Y, Value.Z, Value.W);
			},
			"SetMaterialVector", [](const FLuaComponentRef& Ref, int32 Slot, const FString& Name, float R, float G, float B, sol::optional<float> A)
			{
				DynamicMaterialOf(Ref, Slot).SetVectorParameterValue(Name, FVector4(R, G, B, A.value_or(1.0f)));
			},
			"GetMaterialScalar", [](const FLuaComponentRef& Ref, int32 Slot, const FString& Name)
			{
				float Value = 0.0f;
				if (UMaterialInterface* Material = MeshOf(Ref).GetMaterial(Slot))
					Material->GetScalarParameterValue(Name, Value);
				return Value;
			},
			"SetMaterialScalar", [](const FLuaComponentRef& Ref, int32 Slot, const FString& Name, float Value)
			{
				DynamicMaterialOf(Ref, Slot).SetScalarParameterValue(Name, Value);
			},
			// true = Unlit, false = 빛 받음, nil = 원래 머티리얼 설정대로
			"SetMaterialUnlit", [](const FLuaComponentRef& Ref, int32 Slot, sol::optional<bool> bUnlit)
			{
				UMaterialInstanceDynamic& Instance = DynamicMaterialOf(Ref, Slot);
				FMaterialInstanceBasePropertyOverrides Overrides = Instance.GetBasePropertyOverrides();
				Overrides.bOverride_ShadingModel = bUnlit.has_value();
				Overrides.ShadingModel = bUnlit.value_or(false) ? EMaterialShadingModel::Unlit : EMaterialShadingModel::DefaultLit;
				Instance.SetBasePropertyOverrides(Overrides);
			},
			"IsMaterialUnlit", [](const FLuaComponentRef& Ref, int32 Slot)
			{
				UMaterialInterface* Material = MeshOf(Ref).GetMaterial(Slot);
				return Material && Material->IsUnlit();
			},

			"SimulatePhysics", sol::property(
				[](const FLuaComponentRef& Ref) { return PrimitiveOf(Ref).bSimulatePhysics; },
				[](const FLuaComponentRef& Ref, bool bSimulate) { PrimitiveOf(Ref).SetSimulatePhysics(bSimulate); }),
			// 바디를 지금 Transform과 SimulatePhysics 값으로 새로 만든다. 속도도 0이 된다
			"RecreatePhysicsState", [](const FLuaComponentRef& Ref) { Deref(Ref).RecreatePhysicsState(); },
			// 본을 바인드 포즈로 되돌린다. 스켈레탈 메시가 아니면 아무것도 하지 않는다
			// 애니 멈춤 + 바인드 포즈 고정 (진화 T포즈 단계). 스켈레탈 메시가 아니면 false / 무시
			"AnimationPaused", sol::property(
				[](const FLuaComponentRef& Ref)
				{
					auto* Skeletal = Cast<USkeletalMeshComponent>(&Deref(Ref));
					return Skeletal && Skeletal->IsAnimationPaused();
				},
				[](const FLuaComponentRef& Ref, bool bPaused)
				{
					if (auto* Skeletal = Cast<USkeletalMeshComponent>(&Deref(Ref)))
						Skeletal->SetAnimationPaused(bPaused);
				}),
			"IsSkeletal", [](const FLuaComponentRef& Ref) { return Cast<USkeletalMeshComponent>(&Deref(Ref)) != nullptr; },
			// 메시 공간 AABB (컴포넌트 크기·회전 적용 전). 반환: Min, Max. 메시가 없으면 0, 0
			// 임포트한 모델의 원래 키를 재서 원하는 키로 맞출 때 쓴다 (진화 적 메시)
			"GetLocalBounds", [](const FLuaComponentRef& Ref) -> std::tuple<FVector, FVector>
			{
				if (auto* Scene = Cast<USceneComponent>(&Deref(Ref)))
				{
					const FBox Box = Scene->CalcLocalBounds();
					return { Box.Min, Box.Max };
				}
				return { FVector(), FVector() };
			},
			// 파티클 컴포넌트인가 (SubUV 빌보드 파티클 또는 파티클 시스템). 진화 파티클 토글이 숨길 대상
			"IsParticle", [](const FLuaComponentRef& Ref)
			{
				UActorComponent& Comp = Deref(Ref);
				return Cast<UParticleSubUVComponent>(&Comp) != nullptr || Cast<UParticleSystemComponent>(&Comp) != nullptr;
			},
			// 파티클 시스템 에셋 경로 (.particle). UParticleSystemComponent 전용
			"ParticleTemplate", sol::property(
				[](const FLuaComponentRef& Ref) -> FString
				{
					auto* PSC = Cast<UParticleSystemComponent>(&Deref(Ref));
					return (PSC && PSC->Template) ? UAssetManager::FindParticleSystemPath(PSC->Template) : FString();
				},
				[](const FLuaComponentRef& Ref, const FString& Path)
				{
					auto* PSC = Cast<UParticleSystemComponent>(&Deref(Ref));
					if (!PSC) throw sol::error("ParticleTemplate requires a particle system component.");
					UParticleSystem* System = Path.empty() ? nullptr : UAssetManager::LoadParticleSystem(Path);
					if (!Path.empty() && !System) throw sol::error("ParticleTemplate: particle system not found: " + Path);
					PSC->SetTemplate(System);
				}),
			"ActivateParticle", [](const FLuaComponentRef& Ref, sol::optional<bool> bReset)
			{
				if (auto* PSC = Cast<UParticleSystemComponent>(&Deref(Ref)))
					PSC->Activate(bReset.value_or(true));
			},
			"DeactivateParticle", [](const FLuaComponentRef& Ref)
			{
				if (auto* PSC = Cast<UParticleSystemComponent>(&Deref(Ref)))
					PSC->Deactivate();
			},
			"ResetParticles", [](const FLuaComponentRef& Ref)
			{
				if (auto* PSC = Cast<UParticleSystemComponent>(&Deref(Ref)))
					PSC->ResetParticles();
			},
			// 스켈레탈 메시의 지정 본 월드 위치·회전을 따라간다 (무기/방패 소켓 부착용, EVO-04).
			// 본 행렬의 스케일(0.01 또는 100 등)은 정규화로 제거하므로 무기 크기가 캐릭터 스케일에 오염되지 않는다.
			"SyncToBone", [](const FLuaComponentRef& Ref, const FLuaComponentRef& SkeletalRef, const FString& BoneName,
				sol::optional<FVector> LocalOffset, sol::optional<FRotator> LocalRot, sol::optional<FVector> LocalScale)
			{
				auto* SceneComp = Cast<USceneComponent>(&Deref(Ref));
				auto* SkelComp = Cast<USkeletalMeshComponent>(&Deref(SkeletalRef));
				if (!SceneComp || !SkelComp) return false;
				const int32 BoneIdx = SkelComp->FindBoneIndex(BoneName);
				if (BoneIdx < 0) return false;

				const FMatrix BoneWorld = SkelComp->GetBoneWorldMatrix(BoneIdx);
				FVector AxisX(BoneWorld.M[0][0], BoneWorld.M[0][1], BoneWorld.M[0][2]);
				FVector AxisY(BoneWorld.M[1][0], BoneWorld.M[1][1], BoneWorld.M[1][2]);
				FVector AxisZ(BoneWorld.M[2][0], BoneWorld.M[2][1], BoneWorld.M[2][2]);
				if (AxisX.SizeSquared() > 1e-12f) AxisX = AxisX.Normalized(); else AxisX = FVector(1, 0, 0);
				if (AxisY.SizeSquared() > 1e-12f) AxisY = AxisY.Normalized(); else AxisY = FVector(0, 1, 0);
				if (AxisZ.SizeSquared() > 1e-12f) AxisZ = AxisZ.Normalized(); else AxisZ = FVector(0, 0, 1);

				FMatrix BoneRigid = FMatrix::Identity;
				BoneRigid.M[0][0] = AxisX.X; BoneRigid.M[0][1] = AxisX.Y; BoneRigid.M[0][2] = AxisX.Z;
				BoneRigid.M[1][0] = AxisY.X; BoneRigid.M[1][1] = AxisY.Y; BoneRigid.M[1][2] = AxisY.Z;
				BoneRigid.M[2][0] = AxisZ.X; BoneRigid.M[2][1] = AxisZ.Y; BoneRigid.M[2][2] = AxisZ.Z;
				BoneRigid.M[3][0] = BoneWorld.M[3][0];
				BoneRigid.M[3][1] = BoneWorld.M[3][1];
				BoneRigid.M[3][2] = BoneWorld.M[3][2];

				const FVector Off = LocalOffset.value_or(FVector(0, 0, 0));
				const FRotator Rot = LocalRot.value_or(FRotator(0, 0, 0));
				const FVector Scl = LocalScale.value_or(FVector(1, 1, 1));
				const FMatrix FinalWorld = FTransform(Off, Scl, FQuat(Rot)).GetLocalMatrix() * BoneRigid;
				SceneComp->SetWorldTransform(FinalWorld, false);
				return true;
			},
			"ResetPose", [](const FLuaComponentRef& Ref)
			{
				if (auto* Skeletal = Cast<USkeletalMeshComponent>(&Deref(Ref)))
					Skeletal->ResetPose();
			},
			// 천 시뮬레이션을 처음부터 다시 한다. 천이 없으면 아무것도 하지 않는다
			"ForceClothNextUpdateTeleportAndReset", [](const FLuaComponentRef& Ref)
			{
				if (auto* Skeletal = Cast<USkeletalMeshComponent>(&Deref(Ref)))
					Skeletal->ForceClothNextUpdateTeleportAndReset();
			}
		);
	}
}
