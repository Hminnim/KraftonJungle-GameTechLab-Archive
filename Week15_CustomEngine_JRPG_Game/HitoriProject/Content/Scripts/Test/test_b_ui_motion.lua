-- Test_B_UIMotion.scene 전용: UI-09 런타임 UI 모션 / 트랜스폼 확인 하네스 (소유: B, 게임에서는 안 씀)
-- Play 후 단축키로 전투 HUD 모션을 하나씩 재생한다. 화면 위 안내 줄에 지금 한 동작이 뜬다.
--
-- 조작키:
--   [1] 커맨드 패널 슬라이드인 (숨겼다가 다시 보이기 → 패널 + 버튼 4개 차례로 들어옴)
--   [2] 활성 영웅 카드 1 → 2 → 3 순환 (카드 배경·이름·HP·버튼이 함께 14px 떠오름)
--   [3] 판정 팝업 PERFECT / GOOD / MISS / DODGE / PARRY 순환 (탄성 팝인 + 상승 페이드)
--   [4] 피해 숫자 6개 (아군 3 + 적 3, 떠오르며 사라짐)
--   [5] 보스 피격 -15% (0.28초 뒤 금색 잔상이 따라 내려감)
--   [6] 표시 적 전환 (HP 다른 적으로 바뀜 → 잔상이 생기면 안 됨)
--   [7] 커맨드 패널 RenderScale 0.8 ↔ 1.0 (자식 버튼·글자도 같이 줄어야 함)
--   [8] 커맨드 패널 RenderOffset (0,0) ↔ (-120,-60) (버튼 클릭 영역도 같이 이동해야 함)
--   [R] 전부 초기화 (ResetBattleOverlays)

local S       = require("jrpg_session")
local UI      = require("jrpg_ui")
local Evo     = require("jrpg_evolution")
local Present = require("jrpg_present")

local W = UI.W
local PrevKeys = {}
local WATCH = { "1", "2", "3", "4", "5", "6", "7", "8", "R" }

local JudgeOrder = { "PERFECT", "GOOD", "MISS", "DODGE", "PARRY" }
local JudgeIdx = 0
local Scaled, Moved = false, false

-- 표시 적 두 명 (같은 테이블이면 같은 적, 바뀌면 다른 적)
local EnemyA = { name = "공명의 수호자", maxHp = 500, hp = 500, isBoss = true }
local EnemyB = { name = "널 포인터", maxHp = 500, hp = 210, isBoss = true }

local Battle = {
    round = 2,
    subState = "PLAYER_COMMAND",
    activeSlot = 1,
    ap = 3, maxAp = 5,
    bossPhase = 1,
    enemyCharged = false,
    softSkillTurns = 0, tauntTurns = 0, paladinBuffTurns = 0,
    log1 = "UI-09 모션 확인", log2 = "[1~8] 모션  [R] 초기화",
    enemy = EnemyA,
    enemyHp = EnemyA.hp,
}

local function Status(msg)
    print("[UI09] " .. msg)
    pcall(UI.ShowTutorial, "[UI-09] " .. msg .. "   ([1~8] 모션 / [R] 초기화)", 0)
end

local function Refresh()
    Battle.enemyHp = Battle.enemy.hp
    UI.RefreshBattle(Battle, S.Run.party[Battle.activeSlot], { 1, 2, 3 })
end

local function ReadPressed()
    local p = {}
    for _, k in ipairs(WATCH) do
        local down = IsInputKeyDown(k)
        if down and not PrevKeys[k] then p[k] = true end
        PrevKeys[k] = down
    end
    return p
end

local function CommandPanel() return W.Battle and W.Battle:Find("CommandPanel") end

local function ResetAll()
    EnemyA.hp, EnemyB.hp = 500, 210
    Battle.enemy = EnemyA
    Battle.activeSlot = 1
    Scaled, Moved = false, false
    UI.ResetBattleOverlays()
    Refresh()
    UI.SetChildVisible(W.Battle, "CommandPanel", true)
    Status("초기화")
end

function BeginPlay()
    if S.ResetRunState then S.ResetRunState() end
    UI.DestroyWidgets()
    UI.CreateWidgets()
    SetMouseCursorVisible(true)
    Evo.SetStage(8)
    UI.ApplyUIEvolution(8, true)
    UI.ShowOnlyScreen(W.Battle, 15)
    UI.SetEnemyMode(true)
    for _, k in ipairs(WATCH) do PrevKeys[k] = IsInputKeyDown(k) end
    ResetAll()
end

function Tick(dt)
    Present.Tick(dt)        -- 전투 오버레이·모션 Tick (UI.TickBattleOverlays)
    local p = ReadPressed()

    if p["1"] then
        UI.SetChildVisible(W.Battle, "CommandPanel", false)
        StartCoroutine(function()
            wait_frame()     -- 숨김을 한 프레임 보여 줘야 다음 표시가 "새로 보임"으로 잡힌다
            wait_frame()
            UI.SetChildVisible(W.Battle, "CommandPanel", true)
        end)
        Status("커맨드 패널 슬라이드인")
    elseif p["2"] then
        Battle.activeSlot = (Battle.activeSlot % 3) + 1
        Refresh()
        Status("활성 카드 → " .. Battle.activeSlot)
    elseif p["3"] then
        JudgeIdx = (JudgeIdx % #JudgeOrder) + 1
        UI.ShowJudgePopup(JudgeOrder[JudgeIdx], 0.9)
        Status("판정 팝업 " .. JudgeOrder[JudgeIdx])
    elseif p["4"] then
        for i = 1, 3 do
            UI.ShowDamageNumber("Ally", i, 12 * i, i == 3, 0.8)
            UI.ShowDamageNumber("Enemy", i, 37 * i, false, 0.8)
        end
        Status("피해 숫자 6개")
    elseif p["5"] then
        local e = Battle.enemy
        e.hp = math.max(0, e.hp - math.floor(e.maxHp * 0.15))
        if e.hp <= 0 then e.hp = e.maxHp end   -- 바닥나면 다시 채워 계속 시험
        Refresh()
        Status(string.format("%s 피격 → HP %d / %d (금색 잔상이 따라 내려와야 함)", e.name, e.hp, e.maxHp))
    elseif p["6"] then
        Battle.enemy = (Battle.enemy == EnemyA) and EnemyB or EnemyA
        Refresh()
        Status(string.format("표시 적 전환 → %s (잔상이 생기면 버그)", Battle.enemy.name))
    elseif p["7"] then
        Scaled = not Scaled
        local cp = CommandPanel()
        if cp then cp:SetRenderScale(Scaled and 0.8 or 1.0) end
        Status("커맨드 패널 RenderScale " .. (Scaled and "0.8" or "1.0"))
    elseif p["8"] then
        Moved = not Moved
        local cp = CommandPanel()
        if cp then cp:SetRenderOffset(Moved and -120 or 0, Moved and -60 or 0) end
        Status("커맨드 패널 RenderOffset " .. (Moved and "(-120, -60)" or "(0, 0)"))
    elseif p["R"] then
        ResetAll()
    end
end
