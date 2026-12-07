-- 정글 크로니클: 게임 진행 (소유: A)
-- GameManager 액터에 붙는 스크립트. 화면 전환과 입력을 맡고, 나머지는 모듈이 한다.
--   jrpg_session : 공용 상태와 파티        jrpg_ui     : 화면 표시
--   jrpg_field   : 필드 탐험               jrpg_battle : 전투
--   jrpg_util    : 소리, VFX, 카메라       jrpg_data_*, jrpg_text : 수치와 대사
--   jrpg_present : 연출과 효과음           jrpg_evolution : 엔진 진화 단계
-- 모듈끼리 서로 require할 수 없으므로, 필드와 전투 사이의 이동은 여기서 Flow로 연결한다.

local S      = require("jrpg_session")
local Util   = require("jrpg_util")
local UI     = require("jrpg_ui")
local Field  = require("jrpg_field")
local Battle = require("jrpg_battle")
local BattleView = require("jrpg_battle_present")
local Text   = require("jrpg_text")
local Present = require("jrpg_present")
local FX     = require("jrpg_fx")
local Evo    = require("jrpg_evolution")
local EvoCut = require("jrpg_evo_cutscene")

local Actors, Run, W, SOUNDS = S.Actors, S.Run, UI.W, Util.SOUNDS
local SafePlaySound = Util.SafePlaySound
local AimCamera = Util.AimCamera
local SetChildText = UI.SetChildText
local ShowOnlyScreen = UI.ShowOnlyScreen
local ShowToast = UI.ShowToast
local BindButton = UI.BindButton
local ForEachAllHeroes = S.ForEachAllHeroes
local ResetRunState = S.ResetRunState

-- 진화 단계는 B의 jrpg_evolution이 갖는다. 전투 데이터의 기능 이름을 B의 이름으로 바꿔 묻는다.
local EVO_FEATURE = {
    texture = "Texture", ["3d"] = "3D", audio = "Audio", static_mesh = "StaticMesh", anim = "Animation",
    light = "Light", shadow = "Shadow", particle = "Particle", terrain = "Terrain",
}
S.EvoBridge.GetStage   = Evo.GetStage
S.EvoBridge.ApplyStage = Evo.SetStage
S.EvoBridge.HasFeature = function(key) return Evo.Has(EVO_FEATURE[key]) end

-- 전투용 적 액터는 여러 전투가 돌려쓰므로, 새 목록을 걸기 전에 지난 전투의 예외를 지운다
local ExceptionActors = {}
S.EvoBridge.OnHeroJoined = Present.OnHeroJoined
S.EvoBridge.SetBossExceptions = function(list)
    for _, actor in ipairs(ExceptionActors) do Evo.ClearAlwaysOn(actor) end
    ExceptionActors = {}
    for _, x in ipairs(list) do
        local feature = EVO_FEATURE[x.feature]
        if not feature then
            print("[JRPG] 모르는 bossException: " .. tostring(x.feature))
        elseif x.actor and x.actor:IsValid() then
            Evo.SetAlwaysOn(x.actor, feature)
            table.insert(ExceptionActors, x.actor)
        end
    end
end

-- 보스를 이기면 그 보스의 기능까지 진화한다. 이미 얻은 기능이면 그대로 둔다 (같은 보스를 다시 이긴 경우)
local function UnlockEvo(key)
    for stage, feature in ipairs(Evo.Features) do
        if feature.Id == EVO_FEATURE[key] then
            if stage > S.GetEvoStage() then S.SetEvoStage(stage) end
            return
        end
    end
    print("[JRPG] 모르는 unlockFeature: " .. tostring(key))
end

-- 보스 격파 시 7단계 진화 연출(슬로모 → 정지 → 배너 → 기능 켜짐 → 결과 요약 → 필드 복귀 → 새 길 카메라)을 재생한다
local function PlayBossEvolution(key, opts)
    local featureId = EVO_FEATURE[key]
    if not featureId then
        print("[JRPG] 모르는 unlockFeature: " .. tostring(key))
        return false
    end
    local targetStage = nil
    for stage, feature in ipairs(Evo.Features) do
        if feature.Id == featureId then targetStage = stage break end
    end
    if not targetStage or targetStage <= S.GetEvoStage() or EvoCut.IsPlaying() then
        return false
    end
    opts = opts or {}
    return EvoCut.Play({
        Feature  = featureId,
        BossName = opts.bossName,
        Stats    = opts.stats,
        OnField  = opts.onField,
        ReturnTarget = opts.returnTarget,
        -- Run.evoStage까지 맞추되, 동료 합류 배너는 진화 배너와 겹치지 않게 연출이 끝난 뒤 띄운다
        ApplyStage = function(stage) S.SetEvoStage(stage, true) end,
        OnDone     = function() S.NotifyHeroJoinsForStage(targetStage) end,
    }) == true
end

-- 타이밍 바와 입력 잠금이 실제 시간으로 흐르므로 공격 슬로모를 켤 수 있다
Present.EnableTimingSlowMo = true

-- 타이틀 이어하기는 이 레벨에 저장된 체크포인트가 있을 때만 보인다 (UI-03)
UI.ContinueAvailable = Field.HasContinueCheckpoint

local BootTimer = 0.0
local Paused = false
local PauseCursor = 1
local TitleOrbitAngle = 0.0
local TitleCursor = 1
local CreditsReturnState = "RESULT_RANK"
local CreditsPageIndex = 1
local CreditsPageTimer = 0.0

-- ============================================================================
-- 입력
-- ============================================================================
local PrevKeys = {}
local PrevMouseLeft = false
local PrevPadStick = { left = false, right = false, up = false, down = false }
local WatchKeys = {
    "W", "A", "S", "D", "E", "H", "R", "T", "Q",
    "Up", "Down", "Left", "Right",
    "Enter", "Space", "Tab", "Backspace",
    "1", "2", "3", "4", "5",
    "NumPad0", "NumPad1", "NumPad2", "NumPad3", "NumPad4",
    "NumPad5", "NumPad6", "NumPad7", "NumPad8", "NumPad9",
    "F1", "F3", "F4", "F5", "F6", "F7", "F9", "F10", "Escape",
    "LeftMouseButton",
}

