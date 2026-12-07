-- 4단계 핵심 전투 검증 스크립트 (소유: A)
-- 테스트 씬: Content/Scenes/Test_A_Battle.scene
-- 목적: 적 1마리의 3연타(수직 → 수평 → 전체)를 화면 타이밍 바 + 3D 돌진 예고와 함께
--       BattleClock(GetDeltaTime) + 5칸 회피 격자(A/D/W/S) + 쳐내기(E)로 검증한다.
--
-- 조작키:
--   [Space]   : 3연타 패턴 시작 / 다시 실행
--   [A / D]   : 좌 / 우 회피 (청록 구간 ±150ms)
--   [W / S]   : 점프 / 숙이기 회피 (청록 구간 ±150ms, 3D 모드에서만 가능)
--   [E]       : 쳐내기 (노란 중앙 구간 ±70ms, 반격 + AP +1)
--   [F2]      : 2D 모드(W/S 차단) ↔ 3D 모드(W/S 허용) 전환
--   [R]       : HP / AP 초기화

local Judge = require("jrpg_battle_judge")
local Util  = require("jrpg_util")

local HERO_BASE_POS  = FVector(-3.0, -36.0, 0.0)
local ENEMY_BASE_POS = FVector( 3.0, -36.0, 0.0)
local CAM_POS        = FVector(-8.2, -36.0, 2.3)
local CAM_TARGET     = FVector( 2.0, -36.0, 1.0)

-- 타이밍 바 0.0~1.0 매핑 기준: 0.50 = 타격 시각(0ms)
-- Track 반폭 560ms → 노란 구간(0.44~0.56) ≈ ±67ms(쳐내기 ±70ms), 청록 구간(0.36~0.64) ≈ ±156ms(회피 ±150ms)
local TRACK_HALF_MS = 560.0

local TRIPLE_PATTERN = {
    id         = "test_triple_combo",
    name       = "삼연격 (1타 수직 → 2타 수평 → 3타 전체)",
    warnLeadMs = 700,
    hits = {
        { timeMs = 800,  cells = "VERTICAL",   dmgMult = 0.85, telegraph = { "grid" }, element = "none" },
        { timeMs = 1750, cells = "HORIZONTAL", dmgMult = 0.95, telegraph = { "grid" }, element = "none" },
        { timeMs = 2700, cells = "ALL_CELLS",  dmgMult = 1.15, telegraph = { "grid" }, element = "none" },
    },
}

local Actors = {}
local BattleWidget = nil
local PrevKeys = {}
local WatchKeys = { "A", "D", "W", "S", "E", "Space", "F2", "R" }

local HeroHp, HeroMaxHp = 150, 150
local EnemyHp, EnemyMaxHp = 300, 300
local SharedAp, MaxAp = 1, 5
local AllowVertical = true
local ActiveSeq = nil
local BannerTimer = 0.0
 
-- 회피 이동 트윈 상태 (0.15s 이동 → 0.20s 복귀)
local DodgeAnim = { active = false, dir = nil, elapsed = 0.0 }

-- ============================================================================
-- UI 도우미 (기존 JRPG_Battle.widget을 읽기 전용으로 재사용)
-- ============================================================================
local function SetText(name, txt)
    if not BattleWidget or not BattleWidget:IsValid() then return end
    local w = BattleWidget:Find(name)
    if w then w:SetText(txt) end
end

local function SetVis(name, vis)
    if not BattleWidget or not BattleWidget:IsValid() then return end
    local w = BattleWidget:Find(name)
    if w then w.Visible = vis end
end

local function SetSlider(name, val)
    if not BattleWidget or not BattleWidget:IsValid() then return end
    local w = BattleWidget:Find(name)
    if w then w:SetValue(math.max(0.0, math.min(1.0, val))) end
end

local function ShowBanner(txt, dur)
    SetText("BattleBanner", txt)
    SetVis("BannerPanel", true)
    BannerTimer = dur or 1.2
end

