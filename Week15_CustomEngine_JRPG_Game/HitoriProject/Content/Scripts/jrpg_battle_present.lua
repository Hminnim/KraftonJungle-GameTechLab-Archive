-- 전투 이벤트를 D의 연출 창구(jrpg_present)에 잇는다 (소유: A)
-- 판정 팝업, 피해 숫자, 회피 격자, 효과음, 히트스톱, 카메라 확대는 여기서만 부른다.
-- jrpg_battle은 규칙과 액터 위치만 다루고, 같은 연출을 따로 틀지 않는다.

local S       = require("jrpg_session")
local UI      = require("jrpg_ui")
local Present = require("jrpg_present")
local Text    = require("jrpg_text")
local Action  = require("jrpg_action")
local VFX     = require("jrpg_evo_vfx")
local Stage2D = require("jrpg_battle_2d_view")
local EnemyData = require("jrpg_data_enemy")

local M = {}

local Actors, Run = S.Actors, S.Run

local function HeroActor(slotIdx)
    return slotIdx and Actors["BattleHero_" .. slotIdx] or nil
end

local function EnemyActor(Battle, enemyIdx)
    local e = Battle.enemies and Battle.enemies[enemyIdx or 1]
    return e and e.actor or Actors.BattleEnemy
end

-- ============================================================================
-- 화면에 넘길 목록 만들기
-- ============================================================================
-- 턴 순서 대기열: 맨 위가 지금 턴, 그 아래가 이번 라운드에 남은 순서다.
-- 그 뒤는 다음 라운드부터 예측해서 칸(UI.TURN_QUEUE_SLOTS)이 찰 때까지 붙인다. 쓰러진 유닛은 뺀다.
-- 예측 라운드는 지금 속도로 정렬한다 (턴을 마친 유닛은 속도를 다시 계산해 다음 라운드 자리에 들어간다).
-- 정렬 규칙은 jrpg_battle의 BuildRoundTurnQueue와 같아야 한다 (SPD 내림차순, 동속은 아군 우선, 그다음 칸 번호).
local function QueueBefore(a, b)
    if a.spd ~= b.spd then return a.spd > b.spd end
    if a.isEnemy ~= b.isEnemy then return not a.isEnemy end
    return a.order < b.order
end

-- 적 초상화: ENEMY_DB의 portrait (텍스처 파일 이름 또는 경로). 없으면 이름 카드로 그린다.
local function EnemyPortrait(e)
    if e.portrait then return e.portrait end
    local tmpl = EnemyData.ENEMY_DB and EnemyData.ENEMY_DB[e.id]
    return tmpl and tmpl.portrait or nil
end

local function MakeEntry(unit, isEnemy, idx, spd)
    return {
        key      = isEnemy and ("E" .. idx) or ("A" .. idx .. ":" .. tostring(unit.id)),
        name     = unit.name,
        heroId   = (not isEnemy) and unit.id or nil,
        isEnemy  = isEnemy,
        portrait = isEnemy and EnemyPortrait(unit) or nil,
        spd      = spd,
        order    = idx,
    }
end

-- 다음 라운드 한 바퀴: 살아 있는 유닛 전부를 지금 속도로 정렬
local function PredictRound(Battle)
    local round = {}
    for i = 1, 3 do
        local m = Run.party[i]
        if m and m.hp > 0 then table.insert(round, MakeEntry(m, false, i, S.GetHeroEffectiveSpd(m))) end
    end
    for idx, e in ipairs(Battle.enemies or {}) do
        if e.hp > 0 then table.insert(round, MakeEntry(e, true, idx, e.spd or 10)) end
    end
    table.sort(round, QueueBefore)
    return round
end

