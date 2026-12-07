-- 사운드 재생 · 전투 연출 (소유: D)
--
-- 사운드
--   무음 처리는 B의 엔진 오디오 게이트(jrpg_evo_audio.lua)가 맡는다. 진화 3단계(오디오) 전에는
--   이 월드의 모든 소리 볼륨이 0이 되므로, 여기서는 진화 단계를 따로 검사하지 않고 그냥 재생한다.
--   FX.PlaySfx(key, opts)       효과음 (SFX 표의 키). opts.isBoss3Exception = true는 boss3Only 전용 키에만 허용
--   FX.PlayBgm(key)             BGM 전환. 씬에 BGM 표 이름의 액터가 있으면 그것을, 없으면
--                               FX.SetBgmFallbackActor로 넘긴 액터에 FX.BGM_PATHS 소리를 끼워 튼다 (AUDIO-01)
--   FX.StopBgm()
--   FX.AllowBoss3Sounds(keys)   보스 3 전용 예외 사운드를 미리 허용 (보스 3 씬 BeginPlay에서)
--   FX.AllowDefaultBoss3Sounds() 기본 보스 3 전용 키 일괄 허용 (boss3_telegraph, boss3_hit, boss3_roar)
--   FX.ClearBoss3Sounds()       보스 3 예외 사운드 허용 해제 (씬 이탈/전투 종료 시)
--
-- 전투 연출 (판정 이벤트 기반)
--   FX.VFX                                                 VFX 키별 기본 액터·폴백·스케일·높이 오프셋 표
--   FX.PlayVfx(key, targetOrPos, opts)                     파티클 해금(Evo.Has("Particle")) 또는 보스 예외 시 재생
--   FX.OnAttackJudge(grade, attacker, target, evoStage)    PERFECT/GOOD: 히트스톱 + 셰이크 + 대상 쪽 카메라 확대 + VFX
--   FX.OnDefenseJudge(kind, defender, attacker, evoStage)  DODGE/PARRY 성공: 타임스톱 + 방어자 쪽 확대 + VFX
--   FX.SetAttackTimingSlowMo(active)                       공격 타이밍 바 동안 화면 슬로모
--   FX.Tick(dt)                                            매 프레임 호출 (슬로모 유지)
--
-- 시간 주의: 히트스톱·슬로모는 엔진 StartHitStop(월드 시간 배율)을 쓴다. 월드 시간으로 도는 액터 Tick의 dt도
--   함께 느려지므로, 판정 시간에 영향을 주지 않으려면 타이밍 바·QTE 타이머는 실시간 GetDeltaTime()으로 돌려야 한다.

local S         = require("jrpg_session")
local Util      = require("jrpg_util")
local Evo       = require("jrpg_evolution")
local PartyData = require("jrpg_data_party")

local FX = {}
local Actors = S.Actors
local JUDGE_CFG = PartyData.JUDGE_CONFIG or {}

-- ============================================================================
-- 사운드
-- ============================================================================
-- 오리지널 합성 SFX 전용 경로 (Docs/design/Audio.md 3.1절 기준, 키별 1:1 분리)
local SFX_DIR = "Content/Sounds/SFX/"

