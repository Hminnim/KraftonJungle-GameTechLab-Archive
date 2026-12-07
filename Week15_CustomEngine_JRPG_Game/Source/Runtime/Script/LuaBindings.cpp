#include "EnginePCH.h"
#include "LuaBindings.h"
#include "LuaBindingsInternal.h"

#include "GameFramework/Actor.h"
#include "Script/LuaActorRef.h"
#include "Script/LuaWidgetRef.h"
#include "Script/CoroutineScheduler.h"
#include "Script/LuaScriptManager.h"
#include "Engine/World.h"
#include "Engine/GameplayStatics.h"
#include "Engine/GameInstance.h"
#include "UI/UserWidget.h"
#include "UI/Border.h"
#include "UI/Button.h"
#include "UI/CheckBox.h"
#include "UI/Image.h"
#include "UI/ProgressBar.h"
#include "UI/Slider.h"
#include "UI/TextBlock.h"
#include "Asset/AssetManager.h"
#include "Engine/Classes/Sound/SoundWave.h"
#include "Engine/Engine.h"
#include "Audio/AudioDevice.h"

// 바인딩 코어: 공용 헬퍼, Audio/Gameplay/Widget/Coroutine 등록, 진입점.
// 도메인별 바인딩은 LuaBindingsActor.cpp / LuaBindingsInput.cpp / LuaBindingsAnimation.cpp에 있다.

namespace
{
	struct FLuaClickBinding { AActor* Owner; FLuaWidgetRef Button; };
	TArray<FLuaClickBinding> ClickBindings;

	TArray<FLuaActorRef> PendingDestroies;
}

namespace LuaBindingsDetail
{
	AActor* OwnerFromEnv(sol::this_environment& ThisEnv)
	{
		// 액터 스크립트의 함수: 그 environment의 obj
		if (ThisEnv)
		{
			sol::environment& Env = ThisEnv;
			sol::optional<FLuaActorRef> Ref = Env["obj"];
			if (Ref)
				return Ref->Get();
		}
		// 모듈(require) 함수: obj가 없으므로 지금 Lua를 실행 중인 액터 (FLuaScriptManager::FScopedOwner)
		return FLuaScriptManager::Get().GetCurrentOwner();
	}


	UWorld* WorldFromEnv(sol::this_environment& ThisEnv, const char* FuncName)
	{
		AActor* Owner = OwnerFromEnv(ThisEnv);
		UWorld* World = Owner ? Owner->GetWorld() : nullptr;
		if (!World)
			throw sol::error(FString(FuncName) + " must be called from an actor script.");
		return World;
	}

	void AddPendingDestroy(const FLuaActorRef& Ref)
	{
		PendingDestroies.Add(Ref);
	}