local function TurnEntries(Battle)
    local slots = UI.TURN_QUEUE_SLOTS or 7
    local entries = {}
    local q = Battle.turnQueue or {}
    local cursor = Battle.turnCursor or 0
    local activeIdx = nil

    -- 1. 이번 라운드: 지금 턴(커서)과 아직 행동하지 않은 유닛, 라운드 시작 때 정한 순서 그대로
    for i = math.max(cursor, 1), #q do
        local e = q[i]
        local isEnemy = (e.side == "ENEMY")
        local idx = isEnemy and e.enemyIdx or e.slot
        local unit = isEnemy and Battle.enemies and Battle.enemies[idx] or (not isEnemy and Run.party[idx])
        if unit and unit.hp > 0 and (i == cursor or not unit.acted) and #entries < slots then
            table.insert(entries, MakeEntry(unit, isEnemy, idx, e.spd))
            if i == cursor then activeIdx = 1 end
        end
    end

    -- 2. 다음 라운드부터: 칸이 찰 때까지 같은 순서를 되풀이한다
    local round = PredictRound(Battle)
    while #round > 0 and #entries < slots do
        for _, en in ipairs(round) do
            if #entries >= slots then break end
            table.insert(entries, en)
        end
    end

    -- 커서가 0(전투 시작 연출)이거나 지금 턴 유닛이 쓰러졌으면 현재 턴 표시를 하지 않는다
    return entries, activeIdx
end

-- 턴 순서와 적 목록을 다시 그린다 (소리 없음)
function M.RefreshLists(Battle)
    UI.RefreshTurnOrder(TurnEntries(Battle))
    local list = {}
    for i, e in ipairs(Battle.enemies or {}) do
        list[i] = {
            name   = e.name,
            hp     = e.hp,
            maxHp  = e.maxHp,
            intent = (Battle.activeEnemyIdx == i) and "공격 중" or (e.acted and "행동 완료" or nil),
        }
    end
    Present.OnEnemiesChanged(list, Battle.selectedEnemyIdx)
end

-- ============================================================================
-- 회피 격자: 격자는 하나뿐이므로 아직 타격 시각이 지나지 않은 가장 빠른 타격만 보여 준다.
-- 다음 타격의 예고가 먼저 와도 앞 타격의 시각이 지난 뒤에 바꾼다 (늦은 입력은 그 뒤에도 앞 타격에 적용된다).
-- ============================================================================
local function WarningPrompt(seq, h)
    if h.element == "fire" then
        local keys = {}   -- 빨간 칸으로 가는 키는 빼고 알려 준다
        if not h.cells.LEFT then table.insert(keys, "A") end
        if not h.cells.RIGHT then table.insert(keys, "D") end
        if seq.allowVertical and not h.cells.UP then table.insert(keys, "W") end
        if seq.allowVertical and not h.cells.DOWN then table.insert(keys, "S") end
        return "화염: 회피만 가능 [" .. table.concat(keys, " / ") .. "]"
    elseif h.element == "electric" then
        return "전기: 쳐내기만 가능 [E]"
    end
end

-- 격자가 맞을 아군 쪽으로 다가가기 시작하는 시점 (타격까지 남은 ms). 짧을수록 막판에 확 다가간다 (UI-14)
local GRID_FOCUS_MS = 480.0
local GRID_HEAD_Z   = 2.4   -- 아군 발밑에서 격자를 띄울 높이 (m)

-- 한 명만 노리는 타격이면 그 아군 머리 위의 화면 좌표, 파티 전체 공격이면 nil (격자는 가운데에 남는다)
local function TargetScreenPos(seq, hit)
    local slots = (hit and hit.targetSlots) or seq.targetSlots
    if not ProjectWorldToScreen or not slots or #slots ~= 1 then return nil end
    local a = HeroActor(slots[1])
    if not (a and a:IsValid()) then return nil end
    local p = a.Location
    local x, y, ok = ProjectWorldToScreen(FVector(p.x, p.y, p.z + GRID_HEAD_Z))
    if not ok then return nil end
    return x, y
end

-- 적 턴 동안 매 프레임 부른다
function M.UpdateDodgeGrid(Battle)
    local seq = Battle.rtSeq
    if not seq or seq.finished then return end
    local nowMs = seq.clock:NowMs()
    for _, h in ipairs(seq.hits) do
        if not h.resolved and nowMs < h.timeMs then
            if h.warned and Battle.gridHitIdx ~= h.index then
                Battle.gridHitIdx = h.index
                Present.OnEnemyAttackWarning(h.cells, { is3D = seq.allowVertical, prompt = WarningPrompt(seq, h), hitElement = h.element })
            end
            if h.warned and Battle.gridHitIdx == h.index then
                local t = 1.0 - math.max(0.0, math.min(1.0, (h.timeMs - nowMs) / GRID_FOCUS_MS))
                local sx, sy = TargetScreenPos(seq, h)
                UI.SetDodgeGridFocus(sx, sy, t)
            end
            return
        end
    end