-- key -> { 경로, 볼륨, 피치 }
FX.SFX = {
    ui_click        = { SFX_DIR .. "SFX_UI_Click.wav",       0.40, 1.00 },
    ui_focus        = { SFX_DIR .. "SFX_UI_Focus.wav",       0.30, 1.00 },
    ui_back         = { SFX_DIR .. "SFX_UI_Back.wav",        0.40, 1.00 },
    turn_change     = { SFX_DIR .. "SFX_TurnChange.wav",     0.45, 1.00 },
    hit             = { SFX_DIR .. "SFX_HitImpact.wav",      0.70, 1.00 },  -- AUDIO-04: 적·아군 피격 공용 (구 SFX_Hit.wav)
    hit_heavy       = { SFX_DIR .. "SFX_HitImpact.wav",      0.85, 0.88 },  -- AUDIO-04: 같은 피격음을 낮은 피치로 (구 SFX_HitHeavy.wav)
    dodge           = { SFX_DIR .. "SFX_Dodge.wav",          0.55, 1.00 },
    parry           = { SFX_DIR .. "SFX_ParryClash.wav",     0.75, 1.00 },  -- AUDIO-04 (구 SFX_Parry.wav)
    judge_perfect   = { SFX_DIR .. "SFX_JudgePerfect2.wav",  0.60, 1.00 },  -- AUDIO-04 (구 SFX_JudgePerfect.wav)
    judge_good      = { SFX_DIR .. "SFX_JudgeGood.wav",      0.50, 1.00 },
    judge_miss      = { SFX_DIR .. "SFX_JudgeMiss.wav",      0.45, 1.00 },
    attack_cue      = { SFX_DIR .. "SFX_AttackCue.wav",      0.70, 1.00 },  -- 적 공격 예고음 (사운드 큐)
    rhythm_beat     = { SFX_DIR .. "SFX_RhythmBeat.wav",     0.55, 1.00 },  -- 바바리안 리듬 박자
    evolve          = { SFX_DIR .. "SFX_FeatureUnlock.wav",  0.75, 1.00 },  -- AUDIO-04: 기능 획득 (구 SFX_Evolve.wav)
    input_locked    = { SFX_DIR .. "SFX_InputLocked.wav",    0.50, 1.00 },  -- 오입력 잠금 경고음
    input_blocked2d = { SFX_DIR .. "SFX_InputBlocked2D.wav", 0.45, 1.00 },  -- 2D 단계 W/S 차단 경고음
    buff_apply      = { SFX_DIR .. "SFX_BuffApply.wav",      0.55, 1.00 },  -- 버프 적용음
    buff_expire     = { SFX_DIR .. "SFX_BuffExpire.wav",     0.40, 1.00 },  -- 버프 만료음
    heal            = { SFX_DIR .. "SFX_HealChime.wav",      0.60, 1.00 },  -- 회복음 (AUDIO-04, 구 SFX_Heal.wav)
    hidden_path     = { SFX_DIR .. "SFX_HiddenPath.wav",     0.65, 1.00 },  -- 숨겨진 길 발견음
    battle_shatter  = { SFX_DIR .. "SFX_BattleStart.wav",    0.78, 1.00 },  -- 전투 진입 (AUDIO-04: 유리 깨짐 SFX_BattleShatter.wav 대신 전투 시작음)

    -- AUDIO-04 전투 사운드: B의 jrpg_evo_battlevfx가 전투 이벤트 시점에 맞춰 FX.PlaySfx로 튼다
    sword_hit       = { SFX_DIR .. "SFX_SwordHit.wav",         0.70, 1.00 },  -- 근접(바바리안·탱커·성기사) 적중
    arrow_shot      = { SFX_DIR .. "SFX_ArrowHit.wav",         0.75, 1.00 },  -- 화살 발사 (원본 "활 때리는 소리")
    bow_draw        = { SFX_DIR .. "SFX_BowDraw.wav",          0.65, 1.00 },  -- 정밀사격 차징 시위 당기기
    fireball_cast   = { SFX_DIR .. "SFX_FireballCast.wav",     0.70, 1.00 },  -- 불덩이 발사
    ice_magic       = { SFX_DIR .. "SFX_IceMagic.wav",         0.90, 1.00 },  -- 얼음 창 (B가 1.3배로 더 키워 튼다)
    electric_attack = { SFX_DIR .. "SFX_ElectricAttack.wav",   0.70, 1.00 },  -- 낙뢰·전기 속성 공격
    boss_roar       = { SFX_DIR .. "SFX_BossRoar.wav",         0.80, 1.00 },  -- 보스 6~9 강공격 포효
    enemy_death     = { SFX_DIR .. "SFX_EnemyDeath.wav",       0.70, 1.00 },  -- 적 쓰러짐
    hero_death_m    = { SFX_DIR .. "SFX_HeroDeath_Male.wav",   0.75, 1.00 },  -- 남성 아군 쓰러짐
    hero_death_f    = { SFX_DIR .. "SFX_HeroDeath_Female.wav", 0.75, 1.00 },  -- 여성 아군(사제·궁수) 쓰러짐
    -- COMBAT-09 추가 합성 SFX (예고 섬광음 / 전투 전환 유리+꽃잎 / 승리 팡파레)
    enemy_telegraph   = { SFX_DIR .. "SFX_EnemyTelegraph.wav",   0.72, 1.00 },
    battle_transition = { SFX_DIR .. "SFX_BattleTransition.wav", 0.78, 1.00 },
    battle_victory    = { SFX_DIR .. "SFX_BattleVictory.wav",    0.76, 1.00 },

    -- 보스 3(공명의 수호자) 전용 예외 사운드: 일반 SFX와 파일 경로를 완전 분리하여
    -- 스테이지 1~3 무음 구간에서 SetSoundAllowed 경로 누수를 원천 차단한다 (Docs/design/Audio.md).
    boss3_telegraph = { "Content/Sounds/Boss3/SFX_Boss3_Telegraph.wav", 0.85, 1.00, boss3Only = true },
    boss3_hit       = { "Content/Sounds/Boss3/SFX_Boss3_Hit.wav",       0.80, 1.00, boss3Only = true },
    boss3_roar      = { "Content/Sounds/Boss3/SFX_Boss3_Roar.wav",      0.85, 1.00, boss3Only = true },
}