	void RegisterAudio(sol::state& Lua)
	{
		Lua.set_function("PlaySound2D", [](sol::this_environment ThisEnv, const FString& Path,
			sol::optional<float> Volume, sol::optional<float> Pitch)
			{
				if (USoundWave* Sound = UAssetManager::Get().LoadSound(Path))
					UGameplayStatics::PlaySound2D(WorldFromEnv(ThisEnv, "PlaySound2D"), Sound,
						Volume.value_or(1.0f), Pitch.value_or(1.0f));
			});

		Lua.set_function("PlaySoundAtLocation", [](sol::this_environment ThisEnv, const FString& Path,
			const FVector& Location, sol::optional<float> Volume, sol::optional<float> Pitch)
			{
				if (USoundWave* Sound = UAssetManager::Get().LoadSound(Path))
					UGameplayStatics::PlaySoundAtLocation(WorldFromEnv(ThisEnv, "PlaySoundAtLocation"), Sound,
						Location, Volume.value_or(1.0f), Pitch.value_or(1.0f));
			});

		// [GameJam3 B] 진화 음소거 게이트 (FAudioDevice::SetEvoAudioGate). 이 월드의 소리 볼륨에 Gain(0~1)을 곱한다.
		// 소리는 계속 재생되므로 Gain을 올리면 BGM이 그 자리에서 들린다
		Lua.set_function("SetAudioGate", [](sol::this_environment ThisEnv, float Gain)
			{
				UWorld* World = WorldFromEnv(ThisEnv, "SetAudioGate");
				if (FAudioDevice* Device = GEngine ? GEngine->GetMainAudioDevice() : nullptr)
					Device->SetEvoAudioGate(World, std::clamp(std::isfinite(Gain) ? Gain : 1.0f, 0.0f, 1.0f));
			});
		Lua.set_function("GetAudioGate", [](sol::this_environment ThisEnv)
			{
				UWorld* World = WorldFromEnv(ThisEnv, "GetAudioGate");
				FAudioDevice* Device = GEngine ? GEngine->GetMainAudioDevice() : nullptr;
				return Device ? Device->GetEvoAudioGateGain(World) : 1.0f;
			});
		// [GameJam3 D] 설정 메뉴 볼륨 (UI-13). Channel = "Master" | "Music" | "Effects", Volume 0~1.
		// Music = AudioComponent 소리 (BGM 액터), Effects = PlaySound2D / PlaySoundAtLocation. 진화 게이트와 별개로 곱한다
		auto ParseVolumeChannel = [](const std::string& Channel) -> FAudioDevice::EUserVolume
			{
				if (Channel == "Master") return FAudioDevice::EUserVolume::Master;
				if (Channel == "Music") return FAudioDevice::EUserVolume::Music;
				if (Channel == "Effects") return FAudioDevice::EUserVolume::Effects;
				throw sol::error("Unknown volume channel: " + Channel + " (Master | Music | Effects)");
			};
		Lua.set_function("SetUserVolume", [ParseVolumeChannel](const std::string& Channel, float Volume)
			{
				const FAudioDevice::EUserVolume Parsed = ParseVolumeChannel(Channel);
				if (FAudioDevice* Device = GEngine ? GEngine->GetMainAudioDevice() : nullptr)
					Device->SetUserVolume(Parsed, Volume);
			});
		Lua.set_function("GetUserVolume", [ParseVolumeChannel](const std::string& Channel)
			{
				const FAudioDevice::EUserVolume Parsed = ParseVolumeChannel(Channel);
				FAudioDevice* Device = GEngine ? GEngine->GetMainAudioDevice() : nullptr;
				return Device ? Device->GetUserVolume(Parsed) : 1.0f;
			});
		// 음소거 중에도 들리는 사운드 (보스 3 예외). 경로는 PlaySound2D와 같다
		Lua.set_function("SetSoundAllowed", [](const FString& Path, sol::optional<bool> bAllowed)
			{
				FAudioDevice* Device = GEngine ? GEngine->GetMainAudioDevice() : nullptr;
				USoundWave* Sound = UAssetManager::Get().LoadSound(Path);
				if (!Sound) throw sol::error("SetSoundAllowed: sound not found: " + Path);
				if (Device) Device->SetEvoAudioAllowed(Sound, bAllowed.value_or(true));
			});
	}

	void RegisterGameplay(sol::state& Lua)
	{
		// 실제 전환은 다음 Tick 시작. 호출한 뒤의 코드도 이번 프레임에는 그대로 실행된다.
		Lua.set_function("OpenLevel", [](sol::this_environment ThisEnv, const FString& LevelName) {
			UGameplayStatics::OpenLevel(WorldFromEnv(ThisEnv, "OpenLevel"), LevelName);
			});
		Lua.set_function("SetGameValue", [](sol::this_environment ThisEnv, const FString& Key, double Value) {
			if (UGameInstance* GameInstance = UGameplayStatics::GetGameInstance(WorldFromEnv(ThisEnv, "SetGameValue")))
				GameInstance->SetValue(Key, Value);
			});
		Lua.set_function("GetGameValue", [](sol::this_environment ThisEnv, const FString& Key, sol::optional<double> Default) {
			const double Fallback = Default.value_or(0.0);
			UGameInstance* GameInstance = UGameplayStatics::GetGameInstance(WorldFromEnv(ThisEnv, "GetGameValue"));
			return GameInstance ? GameInstance->GetValue(Key, Fallback) : Fallback;
			});
	}

	void ApplyFontRecursive(UWidget* Node, const FString& Path)
	{
		if (!Node) return;
		if (UTextBlock* TextBlock = Cast<UTextBlock>(Node))
			TextBlock->SetFontPath(Path);
		if (UUserWidget* UserWidget = Cast<UUserWidget>(Node))
			ApplyFontRecursive(UserWidget->GetRootWidget(), Path);
		else if (UPanelWidget* Panel = Cast<UPanelWidget>(Node))
		{
			for (UWidget* Child : Panel->GetChildren())
				ApplyFontRecursive(Child, Path);
		}
	}

