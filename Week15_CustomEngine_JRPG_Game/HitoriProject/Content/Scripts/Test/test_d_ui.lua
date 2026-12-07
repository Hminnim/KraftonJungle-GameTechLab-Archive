-- Test_D_UI.scene 전용: 역할 D(UI 진화 · 전투 오버레이 · 안내 · 사운드/연출) 단독 검증 (게임에서는 안 씀)
-- Play하면 아래 단계를 자동으로 돌며 Output Log에 [DTEST] PASS / FAIL을 남긴다.
--   1) Tier 0 (Evo 0, 2D): 잡몹 3, 턴 순서 6, 회피 격자 2D, 판정/피해 숫자, 튜토리얼
--   2) Tier 1 (Evo 2, 3D): 회피 격자 5칸, 진화 안내, 활 차징
--   3) Tier 2 (Evo 5): 보스 모드, 합류 안내, 바바리안 리듬, 마법사 시퀀스
--   4) 연출/사운드: 공격·방어 판정 연출, 슬로모, 효과음, 오디오 게이트, BGM
-- 단계마다 화면을 확인할 수 있게 몇 초씩 멈춘다. R 키로 처음부터 다시 돈다.

local S   = require("jrpg_session")
local UI  = require("jrpg_ui")
local FX  = require("jrpg_fx")
local Evo = require("jrpg_evolution")
local Present = require("jrpg_present")

local W = UI.W
local Pass, Fail = 0, 0
local Failures = {}
local Running = false
local PrevR = false
local PHASE_WAIT = 5.0   -- 단계마다 화면을 확인할 시간 (게임 빌드는 로그 창이 없어 화면 캡처로 본다)

local function Log(msg) print("[DTEST] " .. msg) end

local function Check(name, fn)
    local ok, err = pcall(fn)
    if ok then
        Pass = Pass + 1
        Log("PASS  " .. name)
    else
        Fail = Fail + 1
        table.insert(Failures, name .. " : " .. tostring(err))
        Log("FAIL  " .. name .. "  :: " .. tostring(err))
    end
end

-- 진행 상황과 결과를 화면 상단 튜토리얼 줄에 띄운다 (게임 빌드에서도 보이도록)
local function Status(msg)
    pcall(UI.ShowTutorial, string.format("[DTEST] %s   (PASS %d / FAIL %d)", msg, Pass, Fail), 0)
end

local function Expect(cond, msg)
    if not cond then error(msg, 2) end
end

local CamStart = nil   -- BeginPlay에서 잡은 카메라 시작 위치 (확대 연출 후 복귀 확인용)

local function SetStage(n)
    Evo.SetStage(n)
    UI.SyncUIEvolution()
end

local function Visible(root, name)
    local w = root and root:Find(name)
    return w and w.Visible
end

local function Opacity(root, name)
    local w = root and root:Find(name)
    return w and w.Opacity or -1
end