FX.BOSS3_KEYS = { "boss3_telegraph", "boss3_hit", "boss3_roar" }

-- 일반 SFX 경로 집합: 보스 3 예외 허용 시 공용 경로가 실수로 열리지 않도록 차단한다.
local SharedSoundPaths = {}
for _, entry in pairs(FX.SFX) do
    if not entry.boss3Only and entry[1] then
        SharedSoundPaths[entry[1]] = true
    end
end

-- key -> 씬에 배치한 BGM 액터 이름 (AudioComponent 1개 부착, 자동 재생 꺼 둠)
FX.BGM = {
    field  = "BGM_Field",
    battle = "BGM_Battle",
    boss   = "BGM_Boss",
    ending = "BGM_Ending",
}

-- key -> 오리지널 합성 BGM (Tools/Audio/gen_jrpg_bgm.py, AUDIO-01). 씬에 BGM 액터가 없으면
-- 대체 액터(디렉터의 AudioComponent)에 이 소리를 끼워 재생한다.
local BGM_DIR = "Content/Sounds/BGM/"
FX.BGM_PATHS = {
    title  = BGM_DIR .. "BGM_Title.wav",
    field  = BGM_DIR .. "BGM_Field.wav",
    battle = BGM_DIR .. "BGM_BattleTheme.mp3",   -- AUDIO-04 (구 BGM_Battle.wav)
    victory = BGM_DIR .. "BGM_Victory.mp3",      -- AUDIO-04: 승리 포즈 동안 (B가 Battle.Ended VICTORY에서 튼다)
    boss   = BGM_DIR .. "BGM_BattleTheme.mp3",   -- AUDIO-04: 보스전도 같은 전투 BGM (구 BGM_Boss.wav)
    ending = BGM_DIR .. "BGM_Ending.wav",
}

local CurrentBgmActor = nil
local CurrentBgmKey = nil
local FallbackBgmActor = nil
local AllowedPaths = {}
local WarnedBgm = {}

-- 씬 BGM 액터가 없을 때 쓸 액터 (AudioComponent 1개, bLooping). jrpg_main BeginPlay에서 디렉터를 넘긴다.
function FX.SetBgmFallbackActor(actor)
    FallbackBgmActor = actor
end

local function AllowBoss3Entry(key, entry)
    if not entry then return false end
    local path = entry[1]
    if not entry.boss3Only or SharedSoundPaths[path] then
        print("[FX] 보스 3 예외 거부(공용 경로 누수 방지): " .. tostring(key) .. " -> " .. tostring(path))
        return false
    end
    if AllowedPaths[path] then return true end
    local ok, err = pcall(SetSoundAllowed, path, true)
    if ok then
        AllowedPaths[path] = true
        return true
    end
    print("[FX] 보스 예외 사운드 허용 실패: " .. tostring(path) .. " / " .. tostring(err))
    return false
