#pragma once
#include "Audio/ActiveSound.h"
#include "Audio/AudioMixer.h"

class FAudioDevice
{
public:
	bool Init();
	void Teardown();

	// 월드 Tick 이후 매 프레임. bGameTicking=false면 UI 사운드만 재생.
	void Update(bool bGameTicking);

	void SetListener(UWorld* World, const FVector& Location, const FVector& Front, const FVector& Right);
	const FListener& GetListener() const { return Listener; }

	void AddNewActiveSound(const FActiveSound& NewActiveSound);
	FActiveSound* FindActiveSound(uint64 AudioComponentID);
	void StopActiveSound(uint64 AudioComponentID);

	// 월드 하나(또는 nullptr이면 전부)의 사운드를 즉시 정지. 월드 파괴·PIE 종료 시.
	void Flush(UWorld* WorldToFlush);
	// 에셋 해제 전에 그 에셋을 읽는 소스를 모두 정지.
	void StopSoundsUsingResource(USoundWave* SoundWave);

	void SetTransientPrimaryVolume(float Volume) { Mixer.SetMasterVolume(Volume); }
	uint32 GetSampleRate() const { return Mixer.GetSampleRate(); }

	// [GameJam3 B] 진화 "오디오 이전" 단계 음소거. 소리는 계속 재생되고 볼륨에만 Gain을 곱한다
	// (오디오를 얻는 순간 BGM이 그 자리에서 들리게). GateWorld의 사운드에만 적용하고, AllowedSounds는 통과한다 (보스 3 예외).
	void SetEvoAudioGate(UWorld* World, float Gain) { GateWorld = World; GateGain = Gain; }
	float GetEvoAudioGateGain(UWorld* World) const { return World == GateWorld ? GateGain : 1.0f; }
	void SetEvoAudioAllowed(USoundBase* Sound, bool bAllowed);
	void ClearEvoAudioAllowed() { AllowedSounds.Reset(); }

	// [GameJam3 D] 설정 메뉴 볼륨 (0~1, UI-13). 게이트와 별개로 곱한다.
	// Music = AudioComponent로 재생한 소리 (BGM 액터 등), Effects = 컴포넌트 없는 PlaySound2D/PlaySoundAtLocation
	enum class EUserVolume : uint8 { Master, Music, Effects, Count };
	void SetUserVolume(EUserVolume Channel, float Volume);
	float GetUserVolume(EUserVolume Channel) const;

private:
	float UserVolumes[static_cast<int32>(EUserVolume::Count)] = { 1.0f, 1.0f, 1.0f };
	UWorld* GateWorld = nullptr;
	float GateGain = 1.0f;
	TArray<USoundBase*> AllowedSounds;

	FMixerSourceParams ComputeSourceParams(const FActiveSound& ActiveSound, bool bGameTicking) const;
	void RemoveActiveSoundAt(int32 Index, bool bNotifyComponent);

	FAudioMixer Mixer;
	FListener Listener;
	TArray<FActiveSound> ActiveSounds;
	TArray<uint32> FinishedScratch;
	bool bInitialized = false;
}; 