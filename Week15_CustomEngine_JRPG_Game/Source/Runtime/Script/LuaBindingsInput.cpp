#include "EnginePCH.h"
#include "LuaBindingsInternal.h"

#include "Core/EngineTimer.h"
#include "GameFramework/Actor.h"
#include "GameFramework/PlayerController.h"
#include "GameFramework/TopDownPlayerController.h"
#include "GameFramework/Pawn.h"
#include "Input/InputSystem.h"
#include "Script/LuaActorRef.h"
#include "Engine/World.h"
#include "Engine/Engine.h"
#include "Engine/GameViewportClient.h"
#include "Physics/PhysicsScene.h"
#include "Camera/PlayerCameraManager.h"
#include "Camera/CameraShakeBase.h"
#include <algorithm>
#include <cmath>

// Input/Time, CameraAction(HitStop/Shake 등) 바인딩

namespace
{
	FGameViewportClient* GameViewportFromWorld(UWorld* World)
	{
		FWorldContext* Context = (GEngine && World) ? GEngine->GetWorldContextFromWorld(World) : nullptr;
		return Context ? Context->GameViewport.get() : nullptr;
	}

	EKeyCode ToKeyCode(const std::string& Name)
	{
		if (Name.size() == 1 && std::isalnum(static_cast<unsigned char>(Name[0])))
		{
			// 알파벳 또는 숫자 키를 EKeyCode로 변환
			return static_cast<EKeyCode>(std::toupper(static_cast<unsigned char>(Name[0])));
		}

		static const TMap<std::string, EKeyCode> KeyMap =
		{
			{ "space", EKeyCode::Space },
			{ "enter", EKeyCode::Enter },
			{ "escape", EKeyCode::Escape },
			{ "tab", EKeyCode::Tab },
			{ "shift", EKeyCode::Shift },
			{ "backspace", EKeyCode::Backspace },
			{ "ctrl", EKeyCode::Control },
			{ "alt", EKeyCode::Alt },
			{ "left", EKeyCode::Left },
			{ "right", EKeyCode::Right },
			{ "up", EKeyCode::Up },
			{ "down", EKeyCode::Down },
		};

		std::string Lower = Name;
		std::transform(Lower.begin(), Lower.end(), Lower.begin(), [](unsigned char c) { return std::tolower(c); });
		if (const EKeyCode* Code = KeyMap.Find(Lower))
		{
			return *Code;
		}
		throw sol::error("Unknown key name: " + Name);
	}

	bool TryToGamepadButton(const std::string& Name, EGamepadButton& OutButton)
	{
		std::string Lower = Name;
		std::transform(Lower.begin(), Lower.end(), Lower.begin(), [](unsigned char c) { return std::tolower(c); });
		static const TMap<std::string, EGamepadButton> PadMap =
		{
			{ "a", EGamepadButton::A },
			{ "gamepad_a", EGamepadButton::A },
			{ "facebottom", EGamepadButton::A },
			{ "b", EGamepadButton::B },
			{ "gamepad_b", EGamepadButton::B },
			{ "faceright", EGamepadButton::B },
			{ "x", EGamepadButton::X },
			{ "gamepad_x", EGamepadButton::X },
			{ "faceleft", EGamepadButton::X },
			{ "y", EGamepadButton::Y },
			{ "gamepad_y", EGamepadButton::Y },
			{ "facetop", EGamepadButton::Y },
			{ "lb", EGamepadButton::LeftShoulder },
			{ "l1", EGamepadButton::LeftShoulder },
			{ "leftshoulder", EGamepadButton::LeftShoulder },
			{ "rb", EGamepadButton::RightShoulder },
			{ "r1", EGamepadButton::RightShoulder },
			{ "rightshoulder", EGamepadButton::RightShoulder },
			{ "back", EGamepadButton::Back },
			{ "select", EGamepadButton::Back },
			{ "view", EGamepadButton::Back },
			{ "start", EGamepadButton::Start },
			{ "menu", EGamepadButton::Start },
			{ "l3", EGamepadButton::LeftThumb },
			{ "leftthumb", EGamepadButton::LeftThumb },
			{ "r3", EGamepadButton::RightThumb },
			{ "rightthumb", EGamepadButton::RightThumb },
			{ "dpadup", EGamepadButton::DPadUp },
			{ "dpad_up", EGamepadButton::DPadUp },
			{ "dpaddown", EGamepadButton::DPadDown },
			{ "dpad_down", EGamepadButton::DPadDown },
			{ "dpadleft", EGamepadButton::DPadLeft },
			{ "dpad_left", EGamepadButton::DPadLeft },
			{ "dpadright", EGamepadButton::DPadRight },
			{ "dpad_right", EGamepadButton::DPadRight },
			{ "lt", EGamepadButton::LeftTrigger },
			{ "l2", EGamepadButton::LeftTrigger },
			{ "lefttrigger", EGamepadButton::LeftTrigger },
			{ "rt", EGamepadButton::RightTrigger },
			{ "r2", EGamepadButton::RightTrigger },
			{ "righttrigger", EGamepadButton::RightTrigger },
		};
		if (const EGamepadButton* Found = PadMap.Find(Lower))
		{
			OutButton = *Found;
			return true;
		}
		return false;
	}