end

-- 보스 3 예외는 소리 경로 단위로 허용된다. boss3Only = true 전용 키만 SetSoundAllowed를 호출한다.
function FX.PlaySfx(key, opts)
    local e = FX.SFX[key]
    if not e then
        print("[FX] 알 수 없는 효과음 키: " .. tostring(key))
        return
    end
    if (opts and opts.isBoss3Exception) or e.boss3Only then
        if opts and opts.isBoss3Exception then
            AllowBoss3Entry(key, e)
        end
    end
    local vol = e[2] * ((opts and opts.volume) or 1.0)
    local pitch = (opts and opts.pitch) or e[3]
    Util.SafePlaySound(e[1], vol, pitch)
end

function FX.AllowBoss3Sounds(keys)
    local allowed = 0
    for _, key in ipairs(keys or {}) do
        local e = FX.SFX[key]
        if e and AllowBoss3Entry(key, e) then
            allowed = allowed + 1
        end
    end
    return allowed
end

function FX.AllowDefaultBoss3Sounds()
    return FX.AllowBoss3Sounds(FX.BOSS3_KEYS)
end

function FX.ClearBoss3Sounds()
    for path in pairs(AllowedPaths) do
        pcall(SetSoundAllowed, path, false)
    end
    AllowedPaths = {}
end

local function FindBgmActor(key)
    local name = FX.BGM[key]
    if not name then return nil end
    local a = Actors[name]
    if not (a and a:IsValid()) then
        a = GetActorByName(name)
        Actors[name] = a
    end
    local hasFallback = FallbackBgmActor and FallbackBgmActor:IsValid() and FX.BGM_PATHS[key]
    if not (a and a:IsValid()) and not hasFallback and not WarnedBgm[name] then
        WarnedBgm[name] = true
        print("[FX] BGM 액터가 씬에 없음: " .. name)
    end
    return (a and a:IsValid()) and a or nil
end

function FX.StopBgm()
    if CurrentBgmActor and CurrentBgmActor:IsValid() then
        CurrentBgmActor:StopAudio()
    end
    CurrentBgmActor = nil
    CurrentBgmKey = nil
end

-- 씬에 BGM 표 이름의 액터가 있으면 그것을, 없으면 대체 액터에 BGM_PATHS 소리를 끼워 재생한다.
-- 재생했으면(또는 이미 재생 중이면) true
function FX.PlayBgm(key)
    if key == CurrentBgmKey and CurrentBgmActor and CurrentBgmActor:IsValid() then return true end
    local a = FindBgmActor(key)
    FX.StopBgm()
    if a then
        a:PlayAudio()
        CurrentBgmActor = a
        CurrentBgmKey = key
        return true
    end
    local path = FX.BGM_PATHS[key]
    local fb = FallbackBgmActor
    if path and fb and fb:IsValid() and fb.SetAudioSound then
        local ok, set = pcall(function() return fb:SetAudioSound(path) end)
        if ok and set then
            fb:PlayAudio()
            CurrentBgmActor = fb
            CurrentBgmKey = key
            return true
        end
        print("[FX] BGM 소리 교체 실패: " .. tostring(path))
    end
    return false
end

-- ============================================================================
-- 시간 연출: 히트스톱 · 타임스톱 · 슬로모
-- ============================================================================
local HitStopUntil = 0.0      -- 실시간(GetTime) 기준 히트스톱 종료 시각
local SlowMoActive = false
local SLOWMO_DILATION = 0.35
local SLOWMO_REFRESH  = 0.10

local function HitStop(duration, dilation)
    StartHitStop(duration, dilation)
    HitStopUntil = math.max(HitStopUntil, GetTime() + duration)
end