local function UpdateInputEdges()
    local pressed = {}
    for _, k in ipairs(WatchKeys) do
        local down = IsInputKeyDown(k)
        pressed[k] = down and not (PrevKeys[k] or false)
        PrevKeys[k] = down
    end
    local mouseNow = IsLeftMouseButtonPressed()
    pressed["MouseClick"] = (mouseNow and not PrevMouseLeft) or pressed["LeftMouseButton"]
    PrevMouseLeft = mouseNow

    -- XInput 게임패드 입력을 기존 키보드 흐름으로 통합 매핑한다
    if type(IsGamepadConnected) == "function" and IsGamepadConnected() then
        local function PadPressed(btn)
            return type(IsGamepadButtonPressed) == "function" and IsGamepadButtonPressed(btn)
        end
        local lx = (type(GetGamepadAxis) == "function") and GetGamepadAxis("LeftX") or 0.0
        local ly = (type(GetGamepadAxis) == "function") and GetGamepadAxis("LeftY") or 0.0
        local stickThresh = 0.55
        local sLeft  = lx <= -stickThresh
        local sRight = lx >=  stickThresh
        local sUp    = ly >=  stickThresh
        local sDown  = ly <= -stickThresh

        local dirLeft  = PadPressed("DPadLeft")  or (sLeft  and not PrevPadStick.left)
        local dirRight = PadPressed("DPadRight") or (sRight and not PrevPadStick.right)
        local dirUp    = PadPressed("DPadUp")    or (sUp    and not PrevPadStick.up)
        local dirDown  = PadPressed("DPadDown")  or (sDown  and not PrevPadStick.down)
        PrevPadStick.left, PrevPadStick.right, PrevPadStick.up, PrevPadStick.down = sLeft, sRight, sUp, sDown

        if dirLeft  then pressed["Left"]  = true; pressed["A"] = true end
        if dirRight then pressed["Right"] = true; pressed["D"] = true end
        if dirUp    then pressed["Up"]    = true; pressed["W"] = true end
        if dirDown  then pressed["Down"]  = true; pressed["S"] = true end

        local padA     = PadPressed("A")
        local padB     = PadPressed("B")
        local padX     = PadPressed("X")
        local padY     = PadPressed("Y")
        local padLB    = PadPressed("LB")
        local padRB    = PadPressed("RB")
        local padRT    = PadPressed("RT")
        local padStart = PadPressed("Start")
        local padBack  = PadPressed("Back")

        if padStart then pressed["Escape"] = true end
        if padBack  then pressed["F1"] = true end

        if Paused or UI.IsSettingsOpen() or S.HelpOpen then
            if padA then pressed["Enter"] = true; pressed["Space"] = true end
            if padB then pressed["Escape"] = true; pressed["Backspace"] = true end
        elseif S.State == "FIELD" then
            if padX  then pressed["E"] = true end
            if padY  then pressed["Q"] = true end
            if padLB then pressed["PadPrevSlot"] = true end
            if padRB then pressed["PadNextSlot"] = true end
            if padRT then pressed["PadFieldStrike"] = true end
        elseif S.State == "BATTLE" then
            local bState = Battle and Battle.GetBattleState and Battle.GetBattleState() or nil
            local sub = bState and bState.subState or nil
            local isCmdMenu = (sub == "PLAYER_CHOICE" or sub == "SKILL_MENU" or sub == "ITEM_MENU"
                or sub == "PALADIN_TARGET" or sub == "SWAP_MENU")
            if isCmdMenu then
                if padA  then pressed["1"] = true end
                if padX  then pressed["2"] = true end
                if padY  then pressed["3"] = true end
                if padRT then pressed["4"] = true end
                if padLB then pressed["5"] = true; pressed["Q"] = true end
                if padB  then pressed["Backspace"] = true end
            else
                if padA  then pressed["Space"] = true; pressed["Enter"] = true end
                if padB  then pressed["Backspace"] = true end
                if padRB then pressed["E"] = true end
            end
        elseif S.State == "GAME_OVER" then
            if padA then pressed["Enter"] = true; pressed["Space"] = true end
            if padB then pressed["T"] = true end
        else
            -- BOOT_SPLASH / TITLE / DIALOGUE / CUTSCENE / STAFF_ROLL / RESULT_RANK
            if padA then pressed["Enter"] = true; pressed["Space"] = true end
            if padB then pressed["Backspace"] = true end
            if padY then pressed["Tab"] = true end
        end
    else
        PrevPadStick.left, PrevPadStick.right, PrevPadStick.up, PrevPadStick.down = false, false, false, false
    end

    return pressed
end

-- ============================================================================
-- 화면 전환
-- ============================================================================
local EnterIntroCutscene, EnterStaffRoll, EnterResultScreen, EnterBootSplash, EnterField

-- 체크포인트를 되살리고 그 자리의 필드로 돌아간다. 되살릴 기록이 없으면 false
local function ContinueFromTitle()
    if not UI.ContinueAvailable() or not Field.RestoreContinueCheckpoint() then
        UI.RefreshTitleMenu(1)
        return false
    end
    EnterField(false)
    return true
end

-- ============================================================================
-- 설정 메뉴 (UI-13): 타이틀과 일시정지에서 연다. 열려 있는 동안 아래 메뉴 입력은 받지 않는다.
-- ============================================================================
local SettingsCursor = 1

local function OpenSettings()
    if UI.IsSettingsOpen() then return end
    SettingsCursor = 1
    UI.ToggleSettings(true)
    UI.RefreshSettingsMenu(SettingsCursor)
    SetMouseCursorVisible(true)
    S.InputLock = 0.15
    SafePlaySound(SOUNDS.step, 0.35, 1.25)
end

local function CloseSettings()
    if not UI.IsSettingsOpen() then return end
    UI.ToggleSettings(false)
    S.InputLock = 0.15
    SafePlaySound(SOUNDS.step, 0.35, 0.9)
    if Paused then
        UI.RefreshPauseMenu(PauseCursor)
    elseif S.State == "TITLE" then
        UI.RefreshTitleMenu(TitleCursor)
    end
end

-- 설정이 열려 있을 때 한 프레임: 마우스 드래그 반영 + W/S 줄 이동, A/D 조절, Esc 닫기
local function TickSettingsMenu(pressed)
    UI.TickSettings()
    if S.InputLock > 0 then return end
    local count = UI.SETTINGS_ROW_COUNT
    if pressed["Escape"] or pressed["Backspace"] then
        CloseSettings()
    elseif pressed["W"] or pressed["Up"] then
        SettingsCursor = ((SettingsCursor - 2) % count) + 1
        UI.RefreshSettingsMenu(SettingsCursor)
        SafePlaySound(SOUNDS.step, 0.35, 1.2)
    elseif pressed["S"] or pressed["Down"] then
        SettingsCursor = (SettingsCursor % count) + 1
        UI.RefreshSettingsMenu(SettingsCursor)
        SafePlaySound(SOUNDS.step, 0.35, 1.0)
    elseif pressed["A"] or pressed["Left"] or pressed["D"] or pressed["Right"] then
        local dir = (pressed["D"] or pressed["Right"]) and 1 or -1
        -- 소리는 바뀐 음량으로 들리게 조절한 뒤에 낸다
        if UI.AdjustSetting(SettingsCursor, dir) then
            SafePlaySound(SOUNDS.step, 0.35, dir > 0 and 1.15 or 0.95)
        end
    elseif (pressed["Enter"] or pressed["Space"]) and SettingsCursor == UI.SETTINGS_BACK_ROW then
        CloseSettings()
    end