end

-- Present.OnDefenseJudge는 격자를 숨긴다. 이미 다음 타격을 보여 주던 중이면 소리 없이 되살린다.
local function RestoreDodgeGrid(Battle)
    local seq = Battle.rtSeq
    local h = seq and Battle.gridHitIdx and seq.hits[Battle.gridHitIdx]
    if h and not h.resolved then
        UI.ShowDodgeGrid(h.cells, seq.allowVertical, WarningPrompt(seq, h), h.element)
    end
end

-- ============================================================================
-- 첫 조우 튜토리얼: 새 기믹을 처음 만난 전투에서 한 번만 띄운다 (재도전과 다음 스테이지에서도 다시 띄우지 않는다)
-- ============================================================================
local TUTORIAL_SEC = 6.0   -- 전투 시작 연출(1.55초)이 끝난 뒤에도 읽을 시간이 남게 한다

local function ShowEncounterTutorial(id)
    if not Text.TUTORIAL_LINES[id] then
        print("[JRPG] jrpg_text의 TUTORIAL_LINES에 없는 tutorialId: " .. tostring(id))
        return
    end
    local key = "Tutorial.Seen." .. id
    if GetGameValue(key, 0) > 0 then return end
    SetGameValue(key, 1)
    Present.ShowTutorialOnce(id, TUTORIAL_SEC)
end

-- 새 게임을 시작할 때 부른다
function M.ResetTutorials()
    for id in pairs(Text.TUTORIAL_LINES) do SetGameValue("Tutorial.Seen." .. id, 0) end
end

-- ============================================================================
-- 전투 이벤트 (Docs/JRPG_Contract.md 3장)
-- ============================================================================
local Handlers = {}

Handlers["Battle.Started"] = function(p)
    Present.OnBattleStart({ isBoss = p.isBoss })
    -- 보스 바에는 한 마리만 나오므로, 부하가 함께 나오면 여러 적 패널을 쓴다
    if p.isBoss and p.enemyCount > 1 then UI.SetEnemyMode(false) end
    if p.tutorialId then ShowEncounterTutorial(p.tutorialId) end
end

Handlers["Battle.TurnStarted"] = function(p, Battle)
    Present.OnTurnOrderChanged(TurnEntries(Battle))
    -- P2 #12: 내 턴 시작 시 아군 파티 카드 선버스트
    if p and p.side == "ALLY" and p.slotIdx and UI.PlayPartySunburst then
        UI.PlayPartySunburst(p.slotIdx)
    end
end

-- P0 #3: AP 획득(+1 다이아 플로팅) / 소모(파티 카드 칸 흰색 점멸)
Handlers["Battle.ApChanged"] = function(p)
    if not (p and p.delta and p.delta ~= 0 and UI.PlayApFloat) then return end
    local slotIdx = p.slotIdx
    if not slotIdx and p.heroId then
        for i = 1, 3 do
            if Run.party[i] and Run.party[i].id == p.heroId then slotIdx = i; break end
        end
    end
    if slotIdx then
        UI.PlayApFloat(slotIdx, p.delta, p.prevAp or ((p.ap or 0) - p.delta), p.ap)
    end
end

-- 적중 연출은 실제로 맞는 순간에 M.AttackImpact가 튼다. 여기서는 판정만 알려 준다.
Handlers["Battle.AttackJudge"] = function(p, Battle)
    Present.OnAttackTimingEnd()
    -- 타이밍을 맞춘 판정이면 판정 자리에서 고리가 퍼진다 (다이아몬드가 닫히기 전에 위치를 읽는다)
    if p.offsetMs ~= nil then UI.PlayAttackBurst(p.grade, p.action == "SNIPE") end
    if p.offsetMs ~= nil then
        UI.PlayDiamondKeyPressOut(p.grade)
    else
        UI.HideDiamondTiming()
    end
    -- B2: PERFECT 연속 카운터 누적 / MISS 초기화
    if UI.RecordStreak then
        if p.grade == "PERFECT" then UI.RecordStreak(true, Battle and Battle.stats)
        elseif p.grade == "MISS" then UI.RecordStreak(false, Battle and Battle.stats) end
    end
    if p.grade == "MISS" then
        Present.OnAttackJudge("MISS")
    else
        UI.ShowJudgePopup(p.grade)
    end