local function RefreshStatusHUD()
    SetText("EnemyName", "3연타 테스트 보스  (" .. (AllowVertical and "3D 모드" or "2D 모드: W/S 차단") .. ")")
    SetText("EnemyHpText", string.format("HP  %d / %d", EnemyHp, EnemyMaxHp))
    SetSlider("EnemyHpBar", EnemyHp / math.max(1, EnemyMaxHp))
    SetText("EnemyIntentText", ActiveSeq and not ActiveSeq.finished and "3연타 진행 중!" or "[Space] 3연타 시작")

    SetText("PartyName1", "테스트 영웅")
    SetText("PartyStatus1", AllowVertical and "3D (W/S 가능)" or "2D (W/S 불가)")
    SetText("PartyHpText1", string.format("%d/%d", HeroHp, HeroMaxHp))
    SetSlider("PartyHpBar1", HeroHp / math.max(1, HeroMaxHp))
    SetText("PartyMpText1", string.format("AP %d/%d", SharedAp, MaxAp))
    SetText("PartyApNum1", tostring(SharedAp))
    for p = 1, 5 do
        SetVis(string.format("PartyPip1_%d_On", p), p <= SharedAp)
    end
end

local function ReadEdges()
    local pressed = {}
    for _, k in ipairs(WatchKeys) do
        local down = IsInputKeyDown(k)
        pressed[k] = down and not (PrevKeys[k] or false)
        PrevKeys[k] = down
    end
    return pressed
end

local function DescribeHitPrompt(hitIdx, hitTotal, preset)
    local tag = string.format("[%d/%d타] ", hitIdx, hitTotal)
    if preset == "VERTICAL" then
        return tag .. "수직 내려찍기!   [A / D] 회피(청록)  |  [E] 쳐내기(노랑)"
    elseif preset == "HORIZONTAL" then
        if AllowVertical then
            return tag .. "수평 베기!   [W / S] 회피(청록)  |  [E] 쳐내기(노랑)"
        else
            return tag .. "수평 베기 (2D: W/S 불가!)   [E] 쳐내기 전용(노랑)"
        end
    elseif preset == "ALL_CELLS" then
        return tag .. "전체 공격 (회피 불가!)   [E] 쳐내기 전용(노랑)"
    end
    return tag .. "공격!   [A/D/W/S] 회피(청록)  |  [E] 쳐내기(노랑)"
end

