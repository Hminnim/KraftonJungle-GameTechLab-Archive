-- ============================================================================
-- jrpg_present.lua — 화면·연출·사운드 통합 창구 (소유: D)
-- ============================================================================
-- A·B·C는 이 모듈 하나만 require하고, 게임 이벤트가 일어난 자리에서 한 줄씩 부르면 된다.
-- 판정 팝업·피해 숫자·회피 격자·튜토리얼·효과음·히트스톱·카메라 확대를 여기서 알아서 묶어 처리한다.
--
--   local Present = require("jrpg_present")
--
-- 자동으로 되는 것 (호출할 필요 없음)
--   - 진화 단계가 바뀌면 UI 티어 전환 + 진화 안내 배너 + 효과음 (B의 Evo.OnChanged에 연결)
--   - 오버레이 타이머: 이미 매 프레임 불리는 UI.RefreshBattle / UI.RefreshFieldHUD가 대신 돌린다
--     (둘 다 안 불리는 화면에서도 돌리고 싶으면 Present.Tick(dt)를 부르면 된다. 같은 프레임 중복 호출은 무시)
--
-- 전투 (A: jrpg_battle.lua)
--   Present.OnBattleStart({ isBoss = true, storyKey = 적 id }) 전투 시작: 오버레이 초기화, 보스/잡몹 UI, BGM, battle_<id> 스토리
--   Present.OnBattleEnd(victory)                               전투 종료: 연출 해제, 필드 BGM
--   Present.OnEnemiesChanged(enemies, selectedIdx)             잡몹 슬롯 갱신 { {name, hp, maxHp, intent}, ... }
--   Present.OnTurnOrderChanged(entries, activeIdx)             턴 순서 7칸 { {key, name, heroId | isEnemy, portrait?, spd}, ... } (맨 위가 지금 턴)
--   Present.OnAttackTimingStart() / OnAttackTimingEnd()        공격 타이밍 바 열림/닫힘 (첫 공격 튜토리얼, 슬로모)
--   Present.OnAttackJudge(grade, opts)                         내 공격 판정
--       grade: "PERFECT" | "GOOD" | "MISS" (A의 기존 라벨 "★ PERFECT!! (x1.5) ★", "GREAT!" 등도 그대로 받는다)
--       opts : { attacker = 액터, target = 액터, damage = 숫자, enemySlot = 1~3 }
--   Present.OnEnemyAttackWarning(cells, opts)                  적 공격 예고: 회피 격자 + 예고음 + 회피 튜토리얼(1회)
--       cells: { center = true, left = true } 또는 { "center", "left" }
--       opts : { is3D = 생략 시 진화 3D 여부, prompt = 안내 문구 }
--   Present.OnDefenseJudge(result, opts)                       적 공격 결과
--       result: "DODGE" | "PARRY" | "HIT"
--       opts  : { defender = 액터, attacker = 액터, damage = 숫자, allySlot = 1~3 }
--   Present.OnInputLocked(payload)                             Battle.InputLocked 피드백 (경고음 + DodgePromptText)
--   Present.OnInputBlocked2D(payload)                          Battle.InputBlocked2D 피드백 (경고음 + DodgePromptText)
--   Present.OnBuffChanged(payload, opts)                       Battle.BuffChanged 피드백 (BattleBuffText + 버프 음향/VFX)
--   Present.OnBattleEvent(eventName, payload)                  Battle.Subscribe 직접 구독용 이벤트 라우터
--   Present.OnDamage(side, slot, value, isHeal)                판정과 무관한 피해/회복 숫자 ("ally" | "enemy")
--   Present.OnRhythmBeat(count, maxCount)                      바바리안 연타 한 박자 (박자 플래시 + 박자음)
--   Present.OnRhythmEnd()
--   (활 차징·마법사 시퀀스는 매 프레임 값이 바뀌므로 UI.RefreshArcherCharge / UI.RefreshMageSequence를 직접 부른다)
--
-- 진화 연출 (B: jrpg_evo_cutscene.lua)
--   Present.BeginEvolutionReveal(stageNum, opts)               시네마틱 시작: HUD 숨김 + 진화 배너/스토리 지연 옵션
--   Present.EndEvolutionReveal(opts)                           시네마틱 종료: HUD 복원 + 지연된 배너/스토리 방출
--   Present.IsEvolutionRevealActive()                          진화 시네마틱 진행 여부
--
-- 진행 (A·C)
--   Present.OnFieldEnter(stageId)                              필드 BGM + stage_<id> 스토리 (stageId 생략 가능)
--   Present.OnHiddenPathFound(titleOrMsg, detail, opts)        숨겨진 길 발견 토스트 + 발견음 + 선택 VFX
--   Present.OnHeroJoined(heroId)                               동료 합류 배너 ("seunghyun" | "jeonghwan")
--   Present.OnEnding()                                         엔딩 BGM
--   Present.ShowTutorialOnce(key)                              Text.TUTORIAL_LINES 키를 이번 판에 한 번만 표시
--
-- 스토리 (글은 jrpg_text.lua의 STORY 표에만 쓴다. 키 규칙은 그 파일 설명 참고)
--   자동: evolve_<n> (진화 직후), battle_<id> (OnBattleStart의 storyKey), join_<id> (OnHeroJoined),
--         stage_<id> (OnFieldEnter(stageId))
--   직접: Present.PlayStory(key, onFinish)   지금 바로 재생 (없거나 이미 봤으면 onFinish만 바로 부른다)
--         Present.QueueStory(key)            필드·전투 화면으로 돌아왔을 때 재생
--   대사 중엔 S.State가 "NPC_DIALOGUE"라 전투·필드 Tick이 멈추고, 끝나면 원래 상태·화면으로 돌아간다.
--
-- 설정
--   Present.EnableTimingSlowMo = false   공격 타이밍 슬로모. 엔진 히트스톱이 월드 시간(액터 Tick의 dt)을 늦추므로
--                                        A가 타이밍 바를 실시간 GetDeltaTime()으로 돌리게 바꾼 뒤에 true로 켠다.
-- ============================================================================

