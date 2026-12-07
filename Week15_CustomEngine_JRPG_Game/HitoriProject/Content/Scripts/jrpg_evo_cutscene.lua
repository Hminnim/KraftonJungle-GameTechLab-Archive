-- ============================================================================
-- jrpg_evo_cutscene.lua — 진화 연출 공통 틀 (담당: B, 기획 12장 / B 계획 15번)
-- ============================================================================
-- 보스를 이겼을 때 한 번 부른다. 순서 (기획 12장):
--   1 슬로모 → 2 화면 정지(번쩍) → 3 "OO 기능 획득" 문구 → 4 기능 켜짐 연출 → 5 결과창 → 6 필드 복귀 → 7 새로 열린 길 카메라
--   3번 문구부터 4번 켜짐까지 3~5초. Tab으로 1~4를 넘긴다 (바로 켜진 상태로).
--
--   EvoCut.Play{
--       Feature  = "Light",                 -- 얻을 기능 Id. 없으면 다음 단계 기능
--       OnResult = function(done) … end,    -- 5 결과창 (A·D). 다 보면 done()을 부른다. 없으면 건너뜀
--       OnField  = function() … end,        -- 6 필드 복귀 (A·C). 없으면 건너뜀
--       OnPath   = function(done) … end,    -- 7 새로 열린 길 카메라 (계획 17번). 없으면 EvoPath_<Id>를 비춤(jrpg_evo_path), false면 건너뜀
--       OnDone   = function() … end,        -- 다 끝났을 때
--       ReturnTarget = actor,               -- 연출 카메라에서 돌아갈 대상 (전투 중이면 전투 카메라). 없으면 플레이어
--       ApplyStage = function(stage) … end, -- 단계를 올리는 함수 (A가 S.SetEvoStage를 넘긴다). 없으면 Evo.SetStage
--   }  → 시작했으면 true, 못 했으면 false
--   1~4는 물론 5~7에서 에러가 나도 정리 단계(HUD 복원·Playing 해제·OnDone)는 반드시 돈다
--   EvoCut.IsPlaying()
--   EvoCut.TurnOn[기능 Id] = function(ctx) … end   -- 기능별 켜짐 연출 (계획 16번). ctx.Apply()로 기능을 켠다.
--                                                   -- 함수가 끝날 때까지 기다린다 (ctx.Wait(초) 사용). 없으면 공통 연출(번쩍 + 전환)
--   EvoCut.ShowText(title, sub, stage) / EvoCut.HideText()  -- 문구 표시. D의 진화 배너(JRPG_Notice)가 있으면 그것, 없으면 EvoUnlock.widget
--
-- 시간은 실제 시간(GetDeltaTime)으로 잰다. 슬로모·정지는 엔진 히트스톱(StartHitStop: 실제 시간 동안 월드 시간 배율)을 쓴다.
-- ============================================================================

local Evo  = require("jrpg_evolution")
local View = require("jrpg_evo_view")

local EvoCut = {}

EvoCut.SlowDilation  = 0.2    -- 1 슬로모 배율
EvoCut.SlowTime      = 1.0    -- 1 슬로모 길이 (실제 초)
EvoCut.FreezeTime    = 0.6    -- 2 화면 정지 길이
EvoCut.TextLeadTime  = 1.3    -- 3 문구만 보이는 시간 (그 뒤 켜짐 연출 시작)
EvoCut.TurnOnTime    = 2.2    -- 4 공통 켜짐 연출 길이 (문구~켜짐 합계 3.5초)
EvoCut.TextHoldTime  = 0.8    -- 4 켜진 뒤 문구가 더 남는 시간
EvoCut.ResultMinWait = 0.25   -- 5 결과창 최소 표시 시간 (연타로 바로 닫히는 것 방지)
EvoCut.StepTimeout   = 30.0   -- 5·7 콜백이 done()을 안 불러도 이 시간(실제 초) 뒤 다음 단계로
EvoCut.WidgetPath    = "Content/UI/Evo/EvoUnlock.widget"
EvoCut.SkipKey       = "Tab"