function FX.SetAttackTimingSlowMo(active)
    SlowMoActive = active and true or false
    if SlowMoActive then
        if GetTime() >= HitStopUntil then StartHitStop(SLOWMO_REFRESH, SLOWMO_DILATION) end
    elseif GetTime() >= HitStopUntil then
        StartHitStop(0.0, 1.0)   -- 남은 슬로모를 즉시 정상 속도로
    end
end

-- 매 프레임: 슬로모를 짧게 계속 갱신한다. 더 강한 히트스톱이 도는 동안은 덮어쓰지 않는다.
function FX.Tick(dt)
    if SlowMoActive and GetTime() >= HitStopUntil then
        StartHitStop(SLOWMO_REFRESH, SLOWMO_DILATION)
    end
end

-- ============================================================================
-- 카메라 확대 (펀치 인)
-- A가 AimCamera로 배치한 현재 위치를 기준으로 잠깐 다가갔다가 돌아온다.
-- 도중에 A가 카메라를 옮기면 그 위치를 존중하고 되돌리지 않는다.
-- ============================================================================
local ZoomToken = 0
local ZoomState = nil         -- 진행 중인 확대: { basePos, baseRot, lastSet }

local function Near(a, b)
    return (a - b):Length() < 0.001
end

local function Ease(t) return 1 - (1 - t) * (1 - t) end

local function ActorFocus(actor, zOffset)
    if not actor or not actor:IsValid() then return nil end
    local p = actor.Location
    return FVector(p.x, p.y, p.z + (zOffset or 1.2))
end

-- focus: 바라볼 월드 좌표, amount: 카메라→focus 거리 중 다가갈 비율, inT/holdT/outT: 실시간 초
local function PunchZoom(focus, amount, inT, holdT, outT)
    -- 3D 전투 카메라가 활성 중이면 BattleCam 내부 펀치 레이어에 위임해 MoveTo/ImpactShot과 충돌을 막는다
    local okCam, BattleCam = pcall(require, "jrpg_battle_camera")
    if okCam and BattleCam and BattleCam.GetFrame and BattleCam.GetFrame() and BattleCam.Punch then
        BattleCam.Punch(amount, inT, holdT, outT)
        return
    end
    local cam = Actors.BattleCamera
    if not (cam and cam:IsValid() and focus) then return end
    ZoomToken = ZoomToken + 1
    local my = ZoomToken
    -- 이전 확대가 아직 진행 중이면(카메라가 그 확대가 둔 자리에 있으면) 그 기준 위치를 이어받는다.
    -- 그렇지 않으면 확대된 위치를 새 기준으로 잡아 카메라가 점점 밀려난다.
    local st = ZoomState
    if not (st and Near(cam.Location, st.lastSet)) then
        st = { basePos = cam.Location, baseRot = cam.Rotation }
    end
    st.lastSet = cam.Location
    ZoomState = st
    local basePos, baseRot = st.basePos, st.baseRot
    local d = focus - basePos
    local nearPos = FVector(basePos.x + d.x * amount, basePos.y + d.y * amount, basePos.z + d.z * amount)

    StartCoroutine(function()
        local t, total = 0.0, inT + holdT + outT
        while ZoomToken == my do
            if not cam:IsValid() or not Near(cam.Location, st.lastSet) then  -- A가 카메라를 옮김
                ZoomState = nil
                return
            end
            t = t + GetDeltaTime()
            local a
            if t < inT then a = Ease(t / inT)
            elseif t < inT + holdT then a = 1.0
            else a = 1.0 - Ease(math.min(1.0, (t - inT - holdT) / math.max(0.001, outT))) end
            if t >= total then
                cam.Location = basePos
                cam.Rotation = baseRot
                ZoomState = nil
                return
            end
            local p = FVector(basePos.x + (nearPos.x - basePos.x) * a,
                              basePos.y + (nearPos.y - basePos.y) * a,
                              basePos.z + (nearPos.z - basePos.z) * a)
            Util.AimCamera(cam, p, focus)
            st.lastSet = cam.Location
            wait_frame()
        end
    end)
end