local S    = require("jrpg_session")
local UI   = require("jrpg_ui")
local FX   = require("jrpg_fx")
local Evo  = require("jrpg_evolution")
local Text = require("jrpg_text")

local P = {}

P.EnableTimingSlowMo = false

local Run = S.Run
local EvoUnsub = nil
local LastTickTime = -1.0
local RhythmFlash = 0.0
local RhythmActive = false
local RhythmCount, RhythmMax = 0, 5
-- 재생 대기 중인 스토리 키는 Run.storyQueue에 둔다 (A의 ResetRunState가 판마다 비운다)
local StoryPlaying = false
local EvoRevealActive = false
local EvoRevealOpts = {}
local PendingEvoNoticeStage = nil
local PendingEvoStoryKeys = {}
local LastBuffIds = {}
local RumbleTimer = 0.0
local RumbleLeft = 0.0
local RumbleRight = 0.0

-- 게임패드 진동 (실시간 초 단위, 히트스톱/슬로모에 영향받지 않음)
function P.PulseRumble(left, right, duration)
    if type(SetGamepadVibration) ~= "function" then return end
    if type(IsGamepadConnected) == "function" and not IsGamepadConnected() then return end
    local l = math.max(0.0, math.min(1.0, tonumber(left) or 0.0))
    local r = math.max(0.0, math.min(1.0, tonumber(right) or 0.0))
    local dur = math.max(0.02, tonumber(duration) or 0.12)
    if RumbleTimer > 0.0 then
        l = math.max(l, RumbleLeft)
        r = math.max(r, RumbleRight)
        dur = math.max(dur, RumbleTimer)
    end
    RumbleLeft, RumbleRight, RumbleTimer = l, r, dur
    SetGamepadVibration(l, r)
end

function P.StopRumble()
    if RumbleTimer > 0.0 or RumbleLeft > 0.0 or RumbleRight > 0.0 then
        RumbleTimer, RumbleLeft, RumbleRight = 0.0, 0.0, 0.0
        if type(SetGamepadVibration) == "function" then
            SetGamepadVibration(0.0, 0.0)
        end
    end
end

-- ---------------------------------------------------------------- 내부 도우미
local function NormalizeGrade(grade)
    local g = string.upper(tostring(grade or ""))
    if g:find("PERFECT") then return "PERFECT" end
    if g:find("GREAT") or g:find("GOOD") then return "GOOD" end
    return "MISS"
end

local function Is3D(opts)
    if opts and opts.is3D ~= nil then return opts.is3D end
    local ok, has = pcall(Evo.Has, "3D")
    return ok and has or false
end