	bool TryToGamepadAxis(const std::string& Name, EGameInputAxis& OutAxis)
	{
		std::string Lower = Name;
		std::transform(Lower.begin(), Lower.end(), Lower.begin(), [](unsigned char c) { return std::tolower(c); });
		static const TMap<std::string, EGameInputAxis> AxisMap =
		{
			{ "leftx", EGameInputAxis::GamepadLeftX },
			{ "lx", EGameInputAxis::GamepadLeftX },
			{ "gamepad_leftx", EGameInputAxis::GamepadLeftX },
			{ "lefty", EGameInputAxis::GamepadLeftY },
			{ "ly", EGameInputAxis::GamepadLeftY },
			{ "gamepad_lefty", EGameInputAxis::GamepadLeftY },
			{ "rightx", EGameInputAxis::GamepadRightX },
			{ "rx", EGameInputAxis::GamepadRightX },
			{ "gamepad_rightx", EGameInputAxis::GamepadRightX },
			{ "righty", EGameInputAxis::GamepadRightY },
			{ "ry", EGameInputAxis::GamepadRightY },
			{ "gamepad_righty", EGameInputAxis::GamepadRightY },
			{ "lefttrigger", EGameInputAxis::GamepadLeftTrigger },
			{ "lt", EGameInputAxis::GamepadLeftTrigger },
			{ "righttrigger", EGameInputAxis::GamepadRightTrigger },
			{ "rt", EGameInputAxis::GamepadRightTrigger },
		};
		if (const EGameInputAxis* Found = AxisMap.Find(Lower))
		{
			OutAxis = *Found;
			return true;
		}
		return false;
	}
}