end

local function ActivateTitleOption(idx)
    if S.State ~= "TITLE" or S.HelpOpen or S.InputLock > 0 or UI.IsSettingsOpen() then return end
    TitleCursor = idx
    UI.RefreshTitleMenu(TitleCursor)
    S.InputLock = 0.25
    SafePlaySound(SOUNDS.chime, 0.65, 1.2)
    if idx == 1 then
        EnterIntroCutscene()
    elseif idx == 2 then
        UI.ToggleHelp(true)
    elseif idx == 3 then
        EnterStaffRoll("TITLE")
    elseif idx == 4 then
        EnterBootSplash()
    elseif idx == UI.TITLE_CONTINUE_IDX then
        if not ContinueFromTitle() then TitleCursor = 1 end
    elseif idx == UI.TITLE_SETTINGS_IDX then
        OpenSettings()
    end
end

EnterBootSplash = function()
    S.State = "BOOT_SPLASH"
    BootTimer = 0.0
    S.InputLock = 0.25
    ShowOnlyScreen(W.Boot, 15)
    SetMouseCursorVisible(true)
    if Actors.TitleCamera then
        SetViewTargetWithBlend(Actors.TitleCamera, 0.0, "Linear", 1.0)
    end
    StartCameraFade(1.0, 0.0, 0.8, 0.0, 0.0, 0.0, false)
end

local function EnterTitle()
    EvoCut.StopEndingPanorama()
    S.State = "TITLE"
    S.InputLock = 0.25
    TitleCursor = 1
    ShowOnlyScreen(W.Title, 15)
    SetMouseCursorVisible(true)
    UI.RefreshTitleMenu(TitleCursor)
    if Actors.TitleCamera then
        SetViewTargetWithBlend(Actors.TitleCamera, 0.6, "EaseInOut", 2.0)
    end
    StartCameraFade(0.6, 0.0, 0.45, 0.0, 0.0, 0.0, false)
    -- 타이틀 BGM (AUDIO-01). 소리 교체 바인딩이 없는 옛 에디터에서는 씬에 지정된 소리를 그대로 튼다
    if obj.SetAudioSound and FX.PlayBgm("title") then
        -- 타이틀 BGM 재생됨
    else
        FX.StopBgm()
        pcall(function() obj:PlayAudio() end)
    end
end

EnterField = function(showWelcomeToast)
    -- 필드 BGM 액터가 있는 씬에서는 타이틀 음악을 끈다
    if GetActorByName(FX.BGM.field) then pcall(function() obj:StopAudio() end) end
    Present.OnFieldEnter()
    Field.Enter(showWelcomeToast)
    -- 시점 감도·음량을 다시 넣는다 (씬을 다시 불러와 컨트롤러가 새로 생긴 경우, UI-13)
    UI.ApplySavedSettings()
end

EnterIntroCutscene = function()
    ResetRunState()
    S.SetEvoStage(0)   -- 새 게임은 진화 0단계부터. ResetRunState는 씬이 열릴 때마다 불려서 거기서 하면 안 된다
    BattleView.ResetTutorials()
    S.State = "INTRO_CUTSCENE"
    StartCameraFade(0.8, 0.0, 0.5, 0.0, 0.0, 0.0, false)
    local function StartEngineIntro()
        UI.StartDialogue(Text.INTRO_DIALOGUE, true, function()
            EnterField(true)
        end)
    end
    if not Text.INTRO_COMIC then StartEngineIntro(); return end
    -- 프롤로그 만화 3컷 -> 나선 암전(엔진 속으로 빨려 들어감) -> 엔진 안 오프닝 대화
    UI.StartDialogue(Text.INTRO_COMIC, true, function()
        S.InputLock = 1.2   -- 나선이 덮는 동안 대사 넘김 입력을 막는다
        -- 나선이 이미 재생 중이면 바로 넘어간다 (위젯이 없을 때는 Play2DSpiralTransition이 직접 콜백을 부른다)
        if UI.Is2DSpiralPlaying() then
            StartEngineIntro()
        else
            UI.Play2DSpiralTransition(StartEngineIntro, { coverSec = 0.9, holdSec = 0.35, fadeOutSec = 0.45 })
        end
    end)
end

local function StripDialogueCam(line)
    if not line then return nil end
    local copy = {}
    for k, v in pairs(line) do
        if k ~= "camPos" and k ~= "camTarget" then copy[k] = v end
    end
    return copy
end

local function EnterEndingCutscene()
    S.State = "ENDING_CUTSCENE"
    Present.OnEnding()
    local P = EvoCut and EvoCut.Path
    local dlg = Text.ENDING_DIALOGUE or {}
    if P and P.StartEndingBuildingOrbit and P.StartEndingHeroGroupShot and P.PlayEndingTeaser and #dlg >= 2 then
        -- 컷 1: 첫 대사 + 맑은 낮 하늘 건물 회전 파노라마
        P.StartEndingBuildingOrbit()
        local firstPart = { StripDialogueCam(dlg[1]) }
        local restPart = {}
        for i = 2, #dlg do table.insert(restPart, StripDialogueCam(dlg[i])) end
        UI.StartDialogue(firstPart, true, function()
            -- 컷 2: 다음 대사들 + 본관 앞 1층 광장 6명 승리 포즈
            P.StartEndingHeroGroupShot()
            UI.StartDialogue(restPart, true, function()
                -- 컷 3: 대사 종료 후 암전 + 하얀 글씨 "끝" → "...?" 한 글자씩 → 컷 4: 크레딧
                ShowOnlyScreen(nil, 0)
                P.PlayEndingTeaser(function()
                    EnterStaffRoll("RESULT_RANK")
                end)
            end)
        end)
    else
        EvoCut.StartEndingPanorama()
        StartCameraFade(0.8, 0.0, 0.6, 1.0, 0.96, 0.85, false)
        UI.StartDialogue(Text.ENDING_DIALOGUE, true, function()
            EnterStaffRoll("RESULT_RANK")
        end)
    end
end

local function EnterGameOver()
    S.State = "GAME_OVER"
    S.InputLock = 0.25
    ShowOnlyScreen(W.GameOver, 25)
    local retryLabel = (Run.lastBattleId == "boss")
        and "▶  보스전부터 바로 재도전  [R / Enter]"
        or  "▶  직전 체크포인트에서 재도전  [R / Enter]"
    SetChildText(W.GameOver, "LblRetryBoss", retryLabel)