local function OnBattleEvent(ev, p)
    if ev == "Battle.DodgeWarn" then
        SetVis("TimingPanel", true)
        SetVis("TimingGreatZone", true)
        SetVis("TimingPerfectZone", true)
        SetVis("TimingGreatZoneWide", false)
        SetVis("TimingPerfectZoneWide", false)
        SetText("TimingPrompt", DescribeHitPrompt(p.hitIdx, p.hitTotal, p.cellPreset))
        SetText("TimingResult", "바늘이 중앙(노랑=쳐내기 ±70ms / 청록=회피 ±150ms)에 올 때 입력!")
        Util.SafePlaySound(Util.SOUNDS.step, 0.55, 1.35)
        Util.SafePlayVFX(Actors.BattleVFX_Enemy, ENEMY_BASE_POS + FVector(0, 0, 1.6), 1.4)
        Util.SetBattleAnim(Actors.BattleEnemy, "DoAttack", true)
        print(string.format("[TestA][WARN] %d/%d타 예고 (%dms 후) | %s",
            p.hitIdx, p.hitTotal, math.floor(p.leadMs), tostring(p.cellPreset)))

    elseif ev == "Battle.DefenseJudge" then
        if p.result == "PARRY" then
            SharedAp = math.min(MaxAp, SharedAp + p.apGain)
            EnemyHp = math.max(0, EnemyHp - p.counterDmg)
            Util.SafePlaySound(Util.SOUNDS.chime, 0.9, 1.45)
            Util.SafePlayVFX(Actors.BattleVFX_Hero, HERO_BASE_POS + FVector(0.8, 0, 1.3), 1.8)
            pcall(function() StartHitStop(0.13, 0.05) end)
            pcall(function() StartCameraShake(0.45) end)
            ShowBanner(string.format("PARRY!! (%d/%d타 · 오차 %+dms · 반격 -%d · AP +1)",
                p.hitIdx, p.hitTotal, math.floor(p.offsetMs), p.counterDmg), 0.95)
            print(string.format("[TestA][PARRY!] %d/%d타 (오차 %+dms) | 반격 -%d | AP %d/%d",
                p.hitIdx, p.hitTotal, math.floor(p.offsetMs), p.counterDmg, SharedAp, MaxAp))

        elseif p.result == "DODGE" then
            DodgeAnim = { active = true, dir = p.dir, elapsed = 0.0 }
            Util.SetBattleAnim(Actors.BattleHero_1, "DoEvade", true)
            Util.SafePlaySound(Util.SOUNDS.chime, 0.75, 1.2)
            pcall(function() StartHitStop(0.07, 0.15) end)
            ShowBanner(string.format("DODGE [%s]!! (%d/%d타 · 오차 %+dms · 피해 0)",
                tostring(p.dir), p.hitIdx, p.hitTotal, math.floor(p.offsetMs)), 0.85)
            print(string.format("[TestA][DODGE!] %d/%d타 [%s] (오차 %+dms) | 피해 0",
                p.hitIdx, p.hitTotal, tostring(p.dir), math.floor(p.offsetMs)))

        else
            HeroHp = math.max(0, HeroHp - p.damage)
            Util.SetBattleAnim(Actors.BattleHero_1, "DoHit", true)
            Util.SafePlaySound(Util.SOUNDS.hit, 0.85, 0.9)
            Util.SafePlayVFX(Actors.BattleVFX_Hero, HERO_BASE_POS + FVector(0, 0, 1.3), 1.5)
            pcall(function() StartCameraShake(0.65) end)
            ShowBanner(string.format("HIT!! (%d/%d타 · -%d HP)", p.hitIdx, p.hitTotal, p.damage), 0.85)
            print(string.format("[TestA][HIT!] %d/%d타 피격 -%d | 아군 HP %d/%d",
                p.hitIdx, p.hitTotal, p.damage, HeroHp, HeroMaxHp))
        end
        RefreshStatusHUD()

    elseif ev == "Battle.InputLocked" then
        Util.SafePlaySound(Util.SOUNDS.step, 0.45, 0.65)
        local reasonTxt = (p.reason == "unsafe_direction") and "공격받는 칸으로 이동!" or "타이밍 불일치!"
        SetText("TimingResult", string.format("오입력 [%s] (%s) -> 300ms 입력 잠금!", tostring(p.key), reasonTxt))
        print(string.format("[TestA][LOCK] [%s] %s (오차 %+dms) → 300ms 잠금",
            tostring(p.key), tostring(p.reason), math.floor(p.offsetMs or 0)))

    elseif ev == "Battle.InputBlocked2D" then
        SetText("TimingResult", string.format("2D 모드(스테이지 1~2)에서는 [%s] 회피 불가! [E] 쳐내기 사용", tostring(p.key)))
        print(string.format("[TestA][2D] [%s] 회피 차단", tostring(p.key)))
    end
end

local function StartTripleCombo()
    if ActiveSeq and not ActiveSeq.finished then return end
    SetVis("TimingPanel", true)
    SetSlider("TimingSlider", 0.0)
    SetText("TimingPrompt", "적의 3연타가 곧 시작됩니다! 준비하세요...")
    SetText("TimingResult", "청록 구간 = 방향 회피(±150ms)  |  노란 중앙 = E 쳐내기(±70ms)")
    ActiveSeq = Judge.NewSequence({
        pattern       = TRIPLE_PATTERN,
        enemyAtk      = 24,
        targetSlots   = { 1 },
        allowVertical = AllowVertical,
        dodgeMult     = 1.0,
        parryMult     = 1.0,
        counterAtk    = 24,
        emit          = OnBattleEvent,
    })
    RefreshStatusHUD()
end