namespace LuaBindingsDetail
{
	void RegisterInput(sol::state& Lua)
	{
		// 현재 월드의 플레이어에게 전달된 키와 마우스 버튼의 누름 상태
		Lua.set_function("IsInputKeyDown", [](sol::this_environment Env, const FString& KeyName)
		{
			const APlayerController* Controller = WorldFromEnv(Env, "IsInputKeyDown")->GetPlayerController();
			return Controller && Controller->IsKeyDown(FInputKeyNames::FromString(KeyName).Code);
		});
		// 게임 뷰포트가 수신한 커서 캡처 보정 이후의 이동량
		Lua.set_function("GetInputMouseDelta", [](sol::this_environment Env)
		{
			UWorld* World = WorldFromEnv(Env, "GetInputMouseDelta");
			const FWorldContext* Context = GEngine ? GEngine->GetWorldContextFromWorld(World) : nullptr;
			const FVector2 Delta = Context && Context->GameViewport ? Context->GameViewport->GetInputMouseDelta() : FVector2{};
			return std::make_tuple(Delta.X, Delta.Y);
		});
		// true면 Esc가 종료 대신 게임 입력(IsInputKeyDown("Escape"))으로 온다. Shift+Esc는 그대로 종료. 레벨이 바뀌면 꺼진다.
		Lua.set_function("SetEscapeHandledByGame", [](sol::this_environment Env, bool bHandled)
		{
			UWorld* World = WorldFromEnv(Env, "SetEscapeHandledByGame");
			const FWorldContext* Context = GEngine ? GEngine->GetWorldContextFromWorld(World) : nullptr;
			if (!Context || !Context->GameViewport) return false;
			Context->GameViewport->SetEscapeHandledByGame(bHandled);
			return true;
		});
		// 월드 위치 → 화면 비율 좌표. 반환: x, y (0~1, 왼쪽 위 0), 화면 앞이면 true (UI-14: 캐릭터 옆 위험 표시)
		Lua.set_function("ProjectWorldToScreen", [](sol::this_environment Env, const FVector& WorldPos)
		{
			FGameViewportClient* Viewport = GameViewportFromWorld(WorldFromEnv(Env, "ProjectWorldToScreen"));
			FVector2 Screen01{};
			const bool bOk = Viewport && Viewport->ProjectWorldToScreen01(WorldPos, Screen01);
			return std::make_tuple(Screen01.X, Screen01.Y, bOk);
		});
		Lua.set_function("IsKeyDown", [](const std::string& K) {
			return FInputSystem::IsKeyDown(ToKeyCode(K));
			});
		Lua.set_function("IsKeyPressed", [](const std::string& K) {
			return FInputSystem::IsKeyPressed(ToKeyCode(K));
			});
		Lua.set_function("IsKeyReleased", [](const std::string& K) {
			return FInputSystem::IsKeyReleased(ToKeyCode(K));
			});

		Lua.set_function("IsLeftMouseButtonPressed", []() {
			return FInputSystem::IsMousePressed(EMouseButton::Left);
			});

		Lua.set_function("IsRightMouseButtonPressed", []() {
			return FInputSystem::IsMousePressed(EMouseButton::Right);
			});

		// XInput 게임패드 상태 및 진동 바인딩
		Lua.set_function("IsGamepadConnected", []() {
			return FInputSystem::IsGamepadConnected();
			});
		Lua.set_function("IsUsingGamepad", []() {
			return FInputSystem::IsUsingGamepad();
			});
		Lua.set_function("IsGamepadButtonDown", [](const std::string& Name) {
			EGamepadButton Btn{};
			return TryToGamepadButton(Name, Btn) && FInputSystem::IsGamepadButtonDown(Btn);
			});
		Lua.set_function("IsGamepadButtonPressed", [](const std::string& Name) {
			EGamepadButton Btn{};
			return TryToGamepadButton(Name, Btn) && FInputSystem::IsGamepadButtonPressed(Btn);
			});
		Lua.set_function("IsGamepadButtonReleased", [](const std::string& Name) {
			EGamepadButton Btn{};
			return TryToGamepadButton(Name, Btn) && FInputSystem::IsGamepadButtonReleased(Btn);
			});
		Lua.set_function("GetGamepadAxis", [](const std::string& Name) {
			EGameInputAxis Axis{};
			return TryToGamepadAxis(Name, Axis) ? FInputSystem::GetGamepadAxis(Axis) : 0.0f;
			});
		Lua.set_function("SetGamepadVibration", [](float LeftMotor, float RightMotor) {
			FInputSystem::SetGamepadVibration(LeftMotor, RightMotor);
			});

		// Viewport 포지션을 반환한다.
		Lua.set_function("GetMousePosition", [](sol::this_environment ThisEnv) {
			AActor* Owner = OwnerFromEnv(ThisEnv);
			if (!Owner)
			{
				throw sol::error("GetMousePosition must be called from a coroutine with an Actor context.");
			}

			UWorld* World = Owner->GetWorld();
			if (!World)
			{
				throw sol::error("GetMousePosition must be called from a coroutine with an Actor context.");
			}

			FWorldContext* Context =
				GEngine ? GEngine->GetWorldContextFromWorld(World) : nullptr;

			if (!Context || !Context->GameViewport)
			{
				throw sol::error("GetMousePosition must be called from a coroutine with an Actor context.");
			}

			FGameViewportClient* Viewport = Context->GameViewport.get();

			const FRect& ViewportRect = Viewport->GetRect();

			//const float MouseX = FInputSystem::GetMouseX();
			//const float MouseY = FInputSystem::GetMouseY();
			POINT Mouse{};
			if (!::GetCursorPos(&Mouse))
			{
				throw sol::error("Failed to get mouse cursor position.");
			}

			const float LocalX = static_cast<float>(Mouse.x) - ViewportRect.X;
			const float LocalY = static_cast<float>(Mouse.y) - ViewportRect.Y;

			return std::make_tuple(
				LocalX,
				LocalY);
			});
		Lua.set_function("GetViewportSize",
			[](sol::this_environment ThisEnv) -> std::tuple<float, float>
			{
				AActor* Owner = OwnerFromEnv(ThisEnv);
				if (!Owner)
				{
					throw sol::error("GetMousePosition must be called from a coroutine with an Actor context.");
				}

				UWorld* World = Owner->GetWorld();
				if (!World)
				{
					throw sol::error("GetMousePosition must be called from a coroutine with an Actor context.");
				}

				FWorldContext* Context =
					GEngine ? GEngine->GetWorldContextFromWorld(World) : nullptr;

				if (!Context || !Context->GameViewport)
				{
					throw sol::error("GetMousePosition must be called from a coroutine with an Actor context.");
				}

				FGameViewportClient* Viewport = Context->GameViewport.get();

				const FRect& ViewportRect = Viewport->GetRect();

				return  std::make_tuple(
					static_cast<float>(ViewportRect.Width),
					static_cast<float>(ViewportRect.Height));
			}
		);

		Lua.set_function("ScreenToWorldRay",
			[](sol::this_environment Env, float X, float Y)
			-> std::tuple<sol::optional<FVector>, sol::optional<FVector>>
			{
				AActor* Owner = OwnerFromEnv(Env);
				UWorld* World = Owner ? Owner->GetWorld() : nullptr;

				if (!GEngine || !World)
				{
					return {};
				}

				FWorldContext* Context =
					GEngine->GetWorldContextFromWorld(World);

				if (!Context || !Context->GameViewport)
				{
					return {};
				}

				FRay Ray;
				if (!Context->GameViewport->ScreenToWorldRay(X, Y, &Ray))
				{
					return {};
				}

				return {
					sol::optional<FVector>(Ray.Origin),
					sol::optional<FVector>(Ray.Direction)
				};
			}
		);

		Lua.set_function("Raycast",
			[](sol::this_environment Env,
				const FVector& Origin,
				const FVector& Direction) -> sol::optional<FVector>
			{
				AActor* Owner = OwnerFromEnv(Env);
				UWorld* World = Owner ? Owner->GetWorld() : nullptr;

				if (!World || Direction.Dot(Direction) <= 0.0000001f)
				{
					return sol::nullopt;
				}

				FRay Ray{
					Origin,
					Direction.Normalized()
				};

				FHitResult Hit;
				if (!World->LineTraceSingle(Ray, Hit))
				{
					return sol::nullopt;
				}

				return Hit.ImpactPoint;
			});

		Lua.set_function("PhysicsRaycast",
			[](sol::this_environment Env, const FVector& Origin,
				const FVector& Direction, float MaxDistance) -> sol::optional<FVector>
			{
				AActor* Owner = OwnerFromEnv(Env);
				UWorld* World = Owner ? Owner->GetWorld() : nullptr;
				FPhysicsScene* Physics = World ? World->GetPhysicsScene() : nullptr;
				if (!Physics || MaxDistance <= 0.0f || Direction.Dot(Direction) <= 0.0000001f)
					return sol::nullopt;

				const FRay Ray{ Origin, Direction.Normalized() };
				FHitResult Hit;
				if (!Physics->Raycast(Ray, MaxDistance, Hit, Owner))
					return sol::nullopt;

				return Hit.ImpactPoint;
			});

		Lua.set_function("SetMouseCursorVisible",
			[](sol::this_environment Env, bool bVisible)
			{
				UWorld* World = WorldFromEnv(Env, "SetMouseCursorVisible");
				if (APlayerController* PC = World->GetPlayerController())
				{
					PC->bShowMouseCursor = bVisible;
				}
			});

		// TopDownPlayerController의 우클릭 지점 이동을 켜고 끈다. 다른 컨트롤러면 false (EVO-02)
		Lua.set_function("SetClickMoveEnabled",
			[](sol::this_environment Env, bool bEnable) -> bool
			{
				UWorld* World = WorldFromEnv(Env, "SetClickMoveEnabled");
				if (auto* PC = Cast<ATopDownPlayerController>(World->GetPlayerController()))
				{
					PC->bClickMoveEnabled = bEnable;
					return true;
				}
				return false;
			});

		// TopDownPlayerController의 마우스 시점 회전을 켜고 끈다. 다른 컨트롤러면 false (EVO-03: 대화 중 시점 고정)
		Lua.set_function("SetCameraLookEnabled",
			[](sol::this_environment Env, bool bEnable) -> bool
			{
				UWorld* World = WorldFromEnv(Env, "SetCameraLookEnabled");
				if (auto* PC = Cast<ATopDownPlayerController>(World->GetPlayerController()))
				{
					PC->bCameraLookEnabled = bEnable;
					return true;
				}
				return false;
			});

		// TopDownPlayerController의 마우스 시점 회전 배율 (1 = 기본, 0.1~3으로 자른다). 다른 컨트롤러면 false (UI-13 설정 메뉴)
		Lua.set_function("SetCameraLookSensitivity",
			[](sol::this_environment Env, float Scale) -> bool
			{
				UWorld* World = WorldFromEnv(Env, "SetCameraLookSensitivity");
				if (auto* PC = Cast<ATopDownPlayerController>(World->GetPlayerController()))
				{
					PC->CameraLookSensitivity = std::isfinite(Scale) ? std::clamp(Scale, 0.1f, 3.0f) : 1.0f;
					return true;
				}
				return false;
			});

		// 플레이어 컨트롤러의 시점 Yaw(도)를 정한다. 숄더뷰 스프링암(UseControlRot)이 이 방향으로 돈다 (EVO-03: 대화 NPC 바라보기)
		Lua.set_function("SetControlYaw",
			[](sol::this_environment Env, float Yaw) -> bool
			{
				UWorld* World = WorldFromEnv(Env, "SetControlYaw");
				if (APlayerController* PC = World->GetPlayerController())
				{
					PC->ControlRotation.Yaw = Yaw;
					return true;
				}
				return false;
			});

		Lua.set_function("GetPlayerPawn",
			[](sol::this_environment Env) -> sol::optional<FLuaActorRef>
			{
				UWorld* World = WorldFromEnv(Env, "GetPlayerPawn");
				APlayerController* Controller = World->GetPlayerController();
				APawn* Pawn = Controller ? Controller->GetPawn() : nullptr;
				if (!Pawn)
					return sol::nullopt;

				return FLuaActorRef::Make(Pawn);
			});

		// Tick(dt)의 dt를 쓰는 게 원칙. 코루틴처럼 dt를 못 받는 곳에서만 쓴다
		Lua.set_function("GetDeltaTime", []() {
			return EngineTimer::GetDeltaTime();
			});
		Lua.set_function("GetTime", []() {
			return EngineTimer::GetTotalTime();
			});
	}