end

local function RetryFromGameOver()
    ForEachAllHeroes(function(m)
        m.hp = m.maxHp
        m.mp = m.maxMp
    end)
    Run.potions = math.max(Run.potions, 3)
    StartCameraFade(0.8, 0.0, 0.45, 0.0, 0.0, 0.0, false)
    if Run.lastBattleId == "boss" then
        Battle.Start("boss")
    else
        if Actors.Player and Actors.Player:IsValid() then
            Actors.Player:StopPathFollowing()
            Actors.Player.Location = Run.checkpointPos
            S.LockedPlayerPos = Run.checkpointPos
        end
        EnterField(false)
        ShowToast("체크포인트(" .. Run.checkpointName .. ")에서 원정대 전원 회복 후 복귀!", 3.5)
    end
end

EnterStaffRoll = function(returnState)
    S.State = "STAFF_ROLL"
    CreditsReturnState = returnState or "RESULT_RANK"
    CreditsPageIndex = 1
    CreditsPageTimer = 0.0
    S.InputLock = 0.25
    ShowOnlyScreen(W.Credits, 25)
    UI.RefreshCreditsPage(CreditsPageIndex, CreditsReturnState)
    if Actors.TitleCamera and not (EvoCut.Path and EvoCut.Path.IsEndingPanoramaActive()) then
        SetViewTargetWithBlend(Actors.TitleCamera, 0.8, "EaseInOut", 2.0)
    end
    StartCameraFade(0.7, 0.0, 0.5, 0.0, 0.0, 0.0, false)
end

local function AdvanceCredits(skipAll)
    if skipAll or CreditsPageIndex >= #Text.STAFF_ROLL_PAGES then
        if CreditsReturnState == "RESULT_RANK" then
            EnterResultScreen()
        else
            EnterTitle()
        end
    else
        CreditsPageIndex = CreditsPageIndex + 1
        CreditsPageTimer = 0.0
        S.InputLock = 0.18
        UI.RefreshCreditsPage(CreditsPageIndex, CreditsReturnState)
        SafePlaySound(SOUNDS.step, 0.35, 1.2)
    end
end

EnterResultScreen = function()
    -- 파노라마가 다른 카메라(EvoEndingCam)를 쓰고 있었다면 멈춘 화면이 남지 않게 타이틀 오르빗 카메라로 넘긴다
    local panorama = EvoCut.Path.IsEndingPanoramaActive()
    EvoCut.StopEndingPanorama()
    if panorama and Actors.TitleCamera and Actors.TitleCamera:IsValid() then
        SetViewTargetWithBlend(Actors.TitleCamera, 0.8, "EaseInOut", 2.0)
    end
    S.State = "RESULT_RANK"
    S.InputLock = 0.25
    ShowOnlyScreen(W.Result, 25)

    local s = S.ComputeScoreBreakdown()
    local prevBest = GetGameValue("JRPG_BestScore", 0)
    if s.total > prevBest then
        SetGameValue("JRPG_BestScore", s.total)
    end

    UI.RefreshResult(s)

    SafePlaySound(SOUNDS.chime, 0.7, 1.25)
    StartCameraFade(0.6, 0.0, 0.45, 0.0, 0.0, 0.0, false)
end

-- 필드에서 적을 만나면 필드 화면이 깨지고 그 아래로 전투가 드러난다.
-- 전투 인트로(1.55초)가 끝나 입력을 받기 전에 조각이 다 떨어지게 한다.
local SHATTER_CRACK_TIME = 0.35
local SHATTER_FALL_TIME  = 1.1