-- 다음 미해결 타격 시각 기준으로 타이밍 바 바늘과 적 3D 돌진을 동기화한다
local function UpdateTimingAndEnemyVisual()
    local enemy = Actors.BattleEnemy
    if not ActiveSeq or ActiveSeq.finished then
        if enemy and enemy:IsValid() then enemy.Location = ENEMY_BASE_POS end
        return
    end

    local nowMs = ActiveSeq.clock:NowMs()
    local targetHit = nil
    for _, h in ipairs(ActiveSeq.hits) do
        if not h.resolved then
            targetHit = h
            break
        end
    end

    if not targetHit then
        if enemy and enemy:IsValid() then enemy.Location = ENEMY_BASE_POS end
        return
    end

    -- 1. 타이밍 바 바늘 위치: offsetMs == 0 이 정확히 0.50 (노란 구간 정중앙)
    local offsetMs = nowMs - targetHit.timeMs
    local sliderPos = 0.50 + (offsetMs / (TRACK_HALF_MS * 2.0))
    SetSlider("TimingSlider", sliderPos)

    -- 2. 적 3D 예비동작(뒤로 살짝 당김) → 타격 시각(0ms)에 맞춰 전방 돌진!
    if enemy and enemy:IsValid() then
        local lungeX = 0.0
        if offsetMs >= -500 and offsetMs < -180 then
            -- 예비동작: 뒤로 0.55m 물러나며 힘 모으기
            local t = (offsetMs + 500) / 320.0
            lungeX = 0.55 * math.sin(t * math.pi * 0.5)
        elseif offsetMs >= -180 and offsetMs <= 160 then
            -- 타격 돌진: -180ms → 0ms 에 맞춰 아군 앞으로 급돌진!
            local t = (offsetMs + 180) / 340.0
            lungeX = 0.55 - 2.95 * math.sin(t * math.pi)
        end
        enemy.Location = ENEMY_BASE_POS + FVector(lungeX, 0.0, 0.0)
    end
end

local function UpdateDodgeMotion(realDt)
    local hero = Actors.BattleHero_1
    if not hero or not hero:IsValid() then return end

    if not DodgeAnim.active then
        hero.Location = HERO_BASE_POS
        return
    end

    DodgeAnim.elapsed = DodgeAnim.elapsed + realDt
    local moveDur, returnDur = 0.15, 0.20
    local factor = 0.0
    if DodgeAnim.elapsed <= moveDur then
        factor = DodgeAnim.elapsed / moveDur
    elseif DodgeAnim.elapsed <= (moveDur + returnDur) then
        factor = 1.0 - (DodgeAnim.elapsed - moveDur) / returnDur
    else
        DodgeAnim.active = false
        hero.Location = HERO_BASE_POS
        return
    end

    local off = FVector(0, 0, 0)
    if DodgeAnim.dir == "A" then off = FVector(0, -1.0 * factor, 0)
    elseif DodgeAnim.dir == "D" then off = FVector(0, 1.0 * factor, 0)
    elseif DodgeAnim.dir == "W" then off = FVector(0, 0, 1.0 * factor)
    elseif DodgeAnim.dir == "S" then off = FVector(0, 0, -0.35 * factor)
    end
    hero.Location = HERO_BASE_POS + off
end