EvoCut.TurnOn = require("jrpg_evo_turnon")   -- [기능 Id] = function(ctx) (9종 기능별 연출)
EvoCut.Path   = require("jrpg_evo_path")     -- 7 새로 열린 길 카메라 + 엔딩 파노라마

local Playing = false
local Widget = nil

-- ── 선택 모듈 안전 참조 (단독 테스트 씬 호환) ─────────────────────────

local function SafeMod(name)
    local ok, m = pcall(require, name)
    if ok and type(m) == "table" then return m end
    return nil
end

local function DUI()
    local UI = SafeMod("jrpg_ui")
    if UI and UI.W and UI.W.Notice and UI.W.Notice:IsValid() then return UI end
    return nil
end

-- 연출이 끝난 뒤에도 잠깐 점프를 막는다 (결과 요약을 닫은 Space가 같은 프레임에 점프로 새지 않게)
EvoCut.JumpGraceTime = 0.3
local JumpBlockUntil = -1

-- 점프와 마우스 시점 회전을 함께 켜고 끈다 (연출 중에는 둘 다 막는다)
local function SetPawnJump(on)
    local pawn = GetPlayerPawn()
    if pawn and pawn:IsValid() and pawn.SetJumpEnabled then pawn:SetJumpEnabled(on) end
    if type(SetCameraLookEnabled) == "function" then SetCameraLookEnabled(on) end
end

local function HoldInput()
    local S = SafeMod("jrpg_session")
    if S then S.InputLock = math.max(S.InputLock or 0, 0.25) end
    SetPawnJump(false)          -- jrpg_main이 없는 테스트 씬에서도 Space가 점프로 새지 않게
    JumpBlockUntil = GetTime() + EvoCut.JumpGraceTime
end

-- ── 문구 (D가 덮어써도 된다) ────────────────────────────────────────────

-- D의 진화 배너(JRPG_Notice, Text.EVOLUTION_NOTICES)가 떠 있으면 그것을 쓴다.
-- Present.BeginEvolutionReveal로 Evo.OnChanged 중복 배너는 지연되므로 겹치지 않는다.
local UsingNotice = false

function EvoCut.ShowText(title, sub, stage, kicker)
    local UI = DUI()
    if UI then
        if stage and not kicker and UI.ShowEvolutionNotice(stage, 60.0) then
            UsingNotice = true
            return
        end
        if UI.EnsureNoticeAttached then UI.EnsureNoticeAttached() end
        UI.SetChildText(UI.W.Notice, "NoticeKicker", kicker or (stage and string.format("EVOLUTION %d / 9", stage) or "EVOLUTION"))
        UI.SetChildText(UI.W.Notice, "NoticeTitle", title or "")
        UI.SetChildText(UI.W.Notice, "NoticeSub", sub or "")
        UI.SetChildVisible(UI.W.Notice, "NoticeBannerPanel", true)
        UsingNotice = true
        return
    end
    if not (Widget and Widget:IsValid()) then
        local ok, w = pcall(CreateWidget, EvoCut.WidgetPath)
        Widget = ok and w or nil
    end
    if not Widget then print("[EvoCut] " .. tostring(title) .. "  " .. tostring(sub or "")) return end
    local t, s = Widget:Find("UnlockText"), Widget:Find("UnlockSub")
    if t then t:SetText(title or "") end
    if s then s:SetText(sub or "") end
    Widget:AddToViewport(50)
    Widget.Visible = true
    Widget.Opacity = 1
end

function EvoCut.HideText()
    if UsingNotice then
        local UI = DUI()
        if UI then UI.HideNoticeBanner() end
        UsingNotice = false
    end
    if Widget and Widget:IsValid() then
        Widget.Visible = false
        Widget:RemoveFromViewport()
    end
end