local function RunSuite()
    Running = true
    Pass, Fail, Failures = 0, 0, {}
    Log("===== 시작 =====")
    wait(2.0)   -- 첫 프레임 직후 화면이 안정될 때까지

    -- 0) 위젯 생성 + 전투 화면 표시
    Check("CreateWidgets + 전투 화면", function()
        UI.DestroyWidgets()
        UI.CreateWidgets()
        Expect(W.Battle and W.Battle:IsValid(), "W.Battle 생성 실패")
        Expect(W.Notice and W.Notice:IsValid(), "W.Notice 생성 실패")
        UI.ShowOnlyScreen(W.Battle, 15)
        UI.ResetBattleOverlays()
        UI.BindEnemyTargetClicks(function(i) Log("적 슬롯 클릭: " .. i) end)
    end)

    Check("폰트에 없는 글자 치환", function()
        local got = UI.SanitizeGlyphs("A · B ▶ ✨C🔥 ★")
        Expect(got == "A - B > C *", "결과: " .. got)
    end)

    -- 1) Tier 0
    Check("Tier 0 전환 (Evo 0)", function()
        SetStage(0)
        Expect(UI.GetUITier() == 0, "tier=" .. tostring(UI.GetUITier()))
        Expect(UI.StageToUITier(0) == 0 and UI.StageToUITier(4) == 1 and UI.StageToUITier(5) == 2, "StageToUITier 경계")
        Expect(Opacity(W.Battle, "TopLeftCrest") == 0, "Tier 0에서 장식이 보임")
    end)
    Check("잡몹 모드 + 적 3", function()
        UI.SetEnemyMode(false)
        UI.RefreshMultiEnemies({
            { name = "버그 슬라임", hp = 80,  maxHp = 120, intent = "다음 턴 공격" },
            { name = "링커 에러",   hp = 0,   maxHp = 90 },
            { name = "널 포인터",   hp = 150, maxHp = 150, intent = "강공격 준비" },
        }, 3)
        Expect(Visible(W.Battle, "MultiEnemyPanel"), "MultiEnemyPanel 숨김")
        Expect(Opacity(W.Battle, "BossBarFrame") == 0, "보스바가 보임")
        Expect(Opacity(W.Battle, "EnemySelected3") == 1, "선택 표시 없음")
        Expect(Opacity(W.Battle, "EnemySelected2") == 0, "처치된 적에 선택 표시")
    end)
    Check("턴 순서 6칸", function()
        UI.RefreshTurnOrder({
            { name = "준원", heroId = "junwon", spd = 12 },
            { name = "버그 슬라임", isEnemy = true },
            { name = "성민", heroId = "seongmin", state = "done" },
            { name = "종곤", heroId = "jonggon", spd = 9 },
            { name = "널 포인터", isEnemy = true },
            { name = "석원", heroId = "seokwon", state = "dead" },
        }, 1)
        Expect(Visible(W.Battle, "TurnOrderPanel"), "TurnOrderPanel 숨김")
        for q = 1, 6 do Expect(Visible(W.Battle, "TurnQueueTxt" .. q), "칸 " .. q .. " 숨김") end
        Expect(Visible(W.Battle, "TurnQueueActive1"), "현재 턴 표시 없음")
    end)
    Check("회피 격자 2D (중앙+왼쪽 위험)", function()
        UI.ShowDodgeGrid({ center = true, left = true }, false)
        Expect(Visible(W.Battle, "DodgeGridPanel"), "격자 숨김")
        Expect(Opacity(W.Battle, "DodgeCell_Up") == 0 and Opacity(W.Battle, "DodgeCell_Down") == 0, "2D인데 위/아래 칸이 보임")
        Expect(Opacity(W.Battle, "DodgeCell_Left") == 1, "왼쪽 칸 숨김")
    end)
    Check("판정 팝업 + 피해 숫자", function()
        UI.ShowJudgePopup("PERFECT", 2.5)
        UI.ShowDamageNumber("enemy", 1, 45, false, 2.5)
        UI.ShowDamageNumber("ally", 2, 24, false, 2.5)
        UI.ShowDamageNumber("ally", 3, 30, true, 2.5)
        Expect(Opacity(W.Battle, "JudgePopupText") == 1, "판정 팝업 숨김")
    end)
    Check("튜토리얼 (키)", function()
        UI.ShowTutorial("dodge_lr", 3.0)
        Expect(Visible(W.Notice, "TutorialPanel"), "튜토리얼 숨김")
    end)
    wait(PHASE_WAIT)
    Check("오버레이 자동 숨김", function()
        Expect(Opacity(W.Battle, "JudgePopupText") == 0, "판정 팝업이 남아 있음")
        Expect(Opacity(W.Battle, "DamageNum_Enemy1") == 0, "피해 숫자가 남아 있음")
        Expect(not Visible(W.Notice, "TutorialPanel"), "튜토리얼이 남아 있음")
    end)
    Status("2단계: Tier 1")

    -- 2) Tier 1
    Check("Tier 1 전환 (Evo 2)", function()
        SetStage(2)
        Expect(UI.GetUITier() == 1, "tier=" .. tostring(UI.GetUITier()))
    end)
    Check("회피 격자 3D (위+오른쪽 위험)", function()
        UI.ShowDodgeGrid({ "up", "right" }, true)
        Expect(Opacity(W.Battle, "DodgeCell_Up") == 1 and Opacity(W.Battle, "DodgeCell_Down") == 1, "3D인데 위/아래 칸 숨김")
    end)
    Check("진화 안내 배너 2", function()
        Expect(UI.ShowEvolutionNotice(2, 3.0) == true, "배너 데이터 없음")
        Expect(Visible(W.Notice, "NoticeBannerPanel"), "배너 숨김")
    end)
    Check("활 차징 2단계", function()
        UI.SetChildVisible(W.Battle, "TimingPanel", true)
        UI.RefreshArcherCharge(true, 2, 0.6)
        Expect(Opacity(W.Battle, "ChargeZone_2") == 1 and Opacity(W.Battle, "ChargeZone_1") == 0, "차징 칸 표시 오류")
    end)
    wait(PHASE_WAIT)
    Status("3단계: Tier 2")

    -- 3) Tier 2
    Check("Tier 2 전환 (Evo 5)", function()
        SetStage(5)
        Expect(UI.GetUITier() == 2, "tier=" .. tostring(UI.GetUITier()))
        Expect(Opacity(W.Battle, "TopLeftCrest") == 1, "Tier 2인데 장식 숨김")
    end)
    Check("보스 모드", function()
        UI.HideDodgeGrid()
        UI.SetEnemyMode(true)
        UI.SetChildText(W.Battle, "EnemyName", "수료 심사")
        Expect(not Visible(W.Battle, "MultiEnemyPanel"), "MultiEnemyPanel이 보임")
        Expect(Opacity(W.Battle, "BossBarFrame") == 1, "보스바 숨김")
    end)
    Check("합류 안내 배너", function()
        Expect(UI.ShowJoinNotice("seunghyun", 3.0) == true, "합류 데이터 없음")
    end)
    Check("바바리안 리듬 3/5", function()
        UI.RefreshArcherCharge(false)
        UI.RefreshBarbarianRhythm(true, 3, 5, 0.8)
        Expect(Opacity(W.Battle, "RhythmCountText") == 1, "리듬 텍스트 숨김")
    end)
    wait(PHASE_WAIT)
    Check("마법사 시퀀스", function()
        UI.SetChildVisible(W.Battle, "TimingPanel", false)
        UI.RefreshBarbarianRhythm(false)
        UI.SetChildVisible(W.Battle, "QtePanel", true)
        UI.RefreshMageSequence({ "W", "A", "S", "D", "W", "D", "A", "S", "W", "A" }, 4, 1.8, 3.0)
        UI.RefreshMageSequence({ "W" }, nil, 1.0, 3.0)   -- currentIdx 생략 시 에러 없어야 함
        UI.RefreshMageSequence({ "W", "A", "S", "D", "W", "D", "A", "S", "W", "A" }, 4, 1.8, 3.0)
    end)
    wait(PHASE_WAIT)
    UI.SetChildVisible(W.Battle, "QtePanel", false)
    Status("4단계: 연출/사운드")

    -- 4) 연출 / 사운드
    local target, defender = GetActorByName("TargetBox"), GetActorByName("DefenderBox")
    Check("오디오 게이트: Evo 2 무음", function()
        SetStage(2)
        Log("  GetAudioGate = " .. tostring(GetAudioGate()) .. " (페이드 중일 수 있음)")
    end)
    Check("효과음 전 키 재생", function()
        for key in pairs(FX.SFX) do FX.PlaySfx(key) end
        FX.PlaySfx("hit", { isBoss3Exception = true })   -- 보스 3 예외 경로 등록
    end)
    Check("BGM 액터 없음 경고만", function()
        FX.PlayBgm("battle")
        FX.StopBgm()
    end)
    Check("공격 판정 PERFECT 연출 (Evo 8, 파티클)", function()
        SetStage(8)
        FX.OnAttackJudge("PERFECT", defender, target)
    end)
    wait(1.0)
    Check("공격 판정 GOOD / MISS", function()
        FX.OnAttackJudge("GOOD", defender, target)
        FX.OnAttackJudge("MISS", defender, target)
    end)
    wait(1.0)
    Check("방어 판정 PARRY / DODGE", function()
        FX.OnDefenseJudge("PARRY", defender, target)
    end)
    wait(1.0)
    Check("방어 판정 DODGE", function()
        FX.OnDefenseJudge("DODGE", defender, target)
    end)
    wait(1.0)
    Check("슬로모 켜기/끄기", function()
        FX.SetAttackTimingSlowMo(true)
    end)
    wait(1.0)
    Check("슬로모 끄기 + Reset", function()
        FX.SetAttackTimingSlowMo(false)
        FX.Reset()
    end)
    wait(1.0)
    Check("카메라 원위치 복귀", function()
        local cam = S.Actors.BattleCamera
        local d = cam.Location - CamStart
        Expect(d:Length() < 0.01, string.format("카메라가 %.3f 밀려남", d:Length()))
    end)

    -- 5) 통합 창구 (A·B·C가 쓰는 방식 그대로: Present.* 한 줄 호출)
    Status("5단계: 통합 창구 jrpg_present")
    Check("진화 자동 연동 (Evo.SetStage만 호출)", function()
        Evo.SetStage(0)
        Evo.SetStage(1)   -- UI.SyncUIEvolution을 부르지 않아도 티어가 따라와야 한다 (단계 상승 = 배너)
        Expect(UI.GetUITier() == 1, "tier=" .. tostring(UI.GetUITier()))
        Expect(Visible(W.Notice, "NoticeBannerPanel"), "진화 안내 배너가 자동으로 안 뜸")
    end)
    wait(2.0)
    Check("OnBattleStart 잡몹전", function()
        S.Run.tutorialSeen = nil
        Present.OnBattleStart({ isBoss = false })
        Present.OnEnemiesChanged({ { name = "세그폴트", hp = 60, maxHp = 100, intent = "공격 준비" } }, 1)
        Expect(Visible(W.Battle, "MultiEnemyPanel"), "잡몹 패널 숨김")
        Expect(not Visible(W.Battle, "EnemySlot2"), "빈 슬롯이 보임")
    end)
    Check("OnAttackTimingStart: 공격 튜토리얼 1회", function()
        Present.OnAttackTimingStart()
        Expect(Visible(W.Notice, "TutorialPanel"), "공격 튜토리얼 안 뜸")
        Expect(Present.ShowTutorialOnce("attack") == false, "같은 튜토리얼이 두 번 뜸")
        Present.OnAttackTimingEnd()
    end)
    Check("OnAttackJudge: A의 기존 라벨 그대로", function()
        Expect(Present.OnAttackJudge("★ PERFECT!! (x1.5) ★", { attacker = defender, target = target, damage = 52 }) == "PERFECT", "PERFECT 변환")
        Expect(Opacity(W.Battle, "DamageNum_Enemy1") == 1, "피해 숫자 안 뜸")
    end)
    wait(1.5)
    Check("OnAttackJudge: GREAT -> GOOD", function()
        Expect(Present.OnAttackJudge("GREAT! (x1.25)", { attacker = defender, target = target }) == "GOOD", "GREAT 변환")
    end)
    wait(1.5)
    Check("OnEnemyAttackWarning (1단계 = 2D)", function()
        Present.OnEnemyAttackWarning({ "center", "right" })
        Expect(Visible(W.Battle, "DodgeGridPanel"), "회피 격자 안 뜸")
        Expect(Opacity(W.Battle, "DodgeCell_Up") == 0, "3D 전인데 위 칸이 보임")
    end)
    wait(2.0)
    Check("OnDefenseJudge PARRY", function()
        Present.OnDefenseJudge("PARRY", { defender = defender, attacker = target })
        Expect(not Visible(W.Battle, "DodgeGridPanel"), "회피 격자가 안 닫힘")
    end)
    wait(1.5)
    Check("OnDefenseJudge HIT + 피해 숫자", function()
        Present.OnDefenseJudge("HIT", { damage = 18, allySlot = 2 })
        Expect(Opacity(W.Battle, "DamageNum_Ally2") == 1, "아군 피해 숫자 안 뜸")
    end)
    Check("OnRhythmBeat 박자 플래시", function()
        UI.SetChildVisible(W.Battle, "TimingPanel", true)
        Present.OnRhythmBeat(2, 5)
        Expect(Opacity(W.Battle, "RhythmBeatFlash") == 1, "플래시 안 켜짐")
    end)
    wait(1.0)
    Check("박자 플래시 자동 감쇠", function()
        Expect(Opacity(W.Battle, "RhythmBeatFlash") < 0.5, "플래시가 안 줄어듦: " .. Opacity(W.Battle, "RhythmBeatFlash"))
        Present.OnRhythmEnd()
        UI.SetChildVisible(W.Battle, "TimingPanel", false)
    end)
    Check("OnHeroJoined", function()
        Present.OnHeroJoined("jeonghwan")
        Expect(Visible(W.Notice, "NoticeBannerPanel"), "합류 배너 안 뜸")
    end)
    wait(2.0)
    Check("OnBattleEnd 정리", function()
        Present.OnBattleEnd(true)
        Expect(not Visible(W.Notice, "TutorialPanel"), "튜토리얼이 남아 있음")
        Expect(Opacity(W.Battle, "DamageNum_Ally2") == 0, "피해 숫자가 남아 있음")
    end)

    -- 6) 스토리 (jrpg_text.lua의 STORY 표에 글만 넣으면 나오는지)
    Status("6단계: 스토리 자동 재생")
    local Text = require("jrpg_text")
    local prevState = S.State
    Text.STORY.battle_dtest = {
        { banner = "DTEST  |  스토리 1/2", speaker = "황성민 (회피 탱커)", line1 = "전투 시작 전 스토리 장면입니다.", line2 = "Space로 넘깁니다." },
        { banner = "DTEST  |  스토리 2/2", speaker = "고준원 (바바리안)", line1 = "끝나면 전투 화면으로 돌아갑니다.", line2 = "" },
    }
    Text.STORY.evolve_3 = {
        { banner = "DTEST  |  진화 스토리", speaker = "김종곤 (활 딜러)", line1 = "진화 3단계 직후 자동으로 나오는 장면입니다.", line2 = "" },
    }
    S.Run.storySeen, S.Run.storyQueue = nil, nil   -- 앞 단계의 진화로 쌓인 대기열 비우기
    S.State, S.InputLock, S.HelpOpen = "BATTLE", 0, false
    UI.ShowOnlyScreen(W.Battle, 15)
    Check("battle_<id>: OnBattleStart(storyKey)로 재생", function()
        Present.OnBattleStart({ isBoss = true, storyKey = "dtest" })
        Present.UpdateStory()
        Expect(S.State == "NPC_DIALOGUE", "상태=" .. tostring(S.State))
        Expect(UI.GetActiveScreen() == W.Dialogue, "대화창이 안 뜸")
    end)
    wait(2.0)
    Check("대사 2장 넘기면 전투로 복귀", function()
        UI.AdvanceDialogue()
        Expect(S.State == "NPC_DIALOGUE", "1장만에 끝남")
        UI.AdvanceDialogue()
        Expect(S.State == "BATTLE", "상태=" .. tostring(S.State))
        Expect(UI.GetActiveScreen() == W.Battle, "전투 화면으로 안 돌아옴")
    end)
    Check("같은 장면은 한 판에 한 번", function()
        Expect(Present.PlayStory("battle_dtest") == false, "두 번 재생됨")
        local called = false
        Expect(Present.PlayStory("no_such_key", function() called = true end) == false, "없는 키가 재생됨")
        Expect(called, "없는 키에서 onFinish가 안 불림")
    end)
    Check("evolve_<n>: Evo.SetStage만으로 자동 재생", function()
        Evo.SetStage(2)
        Evo.SetStage(3)
        S.InputLock = 0
        Present.UpdateStory()
        Expect(S.State == "NPC_DIALOGUE", "진화 스토리가 안 나옴 (상태=" .. tostring(S.State) .. ")")
    end)
    wait(2.0)
    Check("진화 스토리 끝나고 복귀", function()
        UI.AdvanceDialogue()
        Expect(S.State == "BATTLE", "상태=" .. tostring(S.State))
    end)
    Text.STORY.battle_dtest, Text.STORY.evolve_3 = nil, nil
    S.State = prevState

    Log(string.format("===== 끝: PASS %d / FAIL %d =====", Pass, Fail))
    -- 결과를 화면에 고정 표시 (실패가 있으면 앞의 2건을 함께)
    UI.ShowTutorial(string.format("[DTEST] 완료  PASS %d / FAIL %d", Pass, Fail), 0)
    pcall(function()
        UI.EnsureNoticeAttached()
        UI.SetChildText(W.Notice, "NoticeKicker", "DTEST RESULT")
        UI.SetChildText(W.Notice, "NoticeTitle", string.format("PASS %d / FAIL %d", Pass, Fail))
        UI.SetChildText(W.Notice, "NoticeSub", (#Failures > 0) and table.concat({ Failures[1], Failures[2] }, "  |  ") or "모든 항목 통과")
        UI.SetChildVisible(W.Notice, "NoticeBannerPanel", true)
    end)
    Running = false
end

function BeginPlay()
    local cam = GetActorByName("BattleCamera")
    S.Actors.BattleCamera = cam
    S.Actors.BattleVFX_Enemy = GetActorByName("BattleVFX_Enemy")
    S.Actors.BattleVFX_Hero = GetActorByName("BattleVFX_Hero")
    if cam then
        local tb = GetActorByName("TargetBox")
        if tb then
            local p = tb.Location
            local Util = require("jrpg_util")
            Util.AimCamera(cam, cam.Location, FVector(p.x - 1.0, p.y, p.z + 1.0))
        end
        SetViewTargetWithBlend(cam, 0.0, "EaseInOut", 2.0)
        CamStart = cam.Location
    end
    Log("카메라 시작 위치 = " .. (cam and string.format("%.3f, %.3f, %.3f", cam.Location.x, cam.Location.y, cam.Location.z) or "없음"))
    StartCoroutine(RunSuite)
end

function Tick(dt)
    Present.Tick(dt)   -- 실제 게임에서는 RefreshBattle/RefreshFieldHUD가 대신 부른다
    local r = IsInputKeyDown("R")
    if r and not PrevR and not Running then StartCoroutine(RunSuite) end
    PrevR = r
end
