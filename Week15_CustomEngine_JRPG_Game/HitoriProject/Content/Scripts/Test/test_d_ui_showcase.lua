-- Test_D_UI.scene 인터랙티브 전 화면 / 티어 / SFX QA 하네스 (소유: D, UI-11)
-- 씬의 테스트 액터에 붙여 PIE 실행하면 단축키로 11개 위젯, Tier 0/1/2, 전투 오버레이, 24종 SFX를 즉시 순회 검증한다.
--
-- 조작키:
--   [Right / N] 다음 화면 슬라이드   [Left / P] 이전 화면 슬라이드
--   [1] Tier 0 (Evo 0)   [2] Tier 1 (Evo 2)   [3] Tier 2 (Evo 8)
--   [H] 진화 연출 HUD 숨김/복원 토글 (BeginEvolutionReveal / EndEvolutionReveal)
--   [F] 전투 피드백 버스트 (판정 팝업 + 피해/회복 숫자 + InputLocked/Blocked2D + BuffChanged)
--   [S] 24종 SFX 순차 재생 (일반 21종 + 보스 3 전용 3종)
--   [B] 보스 3 예외 사운드 허용/해제 토글 (무음 단계 누수 확인용)

local S       = require("jrpg_session")
local UI      = require("jrpg_ui")
local FX      = require("jrpg_fx")
local Evo     = require("jrpg_evolution")
local Present = require("jrpg_present")
local Text    = require("jrpg_text")

local W = UI.W
local PrevKeys = {}
local SlideIdx = 1
local SfxIdx = 0
local Boss3Allowed = false
local RevealActive = false

local WATCH_KEYS = { "Left", "Right", "N", "P", "1", "2", "3", "H", "F", "S", "B" }

local SFX_ORDER = {
    "ui_click", "ui_focus", "ui_back", "turn_change",
    "hit", "hit_heavy", "dodge", "parry",
    "judge_perfect", "judge_good", "judge_miss",
    "attack_cue", "rhythm_beat", "evolve",
    "input_locked", "input_blocked2d",
    "buff_apply", "buff_expire", "heal", "hidden_path",
    "battle_shatter",
    "boss3_telegraph", "boss3_hit", "boss3_roar",
}

local function MakeSampleBattle(isBoss)
    return {
        round = 2,
        subState = "PLAYER_COMMAND",
        activeSlot = 1,
        ap = 3,
        maxAp = 5,
        enemyHp = 340,
        bossPhase = isBoss and 2 or 1,
        enemyCharged = false,
        softSkillTurns = 2,
        tauntTurns = 2,
        tauntSlot = 2,
        paladinBuffTurns = 0,
        log1 = "UI-11 쇼케이스: 전투 HUD 레이아웃 및 오버레이 점검 중",
        log2 = "[Right/N] 다음 화면 | [1/2/3] Tier 전환 | [F] 피드백 | [S] SFX",
        enemy = {
            name = isBoss and "공명의 수호자" or "프로토타입 슬라임",
            maxHp = 500,
            isBoss = isBoss,
        },
    }
end

local function ClearOverlays()
    UI.TogglePause(false)
    UI.ToggleHelp(false)
    UI.HideNoticeBanner()
    if W.Battle and W.Battle:IsValid() then
        UI.SetChildVisible(W.Battle, "CommandPanel", false)
        UI.SetChildVisible(W.Battle, "SwapPanel", false)
        UI.SetChildVisible(W.Battle, "TimingPanel", false)
        UI.SetChildVisible(W.Battle, "QtePanel", false)
        UI.HideDodgeGrid()
    end
end

local function PrepareBattleBase(isBoss)
    UI.ShowOnlyScreen(W.Battle, 15)
    UI.ResetBattleOverlays()
    UI.SetEnemyMode(isBoss)
    local b = MakeSampleBattle(isBoss)
    local active = S.Run.party[1]
    UI.RefreshBattle(b, active, { 1, 2, 3 })
    UI.RefreshTurnOrder({
        { name = "준원", heroId = "junwon", spd = 14 },
        { name = "성민", heroId = "seongmin", spd = 12 },
        { name = isBoss and "공명의 수호자" or "버그 슬라임", isEnemy = true, spd = 11 },
        { name = "종곤", heroId = "jonggon", spd = 15, state = "done" },
    }, 1)
    return b, active