Field.Flow.StartBattle = function(enemyId, opts)
    -- 2D 세상(3D 해금 전): 달팽이 모양 검은 사각형이 바깥에서 안쪽으로 덮으며 전환
    if not S.HasEvoFeature("3d") then
        if UI.Is2DSpiralPlaying() then return end
        S.InputLock = 0.90
        if Actors.Player and Actors.Player:IsValid() then
            Actors.Player:StopPathFollowing()
            S.LockedPlayerPos = Actors.Player.Location
        end
        UI.Play2DSpiralTransition(function()
            Battle.Start(enemyId, opts)
        end)
        return
    end
    -- 3D 세상(3D 해금 후): 화면이 유리처럼 깨지며 전투 드러남 + 파편이 떨어질 때(#21) 카메라 앞 2.0m 꽃잎 소용돌이(#8)
    if StartScreenShatter then StartScreenShatter(0.5, 0.5, SHATTER_CRACK_TIME, SHATTER_FALL_TIME) end
    if Evo.Has("Audio") and FX and FX.PlaySfx then FX.PlaySfx("battle_transition") end
    Battle.Start(enemyId, opts)
    local okVfx, EvoVFX = pcall(require, "jrpg_evo_vfx")
    if Evo.Has("Particle") and okVfx and EvoVFX and EvoVFX.PlayTransitionPetalVortex and Actors.BattleCamera and Actors.BattleCamera:IsValid() then
        local delay = (EvoVFX.PetalVortexDelay ~= nil) and EvoVFX.PetalVortexDelay or (SHATTER_CRACK_TIME * 0.8)
        if StartCoroutine and delay > 0 then
            StartCoroutine(function()
                local t = 0.0
                while t < delay do
                    local dt = GetDeltaTime()
                    if type(dt) ~= "number" or dt <= 0 then dt = 0.016 end
                    t = t + math.min(dt, 0.05)
                    wait_frame()
                end
                if S.State == "BATTLE" and Actors.BattleCamera and Actors.BattleCamera:IsValid() then
                    pcall(EvoVFX.PlayTransitionPetalVortex, Actors.BattleCamera)
                end
            end)
        else
            pcall(EvoVFX.PlayTransitionPetalVortex, Actors.BattleCamera)
        end
    end
end
local BlackFadePlaying = false

-- 화면 전체를 검게 페이드 아웃 → onMidpoint 실행(필드 복귀) → 서서히 페이드 인(밝아짐)
-- W.Transition2D의 Tile_1을 전체 화면(0~1)으로 잠시 늘려 ZOrder 55에서 3D/2D·UI 전체를 덮는다.
local function PlayFadeTransition(onMidpoint, opts)
    opts = opts or {}
    local w = W.Transition2D
    local tile1 = (w and w:IsValid()) and w:Find("Tile_1") or nil
    if not tile1 or BlackFadePlaying or (UI.Is2DSpiralPlaying and UI.Is2DSpiralPlaying()) then
        if onMidpoint then pcall(onMidpoint) end
        return false
    end

    BlackFadePlaying = true
    local fadeOutSec = opts.fadeOutSec or 0.38
    local holdSec    = opts.holdSec    or 0.14
    local fadeInSec  = opts.fadeInSec  or 0.55

    local ax, ay, az, aw = tile1:GetAnchors()
    for i = 2, 60 do
        UI.SetChildVisible(w, "Tile_" .. i, false)
    end
    tile1:SetAnchors(0.0, 0.0, 1.0, 1.0)
    tile1.Visible = true
    w.Opacity = (fadeOutSec <= 0.0) and 1.0 or 0.0
    w:AddToViewport(55)
    w.Visible = true
    S.InputLock = math.max(S.InputLock or 0.0, fadeOutSec + holdSec + 0.15)

    StartCoroutine(function()
        -- 1. 서서히 검게 (0 -> 1)
        if fadeOutSec > 0.0 then
            local t = 0.0
            while t < fadeOutSec do
                if not (w and w:IsValid()) then BlackFadePlaying = false; return end
                local dt = GetDeltaTime()
                if type(dt) ~= "number" or dt <= 0 then dt = 0.016 end
                t = t + math.min(dt, 0.05)
                w.Opacity = math.min(1.0, t / fadeOutSec)
                wait_frame()
            end
            w.Opacity = 1.0
        end

        -- 2. 완전히 까만 상태에서 화면/맵 전환 실행
        if onMidpoint then pcall(onMidpoint) end

        -- 3. 짧은 암전 유지
        local hold = 0.0
        while hold < holdSec do
            if not (w and w:IsValid()) then BlackFadePlaying = false; return end
            local dt = GetDeltaTime()
            if type(dt) ~= "number" or dt <= 0 then dt = 0.016 end
            hold = hold + math.min(dt, 0.05)
            wait_frame()
        end

        -- 4. 맵으로 돌아온 뒤 서서히 밝아짐 (1 -> 0)
        if fadeInSec > 0.0 then
            local t = 0.0
            while t < fadeInSec do
                if not (w and w:IsValid()) then BlackFadePlaying = false; return end
                local dt = GetDeltaTime()
                if type(dt) ~= "number" or dt <= 0 then dt = 0.016 end
                t = t + math.min(dt, 0.05)
                w.Opacity = math.max(0.0, 1.0 - t / fadeInSec)
                wait_frame()
            end
        end

        if w and w:IsValid() then
            if tile1 and tile1:IsValid() then
                tile1:SetAnchors(ax, ay, az, aw)
                tile1.Visible = false
            end
            w.Opacity = 1.0
            w:RemoveFromViewport()
        end
        BlackFadePlaying = false
    end)
    return true
end

Battle.Flow.EnterField = EnterField
Battle.Flow.PlayFadeTransition = PlayFadeTransition
Battle.Flow.EnterEndingCutscene = EnterEndingCutscene
Battle.Flow.EnterGameOver = EnterGameOver
Battle.Flow.UnlockEvo = UnlockEvo
Battle.Flow.PlayBossEvolution = PlayBossEvolution

-- ============================================================================
-- 일시정지 (Esc, UI-03)
-- ============================================================================
-- 엔진에 일시정지가 없으므로 월드 시간 배율을 최소로 짧게 계속 걸어 둔다 (FX 슬로모와 같은 방식).
-- 필드·전투 Tick도 부르지 않으니 전투 시계와 타이밍 판정도 멈춘다. 풀면 FX.Tick이 공격 슬로모를 다시 건다.
local PAUSE_FREEZE_REFRESH = 0.10
local PAUSE_FREEZE_DILATION = 0.0001

local function FreezeWorld()
    StartHitStop(PAUSE_FREEZE_REFRESH, PAUSE_FREEZE_DILATION)
end

-- 전투 서브메뉴(기술·대상 선택·아이템·교체)에서는 Esc가 일시정지 대신 메뉴 뒤로 가기로 넘어가야 한다
local BATTLE_SUBMENU_STATES = {
    SKILL_MENU = true, SKILL_TARGET = true, ITEM_MENU = true, SWAP_MENU = true, PALADIN_TARGET = true,
}

-- 필드·전투 중, 진화 연출·화면 전환·도움말·전투 서브메뉴가 아닐 때만 연다
local function CanPause()
    if S.State == "BATTLE" and Battle.GetBattleState then
        local b = Battle.GetBattleState()
        if b and BATTLE_SUBMENU_STATES[b.subState] then return false end
    end
    return (S.State == "FIELD" or S.State == "BATTLE")
        and not S.HelpOpen and S.InputLock <= 0
        and not EvoCut.IsPlaying() and not UI.Is2DSpiralPlaying()
end

local function OpenPause()
    Paused = true
    PauseCursor = 1
    -- 정지 동안 Tick이 플레이어를 이 자리에 묶는다 (필드에서는 지금 위치)
    if S.State == "FIELD" and Actors.Player and Actors.Player:IsValid() then
        Actors.Player:StopPathFollowing()
        S.LockedPlayerPos = Actors.Player.Location
    end
    UI.TogglePause(true)
    UI.RefreshPauseMenu(PauseCursor)
    if Battle and Battle.OnPauseChanged then Battle.OnPauseChanged(true) end
    SetMouseCursorVisible(true)
    FreezeWorld()
    S.InputLock = 0.15
    SafePlaySound(SOUNDS.step, 0.35, 1.25)
end

-- 정지를 풀고 메뉴를 닫는다. 화면은 그대로 (계속하기). 커서는 필드 규칙(숨김)으로 되돌린다.
local function ClosePause()
    if not Paused then return end
    Paused = false
    UI.ToggleSettings(false)
    UI.TogglePause(false)
    if Battle and Battle.OnPauseChanged then Battle.OnPauseChanged(false) end
    StartHitStop(0.0, 1.0)
    -- 필드는 2D·3D 모두 커서 숨김 + 중앙 고정. 전투 등 다른 화면은 예전 규칙(3D면 숨김)
    SetMouseCursorVisible(S.State ~= "FIELD" and not Evo.Has("3D"))
    S.InputLock = 0.15
end

local function ResumeFromPause()
    if not Paused then return end
    ClosePause()
    SafePlaySound(SOUNDS.step, 0.35, 0.9)
end

-- 진행 중이던 전투·필드를 버리고 나간다. 슬로모·확대도 함께 끈다.
local function LeavePause(enter)
    if not Paused then return end
    ClosePause()
    FX.Reset()
    ResetRunState()
    enter()
end

local function ActivatePauseOption(idx)
    if not Paused or S.InputLock > 0 or UI.IsSettingsOpen() then return end
    PauseCursor = idx
    UI.RefreshPauseMenu(PauseCursor)
    if idx == 1 then
        ResumeFromPause()
    elseif idx == 2 then
        OpenSettings()
    elseif idx == 3 then
        LeavePause(EnterTitle)
    elseif idx == 4 then
        LeavePause(EnterBootSplash)
    end
end

-- 일시정지 중 한 프레임: 정지 유지, 메뉴 입력만 받는다 (설정이 열려 있으면 설정 입력)
local function TickPause(pressed)
    FreezeWorld()
    if UI.IsSettingsOpen() then
        TickSettingsMenu(pressed)
        return
    end
    if S.InputLock > 0 then return end
    if pressed["Escape"] then
        ResumeFromPause()
    elseif pressed["W"] or pressed["Up"] then
        PauseCursor = ((PauseCursor - 2) % UI.PAUSE_OPTION_COUNT) + 1
        UI.RefreshPauseMenu(PauseCursor)
        SafePlaySound(SOUNDS.step, 0.35, 1.2)
    elseif pressed["S"] or pressed["Down"] then
        PauseCursor = (PauseCursor % UI.PAUSE_OPTION_COUNT) + 1
        UI.RefreshPauseMenu(PauseCursor)
        SafePlaySound(SOUNDS.step, 0.35, 1.0)
    elseif pressed["Enter"] or pressed["Space"] then
        ActivatePauseOption(PauseCursor)
    end
end

-- ============================================================================
-- 버튼 연결
-- ============================================================================
local function BindButtons()
    -- Boot
    BindButton(W.Boot, "BtnBootSkip", function()
        if S.State == "BOOT_SPLASH" and S.InputLock <= 0 then EnterTitle() end
    end)

    -- Title
    BindButton(W.Title, "BtnNewGame",   function() ActivateTitleOption(1) end)
    BindButton(W.Title, "BtnHowToPlay", function() ActivateTitleOption(2) end)
    BindButton(W.Title, "BtnCredits",   function() ActivateTitleOption(3) end)
    BindButton(W.Title, "BtnQuit",      function() ActivateTitleOption(4) end)
    BindButton(W.Title, "BtnContinue",  function() ActivateTitleOption(UI.TITLE_CONTINUE_IDX) end)

    -- Pause
    BindButton(W.Pause, "BtnResume",        function() ActivatePauseOption(1) end)
    BindButton(W.Pause, "BtnPauseSettings", function() ActivatePauseOption(2) end)
    BindButton(W.Pause, "BtnPauseTitle",    function() ActivatePauseOption(3) end)
    BindButton(W.Pause, "BtnPauseQuit",     function() ActivatePauseOption(4) end)
    BindButton(W.Title, "BtnSettings",      function() ActivateTitleOption(UI.TITLE_SETTINGS_IDX) end)

    -- Settings (UI-13)
    BindButton(W.Settings, "BtnSettingsBack", function()
        if S.InputLock <= 0 then CloseSettings() end
    end)

    -- Dialogue
    BindButton(W.Dialogue, "BtnAdvance", function()
        if (S.State == "INTRO_CUTSCENE" or S.State == "NPC_DIALOGUE" or S.State == "ENDING_CUTSCENE")
           and not S.HelpOpen and S.InputLock <= 0 then
            UI.AdvanceDialogue()
        end
    end)
    BindButton(W.Dialogue, "BtnSkip", function()
        if (S.State == "INTRO_CUTSCENE" or S.State == "ENDING_CUTSCENE") and not S.HelpOpen and S.InputLock <= 0 then
            UI.SkipDialogue()
        end
    end)

    -- Field HUD
    BindButton(W.FieldHUD, "BtnFieldChar1", function() Field.SelectSlot(1) end)
    BindButton(W.FieldHUD, "BtnFieldChar2", function() Field.SelectSlot(2) end)
    BindButton(W.FieldHUD, "BtnFieldChar3", function() Field.SelectSlot(3) end)
    BindButton(W.FieldHUD, "BtnInteract", function()
        if S.State == "FIELD" and not S.HelpOpen then
            Field.InteractCurrent()
        end
    end)
    BindButton(W.FieldHUD, "BtnHelp", function()
        if S.State == "FIELD" and S.InputLock <= 0 then UI.ToggleHelp() end
    end)
    BindButton(W.FieldHUD, "BtnBossWarp", function()
        if S.State == "FIELD" and not S.HelpOpen and S.InputLock <= 0 then Field.WarpToBoss() end
    end)

    -- Battle Commands + Target Selection + Reserve Member Swap Panel (3 Reserve Slots)!
    BindButton(W.Battle, "BtnAttack", function() Battle.TriggerCommand("ATTACK") end)
    BindButton(W.Battle, "BtnSkill",  function() Battle.TriggerCommand("SKILL") end)
    BindButton(W.Battle, "BtnSkill2", function() Battle.TriggerCommand("SKILL2") end)
    BindButton(W.Battle, "BtnItem",   function() Battle.TriggerCommand("ITEM") end)
    BindButton(W.Battle, "BtnSwitch", function() Battle.TriggerCommand("SWITCH") end)
    -- Multi-Enemy Target Selection (D Phase 2 MultiEnemyPanel)
    BindButton(W.Battle, "BtnTargetEnemy1", function() Battle.SelectTarget(1) end)
    BindButton(W.Battle, "BtnTargetEnemy2", function() Battle.SelectTarget(2) end)
    BindButton(W.Battle, "BtnTargetEnemy3", function() Battle.SelectTarget(3) end)
    -- Clicking the active turn party card also opens Reserve Member Swap!
    BindButton(W.Battle, "BtnPartySlot1", function() Battle.OnPartySlotClicked(1) end)
    BindButton(W.Battle, "BtnPartySlot2", function() Battle.OnPartySlotClicked(2) end)
    BindButton(W.Battle, "BtnPartySlot3", function() Battle.OnPartySlotClicked(3) end)
    -- Reserve Substitution Modal Buttons (3 Reserve Members)
    BindButton(W.Battle, "BtnSwapReserve1", function() Battle.ConfirmReserveSwap(1) end)
    BindButton(W.Battle, "BtnSwapReserve2", function() Battle.ConfirmReserveSwap(2) end)
    BindButton(W.Battle, "BtnSwapReserve3", function() Battle.ConfirmReserveSwap(3) end)
    BindButton(W.Battle, "BtnSwapCancel",   function() Battle.CloseReserveSwapMenu() end)

    -- 타이밍 바 클릭(BtnTimingHit)은 연결하지 않는다. 버튼은 마우스를 뗄 때 불리므로,
    -- 누르는 순간을 받는 Battle.Tick의 MouseClick과 겹쳐 두 번 입력된다.

    -- Help / Credits / Result / GameOver
    BindButton(W.Help, "BtnCloseHelp", function()
        if S.HelpOpen then UI.ToggleHelp(false) end
    end)
    BindButton(W.Credits, "BtnCreditsNext", function()
        if S.State == "STAFF_ROLL" and not S.HelpOpen and S.InputLock <= 0 then AdvanceCredits(false) end
    end)
    BindButton(W.Result, "BtnReturnTitle", function()
        if S.State == "RESULT_RANK" and not S.HelpOpen and S.InputLock <= 0 then
            ResetRunState()
            EnterTitle()
        end
    end)
    BindButton(W.GameOver, "BtnRetryBoss", function()
        if S.State == "GAME_OVER" and not S.HelpOpen and S.InputLock <= 0 then RetryFromGameOver() end
    end)
    BindButton(W.GameOver, "BtnGameOverTitle", function()
        if S.State == "GAME_OVER" and not S.HelpOpen and S.InputLock <= 0 then
            ResetRunState()
            EnterTitle()
        end
    end)
end

-- ============================================================================
-- BeginPlay / Tick / EndPlay
-- ============================================================================
function BeginPlay()
    local names = {
        "Player", "TitleCamera", "CutsceneCamera", "BattleCamera",
        "BattleHero_1", "BattleHero_2", "BattleHero_3",
        "BattleEnemy", "BattleEnemy_2", "BattleEnemy_3", "BattleSummon",
        "BattleTurnMarker", "BattleTurnLight",
        "BattleVFX_Enemy", "BattleVFX_Hero", "FieldVFX",
        "NPC_Instructor", "NPC_Member1", "NPC_Member2",
        "Enemy_Goblin", "Enemy_Knight", "Enemy_Boss",
        "Prop_Chest", "Prop_ChestBeacon", "Prop_HealFountain", "Prop_SaveCrystal",
        "Prop_VendingMachine",   -- 정글 시그니처 음료 자판기 (정글 캠퍼스 씬, STAGE-08)
    }
    for _, n in ipairs(names) do
        Actors[n] = GetActorByName(n)
    end
    if not Actors.Player then
        Actors.Player = GetPlayerPawn()
    end
    if Actors.Player and Actors.Player:IsValid() then
        S.PlayerStartPos = Actors.Player.Location
        S.LockedPlayerPos = S.PlayerStartPos
    end

    for _, k in ipairs({ "Enemy_Goblin", "Enemy_Knight", "Enemy_Boss" }) do
        if Actors[k] and Actors[k]:IsValid() then
            S.SavedEnemyPositions[k] = Actors[k].Location
        end
    end

    for _, vfxName in ipairs({ "BattleVFX_Enemy", "BattleVFX_Hero", "FieldVFX" }) do
        local a = Actors[vfxName]
        if a and a:IsValid() then
            pcall(function()
                a:SetParticleTexture("Engine/SubUV/StarParticle.png")
                a:SetSubUVSize(4, 4)
                a:SetParticleFrameRate(24.0)
            end)
        end
    end

    UI.CreateWidgets()
    -- 씬에 BGM 액터가 없으면 디렉터의 AudioComponent로 BGM을 바꿔 튼다 (AUDIO-01)
    FX.SetBgmFallbackActor(obj)
    BindButtons()
    ResetRunState()
    EnterBootSplash()
    print("[JRPG Prototype] Ready")
end

function EndPlay()
    if Paused then
        Paused = false
        StartHitStop(0.0, 1.0)
    end
    if type(SetEscapeHandledByGame) == "function" then pcall(SetEscapeHandledByGame, false) end
    UI.DestroyWidgets()
    pcall(function() obj:StopAudio() end)
end

function Tick(dt)
    local safeDt = math.min(dt, 0.05)
    local pressed = UpdateInputEdges()

    Present.Tick(safeDt)
    if S.InputLock > 0 then
        S.InputLock = S.InputLock - math.min(GetDeltaTime(), 0.05)   -- 슬로모 중에도 실제 시간으로 푼다
    end

    -- Esc를 게임이 받을지 (UI-03). 부트·타이틀에서는 엔진 기본대로 Esc가 게임 종료이고,
    -- 그 밖의 화면에서는 일시정지 키라 실수로 꺼지지 않는다. Shift+Esc는 언제나 종료다.
    if type(SetEscapeHandledByGame) == "function" then
        -- 타이틀에서 설정이 열려 있으면 Esc는 설정 닫기 (UI-13)
        SetEscapeHandledByGame((S.State ~= "BOOT_SPLASH" and S.State ~= "TITLE") or UI.IsSettingsOpen())
    end
    -- 타이틀 설정이 열린 채 다른 화면으로 넘어갔으면 닫는다 (일시정지 쪽은 ClosePause가 닫는다)
    if UI.IsSettingsOpen() and not Paused and S.State ~= "TITLE" then UI.ToggleSettings(false) end
    -- 일시정지 중에 필드·전투가 아닌 화면으로 바뀌었으면(외부 연출 등) 정지를 푼다
    if Paused and S.State ~= "FIELD" and S.State ~= "BATTLE" then ClosePause() end

    if (S.State ~= "FIELD" or S.HelpOpen or Paused) and Actors.Player and Actors.Player:IsValid() then
        Actors.Player:StopPathFollowing()
        Actors.Player.Location = S.LockedPlayerPos
    end
    -- 점프(Space)는 필드 이동 중에만. 대화·도움말·전투·진화 연출(결과 요약의 Space 확인)에서 캐릭터 점프로 새지 않게 (EVO-02/03)
    local fieldControl = S.State == "FIELD" and not S.HelpOpen and not Paused and not EvoCut.IsJumpBlocked()
    if Actors.Player and Actors.Player:IsValid() and Actors.Player.SetJumpEnabled then
        Actors.Player:SetJumpEnabled(fieldControl)
    end
    -- 마우스 시점 회전도 같은 조건: NPC·진화 스토리 대화(NPC_DIALOGUE), 도움말, 진화 연출 중에는 시점을 고정한다 (EVO-03)
    -- 2D 탑뷰에서는 커서를 숨겨도 마우스로 시점이 돌지 않게 3D에서만 켠다
    if type(SetCameraLookEnabled) == "function" then SetCameraLookEnabled(fieldControl and Evo.Has("3D")) end

    if Paused then
        TickPause(pressed)
        return
    end
    if UI.IsSettingsOpen() then
        TickSettingsMenu(pressed)
        return
    end
    if pressed["Escape"] then
        if S.HelpOpen and S.InputLock <= 0 then
            UI.ToggleHelp(false)
            return
        elseif CanPause() then
            OpenPause()
            return
        end
    end

    if S.InputLock <= 0 and (pressed["F1"] or pressed["H"]) and S.State ~= "BOOT_SPLASH" then
        UI.ToggleHelp()
        return
    end
    if S.InputLock <= 0 and (S.State == "FIELD" or S.State == "BATTLE") then
        local targetStage = nil
        if pressed["F6"] then
            targetStage = S.GetEvoStage() - 1
        elseif pressed["F7"] then
            targetStage = S.GetEvoStage() + 1
        else
            for st = 0, 9 do
                if pressed["NumPad" .. st] then
                    targetStage = st
                    break
                end
            end
        end
        if targetStage ~= nil then
            local nextStage = S.SetEvoStage(targetStage)
            local labels = {
                [0] = "0: 시작 (2D·무음·VFX없음)",
                [1] = "1: 텍스처 (무늬 예고 · 2D W/S잠김)",
                [2] = "2: 3D (W/S 회피 해금 · 성기사 전체공격)",
                [3] = "3: 오디오 (소리큐 · 바바리안 박자음)",
                [4] = "4: 스태틱 메시 (무기 예고)",
                [5] = "5: 애니메이션 (페인트 · 성기사 기본공격2회)",
                [6] = "6: 빛 (눈부심 · 성기사 적실명 ×1.2)",
                [7] = "7: 그림자 (공중 낙하 공격)",
                [8] = "8: 파티클 (불/전기 속성 · 성기사 피해×1.3)",
                [9] = "9: 지형 (모든 기믹 종합)",
            }
            S.InputLock = 0.14
            ShowToast("[디버그 진화] " .. (labels[nextStage] or tostring(nextStage)), 2.5)
        end
    end
    -- 개발자 단축키: F3 마나(AP/MP) 최대 충전, F4 선택 적 1마리 즉시 처치, F5 적 전원 즉시 처치(F8은 에디터 Eject라 피함)
    if S.InputLock <= 0 and pressed["F3"] and (S.State == "FIELD" or S.State == "BATTLE") then
        S.InputLock = 0.14
        Battle.DebugFillMana()
    end
    if S.InputLock <= 0 and pressed["F4"] and S.State == "BATTLE" then
        S.InputLock = 0.20
        Battle.DebugKillSelectedEnemy()
    end
    if S.InputLock <= 0 and pressed["F5"] and S.State == "BATTLE" then
        S.InputLock = 0.25
        Battle.DebugForceWin()
    end
    if S.InputLock <= 0 and pressed["F10"] and (S.State == "FIELD" or S.State == "BATTLE") then
        S.InputLock = 0.14
        Battle.ToggleDebugJudgeWindow()
    end
    if S.HelpOpen then
        if S.InputLock <= 0 and (pressed["Enter"] or pressed["Space"] or pressed["Backspace"]) then
            UI.ToggleHelp(false)
        end
        return
    end

    if (S.State == "BOOT_SPLASH" or S.State == "TITLE" or S.State == "STAFF_ROLL" or S.State == "RESULT_RANK")
       and Actors.TitleCamera and Actors.TitleCamera:IsValid()
       and not (EvoCut.Path and EvoCut.Path.IsEndingPanoramaActive()) then
        TitleOrbitAngle = TitleOrbitAngle + safeDt * 0.14
        local cx = 2.0 + math.cos(TitleOrbitAngle) * 18.0
        local cy = -13.5 + math.sin(TitleOrbitAngle * 0.7) * 4.0
        AimCamera(Actors.TitleCamera, FVector(cx, cy, 8.8), FVector(2.0, 0.0, 1.4))
    end

    if S.State == "BOOT_SPLASH" then
        BootTimer = BootTimer + safeDt
        if BootTimer >= 2.6 or (S.InputLock <= 0 and (pressed["Space"] or pressed["Enter"] or pressed["MouseClick"])) then
            EnterTitle()
        end

    elseif S.State == "TITLE" then
        local nx, ny = Util.GetNormalizedMouse()
        local hoveredIdx = UI.HitTestTitle(nx, ny)
        if hoveredIdx and hoveredIdx ~= TitleCursor then
            TitleCursor = hoveredIdx
            UI.RefreshTitleMenu(TitleCursor)
        end

        if S.InputLock <= 0 then
            -- 이어하기(5번)가 보이면 새 게임 바로 아래 칸으로 끼워 순서대로 움직인다
            local order = UI.GetTitleOrder()
            local pos = 1
            for i, idx in ipairs(order) do
                if idx == TitleCursor then pos = i break end
            end
            if pressed["MouseClick"] and hoveredIdx then
                ActivateTitleOption(hoveredIdx)
            elseif pressed["W"] or pressed["Up"] then
                TitleCursor = order[((pos - 2) % #order) + 1]
                UI.RefreshTitleMenu(TitleCursor)
                SafePlaySound(SOUNDS.step, 0.35, 1.2)
            elseif pressed["S"] or pressed["Down"] then
                TitleCursor = order[(pos % #order) + 1]
                UI.RefreshTitleMenu(TitleCursor)
                SafePlaySound(SOUNDS.step, 0.35, 1.0)
            elseif pressed["Enter"] or pressed["Space"] then
                ActivateTitleOption(TitleCursor)
            end
        end

    elseif S.State == "INTRO_CUTSCENE" or S.State == "NPC_DIALOGUE" or S.State == "ENDING_CUTSCENE" then
        if S.InputLock <= 0 then
            if pressed["Tab"] and UI.IsDialogueSkippable() then
                UI.SkipDialogue()
            elseif pressed["Space"] or pressed["Enter"] then
                UI.AdvanceDialogue()
            end
        end

    elseif S.State == "FIELD" then
        Field.Tick(safeDt, pressed)

    elseif S.State == "BATTLE" then
        Battle.Tick(safeDt, pressed)

    elseif S.State == "GAME_OVER" then
        if S.InputLock <= 0 then
            if pressed["R"] or pressed["Enter"] or pressed["Space"] then
                RetryFromGameOver()
            elseif pressed["T"] then
                ResetRunState()
                EnterTitle()
            end
        end

    elseif S.State == "STAFF_ROLL" then
        CreditsPageTimer = CreditsPageTimer + safeDt
        if CreditsPageTimer >= 5.2 then
            AdvanceCredits(false)
        elseif S.InputLock <= 0 then
            if pressed["Tab"] then
                AdvanceCredits(true)
            elseif pressed["Space"] or pressed["Enter"] then
                AdvanceCredits(false)
            end
        end

    elseif S.State == "RESULT_RANK" then
        if S.InputLock <= 0 and (pressed["Enter"] or pressed["Space"]) then
            ResetRunState()
            EnterTitle()
        end
    end
end