	void RegisterWidget(sol::state& Lua)
	{
		Lua.new_usertype<FLuaWidgetRef>("Widget", sol::no_constructor,
			"IsValid", [](const FLuaWidgetRef& R) { return R.Get() != nullptr; },
			"Name", sol::property([](const FLuaWidgetRef& R) { return DerefWidget<UWidget>(R).WidgetName; }),
			"Visible", sol::property(
				[](const FLuaWidgetRef& R) { return DerefWidget<UWidget>(R).IsVisible(); },
				[](const FLuaWidgetRef& R, bool b) { DerefWidget<UWidget>(R).Visibility = b ? 0 : 1; }),
			"Opacity", sol::property(
				[](const FLuaWidgetRef& R) { return DerefWidget<UWidget>(R).RenderOpacity; },
				[](const FLuaWidgetRef& R, float V) { DerefWidget<UWidget>(R).RenderOpacity = std::clamp(V, 0.0f, 1.0f); }),
			"SetPosition", [](const FLuaWidgetRef& R, float X, float Y)
			{
				UWidget& W = DerefWidget<UWidget>(R);
				W.Offsets.X = X;
				W.Offsets.Y = Y;
			},
			"SetOffsets", [](const FLuaWidgetRef& R, float X, float Y, float Z, float WVal)
			{
				DerefWidget<UWidget>(R).Offsets = FVector4(X, Y, Z, WVal);
			},
			"GetOffsets", [](const FLuaWidgetRef& R)
			{
				const FVector4& O = DerefWidget<UWidget>(R).Offsets;
				return std::make_tuple(O.X, O.Y, O.Z, O.W);
			},
			"SetAnchors", [](const FLuaWidgetRef& R, float MinX, float MinY, float MaxX, float MaxY)
			{
				DerefWidget<UWidget>(R).Anchors = FVector4(MinX, MinY, MaxX, MaxY);
			},
			"GetAnchors", [](const FLuaWidgetRef& R)
			{
				const FVector4& A = DerefWidget<UWidget>(R).Anchors;
				return std::make_tuple(A.X, A.Y, A.Z, A.W);
			},
			"SetRenderOffset", [](const FLuaWidgetRef& R, float DX, float DY)
			{
				DerefWidget<UWidget>(R).SetRenderOffset(DX, DY);
			},
			"GetRenderOffset", [](const FLuaWidgetRef& R)
			{
				const FVector2& O = DerefWidget<UWidget>(R).GetRenderOffset();
				return std::make_tuple(O.X, O.Y);
			},
			"SetRenderScale", [](const FLuaWidgetRef& R, float SX, sol::optional<float> SY)
			{
				DerefWidget<UWidget>(R).SetRenderScale(SX, SY.value_or(SX));
			},
			"GetRenderScale", [](const FLuaWidgetRef& R)
			{
				const FVector2& S = DerefWidget<UWidget>(R).GetRenderScale();
				return std::make_tuple(S.X, S.Y);
			},
			"ResetRenderTransform", [](const FLuaWidgetRef& R)
			{
				DerefWidget<UWidget>(R).ResetRenderTransform();
			},
			"Find", [](const FLuaWidgetRef& R, const std::string& Name) -> sol::optional<FLuaWidgetRef>
			{
				UWidget* Found = DerefWidget<UUserWidget>(R).FindWidget(Name);
				return Found ? sol::optional(FLuaWidgetRef::Make(Found)) : sol::nullopt;
			},
			"AddToViewport", [](const FLuaWidgetRef& R, sol::optional<int> Z) { DerefWidget<UUserWidget>(R).AddToViewport(Z.value_or(0)); },
			"RemoveFromViewport", [](const FLuaWidgetRef& R) { DerefWidget<UUserWidget>(R).RemoveFromViewport(); },
			"Destroy", [](const FLuaWidgetRef& R) { DerefWidget<UUserWidget>(R).Destroy(); },
			"SetText", [](const FLuaWidgetRef& R, const std::string& T) { DerefWidget<UTextBlock>(R).SetText(T); },
			"SetFont", [](const FLuaWidgetRef& R, const std::string& Path) { DerefWidget<UTextBlock>(R).SetFontPath(Path); },
			"SetFontAll", [](const FLuaWidgetRef& R, const std::string& Path) { ApplyFontRecursive(&DerefWidget<UWidget>(R), Path); },
			"SetFontSize", [](const FLuaWidgetRef& R, float Size) { DerefWidget<UTextBlock>(R).SetFontSize(Size); },
			"SetTexture", [](const FLuaWidgetRef& R, const std::string& Path)
			{
				UWidget* W = &DerefWidget<UWidget>(R);
				if (UImage* Image = Cast<UImage>(W)) Image->SetTexturePath(Path);
				else if (UBorder* Border = Cast<UBorder>(W)) Border->SetTexturePath(Path);
				else throw sol::error("SetTexture requires a UImage or UBorder widget.");
			},
			"SetColor", [](const FLuaWidgetRef& R, float Red, float Green, float Blue, sol::optional<float> Alpha)
			{
				const FLinearColor Color(Red, Green, Blue, Alpha.value_or(1.0f));
				UWidget* W = &DerefWidget<UWidget>(R);
				if (UImage* Image = Cast<UImage>(W)) Image->SetColorAndOpacity(Color);
				else if (UBorder* Border = Cast<UBorder>(W)) Border->SetBrushColor(Color);
				else if (UTextBlock* TextBlock = Cast<UTextBlock>(W)) TextBlock->SetColorAndOpacity(Color);
				else if (UProgressBar* Bar = Cast<UProgressBar>(W)) Bar->SetFillColorAndOpacity(Color);
				else if (UButton* Button = Cast<UButton>(W)) Button->NormalColor = Color;
				else if (USlider* Slider = Cast<USlider>(W)) Slider->FillColor = Color;
				else throw sol::error("SetColor is not supported on this widget type.");
			},
			"SetBackgroundColor", [](const FLuaWidgetRef& R, float Red, float Green, float Blue, sol::optional<float> Alpha)
			{
				const FLinearColor Color(Red, Green, Blue, Alpha.value_or(1.0f));
				UWidget* W = &DerefWidget<UWidget>(R);
				if (UProgressBar* Bar = Cast<UProgressBar>(W)) Bar->BackgroundColor = Color;
				else if (USlider* Slider = Cast<USlider>(W)) Slider->BarColor = Color;
				else if (UBorder* Border = Cast<UBorder>(W)) Border->SetBrushColor(Color);
				else throw sol::error("SetBackgroundColor requires a UProgressBar, USlider, or UBorder widget.");
			},
			"SetHoveredColor", [](const FLuaWidgetRef& R, float Red, float Green, float Blue, sol::optional<float> Alpha)
			{
				DerefWidget<UButton>(R).HoveredColor = FLinearColor(Red, Green, Blue, Alpha.value_or(1.0f));
			},
			"SetPressedColor", [](const FLuaWidgetRef& R, float Red, float Green, float Blue, sol::optional<float> Alpha)
			{
				DerefWidget<UButton>(R).PressedColor = FLinearColor(Red, Green, Blue, Alpha.value_or(1.0f));
			},
			"GetPercent", [](const FLuaWidgetRef& R) { return DerefWidget<UProgressBar>(R).GetPercent(); },
			"SetPercent", [](const FLuaWidgetRef& R, float P) { DerefWidget<UProgressBar>(R).SetPercent(P); },
			"GetTrailPercent", [](const FLuaWidgetRef& R) -> float
			{
				UWidget* W = &DerefWidget<UWidget>(R);
				if (UProgressBar* Bar = Cast<UProgressBar>(W)) return Bar->GetTrailPercent();
				if (USlider* Slider = Cast<USlider>(W)) return Slider->GetTrailPercent();
				throw sol::error("GetTrailPercent requires a UProgressBar or USlider widget.");
			},
			"SetTrailPercent", [](const FLuaWidgetRef& R, float P)
			{
				UWidget* W = &DerefWidget<UWidget>(R);
				if (UProgressBar* Bar = Cast<UProgressBar>(W)) Bar->SetTrailPercent(P);
				else if (USlider* Slider = Cast<USlider>(W)) Slider->SetTrailPercent(P);
				else throw sol::error("SetTrailPercent requires a UProgressBar or USlider widget.");
			},
			"SetTrailColor", [](const FLuaWidgetRef& R, float Red, float Green, float Blue, sol::optional<float> Alpha)
			{
				const FLinearColor Color(Red, Green, Blue, Alpha.value_or(0.85f));
				UWidget* W = &DerefWidget<UWidget>(R);
				if (UProgressBar* Bar = Cast<UProgressBar>(W)) Bar->SetTrailColor(Color);
				else if (USlider* Slider = Cast<USlider>(W)) Slider->SetTrailColor(Color);
				else throw sol::error("SetTrailColor requires a UProgressBar or USlider widget.");
			},
			"IsChecked", [](const FLuaWidgetRef& R) { return DerefWidget<UCheckBox>(R).IsChecked(); },
			"SetChecked", [](const FLuaWidgetRef& R, bool b) { DerefWidget<UCheckBox>(R).SetIsChecked(b); },
			"GetValue", [](const FLuaWidgetRef& R) { return DerefWidget<USlider>(R).GetValue(); },
			"SetValue", [](const FLuaWidgetRef& R, float V) { DerefWidget<USlider>(R).SetValue(V); },
			"BindClick", [](sol::this_environment Env, const FLuaWidgetRef& R, sol::protected_function Fn)
			{
				AActor* Owner = OwnerFromEnv(Env);
				if (!Owner) throw sol::error("BindClick needs an Actor script context.");
				UButton& Button = DerefWidget<UButton>(R);
				const FLuaActorRef OwnerRef = FLuaActorRef::Make(Owner);
				Button.OnClicked = [OwnerRef, Fn]
					{
						if (!OwnerRef.Get()) return;              // 액터가 이미 지워졌다
						FLuaScriptManager::FScopedOwner Scope(OwnerRef.Get());
						sol::protected_function_result Result = Fn();
						if (!Result.valid())
						{
							sol::error Err = Result;
							HTR_LOG(Error, "[Lua] OnClicked: {}", Err.what());
						}
					};
				ClickBindings.Add({ Owner, R });
			});

		Lua.set_function("CreateWidget", [](sol::this_environment Env, const std::string& Path) -> sol::optional<FLuaWidgetRef>
			{
				AActor* Owner = OwnerFromEnv(Env);
				UUserWidget* W = Owner ? ::CreateWidget(Owner->GetWorld(), Path) : nullptr;
				return W ? sol::optional(FLuaWidgetRef::Make(W)) : sol::nullopt;
			});
	}