-- 진화 단계 변경 → UI 티어 + 안내 배너 + 효과음 (위젯을 만들 때 한 번 연결, 중복 연결 안 함)
function P.AttachEvolution()
    if EvoUnsub then return end
    EvoUnsub = Evo.OnChanged(function(newStage, oldStage)
        UI.ApplyUIEvolution(newStage)
        if newStage > (oldStage or 0) then
            FX.PlaySfx("evolve")
            FX.PlayVfx("evolve", S.Actors.Player, { force = (newStage >= 8) })
            local storyKey = "evolve_" .. tostring(newStage)
            if EvoRevealActive then
                if EvoRevealOpts.deferNotice ~= false then
                    PendingEvoNoticeStage = newStage
                else
                    UI.ShowEvolutionNotice(newStage, 4.0)
                end
                if EvoRevealOpts.deferStory ~= false then
                    table.insert(PendingEvoStoryKeys, storyKey)
                else
                    P.QueueStory(storyKey)
                end
            else
                UI.ShowEvolutionNotice(newStage, 4.0)
                P.QueueStory(storyKey)
            end
        end
    end)
end

function P.DetachEvolution()
    if EvoUnsub then EvoUnsub() end
    EvoUnsub = nil
end

-- B(EVO-03) 진화 연출 시네마틱 진입/종료 훅: HUD 가림 방지 및 배너·스토리 타이밍 제어
-- opts: { hideHud = true, deferNotice = true, deferStory = true, playVfx = false, vfxTarget = actorOrPos }
function P.BeginEvolutionReveal(stageNum, opts)
    opts = opts or {}
    EvoRevealActive = true
    EvoRevealOpts = {
        hideHud     = (opts.hideHud ~= false),
        deferNotice = (opts.deferNotice ~= false),
        deferStory  = (opts.deferStory ~= false),
    }
    PendingEvoNoticeStage = nil
    PendingEvoStoryKeys = {}
    FX.SetAttackTimingSlowMo(false)
    UI.HideTutorial()
    if EvoRevealOpts.hideHud then
        UI.SetHudHidden(true)
    end
    if opts.playVfx then
        FX.PlayVfx("evolve", opts.vfxTarget or S.Actors.Player, { force = true })
    end
    return true
end

-- opts: { restoreHud = true, flushNotice = false, flushStory = true, noticeDuration = 4.0 }
function P.EndEvolutionReveal(opts)
    opts = opts or {}
    EvoRevealActive = false
    if opts.restoreHud ~= false then
        UI.SetHudHidden(false)
    end
    if opts.flushNotice == true and PendingEvoNoticeStage then
        UI.ShowEvolutionNotice(PendingEvoNoticeStage, opts.noticeDuration or 4.0)
    end
    if opts.flushStory ~= false then
        for _, key in ipairs(PendingEvoStoryKeys) do
            P.QueueStory(key)
        end
    end
    PendingEvoNoticeStage = nil
    PendingEvoStoryKeys = {}
    EvoRevealOpts = {}
    return true
end

function P.IsEvolutionRevealActive()
    return EvoRevealActive
end

-- 한 프레임에 한 번만 돈다 (RefreshBattle·RefreshFieldHUD·직접 호출이 겹쳐도 안전)
function P.Tick(dt)
    local now = GetTime()
    if now == LastTickTime then return end
    local realDt = (LastTickTime < 0) and (dt or 0.0) or math.min(0.1, now - LastTickTime)
    LastTickTime = now

    UI.TickBattleOverlays(realDt)
    UI.TickNotice(realDt)
    FX.Tick(realDt)

    if RumbleTimer > 0.0 then
        RumbleTimer = RumbleTimer - realDt
        if RumbleTimer <= 0.0 then
            P.StopRumble()
        end
    end

    if RhythmActive and RhythmFlash > 0 then
        RhythmFlash = math.max(0.0, RhythmFlash - realDt * 4.0)
        UI.RefreshBarbarianRhythm(true, RhythmCount, RhythmMax, RhythmFlash)
    end

    P.UpdateStory()
end

-- ---------------------------------------------------------------- 튜토리얼
function P.ShowTutorialOnce(key, duration)
    Run.tutorialSeen = Run.tutorialSeen or {}
    if Run.tutorialSeen[key] then return false end
    Run.tutorialSeen[key] = true
    UI.ShowTutorial(key, duration or 4.0)
    return true
end

