-- ============================================================================
-- jrpg_evo_audio.lua — 진화 3단계 "오디오" 토글: 무음 ↔ 소리 (담당: B)
-- ============================================================================
-- 오디오 기능 전에는 이 월드의 모든 소리(효과음, BGM, UI)의 볼륨이 0이 된다 (엔진 오디오 게이트).
-- 소리는 계속 재생되므로, 오디오를 얻는 순간 BGM이 그 자리에서 들리기 시작한다.
-- A·D의 사운드 코드는 고칠 필요 없다 (PlaySound2D, PlayAudio 모두 걸린다).
--
--   Audio.InitScene()          씬 시작 때 한 번 (디렉터가 부른다). 지금 단계로 맞추고, 단계가 바뀌면 페이드
--   Audio.AllowSound(path)     보스 3 예외: 이 소리만 무음 단계에서도 들린다. 경로는 PlaySound2D와 같다
--                              예) Audio.AllowSound("Content/Sounds/Boss3_Roar.wav")   (스테이지 씬 BeginPlay에서)
--   Audio.FadeTo(gain, seconds) 직접 페이드 (진화 연출용). 0 = 무음, 1 = 소리
--   Audio.FadeTime             단계가 바뀔 때 기본 페이드 시간 (초)
--
-- 보스 예외를 Evo.SetAlwaysOn(이름, "Audio")로 걸어도 소리는 액터를 모르므로 통과하지 않는다. 소리 경로로 지정한다.
-- ============================================================================

local Evo = require("jrpg_evolution")

local Audio = {}

Audio.FadeTime = 1.0

local Token = 0

function Audio.TargetGain()
    return Evo.Has("Audio") and 1 or 0
end

function Audio.FadeTo(target, seconds, onDone)
    Token = Token + 1
    local my = Token
    local from = GetAudioGate()
    seconds = seconds or Audio.FadeTime
    if seconds <= 0 or from == target then
        SetAudioGate(target)
        if onDone then onDone() end
        return
    end
    StartCoroutine(function()
        local t = 0
        while Token == my do
            t = t + GetDeltaTime()
            local a = math.min(t / seconds, 1)
            SetAudioGate(from + (target - from) * a)
            if a >= 1 then
                if onDone then onDone() end
                return
            end
            wait_frame()
        end
    end)
end

function Audio.AllowSound(path, allowed)
    SetSoundAllowed(path, allowed ~= false)
end

function Audio.InitScene()
    SetAudioGate(Audio.TargetGain())
    Evo.AddApplier(function()
        local target = Audio.TargetGain()
        if GetAudioGate() ~= target then Audio.FadeTo(target, Audio.FadeTime) end
    end)
end

return Audio