end

local SLIDES = {
    {
        name = "01/17 Boot",
        show = function()
            UI.ShowOnlyScreen(W.Boot, 15)
        end,
    },
    {
        name = "02/17 Title",
        show = function()
            SetGameValue("Checkpoint.Valid", 1)
            UI.ShowOnlyScreen(W.Title, 15)
            UI.RefreshTitleMenu(1)
        end,
    },
    {
        name = "03/17 FieldHUD",
        show = function()
            UI.ShowOnlyScreen(W.FieldHUD, 15)
            UI.SetCheckpointStatus({ saved = true, name = "스테이지 3 입구" })
            UI.RefreshFieldHUD(FVector(0, 0, 0))
            UI.ShowFieldPrompt("vending")
            UI.ShowHiddenPathToast("비밀 통로", "소리가 울리는 벽 너머 길이 열렸습니다", 6.0)
        end,
    },
    {
        name = "04/17 Dialogue",
        show = function()
            UI.StartDialogue(Text.INTRO_DIALOGUE, true, function() end)
        end,
    },
    {
        name = "05/17 Battle (Boss + Command)",
        show = function()
            PrepareBattleBase(true)
            UI.SetChildVisible(W.Battle, "CommandPanel", true)
        end,
    },
    {
        name = "06/17 Battle (Multi-Enemy)",
        show = function()
            PrepareBattleBase(false)
            UI.RefreshMultiEnemies({
                { name = "버그 슬라임", hp = 85, maxHp = 120, intent = "공격 준비" },
                { name = "링커 에러",   hp = 0,  maxHp = 90 },
                { name = "널 포인터",   hp = 150, maxHp = 150, intent = "강공격 예고" },
            }, 3)
            UI.SetChildVisible(W.Battle, "CommandPanel", true)
        end,
    },
    {
        name = "07/17 Battle (SwapPanel)",
        show = function()
            local _, active = PrepareBattleBase(true)
            UI.RefreshSwapPanel(active)
            UI.SetChildVisible(W.Battle, "SwapPanel", true)
        end,
    },
    {
        name = "08/17 Battle (Timing + Rhythm)",
        show = function()
            PrepareBattleBase(true)
            UI.SetChildVisible(W.Battle, "TimingPanel", true)
            UI.SetTimingZoneVisual(false)
            UI.RefreshBarbarianRhythm(true, 3, 5, 0.85)
        end,
    },
    {
        name = "09/17 Battle (Archer Charge)",
        show = function()
            PrepareBattleBase(true)
            UI.SetChildVisible(W.Battle, "TimingPanel", true)
            UI.RefreshArcherCharge(true, 2, 0.72, 3.5)
        end,
    },
    {
        name = "10/17 Battle (Mage QTE)",
        show = function()
            PrepareBattleBase(true)
            UI.SetChildVisible(W.Battle, "QtePanel", true)
            UI.RefreshMageSequence({ "W", "A", "S", "D", "W", "D", "A", "S", "W", "D" }, 4, 2.1, 3.0)
        end,
    },
    {
        name = "11/17 Battle (Dodge Grid + Feedback)",
        show = function()
            PrepareBattleBase(true)
            UI.ShowDodgeGrid({ center = true, left = true, up = true }, true)
            Present.OnInputLocked({ key = "W", lockMs = 260, reason = "early" })
            Present.OnBuffChanged({ buffs = { { id = "soft_skill", turns = 2 }, { id = "taunt", turns = 2, slotIdx = 2 } } })
        end,
    },
    {
        name = "12/17 Pause Overlay",
        show = function()
            UI.ShowOnlyScreen(W.FieldHUD, 10)
            UI.TogglePause(true)
        end,
    },
    {
        name = "13/17 Help Overlay",
        show = function()
            UI.ShowOnlyScreen(W.FieldHUD, 10)
            UI.ToggleHelp(true)
        end,
    },
    {
        name = "14/17 Notice Banner",
        show = function()
            UI.ShowOnlyScreen(W.FieldHUD, 10)
            UI.ShowEvolutionNotice(math.max(1, Evo.GetStage()), 15.0)
        end,
    },
    {
        name = "15/17 Result Screen",
        show = function()
            UI.ShowOnlyScreen(W.Result, 15)
            UI.RefreshResult({ total = 9450, rank = "S", rankTitle = "전설의 7팀 수료생" })
        end,
    },
    {
        name = "16/17 GameOver Screen",
        show = function()
            UI.ShowOnlyScreen(W.GameOver, 15)
        end,
    },
    {
        name = "17/17 Credits Screen",
        show = function()
            UI.ShowOnlyScreen(W.Credits, 15)
            UI.RefreshCreditsPage(1, "TITLE")
        end,
    },
}