-- 5단계 기본 보스 격파 결과 요약 (Space / Enter / Tab / 클릭으로 계속)
function EvoCut.ShowResultSummary(info, done)
    done = done or function() end
    local stage = info.Stage or Evo.GetStage()
    local feature = info.Feature or Evo.Feature(stage) or { Id = "", Name = "진화" }
    local kicker = string.format("STAGE %d CLEAR", stage)
    local title
    if info.BossName and info.BossName ~= "" then
        title = string.format("%s 격파! [%s] 해금", info.BossName, feature.Name)
    else
        title = string.format("[%s] 기능 해금 완료!", feature.Name)
    end
    local sub
    local st = info.Stats
    if type(st) == "table" and st.rounds then
        sub = string.format("라운드 %d | 쳐내기 %d | 회피 %d | [Space / Enter] 계속",
            st.rounds or 0, st.parry or 0, st.dodge or 0)
    else
        sub = "파티 전원 완전 회복!  [Space / Enter] 필드로 복귀"
    end

    EvoCut.ShowText(title, sub, stage, kicker)

    local elapsed = 0
    local prevSpace, prevEnter, prevTab, prevClick = true, true, true, true
    while true do
        HoldInput()
        wait_frame()
        elapsed = elapsed + GetDeltaTime()
        local dSpace = IsInputKeyDown("Space") or (type(IsGamepadButtonDown) == "function" and IsGamepadButtonDown("A"))
        local dEnter = IsInputKeyDown("Enter")
        local dTab   = IsInputKeyDown(EvoCut.SkipKey) or (type(IsGamepadButtonDown) == "function" and IsGamepadButtonDown("Y"))
        local dClick = (type(IsLeftMouseButtonPressed) == "function") and IsLeftMouseButtonPressed() or false
        local confirm = elapsed >= EvoCut.ResultMinWait and (
            (dSpace and not prevSpace) or
            (dEnter and not prevEnter) or
            (dTab   and not prevTab) or
            (dClick and not prevClick)
        )
        prevSpace, prevEnter, prevTab, prevClick = dSpace, dEnter, dTab, dClick
        if confirm then break end
    end

    EvoCut.HideText()
    done()
end

-- ── 내부 ────────────────────────────────────────────────────────────────

-- 월드 시간 배율을 실제 seconds초 동안. 1이면 바로 보통 속도로 (남은 히트스톱 시간은 배율 1로 흘러감)
local function TimeScale(dilation, seconds)
    StartHitStop(seconds or 0, dilation)
end

local function Flash(alpha, seconds)
    -- 하얗게 번쩍했다가 걷힌다 (from alpha → 0)
    StartCameraFade(alpha, 0.0, seconds, 1.0, 1.0, 1.0, false)
end

local function FeatureInfo(id)
    for i, f in ipairs(Evo.Features) do
        if f.Id == id then return i, f end
    end
    error("EvoCut: unknown feature '" .. tostring(id) .. "'", 3)
end

function EvoCut.IsPlaying() return Playing end

-- 연출 중이거나 끝난 지 JumpGraceTime이 안 지났으면 true (jrpg_main이 점프 허용 판단에 쓴다)
function EvoCut.IsJumpBlocked()
    return Playing or GetTime() < JumpBlockUntil
end

function EvoCut.StartEndingPanorama(opts)
    return EvoCut.Path.StartEndingPanorama(opts)
end

function EvoCut.StopEndingPanorama()
    EvoCut.Path.StopEndingPanorama()
end