-- ============================================================================
-- VFX 트리거 표 및 재생 헬퍼 (Evo.Has("Particle") + 보스 예외 허용)
-- ============================================================================
-- B(EVO-04)가 속성/회복/버프 전용 액터를 씬에 배치하면 actor 이름으로 자동 연결되고,
-- 아직 없는 씬에서는 fallback 액터를 안전하게 사용한다. 둘 다 없으면 오류 없이 무시한다.
FX.VFX = {
    perfect  = { actor = "BattleVFX_Enemy",    fallback = "BattleVFX_Enemy", scale = 1.6, zOffset = 1.2 },
    good     = { actor = "BattleVFX_Enemy",    fallback = "BattleVFX_Enemy", scale = 1.0, zOffset = 1.2 },
    parry    = { actor = "BattleVFX_Hero",     fallback = "BattleVFX_Hero",  scale = 1.3, zOffset = 1.2 },
    dodge    = { actor = "BattleVFX_Hero",     fallback = "BattleVFX_Hero",  scale = 0.9, zOffset = 1.0 },
    hit      = { actor = "BattleVFX_Hero",     fallback = "BattleVFX_Enemy", scale = 1.1, zOffset = 1.2 },
    fire     = { actor = "BattleVFX_Fire",     fallback = "BattleVFX_Enemy", scale = 1.4, zOffset = 1.2 },
    electric = { actor = "BattleVFX_Electric", fallback = "BattleVFX_Enemy", scale = 1.4, zOffset = 1.2 },
    heal     = { actor = "BattleVFX_Heal",     fallback = "BattleVFX_Hero",  scale = 1.3, zOffset = 1.0 },
    buff     = { actor = "BattleVFX_Buff",     fallback = "BattleVFX_Hero",  scale = 1.2, zOffset = 1.1 },
    evolve   = { actor = "FieldVFX",           fallback = "BattleVFX_Hero",  scale = 1.8, zOffset = 1.5 },
}

local function IsValidActor(a)
    if not a or type(a) == "string" or type(a) == "number" or type(a) == "boolean" then
        return false
    end
    local ok, valid = pcall(function() return a:IsValid() end)
    return ok and valid == true
end

local function LookupActor(nameOrActor)
    if not nameOrActor then return nil end
    if type(nameOrActor) == "string" then
        local cached = Actors[nameOrActor]
        if IsValidActor(cached) then return cached end
        local ok, found = pcall(GetActorByName, nameOrActor)
        if ok and IsValidActor(found) then
            Actors[nameOrActor] = found
            return found
        end
        return nil
    end
    return IsValidActor(nameOrActor) and nameOrActor or nil
end

local function ResolveVfxActor(entry, opts)
    if opts and opts.actor then
        local explicit = LookupActor(opts.actor)
        if explicit then return explicit end
    end
    local primary = LookupActor(entry.actor)
    if primary then return primary end
    if entry.fallback and entry.fallback ~= entry.actor then
        return LookupActor(entry.fallback)
    end
    return nil
end

local function HasParticleFor(actor)
    if not IsValidActor(actor) then return false end
    local ok, has = pcall(Evo.HasFor, actor, "Particle")
    return ok and has == true
end

local function CanPlayParticle(vfxActor, targetActor, opts)
    if opts and (opts.force == true or opts.bossException == true) then
        return true
    end
    local ok, hasGlobal = pcall(Evo.Has, "Particle")
    if ok and hasGlobal then return true end
    if HasParticleFor(vfxActor) then return true end
    if HasParticleFor(targetActor) then return true end
    if opts and HasParticleFor(opts.sourceActor) then return true end
    return false
end

-- key: FX.VFX 키, targetOrPos: 액터 | FVector | nil, opts: { actor, scale, zOffset, sourceActor, bossException, force }
function FX.PlayVfx(key, targetOrPos, opts)
    local entry = FX.VFX[string.lower(tostring(key or ""))]
    if not entry then
        print("[FX] 알 수 없는 VFX 키: " .. tostring(key))
        return false
    end
    local vfxActor = ResolveVfxActor(entry, opts)
    if not vfxActor then return false end

    local targetActor = IsValidActor(targetOrPos) and targetOrPos or nil
    if not CanPlayParticle(vfxActor, targetActor, opts) then
        return false
    end

    local loc = nil
    if targetActor then
        loc = ActorFocus(targetActor, (opts and opts.zOffset) or entry.zOffset or 1.2)
    elseif targetOrPos ~= nil then
        loc = targetOrPos
    end
    local scale = (opts and opts.scale) or entry.scale or 1.2
    Util.SafePlayVFX(vfxActor, loc, scale)
    return true