	void RegisterCoroutine(sol::state& Lua)
	{
		Lua.set_function("StartCoroutine",
			[](sol::this_environment ThisEnv, sol::function Fn)
			{
				UWorld* World = WorldFromEnv(ThisEnv, "StartCoroutine");
				World->GetCoroutineScheduler().Start(OwnerFromEnv(ThisEnv), Fn);
			});

		// C++ 함수가 반환값을 yield 값으로 남기고 멈춘다. 코루틴 밖에서 부르면 Lua 에러
		Lua.set_function("wait", sol::yielding(
			[](float Seconds)
			{
				return std::make_tuple("time", Seconds);
			}));
		Lua.set_function("wait_frame", sol::yielding(
			[]()
			{
				return;
			}));
		Lua.set_function("wait_until", sol::yielding(
			[](sol::function Cond)
			{
				return std::make_tuple("until", Cond);
			}));
		Lua.set_function("wait_until_move_done", sol::yielding(
			[]()
			{
				return "move";
			}));

		Lua.set_function("move_to",
			[](sol::this_environment ThisEnv, const FVector& Target, float Speed)
			{
				UWorld* World = WorldFromEnv(ThisEnv, "move_to");
				World->GetCoroutineScheduler().MoveTo(OwnerFromEnv(ThisEnv), Target, Speed);
			});
	}
}