function EvoCut.Play(opts)
    opts = opts or {}
    if Playing then print("[EvoCut] already playing") return false end
    local stage, feature
    if opts.Feature then
        local ok, s, f = pcall(FeatureInfo, opts.Feature)
        if not ok then print("[EvoCut] " .. tostring(s)) return false end
        stage, feature = s, f
    elseif opts.Stage then
        stage = tonumber(opts.Stage)
        feature = stage and Evo.Feature(stage)
        if not feature then print("[EvoCut] 잘못된 진화 단계: " .. tostring(opts.Stage)) return false end
    else
        stage = Evo.GetStage() + 1
        feature = Evo.Feature(stage)
        if not feature then print("[EvoCut] 이미 모든 기능을 얻었다") return false end
    end
    Playing = true

    local Present = SafeMod("jrpg_present")
    local UI = SafeMod("jrpg_ui")
    if Present and Present.BeginEvolutionReveal then
        pcall(Present.BeginEvolutionReveal, stage, {
            hideHud = true,
            deferNotice = true,
            deferStory = true,
            playVfx = false,
        })
    end

    local skipped = false
    local prevKey = true            -- 시작 프레임에 이미 눌려 있던 Tab은 무시
    local function CheckSkip()
        HoldInput()
        local down = IsInputKeyDown(EvoCut.SkipKey) or (type(IsGamepadButtonDown) == "function" and IsGamepadButtonDown("Y"))
        if down and not prevKey then skipped = true end
        prevKey = down
        return skipped
    end
    -- 실제 시간으로 기다린다. 넘기기를 누르면 바로 false
    local function Wait(seconds)
        local t = 0
        while t < seconds do
            if CheckSkip() then return false end
            wait_frame()
            t = t + GetDeltaTime()
        end
        return not CheckSkip()
    end
    local function Frame()
        HoldInput()
        wait_frame()
        return not CheckSkip()
    end
    local revealed = false
    local function Reveal(blend)
        local cam = GetActorByName("EvoReveal_" .. feature.Id)
        if not cam then return nil end
        revealed = true
        SetViewTargetWithBlend(cam, blend or 0, "EaseInOut", 2.0)
        return cam
    end
    local applied = false
    local function Apply()
        if applied then return end
        applied = true
        local ok, err = true, nil
        if opts.ApplyStage then
            ok, err = pcall(opts.ApplyStage, stage)
        end
        if not ok then print("[EvoCut] ApplyStage error: " .. tostring(err)) end
        if Evo.GetStage() ~= stage then Evo.SetStage(stage) end   -- 훅이 없거나 실패해도 단계는 맞춘다
        if UI and UI.ApplyUIEvolution then
            pcall(UI.ApplyUIEvolution, stage)
        end
    end
    local cleanups = {}
    local function OnCleanup(fn)
        if type(fn) == "function" then table.insert(cleanups, fn) end
    end
    local function RunCleanups()
        for i = #cleanups, 1, -1 do
            local ok, err = pcall(cleanups[i])
            if not ok then print("[EvoCut] cleanup error: " .. tostring(err)) end
        end
        cleanups = {}
    end
    -- 콜백이 done()을 끝내 부르지 않아도(에러 등) 멈추지 않게 실제 시간 상한을 둔다
    local function WaitUntilDone(fn, label)
        if not fn then return end
        local done = false
        local ok, err = pcall(fn, function() done = true end)
        if not ok then
            print(string.format("[EvoCut] %s error: %s", label or "step", tostring(err)))
            return
        end
        local t = 0
        while not done do
            HoldInput()
            wait_frame()
            t = t + GetDeltaTime()
            if t > EvoCut.StepTimeout then
                print(string.format("[EvoCut] %s timeout (%.0fs), 다음 단계로", label or "step", EvoCut.StepTimeout))
                return
            end
        end
    end

    local fieldDone = false
    local function RunField()                -- 6 필드 복귀는 성공이든 에러든 딱 한 번
        if fieldDone or not opts.OnField then return end
        fieldDone = true
        local ok, err = pcall(opts.OnField)
        if not ok then print("[EvoCut] OnField error: " .. tostring(err)) end
    end

    local function Body()
        print(string.format("[EvoCut] start: %s (stage %d)", feature.Name, stage))
        -- 1~4 (Tab으로 넘길 수 있음)
        repeat
            if not opts.SkipSlowMo then
                TimeScale(EvoCut.SlowDilation, EvoCut.SlowTime)        -- 1 슬로모
                if not Wait(EvoCut.SlowTime) then break end
                TimeScale(0.0001, EvoCut.FreezeTime)                   -- 2 정지 + 번쩍
                Flash(0.5, EvoCut.FreezeTime)
                if not Wait(EvoCut.FreezeTime) then break end
                TimeScale(1.0)
            end
            EvoCut.ShowText(feature.Name .. " 기능 획득!", "세계가 한 단계 진화했다", stage)  -- 3 문구 (D 배너가 있으면 그것)
            if not Wait(EvoCut.TextLeadTime) then break end
            local custom = EvoCut.TurnOn[feature.Id]                   -- 4 켜짐
            if custom then
                local ok, err = pcall(custom, {
                    Apply = Apply,
                    Wait = Wait,
                    Frame = Frame,
                    Reveal = Reveal,
                    Flash = Flash,
                    OnCleanup = OnCleanup,
                    Feature = feature,
                    Stage = stage,
                })
                if not ok then print("[EvoCut] TurnOn error: " .. tostring(err)) end
                if skipped then break end
            else
                Flash(1.0, 0.7)
                Apply()
                if not Wait(EvoCut.TurnOnTime) then break end
            end
            Wait(EvoCut.TextHoldTime)
        until true

        -- 넘겼거나 끝났으면 켜진 상태로 완전 정리
        TimeScale(1.0)
        RunCleanups()
        if not applied then Apply() end
        if skipped then
            View.BlendTo(View.TargetMix(), 0)     -- 3D 전환 중이었다면 바로 끝낸다
            print("[EvoCut] skipped")
        end
        EvoCut.HideText()
        StartCameraFade(0.0, 0.0, 0.01, 0, 0, 0, false)   -- 넘기다 남은 암전 정리
        if revealed then                                   -- 연출 카메라에서 돌아온다
            local custom = opts.ReturnTarget and opts.ReturnTarget:IsValid()
            local back = custom and opts.ReturnTarget or GetPlayerPawn()
            if back then SetViewTargetWithBlend(back, skipped and 0.25 or 0.8, "EaseInOut", 2.0) end
            -- 전투 카메라로 돌아갈 때는 전투 틀(BattleCam)이 잡은 초점을 그대로 둔다. 필드로 나갈 때 BattleCam.Exit가 지운다
            if not custom then View.SetFocus(nil, nil, View.DefaultWidth) end
        end

        -- 5 결과창 (커스텀 OnResult가 없으면 기본 보스 격파 요약)
        if opts.OnResult then
            WaitUntilDone(opts.OnResult, "OnResult")
        elseif opts.ShowResult ~= false then
            EvoCut.ShowResultSummary({
                Stage = stage,
                Feature = feature,
                BossName = opts.BossName,
                Stats = opts.Stats,
            })
        end

        -- 6 필드 복귀
        RunField()

        -- 7 새 길 카메라 (기본: EvoPath_<Id>를 비춘다)
        local onPath = opts.OnPath
        if onPath == nil then onPath = function(done) EvoCut.Path.Show(feature.Id, done) end end
        WaitUntilDone(onPath or nil, "OnPath")
    end

    StartCoroutine(function()
        local ok, err = pcall(Body)
        if not ok then
            -- 어느 단계에서 에러가 나도 켜진 상태 + 필드로 돌려놓는다 (전투가 EVO_REVEAL에 갇히지 않게)
            print("[EvoCut] error: " .. tostring(err))
            TimeScale(1.0)
            RunCleanups()
            if not applied then
                local okApply, errApply = pcall(Apply)
                if not okApply then print("[EvoCut] Apply error: " .. tostring(errApply)) end
            end
            pcall(EvoCut.HideText)
            StartCameraFade(0.0, 0.0, 0.01, 0, 0, 0, false)
            RunField()
        end

        -- HUD 복원 + 지연된 진화 스토리(evolve_<n>) 방출
        if Present and Present.EndEvolutionReveal then
            pcall(Present.EndEvolutionReveal, {
                restoreHud = true,
                flushNotice = false,
                flushStory = true,
            })
        end

        Playing = false
        print("[EvoCut] done")
        if opts.OnDone then
            local ok, err = pcall(opts.OnDone)
            if not ok then print("[EvoCut] OnDone error: " .. tostring(err)) end
        end

        -- jrpg_main이 없는 테스트 씬: 유예가 지나면 점프를 되돌린다 (jrpg_main이 있으면 매 프레임 그쪽이 정한다)
        -- jrpg_main은 JRPG 위젯(Notice)을 만들므로 그것으로 판단한다 (S.State는 기본값이 있어 못 쓴다)
        if not DUI() then
            while GetTime() < JumpBlockUntil do wait_frame() end
            if not Playing then SetPawnJump(true) end
        end
    end)
    return true
end

return EvoCut