end

-- ============================================================================
-- 판정 이벤트 (히트스톱 길이는 PartyData.JUDGE_CONFIG와 동기화)
-- ============================================================================
local function HitStopSec(msKey, fallbackSec)
    local ms = JUDGE_CFG[msKey]
    if type(ms) == "number" and ms > 0 then return ms / 1000.0 end
    return fallbackSec
end

-- grade: "PERFECT" | "GOOD" | "MISS", attacker/target: 액터 (없으면 카메라 확대 생략)
function FX.OnAttackJudge(grade, attacker, target, evoStage)
    local g = string.upper(grade or "")
    local forceVfx = (evoStage ~= nil and evoStage >= 8) or false
    if g == "PERFECT" then
        HitStop(HitStopSec("perfectHitstopMs", 0.13), 0.06)
        StartCameraShake(0.55)
        PunchZoom(ActorFocus(target), 0.22, 0.05, 0.11, 0.24)
        FX.PlaySfx("hit_heavy")
        FX.PlayVfx("perfect", target, { sourceActor = attacker, force = forceVfx })
    elseif g == "GOOD" then
        HitStop(HitStopSec("goodHitstopMs", 0.085), 0.15)
        StartCameraShake(0.32)
        PunchZoom(ActorFocus(target), 0.12, 0.04, 0.06, 0.18)
        FX.PlaySfx("hit")
        FX.PlaySfx("judge_good")
        FX.PlayVfx("good", target, { sourceActor = attacker, force = forceVfx })
    else
        -- COMBAT-09: MISS 일반 타격에도 짧은 타격 슬로모션과 셰이크를 넣어 타격감을 유지
        HitStop(HitStopSec("missHitstopMs", 0.055), 0.22)
        StartCameraShake(0.18)
        PunchZoom(ActorFocus(target), 0.06, 0.04, 0.04, 0.14)
        FX.PlaySfx("judge_miss")
    end
end

-- P0 #2: 쳐내기 연타 계단식 고조 상수
FX.PARRY_ESCALATION = {
    pitchStep       = 0.08,   -- 연타 쳐내기 1회마다 피치 상승폭
    maxPitchBonus   = 0.40,
    finalHitPitch   = 0.70,   -- 마지막 타격 쳐내기(카운터 확정) 중첩 저음 피치
    finalHitStopSec = 0.24,   -- 마지막 타격 쳐내기 히트스톱 (평소보다 길게)
    finalHitScale   = 0.05,
    finalPunchAmt   = 0.28,
}

-- kind: "DODGE" | "PARRY" (성공 시에만 호출), opts: { parryCount, isFinalParry }
function FX.OnDefenseJudge(kind, defender, attacker, evoStage, opts)
    local k = string.upper(kind or "")
    local forceVfx = (evoStage ~= nil and evoStage >= 8) or false
    local df, af = ActorFocus(defender), ActorFocus(attacker)
    if k == "PARRY" then
        local esc = FX.PARRY_ESCALATION
        local n = math.max(1, (opts and opts.parryCount) or 1)
        local isFinal = (opts and opts.isFinalParry == true) or false
        local pitch = 1.0 + math.min(esc.maxPitchBonus, (n - 1) * esc.pitchStep)
        local hsDur = isFinal and esc.finalHitStopSec or HitStopSec("parryTimestopMs", 0.18)
        local hsScale = isFinal and esc.finalHitScale or 0.04
        HitStop(hsDur, hsScale)
        StartCameraShake(isFinal and 0.58 or (0.42 + math.min(0.14, (n - 1) * 0.04)))
        local focus = df
        if df and af then focus = FVector((df.x + af.x) * 0.5, (df.y + af.y) * 0.5, (df.z + af.z) * 0.5) end
        PunchZoom(focus, isFinal and esc.finalPunchAmt or 0.22, 0.04, isFinal and 0.18 or 0.14, 0.26)
        FX.PlaySfx("parry", { pitch = pitch })
        if isFinal then
            FX.PlaySfx("hit", { pitch = esc.finalHitPitch, volume = 1.05 })
        end
        FX.PlayVfx("parry", defender, { sourceActor = attacker, force = forceVfx })
    elseif k == "DODGE" then
        HitStop(HitStopSec("dodgeTimestopMs", 0.12), 0.08)
        PunchZoom(df, 0.14, 0.05, 0.10, 0.22)
        FX.PlaySfx("dodge")
        FX.PlayVfx("dodge", defender, { sourceActor = attacker, force = forceVfx })
    end