namespace FLuaBindings
{
	void Register(sol::state& Lua)
	{
		using namespace LuaBindingsDetail;
		// TODO(B): wait, wait_until, wait_until_move_done, StartCoroutine
		RegisterMath(Lua);
		RegisterActor(Lua);
		RegisterComponent(Lua);
		RegisterInput(Lua);
		RegisterCoroutine(Lua);
		RegisterWidget(Lua);
		RegisterGameplay(Lua);
		RegisterAudio(Lua);
		RegisterCameraAction(Lua);
		RegisterAnimation(Lua);
	}

	void FlushPendingDestroy(UWorld* World)
	{
		TArray<FLuaActorRef> ToDestroy = std::move(PendingDestroies);
		PendingDestroies = TArray<FLuaActorRef>();

		for (const FLuaActorRef& Ref : ToDestroy)
		{
			if (Ref.World != World)
			{
				continue;
			}
			if (AActor* Actor = Ref.Get()) // 살아 있는 액터만 Destroy
			{
				Actor->Destroy();
			}
		}
	}

	void ReleaseCallbacks(AActor* Owner)
	{
		for (int32 i = ClickBindings.Num() - 1; i >= 0; --i)
		{
			if (ClickBindings[i].Owner != Owner) continue;
			if (UButton* B = Cast<UButton>(ClickBindings[i].Button.Get()))
				B->OnClicked = nullptr;
			ClickBindings.RemoveAt(i);
		}

		LuaBindingsDetail::ReleaseAnimGraphBindings(Owner);
	}
}