-- ---------------------------------------------------------------- 스토리
local function StoryLines(key)
    local story = Text.STORY
    local lines = story and key and story[key]
    if type(lines) ~= "table" or #lines == 0 then return nil end
    return lines
end

local function StorySeen(key)
    Run.storySeen = Run.storySeen or {}
    return Run.storySeen[key] == true
end

-- 이 키의 장면이 있고 아직 안 봤으면 true
function P.HasStory(key)
    return StoryLines(key) ~= nil and not StorySeen(key)
end

-- 대사 전 상태·화면을 기억했다가 끝나면 그대로 돌려 놓는다
local function RestoreAfterStory(prevState, prevScreen, prevZ, onFinish)
    StoryPlaying = false
    if prevState == "FIELD" then
        local ok, Field = pcall(require, "jrpg_field")
        if ok and Field and Field.Enter then
            Field.Enter(false)
        else
            S.State = prevState
            UI.ShowOnlyScreen(prevScreen, prevZ)
        end
    else
        S.State = prevState
        UI.ShowOnlyScreen(prevScreen, prevZ)
        if prevState == "BATTLE" and S.Actors.BattleCamera and S.Actors.BattleCamera:IsValid() then
            SetViewTargetWithBlend(S.Actors.BattleCamera, 0.45, "EaseInOut", 2.0)
        end
    end
    S.InputLock = math.max(S.InputLock or 0, 0.25)   -- 대사를 넘긴 키가 공격·이동으로 새지 않게
    if onFinish then onFinish() end
end

function P.PlayStory(key, onFinish)
    local lines = StoryLines(key)
    if not lines or StorySeen(key) or StoryPlaying then
        if onFinish then onFinish() end
        return false
    end
    Run.storySeen[key] = true
    StoryPlaying = true
    local prevState = S.State
    local prevScreen, prevZ = UI.GetActiveScreen()
    FX.SetAttackTimingSlowMo(false)
    UI.HideTutorial()
    S.State = "NPC_DIALOGUE"   -- jrpg_main이 이 상태에서 Space/Enter를 대사 넘기기로 보낸다
    UI.StartDialogue(lines, false, function()
        RestoreAfterStory(prevState, prevScreen, prevZ, onFinish)
    end)
    return true
end

local function StoryQueue()
    Run.storyQueue = Run.storyQueue or {}
    return Run.storyQueue
end

function P.QueueStory(key)
    if not P.HasStory(key) then return false end
    local queue = StoryQueue()
    for _, k in ipairs(queue) do
        if k == key then return true end
    end
    table.insert(queue, key)
    return true
end

-- 필드·전투 화면에서 입력을 받을 수 있을 때 대기 중인 장면을 하나 꺼내 재생 (Tick이 부른다)
function P.UpdateStory()
    local queue = StoryQueue()
    if StoryPlaying or EvoRevealActive or #queue == 0 then return end
    if S.State ~= "FIELD" and S.State ~= "BATTLE" then return end
    if S.HelpOpen or (S.InputLock or 0) > 0 then return end
    P.PlayStory(table.remove(queue, 1))
end

function P.ClearStoryQueue()
    Run.storyQueue = {}
end

-- ---------------------------------------------------------------- 전투 흐름
function P.OnBattleStart(info)
    info = info or {}
    UI.ResetBattleOverlays()
    UI.SetEnemyMode(info.isBoss ~= false)
    RhythmActive, RhythmFlash = false, 0.0
    LastBuffIds = {}
    if not info.skipShatterSfx then FX.PlaySfx("battle_shatter") end
    FX.PlayBgm(info.isBoss and "boss" or "battle")
    if info.storyKey then P.QueueStory("battle_" .. tostring(info.storyKey)) end
end

function P.OnBattleEnd(victory)
    P.StopRumble()
    FX.SetAttackTimingSlowMo(false)
    FX.Reset()
    UI.ResetBattleOverlays()
    UI.HideTutorial()
    RhythmActive = false
    LastBuffIds = {}
    FX.PlayBgm("field")
end

function P.OnEnemiesChanged(enemies, selectedIdx)
    UI.RefreshMultiEnemies(enemies, selectedIdx)
end

function P.OnTurnOrderChanged(entries, activeIdx)
    UI.RefreshTurnOrder(entries, activeIdx)
    FX.PlaySfx("turn_change")
end