end

-- B6: 히트스탑/대형 타격 시 BGM 덕킹 (Audio 해금 이후에만, SetAudioGate 대신 GetUserVolume/SetUserVolume 사용)
FX.BGM_DUCK = {
    ratio      = 0.40,
    holdSec    = 0.25,
    recoverSec = 0.20,
}

local BgmDuck = { active = false, savedVol = nil, token = 0 }

function FX.RestoreBgmDuck()
    BgmDuck.token = BgmDuck.token + 1
    if BgmDuck.savedVol ~= nil and type(SetUserVolume) == "function" then
        pcall(SetUserVolume, "Music", BgmDuck.savedVol)
    end
    BgmDuck.savedVol = nil
    BgmDuck.active = false
end

function FX.DuckBgm()
    local okEvo, Evo = pcall(require, "jrpg_evolution")
    if not (okEvo and Evo and Evo.Has and Evo.Has("Audio")) then return end
    if type(GetUserVolume) ~= "function" or type(SetUserVolume) ~= "function" then return end
    if BgmDuck.savedVol == nil then
        local ok, cur = pcall(GetUserVolume, "Music")
        if not ok or type(cur) ~= "number" then return end
        BgmDuck.savedVol = cur
    end
    local baseVol = BgmDuck.savedVol
    local cfg = FX.BGM_DUCK
    local duckVol = baseVol * cfg.ratio
    pcall(SetUserVolume, "Music", duckVol)
    BgmDuck.active = true
    BgmDuck.token = BgmDuck.token + 1
    local my = BgmDuck.token
    if type(StartCoroutine) ~= "function" then return end
    StartCoroutine(function()
        local t = 0.0
        while t < cfg.holdSec do
            if BgmDuck.token ~= my then return end
            local dt = (type(GetDeltaTime) == "function") and GetDeltaTime() or 0.016
            if type(dt) ~= "number" or dt <= 0 then dt = 0.016 end
            t = t + math.min(dt, 0.05)
            wait_frame()
        end
        local r = 0.0
        local rec = math.max(0.01, cfg.recoverSec)
        while r < rec do
            if BgmDuck.token ~= my then return end
            local dt = (type(GetDeltaTime) == "function") and GetDeltaTime() or 0.016
            if type(dt) ~= "number" or dt <= 0 then dt = 0.016 end
            r = r + math.min(dt, 0.05)
            local u = math.min(1.0, r / rec)
            pcall(SetUserVolume, "Music", duckVol + (baseVol - duckVol) * u)
            wait_frame()
        end
        if BgmDuck.token == my then
            pcall(SetUserVolume, "Music", baseVol)
            BgmDuck.savedVol = nil
            BgmDuck.active = false
        end
    end)
end

-- 전투 종료·씬 전환 시: 슬로모 해제, 진행 중인 확대 중단 (카메라는 A가 다시 배치)
function FX.Reset()
    FX.RestoreBgmDuck()
    SlowMoActive = false
    ZoomToken = ZoomToken + 1
    ZoomState = nil
    HitStopUntil = 0.0
    StartHitStop(0.0, 1.0)
end

return FX