function BeginPlay()
    for _, n in ipairs({ "BattleCamera", "BattleHero_1", "BattleEnemy", "BattleVFX_Hero", "BattleVFX_Enemy" }) do
        Actors[n] = GetActorByName(n)
    end

    if Actors.BattleHero_1 and Actors.BattleHero_1:IsValid() then
        Actors.BattleHero_1.Location = HERO_BASE_POS
        Actors.BattleHero_1.Rotation = FRotator(0, 0, 0)
    end
    if Actors.BattleEnemy and Actors.BattleEnemy:IsValid() then
        Actors.BattleEnemy.Location = ENEMY_BASE_POS
        Actors.BattleEnemy.Rotation = FRotator(0, 180, 0)
    end
    if Actors.BattleCamera and Actors.BattleCamera:IsValid() then
        Util.AimCamera(Actors.BattleCamera, CAM_POS, CAM_TARGET)
        SetViewTargetWithBlend(Actors.BattleCamera, 0.0, "Linear", 1.0)
    end

    -- 기존 전투 위젯을 띄워 타이밍 바 / 안내 배너 / HP·AP를 화면에 직접 표시
    BattleWidget = CreateWidget("Content/UI/JRPG/JRPG_Battle.widget")
    if BattleWidget and BattleWidget:IsValid() then
        BattleWidget:AddToViewport(12)
        BattleWidget.Visible = true
        -- 테스트에 불필요한 요소 숨김
        SetVis("TurnOrderPanel", false)
        SetVis("CommandPanel", false)
        SetVis("SwapPanel", false)
        SetVis("QtePanel", false)
        SetVis("PartyCardBg2", false); SetVis("PartyCardBg3", false)
        SetVis("PartyActiveBar2", false); SetVis("PartyActiveBar3", false)
        SetVis("PartyName2", false); SetVis("PartyName3", false)
        SetVis("PartyStatus2", false); SetVis("PartyStatus3", false)
        SetVis("PartyHpText2", false); SetVis("PartyHpText3", false)
        SetVis("PartyHpBar2", false); SetVis("PartyHpBar3", false)
        SetVis("PartyMpText2", false); SetVis("PartyMpText3", false)
        SetVis("PartyChargeIcon2", false); SetVis("PartyChargeIcon3", false)
        SetVis("PartyApDiamond2", false); SetVis("PartyApDiamond3", false)
        SetVis("PartyApNum2", false); SetVis("PartyApNum3", false)
        for i = 2, 3 do
            for _, hid in ipairs({ "junwon", "seongmin", "jonggon", "seokwon", "seunghyun", "jeonghwan" }) do
                SetVis("Portrait" .. i .. "_" .. hid, false)
            end
            for p = 1, 5 do
                SetVis(string.format("PartyPip%d_%d_On", i, p), false)
                SetVis(string.format("PartyPip%d_%d_Off", i, p), false)
            end
        end
        SetVis("EnemyHpText", true)
        SetVis("EnemyIntentText", true)
        SetVis("BattleLogPanel", true)
        SetVis("TimingPanel", true)
        SetSlider("TimingSlider", 0.5)
        SetText("TimingPrompt", "[SPACE]를 눌러 적의 3연타 테스트를 시작하세요!")
        SetText("TimingResult", "청록 구간 = A/D/W/S 회피(±150ms)  |  노란 중앙 = E 쳐내기(±70ms)")
        SetText("LogLine1", "[Space] 3연타 시작  |  [A/D/W/S] 회피(청록)  |  [E] 쳐내기(노랑)")
        SetText("LogLine2", "[F2] 2D(W/S 차단) / 3D 전환  |  [R] HP·AP 초기화")
        RefreshStatusHUD()
    end
end

function EndPlay()
    if BattleWidget and BattleWidget:IsValid() then
        BattleWidget:Destroy()
        BattleWidget = nil
    end
end

function Tick(dt)
    local realDt = GetDeltaTime()
    local pressed = ReadEdges()

    if BannerTimer > 0 then
        BannerTimer = BannerTimer - realDt
        if BannerTimer <= 0 then
            SetVis("BannerPanel", false)
        end
    end

    if pressed["F2"] then
        AllowVertical = not AllowVertical
        ShowBanner("모드 전환: " .. (AllowVertical and "3D (W/S 회피 허용)" or "2D (W/S 회피 차단)"), 1.2)
        RefreshStatusHUD()
    elseif pressed["R"] then
        HeroHp, EnemyHp, SharedAp = HeroMaxHp, EnemyMaxHp, 1
        ActiveSeq = nil
        SetSlider("TimingSlider", 0.5)
        SetText("TimingPrompt", "[SPACE]를 눌러 적의 3연타 테스트를 시작하세요!")
        ShowBanner("HP / AP 초기화 완료", 1.0)
        RefreshStatusHUD()
    elseif pressed["Space"] and (not ActiveSeq or ActiveSeq.finished) then
        StartTripleCombo()
    end

    UpdateDodgeMotion(realDt)

    if ActiveSeq and not ActiveSeq.finished then
        local done = ActiveSeq:Update(realDt, pressed)
        UpdateTimingAndEnemyVisual()
        if done then
            local st = ActiveSeq.stats
            SetText("TimingPrompt", string.format("3연타 종료! 쳐내기 %d | 회피 %d | 피격 %d  ([Space] 다시 시작)",
                st.parry, st.dodge, st.hit))
            SetText("TimingResult", string.format("받은 피해: %d  |  반격 피해: %d  |  현재 AP: %d/%d",
                st.totalDamage, st.totalCounter, SharedAp, MaxAp))
            RefreshStatusHUD()
        end
    end
end