local function UpdateBanner(extra)
    local slide = SLIDES[SlideIdx]
    local tier = UI.GetUITier() or 0
    local msg = string.format("[UI-11] %s | Tier %d (Evo %d) | [Left/Right] 화면 [1/2/3] 티어 [F] 피드백 [S] SFX [H] 숨김",
        slide.name, tier, Evo.GetStage())
    if extra and extra ~= "" then msg = msg .. " | " .. extra end
    UI.ShowTutorial(msg, 0)
    print(msg)
end

local function ApplySlide(idx)
    SlideIdx = ((idx - 1) % #SLIDES) + 1
    ClearOverlays()
    SLIDES[SlideIdx].show()
    UpdateBanner()
end

local function ReadPressed()
    local pressed = {}
    for _, k in ipairs(WATCH_KEYS) do
        local down = IsInputKeyDown(k)
        pressed[k] = down and not (PrevKeys[k] or false)
        PrevKeys[k] = down
    end
    return pressed
end

function BeginPlay()
    if S.ResetRunState then S.ResetRunState() end
    UI.DestroyWidgets()
    UI.CreateWidgets()
    SetMouseCursorVisible(true)
    Evo.SetStage(8)
    UI.ApplyUIEvolution(8, true)
    ApplySlide(5)
end

function Tick(dt)
    Present.Tick(dt)
    UI.TickToast(dt)
    local p = ReadPressed()

    if p["Right"] or p["N"] then
        ApplySlide(SlideIdx + 1)
    elseif p["Left"] or p["P"] then
        ApplySlide(SlideIdx - 1)
    elseif p["1"] then
        Evo.SetStage(0)
        UI.ApplyUIEvolution(0, true)
        UpdateBanner("Tier 0 적용")
    elseif p["2"] then
        Evo.SetStage(2)
        UI.ApplyUIEvolution(2, true)
        UpdateBanner("Tier 1 적용")
    elseif p["3"] then
        Evo.SetStage(8)
        UI.ApplyUIEvolution(8, true)
        UpdateBanner("Tier 2 적용")
    elseif p["H"] then
        RevealActive = not RevealActive
        if RevealActive then
            Present.BeginEvolutionReveal(Evo.GetStage(), { hideHud = true, deferNotice = true, deferStory = true })
            print("[UI-11] BeginEvolutionReveal: HUD hidden")
        else
            Present.EndEvolutionReveal({ restoreHud = true, flushNotice = false, flushStory = false })
            UpdateBanner("HUD 복원 완료")
        end
    elseif p["F"] then
        UI.ShowJudgePopup("PERFECT")
        Present.OnDamage("enemy", 1, 148, false)
        Present.OnDamage("ally", 1, 45, true)
        Present.OnInputBlocked2D({ key = "W" })
        UpdateBanner("전투 피드백 버스트 실행")
    elseif p["S"] then
        SfxIdx = (SfxIdx % #SFX_ORDER) + 1
        local key = SFX_ORDER[SfxIdx]
        FX.PlaySfx(key)
        UpdateBanner(string.format("SFX %d/%d: %s", SfxIdx, #SFX_ORDER, key))
    elseif p["B"] then
        Boss3Allowed = not Boss3Allowed
        if Boss3Allowed then
            FX.AllowDefaultBoss3Sounds()
            UpdateBanner("Boss3 예외 사운드 허용됨")
        else
            FX.ClearBoss3Sounds()
            UpdateBanner("Boss3 예외 사운드 해제됨")
        end
    end
end

function EndPlay()
    FX.ClearBoss3Sounds()
    UI.DestroyWidgets()
end