-- ---------------------------------------------------------------- 내 공격
function P.OnAttackTimingStart()
    P.ShowTutorialOnce("attack")
    if P.EnableTimingSlowMo then FX.SetAttackTimingSlowMo(true) end
end

function P.OnAttackTimingEnd()
    FX.SetAttackTimingSlowMo(false)
end

function P.OnAttackJudge(grade, opts)
    opts = opts or {}
    local g = NormalizeGrade(grade)
    FX.SetAttackTimingSlowMo(false)
    UI.ShowJudgePopup(g)
    FX.OnAttackJudge(g, opts.attacker, opts.target)
    if g == "PERFECT" then
        P.PulseRumble(0.85, 0.95, 0.22)
    elseif g == "GOOD" then
        P.PulseRumble(0.45, 0.55, 0.14)
    end
    if opts.damage and g ~= "MISS" then
        UI.ShowDamageNumber("enemy", opts.enemySlot or 1, opts.damage)
    end
    return g
end

-- ---------------------------------------------------------------- 적 공격
function P.OnEnemyAttackWarning(cells, opts)
    opts = opts or {}
    local is3D = Is3D(opts)
    UI.ShowDodgeGrid(cells, is3D, opts.prompt, opts.hitElement)   -- hitElement: 키 가이드용 (element는 예고 VFX용이라 따로 둔다)
    FX.PlaySfx("attack_cue")
    if opts.element == "fire" or opts.element == "electric" then
        FX.PlayVfx(opts.element, opts.attacker or S.Actors.BattleEnemy, { sourceActor = opts.attacker })
    end
    if not P.ShowTutorialOnce(is3D and "dodge_3d" or "dodge_lr") then
        P.ShowTutorialOnce("parry")   -- 회피 안내를 이미 봤으면 다음 예고에서 쳐내기 안내
    end
end

function P.OnDefenseJudge(result, opts)
    opts = opts or {}
    local r = string.upper(tostring(result or "HIT"))
    UI.HideDodgeGrid(true)   -- 연타 사이에는 격자만 끄고 좌측 하단 키 가이드는 남긴다
    if r == "DODGE" or r == "PARRY" then
        UI.ShowJudgePopup(r)
        UI.PlayDefenseBurst(r)   -- 타이밍 링 자리에서 퍼지며 사라지는 효과
        if r == "PARRY" and UI.ShowParryCallout then
            UI.ShowParryCallout(opts.defender, opts.attacker)
        end
        FX.OnDefenseJudge(r, opts.defender, opts.attacker, nil, {
            parryCount = opts.parryCount,
            isFinalParry = opts.isFinalParry,
        })
        if r == "PARRY" then
            P.PulseRumble(0.60, 0.90, 0.18)
        else
            P.PulseRumble(0.15, 0.30, 0.08)
        end
    else
        FX.PlaySfx("hit")
        FX.PlayVfx("hit", opts.defender, { sourceActor = opts.attacker })
        StartCameraShake(0.3)
        P.PulseRumble(0.95, 0.70, 0.28)
        if opts.damage then
            UI.ShowDamageNumber("ally", opts.allySlot or 1, opts.damage)
        end
    end
    return r
end

-- Battle.InputLocked 피드백 (payload: { lockMs, key, offsetMs, reason })
local INPUT_LOCK_MESSAGES = {
    wrong_dir        = "방향 오류",
    early            = "너무 빠른 입력",
    late             = "늦은 입력",
    element_fire     = "화염 공격은 회피만 가능",
    element_electric = "전기 공격은 쳐내기[E]만 가능",
    aoe_parry_only   = "전체 공격은 쳐내기[E]만 가능",
}

function P.OnInputLocked(payload)
    payload = payload or {}
    FX.PlaySfx("input_locked")
    local keyStr = tostring(payload.key or "?")
    local lockMs = math.floor(tonumber(payload.lockMs) or 0)
    local reasonStr = INPUT_LOCK_MESSAGES[payload.reason]
    local msg = reasonStr
        and string.format("오입력 [%s] - %s (%dms 잠금)", keyStr, reasonStr, lockMs)
        or  string.format("오입력 [%s] - %dms 입력 잠금", keyStr, lockMs)
    UI.ShowDodgePromptFeedback(msg, true)
    return msg
end