	void RegisterCameraAction(sol::state& Lua)
	{
		// [GameJam3 B] 진화 2D 단계 탑뷰 (APlayerCameraManager::TopDownView). 표에 준 키만 바꾼다.
		//   Mix(0~1: 1 직교 탑뷰, 0 원래 카메라), Focus(액터 또는 FVector, false면 해제 → 플레이어 폰),
		//   Yaw(화면 위쪽 방향, 도. false면 해제 → 원래 카메라 Yaw), Width(m), Height(m), MinFOV(도)
		Lua.set_function("SetTopDownView",
			[](sol::this_environment Env, sol::table Params)
			{
				UWorld* World = WorldFromEnv(Env, "SetTopDownView");
				APlayerController* PC = World->GetPlayerController();
				APlayerCameraManager* PCM = PC ? PC->GetCameraManager() : nullptr;
				if (!PCM) return false;
				FTopDownViewSettings& S = PCM->TopDownView;
				if (sol::optional<float> V = Params["Mix"]) S.Mix = FMath::Clamp(*V, 0.0f, 1.0f);
				if (sol::optional<float> V = Params["Width"]) S.Width = std::max(*V, 0.1f);
				if (sol::optional<float> V = Params["Height"]) S.Height = std::max(*V, 1.0f);
				if (sol::optional<float> V = Params["MinFOV"]) S.MinFOV = FMath::Clamp(*V, 0.5f, 60.0f);
				sol::object Yaw = Params["Yaw"];
				if (Yaw.is<float>()) { S.bHasYaw = true; S.Yaw = Yaw.as<float>(); }
				else if (Yaw.is<bool>() && !Yaw.as<bool>()) S.bHasYaw = false;
				sol::object Focus = Params["Focus"];
				if (Focus.is<FLuaActorRef>())
				{
					AActor* Actor = Focus.as<FLuaActorRef>().Get();
					S.FocusActor = Actor;
					S.FocusActorUUID = Actor ? Actor->GetUUID() : 0;
					S.bHasFocusLocation = false;
				}
				else if (Focus.is<FVector>())
				{
					S.FocusActor = nullptr;
					S.bHasFocusLocation = true;
					S.FocusLocation = Focus.as<FVector>();
				}
				else if (Focus.is<bool>() && !Focus.as<bool>())
				{
					S.FocusActor = nullptr;
					S.bHasFocusLocation = false;
				}
				return true;
			});
		Lua.set_function("GetTopDownMix",
			[](sol::this_environment Env)
			{
				UWorld* World = WorldFromEnv(Env, "GetTopDownMix");
				APlayerController* PC = World->GetPlayerController();
				APlayerCameraManager* PCM = PC ? PC->GetCameraManager() : nullptr;
				return PCM ? PCM->TopDownView.Mix : 0.0f;
			});

		// 지금 화면을 그리는 카메라의 월드 위치 (마지막 프레임 값). 카메라가 없으면 nil
		// (2D 스프라이트 스탠디를 화면 쪽으로 돌릴 때. 필드 숄더뷰처럼 카메라 액터가 따로 없는 경우에도 쓴다)
		Lua.set_function("GetCameraLocation",
			[](sol::this_environment Env) -> sol::optional<FVector>
			{
				UWorld* World = WorldFromEnv(Env, "GetCameraLocation");
				APlayerController* PC = World->GetPlayerController();
				APlayerCameraManager* PCM = PC ? PC->GetCameraManager() : nullptr;
				if (!PCM) return sol::nullopt;
				return PCM->GetCameraCachePOV().Location;
			});

		// 탑뷰 화면 위쪽이 가리키는 방향(도). 마지막으로 탑뷰를 그린 프레임 값 (2D 도형을 화면 축에 맞출 때)
		Lua.set_function("GetTopDownYaw",
			[](sol::this_environment Env)
			{
				UWorld* World = WorldFromEnv(Env, "GetTopDownYaw");
				APlayerController* PC = World->GetPlayerController();
				APlayerCameraManager* PCM = PC ? PC->GetCameraManager() : nullptr;
				return PCM ? PCM->TopDownView.LastYaw : 0.0f;
			});

		Lua.set_function("StartHitStop",
			[](sol::this_environment Env, float Duration, float Dilation)
			{
				WorldFromEnv(Env, "StartHitStop")->StartHitStop(Duration, Dilation);
			});

		Lua.set_function("StartCameraFade",
			[](sol::this_environment Env, float FromAlpha, float ToAlpha, float Duration,
				float Red, float Green, float Blue, bool bHoldWhenFinished) -> bool
			{
				if (!std::isfinite(FromAlpha) || !std::isfinite(ToAlpha) ||
					!std::isfinite(Duration) || Duration <= 0.0f ||
					!std::isfinite(Red) || !std::isfinite(Green) || !std::isfinite(Blue))
					return false;

				UWorld* World = WorldFromEnv(Env, "StartCameraFade");
				APlayerController* PC = World->GetPlayerController();
				APlayerCameraManager* PCM = PC ? PC->GetCameraManager() : nullptr;
				if (!PCM) return false;

				PCM->StartCameraFade(FMath::Clamp(FromAlpha, 0.0f, 1.0f),
					FMath::Clamp(ToAlpha, 0.0f, 1.0f), Duration,
					FLinearColor(Red, Green, Blue), bHoldWhenFinished);
				return true;
			});

		Lua.set_function("StartCameraShake",
			[](sol::this_environment Env, float Scale) -> bool
			{
				UWorld* World = WorldFromEnv(Env, "StartCameraShake");
				APlayerController* PC = World->GetPlayerController();
				APlayerCameraManager* PCM = PC ? PC->GetCameraManager() : nullptr;

				if (!PCM) return false;

				UClass* ShakeClass = UCameraShakeBase::StaticClass();
				auto* Settings = static_cast<UCameraShakeBase*>(
					ShakeClass->GetDefaultObject());

				if (!Settings) return false;

				// Lua에서는 Scale로 세기를 조절한다.
				Settings->Duration = 1.0f;
				Settings->BlendInTime = 0.05f;
				Settings->BlendOutTime = 0.3f;
				Settings->RotationPitch.Amplitude = 2.0f;
				Settings->RotationPitch.Frequency = 10.0f;
				Settings->RotationYaw.Amplitude = 1.0f;
				Settings->RotationYaw.Frequency = 13.0f;

				return PCM->StartCameraShake(ShakeClass, Scale) != nullptr;
			});

		// 화면 깨짐. 직전 프레임의 화면이 깨지므로 부른 직후에 장면을 바꿔도 된다.
		// 충격 지점은 화면 비율 좌표(0~1), 시간은 실제 시간(초)이다.
		Lua.set_function("StartScreenShatter",
			[](sol::this_environment Env, sol::optional<float> ImpactX, sol::optional<float> ImpactY,
				sol::optional<float> CrackTime, sol::optional<float> FallTime) -> bool
			{
				const float X = ImpactX.value_or(0.5f);
				const float Y = ImpactY.value_or(0.5f);
				const float Crack = CrackTime.value_or(0.4f);
				const float Fall = FallTime.value_or(1.2f);
				if (!std::isfinite(X) || !std::isfinite(Y) || !std::isfinite(Crack) || !std::isfinite(Fall) ||
					Crack < 0.0f || Fall <= 0.0f)
					return false;

				FGameViewportClient* Viewport = GameViewportFromWorld(WorldFromEnv(Env, "StartScreenShatter"));
				if (!Viewport) return false;
				Viewport->GetScreenShatter().Start(X, Y, Crack, Fall);
				return true;
			});

		Lua.set_function("StopScreenShatter",
			[](sol::this_environment Env)
			{
				if (FGameViewportClient* Viewport = GameViewportFromWorld(WorldFromEnv(Env, "StopScreenShatter")))
					Viewport->GetScreenShatter().Stop();
			});

		Lua.set_function("IsScreenShattering",
			[](sol::this_environment Env) -> bool
			{
				FGameViewportClient* Viewport = GameViewportFromWorld(WorldFromEnv(Env, "IsScreenShattering"));
				return Viewport && Viewport->GetScreenShatter().IsActive();
			});

		Lua.set_function("StopAllCameraShakes",
			[](sol::this_environment Env, bool bImmediately)
			{
				UWorld* World = WorldFromEnv(Env, "StopAllCameraShakes");
				APlayerController* PC = World->GetPlayerController();
				APlayerCameraManager* PCM = PC ? PC->GetCameraManager() : nullptr;

				if (PCM)
				{
					PCM->StopAllCameraShakes(bImmediately);
				}
			});
	}
}