end

-- B4: 적 공격 예고 시 타깃 아군 파티 카드 테두리 맥동 시작
Handlers["Battle.DodgeWarn"] = function(p)
    if p and p.targetSlots and UI.SetEnemyTargetSlots then
        UI.SetEnemyTargetSlots(p.targetSlots)
    end
end

-- 피해 숫자는 DamageApplied에서 띄우므로 damage를 넘기지 않는다
Handlers["Battle.DefenseJudge"] = function(p, Battle)
    -- B4: 판정이 끝나면 즉시 타깃 아군 표시 해제
    if UI.SetEnemyTargetSlots then UI.SetEnemyTargetSlots(nil) end
    -- B2: PARRY 연속 카운터 누적 / HIT(피격·회피 실패) 초기화
    if UI.RecordStreak then
        if p.result == "PARRY" then UI.RecordStreak(true, Battle and Battle.stats)
        elseif p.result == "HIT" then UI.RecordStreak(false, Battle and Battle.stats) end
    end
    -- B3: 아군 피격 시 화면 가장자리 빨간 플래시 (막기/쳐내기 성공 시 미표시)
    if p.result == "HIT" and UI.PlayEdgeHitFlash then
        UI.PlayEdgeHitFlash()
    end
    local totalHits = p.hitTotal or (Battle.rtSeq and Battle.rtSeq.hits and #Battle.rtSeq.hits) or 1
    local parryCount = (Battle.rtParryCount or 0) + ((p.result == "PARRY") and 1 or 0)
    local isFinalParry = (p.result == "PARRY") and (totalHits > 0) and ((p.hitIdx or 1) >= totalHits) and (parryCount >= totalHits)
    Present.OnDefenseJudge(p.result, {
        defender     = HeroActor(p.targetSlots[1]),
        attacker     = EnemyActor(Battle, Battle.activeEnemyIdx),
        parryCount   = parryCount,
        isFinalParry = isFinalParry,
    })
    RestoreDodgeGrid(Battle)
end

Handlers["Battle.Ended"] = function()
    if UI.SetEnemyTargetSlots then UI.SetEnemyTargetSlots(nil) end
    if UI.Combat09 then UI.Combat09.edgeFlashT = 0.0 end
    local okFx, FX = pcall(require, "jrpg_fx")
    if okFx and FX and FX.RestoreBgmDuck then FX.RestoreBgmDuck() end
end

local ELEM_TAG_LABELS = { ice = "얼음", electric = "전기", fire = "화염", holy = "신성" }
local ELEM_HAS_ICON   = { ice = true, electric = true, fire = true, holy = true }

Handlers["Battle.DamageApplied"] = function(p, Battle)
    if p.amount > 0 then
        local dmgOpts = nil
        if p.side == "ENEMY" and not p.isHeal then
            local src = p.source or ""
            local isPerf = (p.grade == "PERFECT")
            local allDead = false
            if p.isDead and Battle and Battle.enemies then
                allDead = true
                for _, en in ipairs(Battle.enemies) do
                    if (en.hp or 0) > 0 then allDead = false; break end
                end
            end
            local isHuge = p.isCounter or allDead
            -- B6: 큰 타격(카운터, 피니셔, huge 티어) 시 BGM 덕킹
            if isHuge then
                local okFx, FX = pcall(require, "jrpg_fx")
                if okFx and FX and FX.DuckBgm then FX.DuckBgm() end
            end
            local isBig = (not isHuge) and (isPerf or (src == "SKILL") or (src == "ICE_SPEAR") or (src == "LIGHTNING_STRIKE") or (src == "BERSERK_FIRST"))
            local tier = isHuge and "huge" or (isBig and "big" or "normal")
            local tag = p.isCounter and "카운터!" or (isPerf and "PERFECT") or (isBig and "강타!") or nil
            -- 속성 아이콘이 이미 숫자 옆에 표시되면 중복 텍스트 태그는 생략한다
            local status = (p.element and not ELEM_HAS_ICON[p.element]) and ELEM_TAG_LABELS[p.element] or nil
            dmgOpts = { tier = tier, tag = tag, status = status }
        end
        Present.OnDamage(p.side == "ALLY" and "ally" or "enemy", p.slotIdx, p.amount, p.isHeal, p.element, dmgOpts)
    end
end

function M.OnEvent(eventName, payload, Battle)
    local fn = Handlers[eventName]
    if fn then fn(payload, Battle) end
    Stage2D.OnEvent(eventName, payload, Battle)
end

function M.TickStage2D(dt, Battle)
    Stage2D.Tick(dt, Battle)
end

-- ============================================================================
-- 이벤트가 아닌 연출 시점
-- ============================================================================
M.AttackTimingStart = Present.OnAttackTimingStart

-- 공격이 실제로 맞는 순간 (PERFECT / GOOD)
function M.AttackImpact(Battle, grade, enemyIdx)
    Present.OnAttackJudge(grade, {
        attacker = HeroActor(Battle.activeSlot),
        target   = EnemyActor(Battle, enemyIdx),
    })
end

M.RhythmBeat = Present.OnRhythmBeat
M.RhythmEnd  = Present.OnRhythmEnd

-- ---------------------------------------------------------------- 타이밍 바 바늘
-- 색 구간의 한쪽 폭. 바늘이 움직이는 거리를 1로 본 값이고, JRPG_Battle.widget의 Anchors에서 계산했다.
-- 위젯의 TimingSlider, Timing*Zone, ChargeZone_* 크기를 바꾸면 여기도 바꾼다.
local ZONE_PERFECT, ZONE_GOOD = 0.070, 0.164
local ZONE_CHARGE = { 0.164, 0.098, 0.057, 0.033 }   -- ChargeZone_0 ~ 3

-- 판정 창의 경계에서 바늘 중심이 색 구간의 경계에 오도록 그린다. 구간 크기는 고정이고 판정 창(ms)은 바뀌기 때문이다.
--   stops: { { 창 한쪽 폭 ms, 구간 한쪽 폭 }, ... } 안쪽부터, 마지막은 바의 끝
local function DrawNeedle(offsetMs, stops)
    local absMs = math.abs(offsetMs)
    local prevMs, prevX, x = 0.0, 0.0, stops[#stops][2]
    for _, s in ipairs(stops) do
        if absMs <= s[1] then
            x = prevX + (s[2] - prevX) * (absMs - prevMs) / math.max(0.001, s[1] - prevMs)
            break
        end
        prevMs, prevX = s[1], s[2]
    end
    UI.SetChildSlider(UI.W.Battle, "TimingSlider", 0.5 + (offsetMs < 0 and -x or x))
end

-- 마름모 시계방향 링 매핑 (UI-10: 전 구간 100% 등속 이동)
--   왼쪽 위 빨간 변(0.76..0.99, 폭 0.23)이 [-outerMs .. +outerMs]에 대응하도록 단일 등속 기울기(0.115 / outerMs)를 적용한다.
--   -outerMs -> 0.76(왼쪽·빨간 구간 시작), 0ms -> 0.875(중앙 황금 PERFECT), +outerMs -> 0.99(위·끝)
local function DrawDiamond(offsetMs, outerMs, edgeMs, keyLabel, subText, slotIdx)
    local out = math.max(24.0, outerMs or 120.0)
    local p = 0.875 + (offsetMs / out) * 0.115
    if p < 0.0 then
        -- 시작점이 0.0보다 이전이면 한 바퀴 모듈로 대신 0.0에 대기하지 않도록 완만히 진입
        p = p % 1.0
    elseif p > 0.995 then
        p = 0.995
    end
    UI.RefreshDiamondTiming(true, p, keyLabel or "SPACE", subText or "", slotIdx)
end

-- 안쪽(노랑)과 바깥쪽(하늘) 두 구간: 공격의 PERFECT/GOOD, 적 턴의 쳐내기/회피
function M.NeedleTwoZones(offsetMs, innerMs, outerMs, edgeMs, showDiamond, keyLabel, subText, slotIdx)
    DrawNeedle(offsetMs, { { innerMs, ZONE_PERFECT }, { outerMs, ZONE_GOOD }, { edgeMs, 0.45 } })
    if showDiamond then
        DrawDiamond(offsetMs, outerMs, edgeMs, keyLabel, subText, slotIdx)
    end
end

function M.NeedleSnipe(offsetMs, halfMs, tierIdx, edgeMs, keyLabel, subText, slotIdx)
    DrawNeedle(offsetMs, { { halfMs, ZONE_CHARGE[tierIdx] or ZONE_CHARGE[1] }, { edgeMs, 0.45 } })
    DrawDiamond(offsetMs, halfMs, edgeMs, keyLabel or "SPACE", subText or "정밀사격", slotIdx)
end

-- 광폭 연타: 하늘색 구간 전체가 성공 창이다
function M.NeedleRhythm(offsetMs, halfMs, keyLabel, subText, slotIdx)
    DrawNeedle(offsetMs, { { halfMs, ZONE_GOOD }, { halfMs * 0.45 / ZONE_GOOD, 0.45 } })
    DrawDiamond(offsetMs, halfMs, halfMs * 3.4, keyLabel or "SPACE", subText or "광폭 연타", slotIdx)
end

-- 정밀사격 차징 중 궁수: 시위를 당긴 자세(Cast = StandingAimOverdraw) + 몸 주변 초록 기운 (UI-14)
local SnipeDraw = { actor = nil, aura = false }

local function StopSnipeAura()
    if SnipeDraw.aura then VFX.StopArcherChargeAura(SnipeDraw.actor) end
    SnipeDraw.aura = false
end

local function StopSnipeDraw()
    StopSnipeAura()
    if SnipeDraw.actor and SnipeDraw.actor:IsValid() then
        Action.PlayAction(SnipeDraw.actor, "Cast", { On = false })
    end
    SnipeDraw.actor = nil
end

local function StartSnipeDraw(actor)
    if not (actor and actor:IsValid()) or SnipeDraw.actor == actor then return end
    StopSnipeDraw()
    SnipeDraw.actor = actor
    Action.PlayAction(actor, "Cast", { On = true })
    VFX.StartArcherChargeAura(actor)
    SnipeDraw.aura = true
end

-- 정밀사격: 차징부터 조준이 끝날 때까지. tierIdx는 SKILL_CONFIG.snipe.tiers의 번호(1~4), slotIdx = 궁수 슬롯
function M.SnipeCharge(tierIdx, ratio, mult, slotIdx)
    -- 차징 게이지는 궁수 옆 도넛 링이 보여 준다 (타이밍 바는 조준 단계에서만)
    UI.SetChildVisible(UI.W.Battle, "TimingPanel", false)
    UI.HideDiamondTiming()
    local actor = HeroActor(slotIdx)
    UI.RefreshArcherCharge(true, tierIdx - 1, ratio, mult, actor)
    if (ratio or 0) > 0 then StartSnipeDraw(actor) end   -- 실제로 누르기 시작하면 시위를 당긴다
end

-- keepDraw: 손을 떼고 조준으로 넘어갈 때 true (링·오라만 끄고 당긴 자세는 사격까지 유지)
function M.SnipeEnd(keepDiamond, keepDraw)
    if not keepDiamond then
        UI.HideDiamondTiming()
    end
    UI.RefreshArcherCharge(false)
    if keepDraw then StopSnipeAura() else StopSnipeDraw() end
end

function M.MageSequence(Battle)
    local keys = {}
    for i, item in ipairs(Battle.qteSeq or {}) do keys[i] = item.label end
    UI.RefreshMageSequence(keys, Battle.qteIdx, Battle.qteTimer, Battle.qteDuration)
end

-- 입력 도중에 전투가 끊길 때 (디버그 승리)
function M.CancelInput()
    Present.OnAttackTimingEnd()
    Present.OnRhythmEnd()
    UI.HideDiamondTiming()
    UI.RefreshArcherCharge(false)
    StopSnipeDraw()
end

-- 전투 화면을 떠날 때. Battle.Ended에서 부르면 마지막 피해 숫자와 승리 화면이 바로 지워진다.
function M.Leave()
    Stage2D.Leave()
    Present.OnBattleEnd()
end

return M