-- Battle.InputBlocked2D 피드백 (payload: { key })
function P.OnInputBlocked2D(payload)
    payload = payload or {}
    FX.PlaySfx("input_blocked2d")
    local keyStr = tostring(payload.key or "W/S")
    local msg = string.format("2D 구간: [%s] 상하 회피 잠김 - A/D 회피 또는 [E] 쳐내기", keyStr)
    UI.ShowDodgePromptFeedback(msg, true)
    return msg
end

-- Battle.BuffChanged 피드백 (payload: { buffs = { { id, turns, slotIdx? }, ... } })
function P.OnBuffChanged(payload, opts)
    local buffs = (payload and payload.buffs) or {}
    UI.RefreshBattleBuffs(buffs)

    local nextIds = {}
    local addedTarget = nil
    local addedCount, prevCount, curCount = 0, 0, 0
    for _ in pairs(LastBuffIds) do prevCount = prevCount + 1 end
    for _, b in ipairs(buffs) do
        if b.id and (b.turns or 0) > 0 then
            local sig = b.id .. ":" .. tostring(b.slotIdx or 0)
            nextIds[sig] = true
            curCount = curCount + 1
            if not LastBuffIds[sig] then
                addedCount = addedCount + 1
                if not addedTarget and b.slotIdx then
                    addedTarget = S.Actors["BattleHero_" .. tostring(b.slotIdx)]
                end
            end
        end
    end
    LastBuffIds = nextIds

    if addedCount > 0 then
        FX.PlaySfx("buff_apply")
        FX.PlayVfx("buff", (opts and opts.target) or addedTarget or S.Actors.BattleHero_1)
    elseif curCount < prevCount then
        FX.PlaySfx("buff_expire")
    end
    return curCount
end

-- Battle.Subscribe(Present.OnBattleEvent) 직접 구독용 라우터
function P.OnBattleEvent(eventName, payload)
    if eventName == "Battle.InputLocked" then
        return P.OnInputLocked(payload)
    elseif eventName == "Battle.InputBlocked2D" then
        return P.OnInputBlocked2D(payload)
    elseif eventName == "Battle.BuffChanged" then
        return P.OnBuffChanged(payload)
    end
end

function P.OnDamage(side, slot, value, isHeal, element, opts)
    UI.ShowDamageNumber(side, slot, value, isHeal, nil, element, opts)
    if isHeal then
        FX.PlaySfx("heal")
        local actor = (side == "ally") and S.Actors["BattleHero_" .. tostring(slot or 1)] or nil
        FX.PlayVfx("heal", actor)
    elseif tonumber(value) and tonumber(value) > 0 then
        if side == "ally" then
            P.PulseRumble(0.75, 0.55, 0.20)
        elseif side == "enemy" then
            P.PulseRumble(0.45, 0.55, 0.13)
        end
    end
end

-- ---------------------------------------------------------------- 직업 기술
function P.OnRhythmBeat(count, maxCount)
    RhythmActive = true
    RhythmCount, RhythmMax = count or 0, maxCount or 5
    RhythmFlash = 1.0
    UI.RefreshBarbarianRhythm(true, RhythmCount, RhythmMax, RhythmFlash)
    FX.PlaySfx("rhythm_beat", { pitch = 1.2 + 0.08 * RhythmCount })
    P.PulseRumble(0.35, 0.45, 0.07)
end

function P.OnRhythmEnd()
    RhythmActive = false
    UI.RefreshBarbarianRhythm(false)
end

-- ---------------------------------------------------------------- 진행
function P.OnFieldEnter(stageId)
    FX.PlayBgm("field")
    if stageId then P.QueueStory("stage_" .. tostring(stageId)) end
end

-- 숨겨진 길 발견 연출 (C 스테이지 기믹 연동)
function P.OnHiddenPathFound(titleOrMsg, detail, opts)
    opts = opts or {}
    local msg = UI.ShowHiddenPathToast(titleOrMsg, detail, opts.duration)
    FX.PlaySfx("hidden_path")
    if opts.vfxTarget or opts.playVfx then
        FX.PlayVfx("evolve", opts.vfxTarget or S.Actors.Player, { force = opts.forceVfx == true })
    end
    return msg
end

function P.OnHeroJoined(heroId)
    if UI.ShowJoinNotice(heroId, 4.0) then FX.PlaySfx("evolve", { pitch = 1.3 }) end
    if heroId then P.QueueStory("join_" .. tostring(heroId)) end
end

function P.OnEnding()
    FX.PlayBgm("ending")
end

return P
