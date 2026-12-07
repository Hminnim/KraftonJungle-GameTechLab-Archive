-- 전투 (소유: A): 다수 적(1~3), 아군+적 속도순 턴, 캐릭터별 AP, 실시간 연타 회피/쳐내기 판정, 파티 교체, 승패 처리

local S           = require("jrpg_session")
local Util        = require("jrpg_util")
local UI          = require("jrpg_ui")
local PartyData   = require("jrpg_data_party")
local EnemyData   = require("jrpg_data_enemy")
local BattleClock = require("jrpg_battle_clock")
local Judge       = require("jrpg_battle_judge")
local View        = require("jrpg_battle_present")
local BattleCam   = require("jrpg_battle_camera")   -- 카메라 샷은 B 모듈이 전투 틀 기준으로 계산
local Action      = require("jrpg_action")          -- B 동작 모듈 (약속 9: 진화 단계에 따라 트윈/애님 자동 선택)
local AnimSet     = require("jrpg_evo_animset")     -- 승리 모션이 끝났는지 (EVO-03)

-- 승리 후 필드 복귀까지: 최소 VictoryMinWait초(배너), 승리 모션이 끝날 때까지 기다리되 VictoryMaxWait초를 넘기지 않는다
local VictoryMinWait = 1.75
local VictoryMaxWait = 7.0
local FINISHER_HOLD_SEC = 0.25   -- P0 #4 보정: 처치 슬로모션 + 모션 종료 뒤 VICTORY 전환 전 추가 홀드 (총 1.1~1.3s 체감)
local VICTORY_INPUT_LOCK_SEC = 0.55 -- #19 A안: 결과 패널 표시 직후 [Space/클릭] 오입력 방지 최소 대기
local MELEE_APPROACH_SEC = 0.50     -- #23: 기본 공격·광폭 연타 근접 돌진 시간 통일 (약 7m)
local PREEMPTIVE_AP_FLOAT_STEP_SEC = 0.08 -- #22: 선제 타격 시작 시 아군 AP +1 플로팅 순차 간격
local ENEMY_DEATH_FREEZE_SEC = 0.12       -- B5: 적 사망 막타 시 피격 자세 유지 후 IsDead 전환 지연

local M = {}

-- 다른 모듈로 넘어가는 함수. jrpg_main.lua가 채운다.
--   EnterField(showWelcomeToast), EnterEndingCutscene(), EnterGameOver()
--   UnlockEvo(featureKey): 이긴 적의 unlockFeature를 얻는다. 필드로 돌아온 다음에 부른다
M.Flow = {}

local Actors, Run, W, SOUNDS = S.Actors, S.Run, UI.W, Util.SOUNDS
local SetChildText = UI.SetChildText
local SetChildVisible = UI.SetChildVisible
local SetChildSlider = UI.SetChildSlider
local SetTimingZoneVisual = UI.SetTimingZoneVisual
local ShowOnlyScreen = UI.ShowOnlyScreen
local ShowToast = UI.ShowToast
local GetHeroEffectiveAtk = S.GetHeroEffectiveAtk
local GetHeroEffectiveSpd = S.GetHeroEffectiveSpd
local ForEachAllHeroes = S.ForEachAllHeroes

-- B의 Action.PlayAction 래퍼 (애니메이션 해금 전에는 트윈, 해금 후에는 스켈레탈 애님 자동 선택)
local function PlayAction(actor, actionName, opts)
    if not (actor and actor:IsValid()) then return nil end
    return Action.PlayAction(actor, actionName, opts)
end

local function SetActionHome(actor)
    if actor and actor:IsValid() then Action.SetHome(actor) end
end

local function ResetAction(actor)
    if actor and actor:IsValid() then Action.Reset(actor) end
end

local BOOL_TO_ACTION = {
    DoAttack   = "Attack",
    DoSkill    = "Skill",
    DoShoot    = "Shoot",
    DoSupport  = "Support",
    DoHit      = "Hit",
    DoEvade    = "Dodge",
    DoLand     = "Land",
    IsCasting  = "Cast",
    IsGuarding = "Guard",
    IsRunning  = "Run",
    IsVictory  = "Victory",
}

local function SetBattleAnim(actor, boolName, val)
    if not (actor and actor:IsValid()) then return end
    if boolName == "IsDead" then
        PlayAction(actor, val and "Death" or "Revive")
        return
    end
    local act = BOOL_TO_ACTION[boolName]
    if act then
        if val then
            PlayAction(actor, act, { On = true })
        elseif boolName:sub(1, 2) == "Is" then
            PlayAction(actor, act, { On = false })
        end
    else
        Util.SetBattleAnim(actor, boolName, val)
    end
end

local Battle = {}                -- 이번 전투의 상태. M.Start가 새로 만든다
local Listeners = {}             -- 이벤트 구독자 (B/D 연동용)

-- 기획서 3.1 / 3.2: 진화 단계에 따른 오디오/파티클 게이팅 (보스 예외 포함)
local function GetCurrentBossException()
    if not Battle or not Battle.enemies then return nil end
    local e = Battle.enemies[Battle.activeEnemyIdx or 0] or Battle.enemies[1]
    return e and e.bossException or nil
end

local function HasBattleFeature(featureKey)
    return S.HasEvoFeature(featureKey, GetCurrentBossException())
end

local function SafePlaySound(path, vol, pitch)
    if not HasBattleFeature("audio") then return end
    Util.SafePlaySound(path, vol, pitch)
end

-- EVO-06: 프로토타입 2D 폭발(SubUV)은 끈다. 파티클 진화 뒤에는 jrpg_evo_battlevfx가 무기·속성별 이펙트를 튼다
-- (같은 순간에 2D 폭발이 겹쳐 새 이펙트를 덮었다). 호출부는 그대로 두고 여기서만 막는다.
local function SafePlayVFX(actor, pos, scale)
end

-- 시간 배율이 적용되지 않은 실제 시간 (히트스톱·슬로모 중에도 입력 판정은 그대로 흐른다)
local function RealDt(dt)
    local ok, rdt = pcall(function() return GetDeltaTime() end)
    if ok and type(rdt) == "number" and rdt > 0 then return math.min(rdt, 0.05) end
    return dt
end

local function HasTelegraph(hit, key)
    if not hit or not hit.telegraph then return false end
    for _, t in ipairs(hit.telegraph) do
        if t == key then return true end
    end
    return false
end

local AP_CFG    = PartyData.AP_CONFIG    or { start = 1, max = 5, perfectGain = 1, parryGain = 1 }
-- 판정 수치 원본은 jrpg_data_party.lua JUDGE_CONFIG 하나 (따로 적은 예비 수치가 어긋나 있어서 없앴다)
local JUDGE_CFG = PartyData.JUDGE_CONFIG or Judge.DEFAULT_CONFIG
local SKILL_CFG = PartyData.SKILL_CONFIG or {}

-- 적 턴의 바에서 바늘이 끝에서 중앙까지 오는 시간
local REALTIME_TRACK_HALF_MS = 560.0

-- ============================================================================
-- 이벤트 버스 (Docs/JRPG_Contract.md 규약)
-- ============================================================================
function M.Subscribe(fn)
    if type(fn) ~= "function" then return end
    for _, existing in ipairs(Listeners) do
        if existing == fn then return end
    end
    table.insert(Listeners, fn)
end

function M.Unsubscribe(fn)
    for i = #Listeners, 1, -1 do
        if Listeners[i] == fn then
            table.remove(Listeners, i)
        end
    end
end

local function Emit(eventName, payload)
    local okView, viewErr = pcall(View.OnEvent, eventName, payload, Battle)
    if not okView then print("[JRPG] 연출 실패: " .. eventName .. " / " .. tostring(viewErr)) end
    for _, fn in ipairs(Listeners) do
        local ok, err = pcall(fn, eventName, payload)
        if not ok then print("[JRPG] 이벤트 처리 실패: " .. eventName .. " / " .. tostring(err)) end
    end
end

function M.GetBattleState()
    return Battle
end

-- ============================================================================
-- 3D 전투 배치 & 카메라 상수
-- ============================================================================
local BASE_ARENA_CENTER = FVector(-0.50, -35.80, 0.0)
local BASE_SLOT_POSITIONS = {
    FVector(-3.40, -36.85, 0.0),  -- Slot 1: Center-left foreground
    FVector(-1.90, -40.30, 0.0),  -- Slot 2: Left flank midground
    FVector(-1.40, -32.60, 0.0),  -- Slot 3: Right flank midground
}
local BASE_SUMMON_POS = FVector(-0.55, -37.25, 0.0)
local BASE_ENEMY_POS  = FVector(1.20, -35.35, 0.0)
local BASE_ENEMY_FORMATION_POS = {
    [1] = {
        FVector(1.20, -35.35, 0.0),
    },
    [2] = {
        FVector(1.20, -36.55, 0.0),
        FVector(1.55, -34.15, 0.0),
    },
    [3] = {
        FVector(1.10, -37.15, 0.0),
        FVector(1.35, -35.35, 0.0),
        FVector(1.10, -33.55, 0.0),
    },
}

local SLOT_ACTORS = { "BattleHero_1", "BattleHero_2", "BattleHero_3" }
local SLOT_POSITIONS = {
    -- 확대 카메라에서 서로 가리지 않도록 좌우 간격을 넓히고 1번을 조금 뒤로 뺐다 (EVO-02)
    FVector(-3.40, -36.85, 0.0),
    FVector(-1.90, -40.30, 0.0),
    FVector(-1.40, -32.60, 0.0),
}
local SLOT_YAWS = { 19.0, 50.0, -31.0 }
local SUMMON_POS = FVector(-0.55, -37.25, 0.0)
local SUMMON_YAW = 32.0

local ENEMY_ACTORS = { "BattleEnemy", "BattleEnemy_2", "BattleEnemy_3" }
local BattleEnemyBasePos = FVector(1.20, -35.35, 0.0)
local BattleEnemyBaseYaw = 195.0

local ENEMY_FORMATION_POS = {
    [1] = { FVector(1.20, -35.35, 0.0) },
    [2] = { FVector(1.20, -36.55, 0.0), FVector(1.55, -34.15, 0.0) },
    [3] = { FVector(1.10, -37.15, 0.0), FVector(1.35, -35.35, 0.0), FVector(1.10, -33.55, 0.0) },
}

-- COMBAT-09: 아군·적 간격. 위 BASE 좌표(약 4.6m 간격)에서 아군은 뒤(-X)로, 적은 앞(+X)으로 민다 (합 4.6m → 약 2배)
--   대형(좌우 배치)은 그대로 두고 두 진영 사이만 벌린다. 아레나 크기·벽(jrpg_evo_arena.lua)도 이 간격에 맞춰 넓혔다
local BATTLE_SPACING = { heroBack = 2.3, enemyForward = 2.3 }

-- 이식형 3종 전투 아레나(EVO-09): 선택한 아레나 중심 좌표로 모든 전투 좌표를 평행 이동한다
local function ApplyBattleArenaCenter(centerPos)
    if not centerPos then return end
    local dx = centerPos.x - BASE_ARENA_CENTER.x
    local dy = centerPos.y - BASE_ARENA_CENTER.y
    local dz = centerPos.z - BASE_ARENA_CENTER.z
    local function Shift(v, ox) return FVector(v.x + dx + (ox or 0.0), v.y + dy, v.z + dz) end
    local hb, ef = -BATTLE_SPACING.heroBack, BATTLE_SPACING.enemyForward
    for i = 1, #BASE_SLOT_POSITIONS do SLOT_POSITIONS[i] = Shift(BASE_SLOT_POSITIONS[i], hb) end
    SUMMON_POS = Shift(BASE_SUMMON_POS, hb)
    BattleEnemyBasePos = Shift(BASE_ENEMY_POS, ef)
    for k, list in pairs(BASE_ENEMY_FORMATION_POS) do
        ENEMY_FORMATION_POS[k] = {}
        for i, v in ipairs(list) do ENEMY_FORMATION_POS[k][i] = Shift(v, ef) end
    end
end
ApplyBattleArenaCenter(BASE_ARENA_CENTER)   -- 아레나 모듈이 없어도 간격은 적용

-- ============================================================================
-- 기본 실시간 적 패턴 (EnemyData에 patterns 필드가 아직 없을 때 사용)
-- ============================================================================
local DEFAULT_PATTERNS = {
    tutorial = {
        {
            id = "tut_combo2",
            name = "훈련 2연타",
            targetRule = "random",
            warnLeadMs = 600,
            hits = {
                { timeMs = 950,  cells = "VERTICAL",   dmgMult = 0.85, telegraph = { "grid", "anim" }, element = "none" },
                { timeMs = 1750, cells = "HORIZONTAL", dmgMult = 1.00, telegraph = { "grid", "anim" }, element = "none" },
            },
        },
    },
    goblin = {
        {
            id = "goblin_slash2",
            name = "척후 2연 베기",
            targetRule = "random",
            warnLeadMs = 550,
            hits = {
                { timeMs = 850,  cells = "VERTICAL",   dmgMult = 0.75, telegraph = { "grid", "anim" }, element = "none" },
                { timeMs = 1500, cells = "HORIZONTAL", dmgMult = 0.90, telegraph = { "grid", "anim" }, element = "none" },
            },
        },
        {
            id = "goblin_flurry3",
            name = "난도질 3연타",
            targetRule = "random",
            warnLeadMs = 520,
            hits = {
                { timeMs = 800,  cells = "SINGLE",     dmgMult = 0.55, telegraph = { "grid", "anim" }, element = "none" },
                { timeMs = 1350, cells = "VERTICAL",   dmgMult = 0.65, telegraph = { "grid", "anim" }, element = "none" },
                { timeMs = 1950, cells = "ALL_CELLS",  dmgMult = 0.85, telegraph = { "grid", "anim" }, element = "none" },
            },
        },
    },
    knight = {
        {
            id = "knight_cleave2",
            name = "수문장 강타 2연",
            targetRule = "random",
            warnLeadMs = 550,
            hits = {
                { timeMs = 900,  cells = "HORIZONTAL", dmgMult = 0.90, telegraph = { "grid", "anim" }, element = "none" },
                { timeMs = 1600, cells = "ALL_CELLS",  dmgMult = 1.10, telegraph = { "grid", "anim" }, element = "none" },
            },
        },
        {
            id = "knight_cross3",
            name = "십자 참격 3연타",
            targetRule = "random",
            warnLeadMs = 520,
            hits = {
                { timeMs = 850,  cells = "VERTICAL",   dmgMult = 0.70, telegraph = { "grid", "anim" }, element = "none" },
                { timeMs = 1400, cells = "HORIZONTAL", dmgMult = 0.75, telegraph = { "grid", "anim" }, element = "none" },
                { timeMs = 1950, cells = "VERTICAL",   dmgMult = 0.95, telegraph = { "grid", "anim" }, element = "none" },
            },
        },
    },
    boss = {
        {
            id = "boss_abyss3",
            name = "심연의 3연참",
            targetRule = "random",
            warnLeadMs = 600,
            hits = {
                { timeMs = 950,  cells = "VERTICAL",   dmgMult = 0.75, telegraph = { "grid", "audio", "feint" }, element = "none" },
                { timeMs = 1650, cells = "HORIZONTAL", dmgMult = 0.85, telegraph = { "grid", "flash" },          element = "none" },
                { timeMs = 2350, cells = "ALL_CELLS",  dmgMult = 1.05, telegraph = { "grid", "shadow" },         element = "electric" },
            },
        },
    },
    boss_aoe = {
        id = "boss_meteor3",
        name = "심연 메테오 3연타 (전체)",
        targetRule = "all_allies",
        warnLeadMs = 600,
        hits = {
            { timeMs = 900,  cells = "ALL_CELLS", dmgMult = 0.75, telegraph = { "grid", "shadow" }, element = "electric" },
            { timeMs = 1500, cells = "ALL_CELLS", dmgMult = 0.85, telegraph = { "grid", "flash" },  element = "none" },
            { timeMs = 2100, cells = "ALL_CELLS", dmgMult = 1.05, telegraph = { "grid", "audio" },  element = "electric" },
        },
    },
}

local DEFAULT_ENEMY_SPD = {
    tutorial = 10,
    goblin   = 13,
    knight   = 12,
    boss     = 14,
}

-- ============================================================================
-- 헬퍼: 액터 / 타겟 / 다수 적 / 캐릭터별 AP / 속도순 턴 큐
-- ============================================================================
local function GetEnemyActor(enemy)
    if enemy and enemy.actor and enemy.actor:IsValid() then
        return enemy.actor
    end
    return Actors.BattleEnemy
end

local function GetEnemyPos(enemy)
    if enemy and enemy.basePos then return enemy.basePos end
    return BattleEnemyBasePos
end

local function GetSelectedEnemy()
    if not Battle.enemies then return nil end
    local e = Battle.enemies[Battle.selectedEnemyIdx or 1]
    if e and e.hp > 0 then return e end
    for idx, cand in ipairs(Battle.enemies) do
        if cand.hp > 0 then
            Battle.selectedEnemyIdx = idx
            Emit("Battle.TargetChanged", { enemyIdx = idx })
            return cand
        end
    end
    return Battle.enemies[1]
end

local function GetActiveEnemy()
    if not Battle.enemies then return nil end
    if Battle.activeEnemyIdx and Battle.enemies[Battle.activeEnemyIdx] then
        return Battle.enemies[Battle.activeEnemyIdx]
    end
    return GetSelectedEnemy()
end

-- jrpg_ui.lua 하위 호환용: Battle.enemy / Battle.enemyHp를 현재 대상/행동 적과 동기화
local function SyncPrimaryEnemyAlias(preferActive)
    local e = preferActive and GetActiveEnemy() or GetSelectedEnemy()
    if not e and Battle.enemies then e = Battle.enemies[1] end
    Battle.enemy = e
    Battle.enemyHp = e and e.hp or 0
end

local function GetAliveEnemies()
    local out = {}
    if not Battle.enemies then return out end
    for idx, e in ipairs(Battle.enemies) do
        if e.hp > 0 then table.insert(out, idx) end
    end
    return out
end

local function AreAllEnemiesDead()
    return #GetAliveEnemies() == 0
end

local function Dir2DToPos(fromPos, toPos)
    local target = toPos or BattleEnemyBasePos
    local dx = target.x - fromPos.x
    local dy = target.y - fromPos.y
    local len = math.sqrt(dx * dx + dy * dy)
    if len < 0.001 then return FVector(1, 0, 0) end
    return FVector(dx / len, dy / len, 0.0)
end

local function Dir2DToEnemy(fromPos, enemy)
    return Dir2DToPos(fromPos, GetEnemyPos(enemy or GetSelectedEnemy()))
end

local function SyncBattleSlotActorScale(slotIdx)
    local m = Run.party and Run.party[slotIdx]
    local actor = Actors[SLOT_ACTORS[slotIdx]]
    if not m or not actor or not actor:IsValid() then return end
    local s = 0.01 * m.scale
    pcall(function()
        actor:SetComponentRelativeScale("USkeletalMeshComponent", FVector(s, s, s))
    end)
    local g = actor:GetAnimGraph()
    if g then
        g:SetBool("IsDead", m.hp <= 0)
        g:SetBool("IsGuarding", false)
    end
end

local function GetSlotActor(slotIdx)
    return Actors[SLOT_ACTORS[slotIdx]]
end

local function GetActiveHero()
    return Run.party[Battle.activeSlot or 1]
end

local function GetAliveActiveSlots()
    local out = {}
    for i = 1, 3 do
        if Run.party[i] and Run.party[i].hp > 0 then table.insert(out, i) end
    end
    return out
end

local function HasAnyAliveReserve()
    for _, m in ipairs(Run.reserve) do
        if m.hp > 0 and S.IsHeroJoined(m) then return true end
    end
    return false
end

local function SyncActiveAP()
    local active = Run and Run.party and Battle and Run.party[Battle.activeSlot or 1] or nil
    local maxAp = (active and active.maxAp) or AP_CFG.max or 5
    Battle.maxAp = maxAp
    Battle.ap = (active and active.ap) or 0
end

local function AddHeroAP(hero, delta, reason)
    if not hero or not delta or delta == 0 then return 0 end
    local maxAp = hero.maxAp or AP_CFG.max or 5
    local prev = hero.ap or 0
    local nextAp = math.max(0, math.min(maxAp, prev + delta))
    hero.ap = nextAp
    hero.maxAp = maxAp
    SyncActiveAP()
    if nextAp ~= prev then
        local slotIdx = nil
        for i = 1, 3 do
            if Run and Run.party and Run.party[i] == hero then slotIdx = i; break end
        end
        Emit("Battle.ApChanged", {
            heroId = hero.id,
            slotIdx = slotIdx,
            prevAp = prev,
            ap = nextAp,
            maxAp = maxAp,
            delta = nextAp - prev,
            reason = reason or "UNKNOWN",
        })
    end
    return nextAp - prev
end

local function AddBattleAP(delta, reason, targetHero)
    local hero = targetHero or (Run and Run.party and Battle and Run.party[Battle.activeSlot or 1]) or nil
    if not hero then return 0 end
    return AddHeroAP(hero, delta, reason)
end

-- 지금 걸려 있는 효과 전체를 보낸다 (걸릴 때, 라운드가 지날 때, 풀릴 때)
local function EmitBuffChanged()
    local buffs = {}
    if (Battle.softSkillTurns or 0) > 0 then
        table.insert(buffs, { id = "soft_skill", turns = Battle.softSkillTurns })
    end
    if (Battle.tauntTurns or 0) > 0 and Battle.tauntSlot then
        table.insert(buffs, { id = "taunt", turns = Battle.tauntTurns, slotIdx = Battle.tauntSlot })
    end
    if Battle.paladinBuff then
        table.insert(buffs, { id = "paladin", turns = Battle.paladinBuff.turns, slotIdx = Battle.paladinBuff.slot })
    end
    if (Battle.enemyBlindTurns or 0) > 0 then
        table.insert(buffs, { id = "enemy_blind", turns = Battle.enemyBlindTurns })
    end
    Emit("Battle.BuffChanged", { buffs = buffs })
end

local function EmitBattleEnded(outcome)
    local base = Battle.statBase or {}
    Emit("Battle.Ended", {
        outcome = outcome,
        encounterId = Battle.encounterId,
        isBoss = Battle.isBoss,
        unlockEvo = (outcome == "VICTORY") and Battle.unlockEvo or nil,
        stats = {
            rounds = Battle.round,
            parry = (Run.parryCount or 0) - (base.parry or 0),
            dodge = (Run.dodgeCount or 0) - (base.dodge or 0),
            damageTaken = (Run.totalDamageTaken or 0) - (base.damageTaken or 0),
        },
    })
end

-- jrpg_ui.lua 하위 호환용 아군 슬롯 정렬
local function GetSortedTurnSlots()
    local slots = { 1, 2, 3 }
    table.sort(slots, function(a, b)
        local ma, mb = Run.party[a], Run.party[b]
        local sa = GetHeroEffectiveSpd(ma)
        local sb = GetHeroEffectiveSpd(mb)
        if sa ~= sb then return sa > sb end
        return a < b
    end)
    return slots
end

-- Step 5 핵심: 아군(1~3) + 적(1~3) 혼합 속도순 턴 큐 생성 (동속 시 아군 우선)
-- 한국어 주격 조사(이/가) 자동 판별 (UTF-8 마지막 한글 음절 받침 기준)
local function SubjectGa(name)
    local s = tostring(name or "")
    local n = #s
    if n >= 3 then
        local b1, b2, b3 = s:byte(n - 2, n)
        if b1 >= 0xE0 and b1 <= 0xEF and b2 >= 0x80 and b3 >= 0x80 then
            local cp = (b1 - 0xE0) * 4096 + (b2 - 0x80) * 64 + (b3 - 0x80)
            if cp >= 0xAC00 and cp <= 0xD7A3 then
                return ((cp - 0xAC00) % 28 ~= 0) and (s .. "이") or (s .. "가")
            end
        end
    end
    return s .. "가"
end

-- COMBAT-09 밸런스 보정: 캐릭터별 AP(2~9) 상향에 맞춰 적 체력 +25%
local ENEMY_HP_BALANCE_MULT = 1.25

local function BuildRoundTurnQueue()
    local q = {}
    for i = 1, 3 do
        local m = Run.party[i]
        if m and m.hp > 0 then
            table.insert(q, {
                side = "ALLY",
                slot = i,
                spd  = GetHeroEffectiveSpd(m),
                name = m.name,
            })
        end
    end
    for idx, e in ipairs(Battle.enemies or {}) do
        if e.hp > 0 then
            table.insert(q, {
                side     = "ENEMY",
                enemyIdx = idx,
                spd      = e.spd or 10,
                name     = e.name,
            })
        end
    end
    local preemptiveRound1 = (Battle.round == 1 and Battle.preemptive == true)
    table.sort(q, function(a, b)
        -- 선제 타격 1라운드: 아군 전원 무조건 선공 (아군 내부/적 내부는 SPD 내림차순)
        if preemptiveRound1 and a.side ~= b.side then return a.side == "ALLY" end
        if a.spd ~= b.spd then return a.spd > b.spd end
        if a.side ~= b.side then return a.side == "ALLY" end
        return (a.slot or a.enemyIdx or 0) < (b.slot or b.enemyIdx or 0)
    end)
    Battle.turnQueue = q
    Battle.turnCursor = 0
    return q
end

-- 다수 적 인스턴스 생성 (EnemyData.ENCOUNTER_DB가 있으면 우선 사용, 없으면 ENEMY_DB 기반 매핑)
local function MakeEnemyInstance(idx, tmpl, overrideName, overrideHpMult, overrideSpd, pos, actor)
    local maxHp = math.max(10, math.floor((tmpl.maxHp or 120) * (overrideHpMult or 1.0) * ENEMY_HP_BALANCE_MULT + 0.5))
    local hasOwnPatterns = tmpl.patterns ~= nil and #tmpl.patterns > 0
    local patterns = hasOwnPatterns and tmpl.patterns or DEFAULT_PATTERNS[tmpl.id] or DEFAULT_PATTERNS.goblin
    local isBoss = tmpl.isBoss or tmpl.kind == "boss" or tmpl.kind == "final_boss"
    return {
        idx       = idx,
        id        = tmpl.id or "goblin",
        name      = overrideName or tmpl.name or "적",
        hp        = maxHp,
        maxHp     = maxHp,
        atk       = tmpl.atk or 18,
        spd       = overrideSpd or tmpl.spd or DEFAULT_ENEMY_SPD[tmpl.id] or 11,
        scale         = tmpl.scale or 1.0,
        isBoss        = isBoss,
        -- 프로토타입 보스의 2페이즈와 전체 메테오는 자기 패턴이 없는 보스에게만 쓴다
        usesPrototypePhase = isBoss and not hasOwnPatterns,
        -- kind가 없는 프로토타입 보스는 최종 보스로 본다
        isFinalBoss = tmpl.kind == "final_boss" or (isBoss and tmpl.kind == nil),
        unlockFeature = tmpl.unlockFeature,
        bossException = tmpl.bossException,
        actorName     = tmpl.actorName,
        acted     = false,
        patternIdx = 0,
        patterns  = patterns,
        patternSelect = tmpl.patternSelect or "cycle",
        signatureEvery = tmpl.signatureEvery or 3,   -- weighted: 대표기(signature)가 최소 N턴마다 한 번
        sinceSignature = 0,
        basePos   = pos or BattleEnemyBasePos,
        actor     = actor,
    }
end

local function BuildEncounterEnemies(encounterId)
    local specs = {}
    local encounter = EnemyData.ENCOUNTER_DB and EnemyData.ENCOUNTER_DB[encounterId]
    if encounter then
        for _, eid in ipairs(encounter.enemies or {}) do
            local t = EnemyData.ENEMY_DB[eid]
            if t then
                table.insert(specs, { tmpl = t })
            else
                print(string.format("[JRPG] 조우 '%s'의 적 '%s'가 ENEMY_DB에 없습니다", encounterId, tostring(eid)))
            end
        end
    end
    if #specs == 0 then
        -- 모르는 id는 1스테이지 잡몹으로 대신한다 (STAGE-03에서 프로토타입 goblin 적이 빠졌다)
        local base = EnemyData.ENEMY_DB[encounterId] or EnemyData.ENEMY_DB.goblin or EnemyData.ENEMY_DB.s1_mob_wire
        if not base then
            print(string.format("[JRPG] 조우 '%s'에 쓸 적 데이터가 없습니다", tostring(encounterId)))
            base = { id = "unknown", name = "적" }
        end
        if encounterId == "goblin" then
            table.insert(specs, { tmpl = base, name = "정글 고블린 A", hpMult = 0.65, spd = 13 })
            table.insert(specs, { tmpl = base, name = "정글 고블린 B", hpMult = 0.65, spd = 11 })
        elseif encounterId == "knight" then
            local gob = EnemyData.ENEMY_DB.goblin or base
            table.insert(specs, { tmpl = base, name = "어둠의 수문장 기사", hpMult = 0.85, spd = 12 })
            table.insert(specs, { tmpl = gob,  name = "고블린 호위병",     hpMult = 0.65, spd = 14 })
        else
            table.insert(specs, { tmpl = base })
        end
    end

    local count = math.max(1, math.min(3, #specs))
    local positions = ENEMY_FORMATION_POS[count] or ENEMY_FORMATION_POS[1]
    -- 같은 적이 둘 이상이면 이름 뒤에 A/B/C를 붙여 대상을 구분한다
    local sameCount, sameSeen = {}, {}
    for i = 1, count do
        local id = specs[i].tmpl.id or "?"
        sameCount[id] = (sameCount[id] or 0) + 1
    end
    local list = {}
    for i = 1, count do
        local sp = specs[i]
        local id = sp.tmpl.id or "?"
        if not sp.name and sameCount[id] > 1 then
            sameSeen[id] = (sameSeen[id] or 0) + 1
            sp.name = (sp.tmpl.name or "적") .. " " .. string.char(64 + sameSeen[id])
        end
        local actor = Actors[ENEMY_ACTORS[i]]
        local e = MakeEnemyInstance(i, sp.tmpl, sp.name, sp.hpMult, sp.spd, positions[i], actor)
        table.insert(list, e)
    end
    return list
end

-- weighted: 패턴의 weight 비율로 뽑는다. signature = true인 패턴(그 보스의 가장 센 기술)은
-- signatureEvery턴(기본 3) 동안 한 번도 안 나왔으면 그 턴에 반드시 나온다.
-- 기본 공격(basic = true 또는 id에 "basic")이 아닌 패턴은 두 턴 연속으로 나오지 않는다
local function IsBasicPattern(p)
    return p.basic == true or (type(p.id) == "string" and p.id:find("basic", 1, true) ~= nil)
end

local function PickWeighted(e, list)
    local sig = nil
    for _, p in ipairs(list) do
        if p.signature then sig = p; break end
    end
    e.sinceSignature = (e.sinceSignature or 0) + 1
    local pick = nil
    if sig and e.sinceSignature >= (e.signatureEvery or 3) and sig ~= e.lastPattern then
        pick = sig
    else
        -- 직전 패턴이 기본 공격이 아니면 이번 추첨에서 뺀다 (남은 패턴의 비율대로 다시 나눈다)
        local candidates = {}
        for _, p in ipairs(list) do
            if not (p == e.lastPattern and not IsBasicPattern(p)) then table.insert(candidates, p) end
        end
        if #candidates == 0 then candidates = list end
        local total = 0
        for _, p in ipairs(candidates) do total = total + (p.weight or 1) end
        local r = math.random() * total
        for _, p in ipairs(candidates) do
            r = r - (p.weight or 1)
            if r <= 0 then pick = p; break end
        end
        pick = pick or candidates[#candidates]
    end
    if pick == sig then e.sinceSignature = 0 end
    e.lastPattern = pick
    return pick
end

-- 패턴 선택: "cycle"(순서대로, 기본) | "random" | "weighted"(비율 + 대표기 보정) | "hp_phase"(HP 비율이 hpMin 초과 hpMax 이하인 패턴만 순서대로)
local function PickPattern(e)
    local list = e.patterns
    if e.patternSelect == "weighted" then
        return PickWeighted(e, list)
    end
    if e.patternSelect == "random" then
        return list[math.random(1, #list)]
    end
    if e.patternSelect == "hp_phase" then
        local ratio = e.hp / math.max(1, e.maxHp)
        local usable = {}
        for _, p in ipairs(list) do
            if ratio > (p.hpMin or 0.0) and ratio <= (p.hpMax or 1.0) then table.insert(usable, p) end
        end
        if #usable > 0 then list = usable end
    end
    e.patternIdx = ((e.patternIdx or 0) % #list) + 1
    return list[e.patternIdx]
end

-- 대상 규칙: "random"(기본) | "lowest_hp" | "all_allies" | "seq_allies". 도발은 파티 전체/순차 공격에는 듣지 않는다.
local function PickTargetSlots(pattern, alive)
    if pattern.targetRule == "all_allies" or pattern.targetRule == "seq_allies" then return alive end
    if Battle.tauntTurns and Battle.tauntTurns > 0 and Battle.tauntSlot then
        local tm = Run.party[Battle.tauntSlot]
        if tm and tm.hp > 0 then return { Battle.tauntSlot } end
    end
    if pattern.targetRule == "lowest_hp" then
        local best = alive[1]
        for _, slot in ipairs(alive) do
            if Run.party[slot].hp < Run.party[best].hp then best = slot end
        end
        return { best }
    end
    return { alive[math.random(1, #alive)] }
end

local function SyncEnemyActorsVisual()
    for i = 1, 3 do
        local actor = Actors[ENEMY_ACTORS[i]]
        local e = Battle.enemies and Battle.enemies[i]
        if actor and actor:IsValid() then
            if e then
                ResetAction(actor)
                actor.Location = e.basePos
                actor.Rotation = FRotator(0, BattleEnemyBaseYaw, 0)
                local s = 0.01 * (e.scale or 1.0)
                pcall(function()
                    actor:SetComponentRelativeScale("USkeletalMeshComponent", FVector(s, s, s))
                end)
                SetActionHome(actor)
                SetBattleAnim(actor, "IsDead", e.hp <= 0)
                SetBattleAnim(actor, "IsVictory", false)
                SetBattleAnim(actor, "IsGuarding", false)
            else
                -- 미사용 적 슬롯은 화면 아래로 치움
                actor.Location = FVector(0, -36, -30.0)
            end
        end
    end
end

-- 보스 예외 (기획서 3.2): 보스는 플레이어가 아직 얻지 못한 기능을 자기 액터에만 켠 채로 싸운다
local function ApplyBossExceptions()
    if not S.EvoBridge.SetBossExceptions then return end
    local list = {}
    for _, e in ipairs(Battle.enemies) do
        if e.bossException then
            table.insert(list, { actor = e.actor, feature = e.bossException })
            if e.bossException == "particle" then   -- 적의 이펙트는 따로 있는 액터가 띄운다
                table.insert(list, { actor = Actors.BattleVFX_Enemy, feature = "particle" })
            end
        end
    end
    S.EvoBridge.SetBossExceptions(list)
end

local function SyncSummonActorVisual()
    local sActor = Actors.BattleSummon
    if not sActor or not sActor:IsValid() then return end
    if Battle.summonTurns and Battle.summonTurns > 0 then
        sActor.Location = SUMMON_POS
        sActor.Rotation = FRotator(0, SUMMON_YAW, 0)
        SetBattleAnim(sActor, "IsDead", false)
    else
        sActor.Location = FVector(SUMMON_POS.x, SUMMON_POS.y, -30.0)
    end
end

-- 턴 마커 액터의 보이는 컴포넌트를 모두 끈다 (위치를 화면 밖으로 빼지 않고 숨김)
local function HideTurnMarkerVisual(marker)
    if not (marker and marker:IsValid()) then return end
    for _, name in ipairs(marker:GetComponentNames()) do
        local comp = marker:GetComponent(name)
        if comp and comp:IsValid() then pcall(function() if comp.Visible then comp.Visible = false end end) end
    end
end

local function PositionBattleTurnMarker(isEnemyTurn, hideMarker)
    local marker = Actors.BattleTurnMarker
    local light = Actors.BattleTurnLight
    local targetPos

    for i = 1, 3 do
        local m = Run.party[i]
        local a = GetSlotActor(i)
        if a and a:IsValid() then
            local stepFwd = (not hideMarker and not isEnemyTurn and i == Battle.activeSlot and m and m.hp > 0) and 0.55 or 0.0
            local dir = Dir2DToEnemy(SLOT_POSITIONS[i])
            a.Location = SLOT_POSITIONS[i] + FVector(dir.x * stepFwd, dir.y * stepFwd, 0.0)
            a.Rotation = FRotator(0, SLOT_YAWS[i] or 0.0, 0)
        end
    end
    SyncSummonActorVisual()

    if hideMarker then
        if marker and marker:IsValid() then marker.Location = FVector(0, -36, -20.0) end
        if light and light:IsValid() then light.Location = BattleEnemyBasePos + FVector(-1.2, 0.0, 3.6) end
        return
    end

    if isEnemyTurn then
        local ae = GetActiveEnemy()
        local ePos = GetEnemyPos(ae)
        targetPos = ePos + FVector(0, 0, (ae and ae.isBoss) and 3.8 or 2.8)
    else
        local slot = Battle.activeSlot or 1
        local base = SLOT_POSITIONS[slot]
        local dir = Dir2DToEnemy(base)
        targetPos = base + FVector(dir.x * 0.55, dir.y * 0.55, 2.75)
    end

    -- 카메라 숄더뷰/확대로 현재 턴 캐릭터가 명확히 보이므로 머리 위 노란 회전 큐브 마커는 숨긴다
    if marker and marker:IsValid() then
        marker.Location = targetPos
        HideTurnMarkerVisual(marker)
    end
    if light and light:IsValid() then light.Location = targetPos + FVector(0, 0, 0.5) end
end

-- ============================================================================
-- UI 갱신
-- ============================================================================
local function RefreshBattleUI()
    SyncActiveAP()
    local isEnemyTurn = (Battle.subState == "PRE_ENEMY" or Battle.subState == "ENEMY_APPROACH"
        or Battle.subState == "ENEMY_REALTIME" or Battle.subState == "PARRY_COUNTER_SEQ"
        or Battle.subState == "ENEMY_CHARGE" or Battle.subState == "BOSS_PHASE2")
    SyncPrimaryEnemyAlias(isEnemyTurn)

    -- UI.RefreshBattle은 프로토타입의 적 턴 상태 이름만 알아본다
    local shown = setmetatable({ subState = isEnemyTurn and "ENEMY_ACTION" or Battle.subState }, { __index = Battle })
    UI.RefreshBattle(shown, GetActiveHero(), GetSortedTurnSlots())
    View.RefreshLists(Battle)

    -- 걸린 효과 전체 (UI.RefreshBattle은 강화 대상과 적 실명을 표시하지 않는다)
    local buffs = {}
    if (Battle.softSkillTurns or 0) > 0 then
        table.insert(buffs, string.format("[소프트 스킬] 판정 창 ×1.3 (%d라운드)", Battle.softSkillTurns))
    end
    local tm = (Battle.tauntTurns or 0) > 0 and Run.party[Battle.tauntSlot or 0]
    if tm and tm.hp > 0 then
        table.insert(buffs, string.format("[도발] %s 집중 (%d라운드)", tm.name, Battle.tauntTurns))
    end
    local pm = Battle.paladinBuff and Run.party[Battle.paladinBuff.slot]
    if pm and pm.hp > 0 then
        table.insert(buffs, string.format("[강화] %s (%d라운드)", pm.name, Battle.paladinBuff.turns))
    end
    if (Battle.enemyBlindTurns or 0) > 0 then
        table.insert(buffs, string.format("[적 실명] 회피·쳐내기 ×1.2 (%d라운드)", Battle.enemyBlindTurns))
    end
    local showBuffs = Battle.subState ~= "INTRO" and #buffs > 0
    if showBuffs then SetChildText(W.Battle, "BattleBuffText", table.concat(buffs, "   |   ")) end
    SetChildVisible(W.Battle, "BattleBuffText", showBuffs)
end

local function RefreshQteUI()
    UI.RefreshQte(Battle, GetActiveHero())
    View.MageSequence(Battle)

    -- 마법사 주문 캐스팅: 앞 키를 입력하면 뒤 키들이 앞으로 당겨져 오는 큐(컨베이어) 표시
    local seq = Battle.qteSeq
    if seq and #seq > 0 then
        local idx = Battle.qteIdx or 1
        local remainAll = {}
        local remainFront = {}
        for i = idx, #seq do
            local lbl = seq[i].label or seq[i].key
            local token = (i == idx) and ("▶[" .. lbl .. "]") or lbl
            table.insert(remainAll, token)
            if #remainFront < 6 then
                table.insert(remainFront, token)
            end
        end
        if #remainAll == 0 then
            SetChildText(W.Battle, "QteKeyText", "★ 영창 완료! ★")
            SetChildText(W.Battle, "QteSeqText", "★ 10/10 완료! ★")
        else
            SetChildText(W.Battle, "QteKeyText", table.concat(remainFront, "  "))
            SetChildText(W.Battle, "QteSeqText", table.concat(remainAll, "  "))
        end
    end
end

local function SetBattleBanner(txt, duration)
    if txt and txt ~= "" then
        SetChildText(W.Battle, "BattleBanner", txt)
        SetChildVisible(W.Battle, "BannerPanel", true)
        Battle.bannerTimer = duration or 1.4
    else
        SetChildVisible(W.Battle, "BannerPanel", false)
        Battle.bannerTimer = 0
    end
end

-- P1 #8: 화면 정중앙 대형 금색 붓 스플래시 ("선제 타격!", "카운터!", "VICTORY!!")
local function SetBattleSplash(txt, duration)
    if UI.ShowSplash and txt and txt ~= "" then
        UI.ShowSplash(txt, duration or 0.90)
    else
        SetBattleBanner(txt, duration)
    end
end

-- ============================================================================
-- 타겟 선택 (다수 적)
-- ============================================================================
function M.SelectTarget(enemyIdx)
    if S.State ~= "BATTLE" or not Battle.enemies then return end
    local e = Battle.enemies[enemyIdx]
    if not e or e.hp <= 0 then return end
    if Battle.selectedEnemyIdx == enemyIdx then return end
    Battle.selectedEnemyIdx = enemyIdx
    SyncPrimaryEnemyAlias(false)
    SafePlaySound(SOUNDS.step, 0.35, 1.35)
    Emit("Battle.TargetChanged", { enemyIdx = enemyIdx })
    -- P1 #6 / #14: SKILL_TARGET은 적 정면 TargetFocus, PLAYER_CHOICE / SKILL_MENU는 AimAt
    if Battle.subState == "SKILL_TARGET" then
        BattleCam.TargetFocus(GetEnemyActor(e))
    elseif Battle.subState == "PLAYER_CHOICE" or Battle.subState == "SKILL_MENU" then
        BattleCam.AimAt(GetSlotActor(Battle.activeSlot), GetEnemyActor(e))
    end
    if Battle.subState == "SKILL_TARGET" and Battle.pendingSkillTarget and UI.RefreshSkillTargetPanel then
        UI.RefreshSkillTargetPanel(true, Battle.pendingSkillTarget.name, Battle.pendingSkillTarget.desc, e.name)
    end
    RefreshBattleUI()
end

function M.CycleTarget(delta)
    if S.State ~= "BATTLE" or not Battle.enemies or #Battle.enemies <= 1 then return end
    local n = #Battle.enemies
    local cur = Battle.selectedEnemyIdx or 1
    for step = 1, n do
        local cand = ((cur - 1 + step * (delta >= 0 and 1 or -1)) % n) + 1
        if Battle.enemies[cand] and Battle.enemies[cand].hp > 0 then
            M.SelectTarget(cand)
            return
        end
    end
end

-- ============================================================================
-- 턴 전환 & 라운드 관리
-- ============================================================================
local BeginPlayerChoice, BeginEnemyTurn, AdvanceTurn, StartNewRound, CheckPostDamageFlow

BeginPlayerChoice = function(showCutIn)
    Battle.subState = "PLAYER_CHOICE"
    Battle.activeEnemyIdx = nil
    Battle.usedPaladinExtraAttack = false
    GetSelectedEnemy() -- 생존한 적 자동 보정
    local active = GetActiveHero()
    if active then
        active.guarding = false
        SetBattleAnim(GetSlotActor(Battle.activeSlot), "IsGuarding", false)
        SetBattleAnim(GetSlotActor(Battle.activeSlot), "IsCasting", false)
        SetBattleAnim(GetSlotActor(Battle.activeSlot), "IsRunning", false)
    end
    SetChildVisible(W.Battle, "CommandPanel", true)
    SetChildVisible(W.Battle, "TimingPanel", false)
    UI.HideDiamondTiming()
    SetChildVisible(W.Battle, "QtePanel", false)
    SetChildVisible(W.Battle, "SwapPanel", false)
    UI.HideDodgeGrid()
    PositionBattleTurnMarker(false, false)
    BattleCam.Shot("Choice", GetSlotActor(Battle.activeSlot))
    -- 자기 턴 확대 때 준비 동작 한 번 (같은 턴에 메뉴로 돌아온 경우는 다시 틀지 않는다)
    local readyKey = tostring(Run.totalTurns or 0) .. ":" .. tostring(Battle.activeSlot)
    if active and active.hp > 0 and Battle.lastReadyKey ~= readyKey then
        Battle.lastReadyKey = readyKey
        SetBattleAnim(GetSlotActor(Battle.activeSlot), "DoReady", true)
    end
    if showCutIn and active then
        if Battle.preemptive and not Battle.preemptiveBannerShown then
            Battle.preemptiveBannerShown = true
            SetBattleSplash("선제 타격!", 1.15)
            SetBattleBanner("아군 전원 AP +1 · 1라운드 선공", 1.55)
            -- #22 (영상 00:06): 선제 타격 시작 시 살아 있는 아군 각각에 AP +1 플로팅 연출만 0.08s 간격으로 재생
            if UI.PlayApFloat then
                local aliveSlots = {}
                for i = 1, 3 do
                    local m = Run.party[i]
                    if m and m.hp > 0 then table.insert(aliveSlots, i) end
                end
                if StartCoroutine and #aliveSlots > 0 then
                    StartCoroutine(function()
                        for idx, slot in ipairs(aliveSlots) do
                            if S.State ~= "BATTLE" then return end
                            if idx > 1 then
                                local t = 0.0
                                while t < PREEMPTIVE_AP_FLOAT_STEP_SEC do
                                    t = t + RealDt(0.016)
                                    wait_frame()
                                end
                            end
                            if S.State == "BATTLE" then
                                UI.PlayApFloat(slot, 1)
                            end
                        end
                    end)
                else
                    for _, slot in ipairs(aliveSlots) do
                        UI.PlayApFloat(slot, 1)
                    end
                end
            end
        else
            SetBattleBanner(active.name .. "의 턴", 0.85)
        end
    end
    Emit("Battle.TurnStarted", {
        side = "ALLY",
        slotIdx = Battle.activeSlot,
        actorId = active and active.id,
        turnQueue = Battle.turnQueue,
        round = Battle.round,
    })
    RefreshBattleUI()
end

AdvanceTurn = function()
    if AreAllEnemiesDead() then
        CheckPostDamageFlow(false)
        return
    end
    local q = Battle.turnQueue or {}
    local idx = (Battle.turnCursor or 0) + 1
    while idx <= #q do
        local entry = q[idx]
        if entry.side == "ALLY" then
            local m = Run.party[entry.slot]
            if m and m.hp > 0 and not m.acted then
                Battle.turnCursor = idx
                Battle.activeSlot = entry.slot
                SyncActiveAP()
                -- 자기 턴이 올 때마다 AP +1 (AdvanceTurn에서 턴을 넘겨받을 때만, 메뉴 취소로 돌아오는 경우 제외)
                AddHeroAP(m, AP_CFG.turnStartGain or 1, "TURN_START")
                local targetHint = (#(Battle.enemies or {}) > 1) and " | [←/→/Tab] 대상 전환" or ""
                Battle.log1 = string.format("다음 턴: %s! (AP %d/%d)%s",
                    m.display, m.ap or 0, m.maxAp or 5, targetHint)
                Battle.log2 = string.format("고유 스킬: %s (%s · AP %d)", m.skillName, m.skillDesc, m.apCost or 2)
                BeginPlayerChoice(true)
                return
            end
        elseif entry.side == "ENEMY" then
            local e = Battle.enemies and Battle.enemies[entry.enemyIdx]
            if e and e.hp > 0 and not e.acted then
                Battle.turnCursor = idx
                Battle.activeEnemyIdx = entry.enemyIdx
                Battle.subState = "PRE_ENEMY"
                Battle.stateTimer = 0.55
                SetChildVisible(W.Battle, "CommandPanel", false)
                PositionBattleTurnMarker(true, false)
                SetBattleBanner("적의 턴 :  " .. e.name, 0.75)
                Emit("Battle.TurnStarted", {
                    side = "ENEMY",
                    slotIdx = entry.enemyIdx,
                    actorId = e.id,
                    turnQueue = q,
                    round = Battle.round,
                })
                RefreshBattleUI()
                return
            end
        end
        idx = idx + 1
    end

    -- 이번 라운드 모든 생존 유닛이 행동 완료 -> 다음 라운드 시작
    StartNewRound()
end

StartNewRound = function()
    Battle.round = (Battle.round or 1) + 1
    local hadBuff = (Battle.softSkillTurns or 0) > 0 or (Battle.tauntTurns or 0) > 0
        or Battle.paladinBuff ~= nil or (Battle.enemyBlindTurns or 0) > 0
    if Battle.softSkillTurns and Battle.softSkillTurns > 0 then
        Battle.softSkillTurns = Battle.softSkillTurns - 1
    end
    if Battle.tauntTurns and Battle.tauntTurns > 0 then
        Battle.tauntTurns = Battle.tauntTurns - 1
        if Battle.tauntTurns <= 0 then Battle.tauntSlot = nil end
    end
    if Battle.summonTurns and Battle.summonTurns > 0 then
        Battle.summonTurns = Battle.summonTurns - 1
        if Battle.summonTurns <= 0 then
            Battle.summonPower = 0
            SyncSummonActorVisual()
        end
    end
    if Battle.paladinBuff and Battle.paladinBuff.turns > 0 then
        Battle.paladinBuff.turns = Battle.paladinBuff.turns - 1
        if Battle.paladinBuff.turns <= 0 then Battle.paladinBuff = nil end
    end
    if Battle.enemyBlindTurns and Battle.enemyBlindTurns > 0 then
        Battle.enemyBlindTurns = Battle.enemyBlindTurns - 1
    end
    if hadBuff then EmitBuffChanged() end

    for i = 1, 3 do
        local m = Run.party[i]
        m.acted = false
        m.guarding = false
        SetBattleAnim(GetSlotActor(i), "IsGuarding", false)
    end
    for _, e in ipairs(Battle.enemies or {}) do
        e.acted = false
    end

    BuildRoundTurnQueue()
    Battle.log1 = string.format("ROUND %d 시작! (아군+적 속도순 턴)", Battle.round)
    Battle.log2 = string.format("AP: %d / %d", Battle.ap or 0, Battle.maxAp or 5)
    AdvanceTurn()
end

-- ============================================================================
-- 파티원 교체 (전투 중 교체는 턴 1회 소모, 개인 버프 해제)
-- ============================================================================
local function OpenReserveSwapMenu()
    if S.State ~= "BATTLE" or Battle.subState ~= "PLAYER_CHOICE" or S.HelpOpen then return end
    Battle.subState = "SWAP_MENU"
    S.InputLock = 0.16
    SetChildVisible(W.Battle, "CommandPanel", false)
    SetChildVisible(W.Battle, "SwapPanel", true)
    UI.RefreshSwapPanel(GetActiveHero())
    -- 미합류 직업은 교체 목록에서 숨김
    for r = 1, 3 do
        local res = Run.reserve[r]
        local joined = res and S.IsHeroJoined(res) or false
        SetChildVisible(W.Battle, "BtnSwapReserve" .. r, joined)
        if not joined then
            SetChildText(W.Battle, "SwapResName" .. r, string.format("[%d] (미합류)", r))
            SetChildText(W.Battle, "SwapResSkill" .. r, "아직 합류하지 않은 동료")
        end
    end
    SafePlaySound(SOUNDS.step, 0.4, 1.2)
end

function M.CloseReserveSwapMenu()
    if S.State ~= "BATTLE" or Battle.subState ~= "SWAP_MENU" then return end
    Battle.subState = "PLAYER_CHOICE"
    S.InputLock = 0.16
    SetChildVisible(W.Battle, "SwapPanel", false)
    SetChildVisible(W.Battle, "CommandPanel", true)
    SafePlaySound(SOUNDS.step, 0.35, 0.9)
end

function M.ConfirmReserveSwap(reserveIdx)
    if S.State ~= "BATTLE" or Battle.subState ~= "SWAP_MENU" or S.HelpOpen then return end
    local incoming = Run.reserve[reserveIdx]
    if not incoming or not S.IsHeroJoined(incoming) then
        SetBattleBanner("아직 합류하지 않은 동료입니다!", 1.0)
        SafePlaySound(SOUNDS.step, 0.35, 0.7)
        return
    end
    if incoming.hp <= 0 then
        SetBattleBanner(incoming.display .. "는 전투불능 상태라 출전할 수 없습니다!", 1.1)
        SafePlaySound(SOUNDS.step, 0.35, 0.7)
        return
    end

    local slotIdx = Battle.activeSlot
    local outgoing = Run.party[slotIdx]
    outgoing.guarding = false

    Battle.swapSlot = slotIdx
    Battle.swapReserveIdx = reserveIdx
    Battle.swapOutgoing = outgoing
    Battle.swapIncoming = incoming
    Battle.subState = "SWAP_OUT"
    Battle.swapDur = 0.40
    Battle.stateTimer = Battle.swapDur
    S.InputLock = 0.25

    SetChildVisible(W.Battle, "SwapPanel", false)
    SetChildVisible(W.Battle, "CommandPanel", false)

    local heroActor = GetSlotActor(slotIdx)
    if heroActor and heroActor:IsValid() then
        heroActor.Rotation = FRotator(0, (SLOT_YAWS[slotIdx] or 0.0) + 180.0, 0)
        SetBattleAnim(heroActor, "IsGuarding", false)
        SetBattleAnim(heroActor, "IsRunning", true)
    end
    SafePlayVFX(Actors.BattleVFX_Hero, SLOT_POSITIONS[slotIdx] + FVector(0, 0, 1.0), 1.3)
    SafePlaySound(SOUNDS.step, 0.7, 1.1)
    Battle.log1 = string.format("[%s] 전장 이탈 중... → 신규 [%s] 투입 준비!", outgoing.display, incoming.display)
    Battle.log2 = "파티원 교체 진행 중 (이번 턴 소모)"
    SetBattleBanner(string.format("%s 퇴장  →  %s 투입!", outgoing.name, incoming.name), 1.2)
    RefreshBattleUI()
end

-- ============================================================================
-- 데미지 적용 / 승패 / 보스 페이즈2 / 수호령 협동타
-- ============================================================================
local function ResolveDamageElement(sourceLabel, heroOverride)
    if sourceLabel == "LIGHTNING_STRIKE" then return "electric" end
    if sourceLabel == "ICE_SPEAR" then return "ice" end
    local hero = heroOverride or GetActiveHero()
    local hid = hero and hero.id or nil
    if hid == "seokwon" then return "fire" end
    if hid == "seunghyun" then return "holy" end
    return nil
end

local GRADED_DAMAGE_SOURCES = {
    ATTACK = true, SKILL = true, ICE_SPEAR = true, LIGHTNING_STRIKE = true, BERSERK_FIRST = true,
}

local function ApplyDamageToEnemy(enemy, dmg, sourceLabel, heroOverride, grade)
    if not enemy or enemy.hp <= 0 then return 0 end
    local beforeHp = enemy.hp
    local dealt = math.max(1, math.floor(dmg))
    enemy.hp = math.max(0, enemy.hp - dealt)
    if Battle and Battle.stats then
        local effectiveDealt = math.min(dealt, beforeHp)
        Battle.stats.dealt = (Battle.stats.dealt or 0) + effectiveDealt
        if effectiveDealt > (Battle.stats.maxHit or 0) then Battle.stats.maxHit = effectiveDealt end
    end
    local validGrade = (sourceLabel and GRADED_DAMAGE_SOURCES[sourceLabel]) and grade or nil
    Emit("Battle.DamageApplied", {
        side = "ENEMY",
        slotIdx = enemy.idx,
        amount = dealt,
        isHeal = false,
        isCounter = (sourceLabel == "PARRY_COUNTER"),
        isDead = (enemy.hp <= 0),
        source = sourceLabel,
        element = ResolveDamageElement(sourceLabel, heroOverride),
        grade = validGrade,
    })
    if enemy.hp <= 0 then
        local eActor = GetEnemyActor(enemy)
        -- B5: 막타 순간 피격 자세를 ENEMY_DEATH_FREEZE_SEC(0.12s) 유지한 뒤 IsDead 전환
        SetBattleAnim(eActor, "DoHit", true)
        if StartCoroutine and ENEMY_DEATH_FREEZE_SEC > 0 and eActor and eActor:IsValid() then
            StartCoroutine(function()
                local t = 0.0
                while t < ENEMY_DEATH_FREEZE_SEC do
                    t = t + RealDt(0.016)
                    wait_frame()
                end
                if eActor:IsValid() and enemy.hp <= 0 then
                    SetBattleAnim(eActor, "IsDead", true)
                end
            end)
        else
            SetBattleAnim(eActor, "IsDead", true)
        end
        SafePlayVFX(Actors.BattleVFX_Enemy, GetEnemyPos(enemy) + FVector(0, 0, 1.5), 2.2)
        -- 선택된 적이 쓰러졌으면 살아있는 다음 적으로 자동 타겟 전환
        if Battle.selectedEnemyIdx == enemy.idx then
            GetSelectedEnemy()
        end
    else
        SetBattleAnim(GetEnemyActor(enemy), "DoHit", true)
    end
    return dealt
end

CheckPostDamageFlow = function(allowSummonFollowup)
    if AreAllEnemiesDead() then
        -- P0 #4 (영상 01:56~02:01): 마지막 적 처치 시 FINISHER_HOLD_SEC(0.25s) 추가 홀드 후 VictoryShot으로 전환
        if not Battle.finisherDone then
            Battle.finisherDone = true
            Battle.subState = "FINISHER_HOLD"
            Battle.stateTimer = FINISHER_HOLD_SEC
            SetChildVisible(W.Battle, "CommandPanel", false)
            SetChildVisible(W.Battle, "TimingPanel", false)
            UI.HideDodgeGrid()
            if UI.RefreshSkillTargetPanel then UI.RefreshSkillTargetPanel(false) end
            return
        end
        Battle.subState = "VICTORY"
        Battle.stateTimer = VICTORY_INPUT_LOCK_SEC   -- [Space/클릭] 오입력 방지 최소 대기
        Battle.victoryElapsed = 0
        Battle.victoryActors = {}
        for _, e in ipairs(Battle.enemies or {}) do
            SetBattleAnim(GetEnemyActor(e), "IsDead", true)
        end
        for i = 1, 3 do
            if Run.party[i].hp > 0 then
                local actor = GetSlotActor(i)
                AnimSet.ResetVictory(actor)
                SetBattleAnim(actor, "IsVictory", true)
                table.insert(Battle.victoryActors, actor)
            end
        end
        -- #19 A안 (영상 02:00): VictoryShot으로 전환하지 않고 마무리 일격 카메라를 유지한 채 결과 패널을 겹친다
        local isBoss = Battle.isBoss
        SafePlayVFX(Actors.BattleVFX_Enemy, BattleEnemyBasePos + FVector(0, 0, 1.6), 2.5)
        StartCameraShake(isBoss and 0.75 or 0.35)
        local okFxV, FxV = pcall(require, "jrpg_fx")
        if okFxV and FxV and FxV.PlaySfx then
            FxV.PlaySfx("battle_victory")
        else
            SafePlaySound(SOUNDS.heavy, 0.8, 1.1)
        end
        Battle.log1 = "모든 적을 물리쳤다!! VICTORY!!"
        Battle.log2 = isBoss and "보스 격파! 원정대 전원 완전 회복!" or "전투 승리! 쓰러진 동료가 HP 1로 복귀합니다."
        SetBattleBanner("", 0)
        if UI.ShowBattleResultPanel then
            local nowT = GetTime()
            local paused = (Battle.stats and Battle.stats.pausedSec) or 0.0
            if Battle.stats and Battle.stats.pauseStart then
                paused = paused + math.max(0, nowT - Battle.stats.pauseStart)
            end
            local elapsed = math.max(0, nowT - ((Battle.stats and Battle.stats.startTime) or nowT) - paused)
            UI.ShowBattleResultPanel(Battle.stats, elapsed, Battle.isFinalBoss)
        end
        EmitBattleEnded("VICTORY")
        RefreshBattleUI()
        return
    end

    -- 보스 페이즈 2 전환 체크
    for _, e in ipairs(Battle.enemies or {}) do
        if e.usesPrototypePhase and e.hp > 0 and Battle.bossPhase == 1 and e.hp <= math.floor(e.maxHp * 0.5) then
            Battle.bossPhase = 2
            Battle.subState = "BOSS_PHASE2"
            Battle.stateTimer = 1.65
            PositionBattleTurnMarker(true, false)
            SetBattleAnim(GetEnemyActor(e), "DoSkill", true)
            SafePlayVFX(Actors.BattleVFX_Enemy, GetEnemyPos(e) + FVector(0, 0, 1.8), 2.8)
            StartCameraShake(1.6)
            StartHitStop(0.16, 0.10)
            StartCameraFade(0.55, 0.0, 0.7, 0.85, 0.05, 0.08, false)
            SafePlaySound(SOUNDS.heavy, 0.95, 0.65)
            BattleCam.Shot("EnemyRoar")
            Battle.log1 = "심연의 군주가 분노로 포효한다! BOSS PHASE 2 각성!!"
            Battle.log2 = "공격력 상승 + 전체 공격 메테오 패턴 해금!"
            SetBattleBanner("BOSS PHASE 2 · 심연 각성!!", 1.6)
            RefreshBattleUI()
            return
        end
    end

    -- 정환 코치님 수호령 소환 중이면 아군 공격 후 협동 추격타 발동
    if allowSummonFollowup and Battle.summonTurns and Battle.summonTurns > 0 then
        local targetEnemy = GetSelectedEnemy()
        if targetEnemy and targetEnemy.hp > 0 then
            Battle.subState = "SUMMON_FOLLOWUP"
            Battle.stateTimer = 0.72
            Battle.summonApplied = false
            Battle.summonTargetIdx = targetEnemy.idx
            Battle.summonDmg = 16 + (Battle.summonPower or 1) * 9 + math.random(-2, 3)
            SyncSummonActorVisual()
            SetBattleAnim(Actors.BattleSummon, "DoAttack", true)
            BattleCam.Shot("Summon")
            Battle.log1 = string.format("그림자 수호령의 협동 추격!! %s에게 추가 %d 데미지!", targetEnemy.name, Battle.summonDmg)
            Battle.log2 = string.format("수호령 유지 남은 턴: %d턴", Battle.summonTurns)
            SetBattleBanner(string.format("수호령 협동 추격! (-%d)", Battle.summonDmg), 0.95)
            RefreshBattleUI()
            return
        end
    end

    AdvanceTurn()
end

-- ============================================================================
-- 아군 공격 실행 / QTE / 회복 (전투 중 부활 없음)
-- ============================================================================
-- 근접 기사(PartyData melee = true)만 기본 공격 때 적 앞으로 다가간다. 궁수·마법사·사제는 제자리에서 공격
local function IsMeleeHero(hero)
    if not hero then return false end
    for _, tpl in ipairs(PartyData.ROSTER_TEMPLATE) do
        if tpl.id == hero.id then return tpl.melee == true end
    end
    return false
end

-- 기술 연속 입력: 앞 입력 UI가 사라진 뒤 다음 입력 UI를 띄우기까지 쉬는 시간 (바바리안 연타 · 마법사 영창 · 궁수 조준)
local FOLLOWUP_UI_GAP_SEC = 0.20
local DIAMOND_FADE_SEC    = 0.36   -- 판정한 마름모가 커지며 사라지는 시간 (jrpg_ui DIAMOND_PRESS_DUR와 같게)

-- 스킬 이펙트가 완전히 끝난 뒤 다음 턴(특히 적 행동)으로 넘어가도록 여운 대기
local SKILL_VFX_TAIL_SEC = {
    ICE_SPEAR        = 1.55,
    LIGHTNING_STRIKE = 1.25,
    BERSERK_COMBO    = 0.85,
    SKILL            = 0.85,
    MISS             = 0.55,
}

local function WaitSkillVfxThenAdvance(delaySec)
    if AreAllEnemiesDead() then
        CheckPostDamageFlow(false)
        return
    end
    Battle.subState = "POST_SUPPORT"
    Battle.stateTimer = math.max(0.45, delaySec or SKILL_VFX_TAIL_SEC.SKILL)
end

-- ============================================================================
-- 3D 빌보드/스탠디 단계(파티클 미해금) 전용 3D 기본 도형 원거리 투사체
--   파티클을 쓰지 않고 Cube/Sphere 기본 메시를 발사해 궁수 화살·마법사 마법 투사체를 표현한다.
-- ============================================================================
local RANGED_PROJ_COMP = "BattleRangedProj"

local function ClearRangedProjectile()
    local p = Battle and Battle.rangedProj
    if p and p.comp and p.comp:IsValid() then
        p.comp.Visible = false
    end
    if Battle then Battle.rangedProj = nil end
end

local function Launch3DRangedProjectile(slotIdx, targetEnemy, style, durSec)
    if not (S.HasEvoFeature("3d") and not S.HasEvoFeature("particle")) then return end
    local heroActor = GetSlotActor(slotIdx)
    if not (heroActor and heroActor:IsValid() and targetEnemy) then return end

    local meshName = "Sphere"
    local scaleVec = FVector(0.40, 0.40, 0.40)
    local col = { 0.55, 0.95, 1.0 }
    local arcHeight = 0.25

    if style == "ARROW" then
        meshName  = "Cube"
        scaleVec  = FVector(1.35, 0.16, 0.16)
        col       = { 0.35, 1.00, 0.45 }
        arcHeight = 0.18
    elseif style == "SNIPE" then
        meshName  = "Cube"
        scaleVec  = FVector(1.85, 0.22, 0.22)
        col       = { 1.00, 0.90, 0.22 }
        arcHeight = 0.10
    elseif style == "FIRE" then
        meshName  = "Sphere"
        scaleVec  = FVector(0.55, 0.55, 0.55)
        col       = { 1.00, 0.42, 0.12 }
        arcHeight = 0.65
    elseif style == "LIGHTNING" then
        meshName  = "Cube"
        scaleVec  = FVector(1.60, 0.22, 0.22)
        col       = { 0.58, 0.92, 1.00 }
        arcHeight = 0.22
    elseif style == "ICE" then
        meshName  = "Cube"
        scaleVec  = FVector(1.65, 0.26, 0.26)
        col       = { 0.52, 0.88, 1.00 }
        arcHeight = 0.18
    end

    ClearRangedProjectile()
    local ok, comp = pcall(function() return heroActor:AddStaticMeshComponent(RANGED_PROJ_COMP, meshName) end)
    if not (ok and comp and comp:IsValid()) then return end
    if comp.StaticMesh ~= meshName then
        pcall(function() comp.StaticMesh = meshName end)
    end
    pcall(function()
        heroActor:SetComponentRelativeScale(RANGED_PROJ_COMP, scaleVec)
        comp:SetMaterialVector(0, "BaseColor", col[1], col[2], col[3], 1.0)
        comp:SetMaterialScalar(0, "EmissiveIntensity", 2.2)
    end)

    local hPos = heroActor.Location
    local ePos = GetEnemyPos(targetEnemy)
    local wx, wy = ePos.x - hPos.x, ePos.y - hPos.y
    local rad = math.rad(-(heroActor.Rotation.yaw or 0.0))
    local c, s = math.cos(rad), math.sin(rad)
    local lx = wx * c - wy * s
    local ly = wx * s + wy * c
    local localYaw = math.deg(math.atan(ly, lx))

    comp.Rotation = FRotator(0, localYaw, 0)
    comp.Location = FVector(0.45, 0.0, 1.25)
    comp.Visible = true

    Battle.rangedProj = {
        comp = comp,
        sx = 0.45, sy = 0.0, sz = 1.25,
        tx = lx,   ty = ly,  tz = 1.20,
        arc = arcHeight,
        elapsed = 0.0,
        dur = math.max(0.16, durSec or 0.30),
    }
end

local function Update3DRangedProjectile(dt)
    local p = Battle and Battle.rangedProj
    if not p then return end
    if not (p.comp and p.comp:IsValid()) then
        Battle.rangedProj = nil
        return
    end
    p.elapsed = p.elapsed + dt
    local t = math.min(1.0, p.elapsed / p.dur)
    local x = p.sx + (p.tx - p.sx) * t
    local y = p.sy + (p.ty - p.sy) * t
    local z = p.sz + (p.tz - p.sz) * t + math.sin(t * math.pi) * (p.arc or 0.2)
    p.comp.Location = FVector(x, y, z)
    if p.elapsed >= p.dur then
        p.comp.Visible = false
        Battle.rangedProj = nil
    end
end

-- 직업별 공격 애니메이션 타격 타이밍 (dur = 전체 연출 시간, hitAt = 실제 무기/화살 적중 시점)
local HERO_ACTION_TIMING = {
    junwon    = { dur = 0.98, hitAt = 0.50 },  -- 바바리안 도끼 내리찍기
    seongmin  = { dur = 1.25, hitAt = 0.80 },  -- 전사 점프 베기 착지 타격
    jeonghwan = { dur = 1.25, hitAt = 0.80 },  -- 성기사 점프 베기 착지 타격
    jonggon   = { dur = 1.22, hitAt = 0.80 },  -- 활 딜러 시위 당김 → 발사 적중
    seokwon   = { dur = 0.96, hitAt = 0.48 },  -- 마법사 캐스팅 발사
    seunghyun = { dur = 0.96, hitAt = 0.50 },  -- 사제 성광탄 발사
}

local function ExecutePlayerDamage(mult, gradeLabel, customBaseDmg, isRangedSpell)
    local active = GetActiveHero()
    local targetEnemy = GetSelectedEnemy()
    if not active or not targetEnemy then
        AdvanceTurn()
        return
    end
    local isSkill = (Battle.pendingAction == "SKILL" or Battle.pendingAction == "LIGHTNING_STRIKE")
    local effAtk = GetHeroEffectiveAtk(active)
    local baseDmg = customBaseDmg or (isSkill and math.floor(effAtk * active.skillMult) or effAtk)
    local variance = math.random(-2, 3)
    local finalDmg = math.max(1, math.floor((baseDmg + variance) * mult))
    local timing = HERO_ACTION_TIMING[active.id] or { dur = 0.95, hitAt = 0.48 }

    Battle.subState = "PLAYER_ACTION"
    Battle.actionDur = timing.dur
    Battle.actionHitAt = timing.hitAt
    Battle.stateTimer = timing.dur
    Battle.actionApplied = false
    Battle.pendingDamage = finalDmg
    Battle.pendingTargetEnemyIdx = targetEnemy.idx
    Battle.pendingGrade = gradeLabel
    Battle.pendingIsSkill = isSkill
    Battle.pendingRanged = isRangedSpell or not IsMeleeHero(active)
    active.acted = true

    if Battle.pendingRanged then
        local style = (active.id == "jonggon") and (isSkill and "SNIPE" or "ARROW")
            or (active.id == "seokwon") and "FIRE"
            or "MAGIC"
        Launch3DRangedProjectile(Battle.activeSlot, targetEnemy, style, math.max(0.24, timing.hitAt * 0.85))
    end

    SetChildVisible(W.Battle, "TimingPanel", false)
    SetChildVisible(W.Battle, "QtePanel", false)
    SetBattleAnim(GetSlotActor(Battle.activeSlot), "IsCasting", false)
    -- 원거리 공격/마법은 애니메이션 해금 전(트윈 모드)에 근접 돌진 트윈을 타지 않게 막는다
    if (not Battle.pendingRanged) or S.HasEvoFeature("anim") then
        SetBattleAnim(GetSlotActor(Battle.activeSlot), isSkill and "DoSkill" or "DoAttack", true)
    end
    BattleCam.Shot("Attack")

    local actionTitle = (Battle.pendingAction == "LIGHTNING_STRIKE")
        and (active.skill2Name or "낙뢰")
        or (isSkill and active.skillName or "공격")
    Battle.log1 = string.format("[%s] %s! %s에게 %d 데미지!",
        active.name, actionTitle, targetEnemy.name, finalDmg)
    Battle.log2 = string.format("판정: %s  |  AP: %d/%d", gradeLabel, Battle.ap or 0, Battle.maxAp or 5)
    SetBattleBanner(active.name .. " · " .. gradeLabel .. string.format(" (-%d)", finalDmg), 1.15)
    RefreshBattleUI()
end

-- 기획서 5.1 / AGENTS.md 4장: 전투 중 부활 없음 — 살아있는 아군만 회복
local function ExecutePartyHealSkill(active, mult, skillTitle)
    active.acted = true
    Run.totalTurns = Run.totalTurns + 1
    SetChildVisible(W.Battle, "CommandPanel", false)
    SetBattleAnim(GetSlotActor(Battle.activeSlot), "DoSupport", true)
    for i = 1, 3 do
        local m = Run.party[i]
        if m and m.hp > 0 then
            local before = m.hp
            m.hp = math.min(m.maxHp, m.hp + math.floor(m.maxHp * (mult or 0.45)))
            Emit("Battle.DamageApplied", {
                side = "ALLY",
                slotIdx = i,
                amount = m.hp - before,
                isHeal = true,
                isCounter = false,
                isDead = false,
            })
            SafePlayVFX(Actors.BattleVFX_Hero, SLOT_POSITIONS[i] + FVector(0, 0, 1.4), 1.6)
        end
    end
    SafePlaySound(SOUNDS.chime, 0.85, 1.35)
    Battle.log1 = string.format("[%s] %s 발동! 생존 아군 전원 회복!", active.name, skillTitle)
    Battle.log2 = string.format("AP: %d/%d · 다음 턴으로 넘어갑니다...", Battle.ap or 0, Battle.maxAp or 5)
    SetBattleBanner(string.format("%s · %s (생존 전원 회복!)", active.name, skillTitle), 1.25)
    RefreshBattleUI()
    Battle.subState = "POST_SUPPORT"
    Battle.stateTimer = 0.85
end

-- 성기사 강화 버프 조회 (6.5)
local function GetPaladinBuffForSlot(slotIdx)
    local b = Battle.paladinBuff
    if b and b.turns and b.turns > 0 and b.slot == slotIdx then
        return b
    end
    return nil
end

-- 성기사 강화(파티클 x1.3, 3D 전체 공격)를 반영한 아군 피해 적용
local function ApplyHeroDamageWithBuffs(slotIdx, primaryEnemy, baseDmg, sourceLabel, forceAoe, grade)
    if not primaryEnemy then return 0 end
    local pBuff = GetPaladinBuffForSlot(slotIdx)
    local pCfg = SKILL_CFG.paladinBuff or {}
    local dmg = math.max(1, math.floor(baseDmg))
    if pBuff and pBuff.hasParticle then
        dmg = math.max(1, math.floor(dmg * (pCfg.particleDmgMult or 1.3) + 0.5))
    end

    local doAoe = forceAoe or (pBuff and pBuff.has3D)
    local totalDealt = 0
    if doAoe then
        local primMult = forceAoe and 1.0 or (pCfg.aoePrimaryMult or 1.0)
        local splashMult = forceAoe and 1.0 or (pCfg.aoeSplashMult or 0.6)
        for _, e in ipairs(Battle.enemies or {}) do
            if e.hp > 0 then
                local m = (e.idx == primaryEnemy.idx) and primMult or splashMult
                local d = math.max(1, math.floor(dmg * m + 0.5))
                totalDealt = totalDealt + ApplyDamageToEnemy(e, d, sourceLabel, nil, grade)
            end
        end
    else
        totalDealt = ApplyDamageToEnemy(primaryEnemy, dmg, sourceLabel, nil, grade)
    end
    return totalDealt
end

-- 성기사 강화(6.5) 대상 확정
local function ConfirmPaladinBuffTarget(targetSlot)
    if S.State ~= "BATTLE" or Battle.subState ~= "PALADIN_TARGET" then return end
    local target = Run.party[targetSlot]
    local active = GetActiveHero()
    if not target or target.hp <= 0 or not active then
        SetBattleBanner("생존한 아군을 선택하세요!", 1.0)
        SafePlaySound(SOUNDS.step, 0.35, 0.7)
        return
    end

    local apCost = active.apCost or 2
    if (Battle.ap or 0) < apCost then
        SetBattleBanner(string.format("AP가 부족합니다! (필요 AP: %d)", apCost), 1.1)
        Battle.subState = "PLAYER_CHOICE"
        SetChildVisible(W.Battle, "CommandPanel", true)
        return
    end
    AddBattleAP(-apCost, "PALADIN_BUFF")

    local pCfg = SKILL_CFG.paladinBuff or {}
    local evo = S.GetEvoStage()
    local has3D       = S.HasEvoFeature("3d")
    local hasAnim     = S.HasEvoFeature("anim")
    local hasLight    = S.HasEvoFeature("light")
    local hasParticle = S.HasEvoFeature("particle")

    Battle.paladinBuff = {
        slot        = targetSlot,
        turns       = pCfg.durationRounds or 2,
        has3D       = has3D,
        hasAnim     = hasAnim,
        hasLight    = hasLight,
        hasParticle = hasParticle,
    }
    if hasLight then
        Battle.enemyBlindTurns = pCfg.blindRounds or 2
    end

    active.acted = true
    Run.totalTurns = Run.totalTurns + 1
    SetChildVisible(W.Battle, "CommandPanel", false)
    SetBattleAnim(GetSlotActor(Battle.activeSlot), "DoSupport", true)
    SafePlayVFX(Actors.BattleVFX_Hero, SLOT_POSITIONS[targetSlot] + FVector(0, 0, 1.5), 2.1)
    SafePlaySound(SOUNDS.chime, 0.85, 1.3)
    StartCameraShake(0.32)

    local effects = {}
    if has3D then table.insert(effects, "전체공격") end
    if hasAnim then table.insert(effects, "기본공격 2회") end
    if hasLight then table.insert(effects, "적 실명(×1.2)") end
    if hasParticle then table.insert(effects, "피해×1.3") end
    local effStr = (#effects > 0) and table.concat(effects, " + ") or "기본 축복"

    Battle.log1 = string.format("[%s] 강화 → [%s]! (2라운드: %s)", active.name, target.name, effStr)
    Battle.log2 = string.format("현재 진화 단계: %d | AP %d/%d", evo, Battle.ap or 0, Battle.maxAp or 5)
    SetBattleBanner(string.format("%s 강화! (%s)", target.name, effStr), 1.3)
    EmitBuffChanged()
    RefreshBattleUI()
    Battle.subState = "POST_SUPPORT"
    Battle.stateTimer = 0.90
end

-- 마름모 12시(p=0.0)에서 출발해 100% 등속으로 한 바퀴 돌아 왼쪽 위 빨간 변(p=0.76..0.99, 중앙 0.875=0ms)에
-- 정확히 도달하도록 timingSpeed를 outerMs로부터 역산한다.
local function DiamondTimingSpeed(outerMs)
    local out = math.max(45.0, outerMs or 145.0)
    local leadMs = out * (0.875 / 0.115)
    return 450.0 / math.max(200.0, leadMs)
end

-- ============================================================================
-- 기술 메뉴 (모든 직업): [2] 기술 -> [1] skill / [2] skill2 / [3] skill3 스킬 카드, [Q] 뒤로
--   명령 버튼 4개를 그대로 쓴다: 공격 칸 = 1번 스킬, 기술 칸 = 2번, 기술2 칸 = 3번, 교체 칸 = 뒤로
-- ============================================================================
local SKILL_MENU_PICK = { ATTACK = "SKILL", SKILL = "SKILL2", SKILL2 = "SKILL3" }

local function OpenSkillMenu()
    Battle.subState = "SKILL_MENU"
    S.InputLock = 0.12
    SafePlaySound(SOUNDS.chime, 0.70, 1.15)
    BattleCam.Shot("SkillMenu", GetSlotActor(Battle.activeSlot))
    RefreshBattleUI()
end

local function CloseSkillMenu()
    Battle.subState = "PLAYER_CHOICE"
    S.InputLock = 0.12
    SafePlaySound(SOUNDS.uiBack, 0.55, 1.0)
    BattleCam.Shot("Choice", GetSlotActor(Battle.activeSlot))
    RefreshBattleUI()
end

-- ============================================================================
-- 아이템 메뉴: [4] 아이템 -> [1] 시그니처 정글 그린티 라떼 / [2] 핫 군고구마 라떼 / [Q] 뒤로
-- ============================================================================
local function EnsureRunItems()
    if not Run.items then
        Run.items = {
            greentea_latte    = 2,
            sweetpotato_latte = 2,
            ginger_tea        = 2,
            hot_choco         = 2,
        }
    else
        if Run.items.ginger_tea == nil then Run.items.ginger_tea = 2 end
        if Run.items.hot_choco  == nil then Run.items.hot_choco  = 2 end
    end
    return Run.items
end

local ITEM_ORDER = { "greentea_latte", "sweetpotato_latte", "ginger_tea", "hot_choco" }

local function GetAvailableItems()
    local items = EnsureRunItems()
    local list = {}
    for _, id in ipairs(ITEM_ORDER) do
        if (items[id] or 0) > 0 then
            table.insert(list, id)
        end
    end
    return list
end

local function OpenItemMenu()
    if #GetAvailableItems() == 0 then
        SetBattleBanner("보유한 아이템이 없습니다!", 0.95)
        SafePlaySound(SOUNDS.step, 0.35, 0.7)
        return
    end
    Battle.subState = "ITEM_MENU"
    S.InputLock = 0.12
    SafePlaySound(SOUNDS.step, 0.4, 1.25)
    RefreshBattleUI()
end

local function CloseItemMenu()
    Battle.subState = "PLAYER_CHOICE"
    S.InputLock = 0.12
    SafePlaySound(SOUNDS.step, 0.35, 0.9)
    RefreshBattleUI()
end

local function UseBattleItem(itemId)
    local active = GetActiveHero()
    if not active then return end
    local items = EnsureRunItems()
    local count = items[itemId] or 0
    if count <= 0 then
        SetBattleBanner("남은 아이템이 없습니다!", 0.95)
        SafePlaySound(SOUNDS.step, 0.35, 0.7)
        return
    end

    -- 핫 초코: 쓰러진 동료가 없으면 소모·턴 소비 없이 안내만 띄운다
    local reviveTarget, reviveSlot = nil, nil
    if itemId == "hot_choco" then
        for i = 1, 3 do
            local m = Run.party[i]
            if m and (m.hp or 0) <= 0 then
                reviveTarget, reviveSlot = m, i
                break
            end
        end
        if not reviveTarget then
            for _, m in ipairs(Run.reserve or {}) do
                if m and (m.hp or 0) <= 0 then
                    reviveTarget = m
                    break
                end
            end
        end
        if not reviveTarget then
            SetBattleBanner("쓰러진 동료가 없습니다!", 0.95)
            SafePlaySound(SOUNDS.step, 0.35, 0.7)
            return
        end
    end

    items[itemId] = count - 1
    active.acted = true
    Run.totalTurns = Run.totalTurns + 1
    SetChildVisible(W.Battle, "CommandPanel", false)
    SetBattleAnim(GetSlotActor(Battle.activeSlot), "DoSupport", true)
    SafePlaySound(SOUNDS.chime, 0.85, 1.35)

    if itemId == "greentea_latte" then
        local healAmt = math.max(1, math.floor((active.maxHp or 100) * 0.50 + 0.5))
        local beforeHp = active.hp or 0
        active.hp = math.min(active.maxHp or 100, beforeHp + healAmt)
        local healed = active.hp - beforeHp
        local apGain = AddHeroAP(active, 2, "ITEM_GREENTEA_LATTE")
        SafePlayVFX(Actors.BattleVFX_Hero, SLOT_POSITIONS[Battle.activeSlot] + FVector(0, 0, 1.3), 1.7)
        Emit("Battle.DamageApplied", {
            side = "ALLY",
            slotIdx = Battle.activeSlot,
            heroId = active.id,
            amount = healed,
            isHeal = true,
            source = "ITEM_GREENTEA_LATTE",
        })
        Battle.log1 = string.format("[%s] 시그니처 정글 그린티 라떼 사용! (HP +%d · AP +%d)", active.name, healed, apGain)
        Battle.log2 = string.format("남은 수량: %d개  |  AP %d/%d", items[itemId], active.ap or 0, active.maxAp or 5)
        SetBattleBanner(string.format("시그니처 정글 그린티 라떼! (%s HP +%d · AP +%d)", active.name, healed, apGain), 1.15)
    elseif itemId == "sweetpotato_latte" then
        local totalHealed = 0
        for i = 1, 3 do
            local m = Run.party[i]
            if m and m.hp > 0 then
                local healAmt = math.max(1, math.floor((m.maxHp or 100) * 0.35 + 0.5))
                local beforeHp = m.hp
                m.hp = math.min(m.maxHp or 100, beforeHp + healAmt)
                local healed = m.hp - beforeHp
                totalHealed = totalHealed + healed
                SafePlayVFX(Actors.BattleVFX_Hero, SLOT_POSITIONS[i] + FVector(0, 0, 1.3), 1.6)
                Emit("Battle.DamageApplied", {
                    side = "ALLY",
                    slotIdx = i,
                    heroId = m.id,
                    amount = healed,
                    isHeal = true,
                    source = "ITEM_SWEETPOTATO_LATTE",
                })
            end
        end
        Battle.log1 = string.format("[%s] 핫 군고구마 라떼 사용! (생존 전원 HP 35%% 회복 · 총 +%d)", active.name, totalHealed)
        Battle.log2 = string.format("남은 수량: %d개", items[itemId])
        SetBattleBanner("핫 군고구마 라떼! (파티 전원 HP 35% 회복)", 1.15)
    elseif itemId == "ginger_tea" then
        local dmgAmt = math.max(1, math.floor((active.maxHp or 100) * 0.25 + 0.5))
        local beforeHp = active.hp or 1
        active.hp = math.max(1, beforeHp - dmgAmt)
        local lost = beforeHp - active.hp
        SetBattleAnim(GetSlotActor(Battle.activeSlot), "DoHit", true)
        SafePlaySound(SOUNDS.hit, 0.75, 0.85)
        StartCameraShake(0.35)
        Emit("Battle.DamageApplied", {
            side = "ALLY",
            slotIdx = Battle.activeSlot,
            heroId = active.id,
            amount = lost,
            isHeal = false,
            source = "ITEM_GINGER_TEA",
        })
        Battle.log1 = string.format("[%s] 핫 생강차 섭취... 너무 쓰다! (HP -%d)", active.name, lost)
        Battle.log2 = string.format("남은 수량: %d개  |  현재 HP %d/%d", items[itemId], active.hp, active.maxHp or 100)
        SetBattleBanner(string.format("핫 생강차!! (%s HP -%d)", active.name, lost), 1.15)
    elseif itemId == "hot_choco" and reviveTarget then
        local revHp = math.max(1, math.floor((reviveTarget.maxHp or 100) * 0.50 + 0.5))
        reviveTarget.hp = revHp
        reviveTarget.acted = false
        if reviveSlot then
            SetBattleAnim(GetSlotActor(reviveSlot), "IsDead", false)
            SafePlayVFX(Actors.BattleVFX_Hero, SLOT_POSITIONS[reviveSlot] + FVector(0, 0, 1.3), 1.9)
            Emit("Battle.DamageApplied", {
                side = "ALLY",
                slotIdx = reviveSlot,
                heroId = reviveTarget.id,
                amount = revHp,
                isHeal = true,
                source = "ITEM_HOT_CHOCO",
            })
        end
        Battle.log1 = string.format("[%s] 핫 초코 사용! %s 부활! (HP %d/%d)",
            active.name, reviveTarget.name, reviveTarget.hp, reviveTarget.maxHp or 100)
        Battle.log2 = string.format("남은 수량: %d개", items[itemId])
        SetBattleBanner(string.format("핫 초코! %s 부활!! (HP +%d)", reviveTarget.name, revHp), 1.25)
    end

    RefreshBattleUI()
    Battle.subState = "POST_SUPPORT"
    Battle.stateTimer = 0.90
end

local ITEM_SLOT_INDEX = { ATTACK = 1, SKILL = 2, SKILL2 = 3, ITEM = 4 }

-- ============================================================================
-- 명령 실행 (캐릭터별 AP 소비, 6장 직업별 기술, 아이템)
-- ============================================================================
local RunCommand

-- P1 #5: 단일 대상 적 공격 기술이면 SKILL_TARGET(대상 선택) 단계를 거친다 (전체·회복·자가버프 제외)
local function GetSingleTargetSkillInfo(active, pick)
    if not active then return nil end
    if pick == "SKILL" then
        local st = active.skillType
        if st == "BERSERK_COMBO" or st == "SNIPE_CHARGE" or st == "MAGE_QTE" then
            return { name = active.skillName, desc = active.skillDesc, apCost = active.apCost or 3 }
        end
    elseif pick == "SKILL3" and active.skill3Type == "ICE_SPEAR" then
        return { name = active.skill3Name or "얼음", desc = active.skill3Desc, apCost = active.skill3ApCost or 3 }
    end
    return nil
end

function M.TriggerCommand(cmd)
    if S.State ~= "BATTLE" or S.HelpOpen then return end
    -- 고른 명령 줄에서 먹물이 퍼진다 (명령 메뉴가 떠 있을 때만)
    if Battle.subState == "PLAYER_CHOICE" or Battle.subState == "SKILL_MENU" or Battle.subState == "ITEM_MENU" then
        UI.PlayCommandInk(cmd)
    end
    if Battle.subState == "ITEM_MENU" then
        if cmd == "SWITCH" or cmd == "BACK" then
            CloseItemMenu()
            return
        end
        local slot = ITEM_SLOT_INDEX[cmd]
        local avail = slot and GetAvailableItems() or nil
        local itemId = avail and avail[slot] or nil
        if itemId then UseBattleItem(itemId) end
        return
    end
    if Battle.subState == "SKILL_MENU" then
        if cmd == "SWITCH" or cmd == "BACK" then
            CloseSkillMenu()
            return
        end
        local pick = SKILL_MENU_PICK[cmd]
        if not pick then return end
        local active = GetActiveHero()
        local targetInfo = GetSingleTargetSkillInfo(active, pick)
        if targetInfo then
            if (Battle.ap or 0) < (targetInfo.apCost or 0) then
                SetBattleBanner(string.format("AP가 부족합니다! (필요 AP: %d / 현재 %d)", targetInfo.apCost or 0, Battle.ap or 0), 1.1)
                SafePlaySound(SOUNDS.denied, 0.55, 1.0)
                return
            end
            Battle.subState = "SKILL_TARGET"
            Battle.pendingSkillTarget = { pick = pick, name = targetInfo.name, desc = targetInfo.desc, apCost = targetInfo.apCost }
            S.InputLock = 0.14
            SetChildVisible(W.Battle, "CommandPanel", false)
            local te = GetSelectedEnemy()
            BattleCam.TargetFocus(GetEnemyActor(te))
            if UI.RefreshSkillTargetPanel then
                UI.RefreshSkillTargetPanel(true, targetInfo.name, targetInfo.desc, te and te.name or nil)
            end
            SafePlaySound(SOUNDS.step, 0.45, 1.25)
            RefreshBattleUI()
            return
        end
        Battle.subState = "PLAYER_CHOICE"
        RunCommand(pick, true)
        if Battle.subState == "PLAYER_CHOICE" then
            Battle.subState = "SKILL_MENU"   -- AP 부족 등으로 실행되지 않음: 메뉴에 남는다
        else
            SafePlaySound(SOUNDS.skillCue, 0.50, 1.15)   -- 기술 발동 결정음 (기술별 개별 효과음 위에 얹힌다)
        end
        return
    end
    if Battle.subState ~= "PLAYER_CHOICE" then return end
    RunCommand(cmd, false)
end

RunCommand = function(cmd, fromMenu)
    local active = GetActiveHero()
    if not active then return end

    if cmd == "ITEM" then
        OpenItemMenu()
        return
    end

    -- COMBAT-09 (참고 14·15): 모든 직업이 [2] 기술 서브메뉴(스킬 카드)에서 기술을 고른다. [3]은 메뉴 안에서만 쓴다
    if not fromMenu then
        if cmd == "SKILL" then OpenSkillMenu() return end
        if cmd == "SKILL2" or cmd == "SKILL3" then return end
    end

    if cmd == "GUARD" or cmd == "POTION" then return end

    if cmd == "SWITCH" then
        OpenReserveSwapMenu()
        return
    end

    local hasSoftSkill = (Battle.softSkillTurns and Battle.softSkillTurns > 0)
    local targetEnemy = GetSelectedEnemy()

    if cmd == "ATTACK" then
        Battle.pendingAction = "ATTACK"
        Battle.heroAtMelee = false
        S.InputLock = 0.16
        SetChildVisible(W.Battle, "CommandPanel", false)
        SetChildVisible(W.Battle, "TimingPanel", false)
        SetBattleBanner(SubjectGa(active.name) .. " 공격합니다.", 1.65)
        SafePlaySound(SOUNDS.chime, 0.75, 0.95)
        SafePlaySound(SOUNDS.cmdSwish, 0.35, 1.25)

        -- COMBAT-09 (참고 5~7): 근접 캐릭터는 먼저 적 앞으로 달려간 뒤 2인 클로즈업에서 타이밍 입력
        if IsMeleeHero(active) and targetEnemy then
            Battle.subState = "PLAYER_APPROACH"
            Battle.approachDur = MELEE_APPROACH_SEC   -- 간격 2배: 약 7m 돌진
            Battle.stateTimer = MELEE_APPROACH_SEC
            Battle.approachTargetIdx = targetEnemy.idx
            local ha = GetSlotActor(Battle.activeSlot)
            if ha and ha:IsValid() then SetBattleAnim(ha, "IsRunning", true) end
            BattleCam.ApproachShot(ha, GetEnemyActor(targetEnemy), 0.28)
            return
        end

        Battle.subState = "TIMING_INPUT"
        Battle.timingPos = 0.05
        local goodMs = BattleClock.ClampHalfWindowMs(JUDGE_CFG.attackGoodMs * (hasSoftSkill and (JUDGE_CFG.softSkillMult or 1.3) or 1.0))
        Battle.timingSpeed = DiamondTimingSpeed(goodMs)
        SetChildVisible(W.Battle, "TimingPanel", Run.debugJudgeWindow and true or false)
        SetTimingZoneVisual(false)
        if S.HasEvoFeature("anim") then
            PlayAction(GetSlotActor(Battle.activeSlot), "Attack", { Target = GetEnemyActor(targetEnemy), Distance = 0 })
        end
        BattleCam.Shot("Attack")
        SetChildText(W.Battle, "TimingPrompt",
            string.format("[%s] 일반 공격 -> %s! [SPACE/클릭] (AP +1)%s",
                active.name, targetEnemy and targetEnemy.name or "적", hasSoftSkill and " (소프트 스킬 완화)" or ""))
        SetChildText(W.Battle, "TimingResult", "MISS x1.0  |  GOOD x1.2  |  PERFECT x1.5  (기본 공격 AP +1)")
        View.AttackTimingStart()

    elseif cmd == "SKILL3" then
        if not active.skill3Name then return end
        local apCost = active.skill3ApCost or (SKILL_CFG.iceSpear and SKILL_CFG.iceSpear.apCost) or 2
        if (Battle.ap or 0) < apCost then
            SetBattleBanner(string.format("AP가 부족합니다! (필요 AP: %d / 현재 %d)", apCost, Battle.ap or 0), 1.1)
            SafePlaySound(SOUNDS.denied, 0.55, 1.0)
            return
        end
        AddBattleAP(-apCost, "SKILL3")
        if active.skill3Type == "ICE_SPEAR" then
            -- 마법사 3번 마법 얼음: 영상 01:25~01:29 행동 배너 + 로우앵글 캐스트 샷 + 다이아 타이밍
            Battle.pendingAction = "ICE_SPEAR"
            Battle.subState = "TIMING_INPUT"
            Battle.timingPos = 0.05
            local goodMs = BattleClock.ClampHalfWindowMs(JUDGE_CFG.attackGoodMs * (hasSoftSkill and (JUDGE_CFG.softSkillMult or 1.3) or 1.0))
            Battle.timingSpeed = DiamondTimingSpeed(goodMs)
            S.InputLock = 0.16
            SetChildVisible(W.Battle, "CommandPanel", false)
            SetChildVisible(W.Battle, "TimingPanel", Run.debugJudgeWindow and true or false)
            SetTimingZoneVisual(false)
            SetBattleAnim(GetSlotActor(Battle.activeSlot), "IsCasting", true)
            SetBattleBanner(string.format("%s %s 시전!", SubjectGa(active.name), active.skill3Name or "얼음"), 1.45)
            BattleCam.Shot("Cast")
            SetChildText(W.Battle, "TimingPrompt",
                string.format("[%s] %s -> %s! 타이밍에 [SPACE / 클릭]!",
                    active.skill3Name or "얼음", active.name, targetEnemy and targetEnemy.name or "적"))
            SetChildText(W.Battle, "TimingResult", "MISS 불발  |  GOOD x1.2  |  PERFECT x1.5")
            SafePlaySound(SOUNDS.chime, 0.7, 1.55)
            View.AttackTimingStart()
        end

    elseif cmd == "SKILL2" then
        if not active.skill2Name then return end
        local apCost = active.skill2ApCost or 3
        if (Battle.ap or 0) < apCost then
            SetBattleBanner(string.format("AP가 부족합니다! (필요 AP: %d / 현재 %d)", apCost, Battle.ap or 0), 1.1)
            SafePlaySound(SOUNDS.denied, 0.55, 1.0)
            return
        end
        AddBattleAP(-apCost, "SKILL2")
        if active.skill2Type == "LIGHTNING_STRIKE" then
            local lCfg = SKILL_CFG.lightningStrike or {}
            Battle.pendingAction = "LIGHTNING_STRIKE"
            Battle.subState = "TIMING_INPUT"
            Battle.timingPos = 0.05
            Battle.lightningHits = 0
            Battle.lightningSuccess = 0
            Battle.lightningMaxHits = lCfg.maxHits or 3
            Battle.lightningTotalDmg = 0
            local goodMs = BattleClock.ClampHalfWindowMs(JUDGE_CFG.attackGoodMs * (hasSoftSkill and (JUDGE_CFG.softSkillMult or 1.3) or 1.0))
            Battle.timingSpeed = DiamondTimingSpeed(goodMs)
            S.InputLock = 0.16
            SetChildVisible(W.Battle, "CommandPanel", false)
            SetChildVisible(W.Battle, "TimingPanel", Run.debugJudgeWindow and true or false)
            SetTimingZoneVisual(false)
            SetBattleAnim(GetSlotActor(Battle.activeSlot), "IsCasting", true)
            SetBattleBanner(string.format("%s %s 시전!", SubjectGa(active.name), active.skill2Name or "낙뢰"), 1.45)
            BattleCam.Shot("Cast")
            SetChildText(W.Battle, "TimingPrompt",
                string.format("[낙뢰 1/%d] 번개가 떨어질 타이밍에 [SPACE / 클릭]!", Battle.lightningMaxHits))
            SetChildText(W.Battle, "TimingResult",
                string.format("적중할 때마다 적 전원에게 번개 낙하! (총 %d회)", Battle.lightningMaxHits))
            SafePlaySound(SOUNDS.chime, 0.72, 1.35)
            View.AttackTimingStart()
            return
        end
        ExecutePartyHealSkill(active, active.skill2Mult or 0.40, active.skill2Name)

    elseif cmd == "SKILL" then
        local apCost = active.apCost or 2
        if (Battle.ap or 0) < apCost then
            SetBattleBanner(string.format("AP가 부족합니다! (필요 AP: %d / 현재 %d)", apCost, Battle.ap or 0), 1.1)
            SafePlaySound(SOUNDS.denied, 0.55, 1.0)
            return
        end

        -- [정환 코치님 · 성기사] 6.5 강화: 아군 1명 대상 선택 후 AP 소비
        if active.skillType == "PALADIN_BUFF" then
            Battle.subState = "PALADIN_TARGET"
            S.InputLock = 0.16
            SetChildVisible(W.Battle, "CommandPanel", false)
            local names = {}
            for i = 1, 3 do
                local m = Run.party[i]
                local tag = (m and m.hp > 0) and string.format("[%d]%s", i, m.name) or string.format("[%d]불능", i)
                table.insert(names, tag)
            end
            Battle.log1 = "[강화] 대상 아군 선택: " .. table.concat(names, "  |  ")
            Battle.log2 = "[1 / 2 / 3] 또는 파티 카드 클릭 (취소: Backspace / Q)"
            SetBattleBanner("강화할 아군 선택 [1 / 2 / 3]", 2.5)
            SafePlaySound(SOUNDS.step, 0.4, 1.2)
            RefreshBattleUI()
            return
        end

        AddBattleAP(-apCost, "SKILL")

        -- [성민 · 회피 탱커] 6.1 "L을 가져가~" (도발): 2라운드 어그로 집중
        if active.skillType == "TAUNT" then
            active.acted = true
            Run.totalTurns = Run.totalTurns + 1
            Battle.tauntSlot = Battle.activeSlot
            Battle.tauntTurns = SKILL_CFG.tauntRounds or 2
            SetChildVisible(W.Battle, "CommandPanel", false)
            SetBattleAnim(GetSlotActor(Battle.activeSlot), "DoSupport", true)
            SafePlayVFX(Actors.BattleVFX_Hero, SLOT_POSITIONS[Battle.activeSlot] + FVector(0, 0, 1.5), 2.0)
            SafePlaySound(SOUNDS.heavy, 0.65, 1.25)
            StartCameraShake(0.32)
            Battle.log1 = string.format("[%s] %s!! 2라운드 동안 모든 적의 공격을 집중!", active.name, active.skillName)
            Battle.log2 = "회피 판정 창 ×1.5 적용! (AP " .. tostring(Battle.ap) .. "/" .. tostring(Battle.maxAp) .. ")"
            SetBattleBanner("성민 · L을 가져가~!! (2라운드 도발)", 1.25)
            EmitBuffChanged()
            RefreshBattleUI()
            Battle.subState = "POST_SUPPORT"
            Battle.stateTimer = 0.80
            return
        end

        -- [승현 코치님 · 사제] 6.1 소프트 스킬: 2라운드 동안 팀 전체 판정 창 ×1.3
        if active.skillType == "SOFT_SKILL" then
            active.acted = true
            Run.totalTurns = Run.totalTurns + 1
            Battle.softSkillTurns = SKILL_CFG.softSkillRounds or 2
            SetChildVisible(W.Battle, "CommandPanel", false)
            SetBattleAnim(GetSlotActor(Battle.activeSlot), "DoSupport", true)
            for i = 1, 3 do
                if Run.party[i] and Run.party[i].hp > 0 then
                    SafePlayVFX(Actors.BattleVFX_Hero, SLOT_POSITIONS[i] + FVector(0, 0, 1.5), 1.7)
                end
            end
            SafePlaySound(SOUNDS.chime, 0.85, 1.45)
            Battle.log1 = string.format("[%s] 소프트 스킬 발동!! 2라운드 동안 팀 전체 판정 창 ×1.3!", active.name)
            Battle.log2 = "공격·회피·쳐내기 타이밍이 크게 완화됩니다!"
            SetBattleBanner("소프트 스킬 발동! 2라운드 판정 창 ×1.3!!", 1.35)
            EmitBuffChanged()
            RefreshBattleUI()
            Battle.subState = "POST_SUPPORT"
            Battle.stateTimer = 0.85
            return
        end

        -- [종곤 · 활 딜러] 6.3 정밀사격 (Space 홀드 차징 -> 조준 사격)
        if active.skillType == "SNIPE_CHARGE" then
            local sCfg = SKILL_CFG.snipe or {}
            Battle.pendingAction = "SNIPE"
            Battle.subState = "SNIPE_CHARGE"
            Battle.snipeHoldSec = 0.0
            Battle.snipeTierIdx = 1
            Battle.snipeHolding = false
            Battle.snipeTier = (sCfg.tiers and sCfg.tiers[1]) or { minHoldSec = 0.0, halfMs = 120.0, mult = 2.0, label = "차징 없음 (x2.0)" }
            S.InputLock = 0.14
            SetChildVisible(W.Battle, "CommandPanel", false)
            SetChildVisible(W.Battle, "TimingPanel", true)
            SetChildSlider(W.Battle, "TimingSlider", 0.02)
            View.SnipeCharge(1, 0.0, Battle.snipeTier.mult, Battle.activeSlot)
            SetChildText(W.Battle, "TimingPrompt",
                string.format("[%s] 정밀사격 → %s! [SPACE]를 꾹 눌러 차징, 떼면 조준 시작!",
                    active.name, targetEnemy and targetEnemy.name or "적"))
            SetChildText(W.Battle, "TimingResult", "0s x2.0(±120ms) | 0.5s x2.5(±72ms) | 1.0s x3.5(±42ms) | 1.5s x5.0(±24ms)")
            SetBattleBanner(string.format("%s 정밀사격 준비!", SubjectGa(active.name)), 1.45)
            BattleCam.Shot("Rapid")
            RefreshBattleUI()
            SafePlaySound(SOUNDS.chime, 0.55, 1.25)
            return
        end

        -- [석원 · 마법사] 6.4 주문 캐스팅: W/A/S/D 무작위 10개, 제한시간 3초, 키당 ATK ×0.4
        if active.skillType == "MAGE_QTE" then
            local mCfg = SKILL_CFG.mageCast or {}
            local seqLen = mCfg.seqLength or 10
            local pool = PartyData.QTE_KEY_POOL
            local seq = {}
            for i = 1, seqLen do
                table.insert(seq, pool[math.random(1, #pool)])
            end
            Battle.pendingAction = "SKILL"
            Battle.subState = "MAGE_QTE"
            Battle.qteSeq = seq
            Battle.qteIdx = 1
            Battle.qteHits = 0
            Battle.qteDuration = mCfg.durationSec or 3.0
            Battle.qteTimer = Battle.qteDuration
            Battle.qteCurrent = seq[1]
            S.InputLock = 0.10
            SetChildVisible(W.Battle, "CommandPanel", false)
            -- 명령 메뉴가 사라지고 FOLLOWUP_UI_GAP_SEC 뒤에 영창 창을 띄운다 (그동안 제한시간·입력 대기)
            Battle.qteUiDelay = FOLLOWUP_UI_GAP_SEC
            SetChildVisible(W.Battle, "QtePanel", false)
            UI.ResetMageSequence()
            SetBattleAnim(GetSlotActor(Battle.activeSlot), "IsCasting", true)
            SetBattleBanner(string.format("%s %s 영창!", SubjectGa(active.name), active.skillName or "폭발"), 1.45)
            BattleCam.Shot("Cast")
            Battle.qteHitMult = mCfg.perKeyMult or 0.40
            SetChildText(W.Battle, "QteTitle",
                string.format("[%s] %s -> %s! 3초 내 W/A/S/D 10개 순서 입력!",
                    active.skillName or "주문 캐스팅", active.name, targetEnemy and targetEnemy.name or "적"))
            SetChildText(W.Battle, "QteFeedbackText", "")
            RefreshQteUI()
            RefreshBattleUI()
            SafePlaySound(SOUNDS.chime, 0.65, 1.25)
            return
        end

        -- [준원 · 바바리안] 6.2 광폭 연타: 적 앞 접근 → 2인 클로즈업 첫 타 타이밍 → 리듬 연타
        if active.skillType == "BERSERK_COMBO" then
            Battle.pendingAction = "BERSERK_COMBO"
            Battle.heroAtMelee = false
            S.InputLock = 0.16
            SetChildVisible(W.Battle, "CommandPanel", false)
            SetChildVisible(W.Battle, "TimingPanel", false)
            SetBattleBanner(string.format("%s 광폭 연타!", SubjectGa(active.name)), 1.55)
            SafePlaySound(SOUNDS.chime, 0.55, 1.25)
            if targetEnemy then
                Battle.subState = "PLAYER_APPROACH"
                Battle.approachDur = MELEE_APPROACH_SEC
                Battle.stateTimer = MELEE_APPROACH_SEC
                Battle.approachTargetIdx = targetEnemy.idx
                local ha = GetSlotActor(Battle.activeSlot)
                if ha and ha:IsValid() then SetBattleAnim(ha, "IsRunning", true) end
                BattleCam.ApproachShot(ha, GetEnemyActor(targetEnemy), 0.28)
                RefreshBattleUI()
                return
            end
            Battle.subState = "TIMING_INPUT"
            Battle.timingPos = 0.05
            local goodMs = BattleClock.ClampHalfWindowMs(JUDGE_CFG.attackGoodMs * (hasSoftSkill and (JUDGE_CFG.softSkillMult or 1.3) or 1.0))
            Battle.timingSpeed = DiamondTimingSpeed(goodMs)
            SetChildVisible(W.Battle, "TimingPanel", Run.debugJudgeWindow and true or false)
            SetTimingZoneVisual(false)
            PlayAction(GetSlotActor(Battle.activeSlot), "Skill", { Target = GetEnemyActor(targetEnemy) })
            BattleCam.Shot("Attack")
            RefreshBattleUI()
            View.AttackTimingStart()
            return
        end
    end
end

-- ============================================================================
-- 아군 공격 타이밍 판정 (기본 공격 PERFECT 시 AP +1 / 광폭 연타 첫 타 연결)
-- ============================================================================
local function GetBerserkBeatTargetMs(beatIdx)
    local lead = Battle.rhythmLeadInMs or 750.0
    local interval = Battle.rhythmIntervalMs or 580.0
    return lead + (beatIdx - 1) * interval
end

local function StartBerserkRhythm(firstHitDmg, grade)
    local bCfg = SKILL_CFG.berserkCombo or {}
    Battle.subState = "BERSERK_RHYTHM"
    -- 광폭 연타 동안 적 코앞에 붙어서 연타하도록 돌격 위치 유지
    local heroActor = GetSlotActor(Battle.activeSlot)
    local targetEnemy = GetSelectedEnemy()
    if heroActor and heroActor:IsValid() and targetEnemy then
        local base = SLOT_POSITIONS[Battle.activeSlot]
        local ePos = GetEnemyPos(targetEnemy)
        local dx, dy = ePos.x - base.x, ePos.y - base.y
        local dist = math.sqrt(dx * dx + dy * dy)
        local dir = Dir2DToEnemy(base, targetEnemy)
        local reach = math.max(2.4, dist - 1.65)
        heroActor.Location = base + FVector(dir.x * reach, dir.y * reach, 0.0)
        SetActionHome(heroActor)
    end
    Battle.rhythmClock = BattleClock.New()
    -- 첫 타의 히트스톱이 끝난 뒤부터 박자를 센다
    -- 첫 타 마름모가 사라지고 FOLLOWUP_UI_GAP_SEC 뒤에 리듬 마름모를 띄운다. 그동안 박자 시계도 멈춰 첫 박자 준비 시간을 온전히 준다
    Battle.rhythmUiDelay = DIAMOND_FADE_SEC + FOLLOWUP_UI_GAP_SEC
    local hitstopMs = (grade == "PERFECT" and JUDGE_CFG.perfectHitstopMs) or (grade == "GOOD" and JUDGE_CFG.goodHitstopMs) or 0.0
    Battle.rhythmClock:Pause(math.max(hitstopMs, Battle.rhythmUiDelay * 1000.0), "followup_ui")
    Battle.rhythmBeatIdx = 1
    Battle.rhythmExtraHits = 0
    Battle.rhythmTotalDmg = firstHitDmg or 0
    Battle.rhythmMaxHits = bCfg.maxExtraHits or 5
    Battle.rhythmLeadInMs = bCfg.leadInMs or 750.0
    Battle.rhythmIntervalMs = bCfg.beatIntervalMs or 580.0
    local hasSoftSkill = (Battle.softSkillTurns and Battle.softSkillTurns > 0)
    local baseHalf = bCfg.beatHalfMs or 130.0
    Battle.rhythmHalfMs = BattleClock.ClampHalfWindowMs(baseHalf * (hasSoftSkill and (JUDGE_CFG.softSkillMult or 1.3) or 1.0))
    Battle.rhythmLastBeat = 0
    S.InputLock = 0.14
    SetChildVisible(W.Battle, "TimingPanel", Run.debugJudgeWindow and true or false)
    SetTimingZoneVisual(false)
    SetChildText(W.Battle, "TimingPrompt",
        string.format("광폭 연타 리듬! [1/%d타] 바늘이 중앙에 올 때 [SPACE / 클릭]!", Battle.rhythmMaxHits))
    SetChildText(W.Battle, "TimingResult",
        string.format("누적 피해: %d  |  추가 타격: 0 / %d (허용 ±%.0fms · 놓치면 종료)", Battle.rhythmTotalDmg, Battle.rhythmMaxHits, Battle.rhythmHalfMs))
end

local function SoftSkillMult()
    return (Battle.softSkillTurns or 0) > 0 and (JUDGE_CFG.softSkillMult or 1.3) or 1.0
end

-- 바늘은 12시에서 시계방향 한 바퀴만 돈다. 빨간 변 끝(+outerMs, 12시)을 지나면 true (타임아웃 MISS)
local function AdvanceTimingNeedle(realDt)
    Battle.timingPos = math.min(0.98, Battle.timingPos + Battle.timingSpeed * realDt)
    local offsetMs = (Battle.timingPos - 0.5) / Battle.timingSpeed * 1000.0
    local edgeMs = 0.45 / Battle.timingSpeed * 1000.0
    local softMult = SoftSkillMult()
    local outerMs
    if Battle.subState == "SNIPE_AIM" then
        outerMs = BattleClock.ClampHalfWindowMs((Battle.snipeTier.halfMs or 180.0) * softMult)
        View.NeedleSnipe(offsetMs, outerMs, Battle.snipeTierIdx or 1, edgeMs, "SPACE",
            string.format("정밀사격 x%.1f", Battle.snipeTier and Battle.snipeTier.mult or 2.0), Battle.activeSlot)
    else
        outerMs = BattleClock.ClampHalfWindowMs(JUDGE_CFG.attackGoodMs * softMult)
        local diamondSub = (Battle.pendingAction == "BERSERK_COMBO") and "광폭 연타 첫 타"
            or ((Battle.pendingAction == "LIGHTNING_STRIKE")
                and string.format("낙뢰 %d/%d타", (Battle.lightningHits or 0) + 1, Battle.lightningMaxHits or 3))
            or ((Battle.pendingAction == "ICE_SPEAR") and "얼음")
            or "공격 타이밍"
        View.NeedleTwoZones(offsetMs,
            BattleClock.ClampHalfWindowMs(JUDGE_CFG.attackPerfectMs * softMult),
            outerMs, edgeMs,
            true, "SPACE", diamondSub, Battle.activeSlot)
    end
    return offsetMs > outerMs + 30.0 or Battle.timingPos >= 0.98
end

-- 음수 = 빠름, 양수 = 늦음
local function GetTimingOffsetMs()
    return (Battle.timingPos - 0.5) / math.max(0.2, Battle.timingSpeed or 1.15) * 1000.0
end

-- timedOut: 바늘이 끝까지 갈 때까지 누르지 않음 -> 위치와 상관없이 MISS
local function ConfirmTimingInput(timedOut)
    if S.State ~= "BATTLE" or Battle.subState ~= "TIMING_INPUT" then return end
    local hasSoftSkill = (Battle.softSkillTurns and Battle.softSkillTurns > 0)
    local multWin = hasSoftSkill and (JUDGE_CFG.softSkillMult or 1.3) or 1.0
    local offsetMs = GetTimingOffsetMs()

    local grade, mult, baseApGain = Judge.JudgeAttackOffset(timedOut and math.huge or offsetMs, multWin, JUDGE_CFG)
    local isBasicAttack = (Battle.pendingAction == "ATTACK")
    local apGain = 0
    if grade == "PERFECT" then
        Run.perfectHits = Run.perfectHits + 1
    elseif grade == "GOOD" then
        Run.greatHits = Run.greatHits + 1
    end
    -- COMBAT-09 (확정 3A): 기본 공격은 판정 등급 무관 본인 AP +1 고정 (PERFECT는 배율·타격감만)
    if isBasicAttack then
        apGain = AP_CFG.basicAttackGain or 1
        AddBattleAP(apGain, "BASIC_ATTACK")
    elseif grade == "PERFECT" and JUDGE_CFG.skillPerfectGrantsAp then
        apGain = AP_CFG.perfectGain or baseApGain or 1
        AddBattleAP(apGain, "SKILL_PERFECT")
    end

    local label
    if grade == "PERFECT" then
        label = apGain > 0 and "PERFECT!! (x1.5 · AP +1)" or "PERFECT!! (x1.5)"
    elseif grade == "GOOD" then
        label = apGain > 0 and "GOOD! (x1.2 · AP +1)" or "GOOD! (x1.2)"
    else
        label = apGain > 0 and "MISS (x1.0 · AP +1)" or "MISS (x1.0)"
    end

    Emit("Battle.AttackJudge", {
        slotIdx = Battle.activeSlot,
        enemyIdx = Battle.selectedEnemyIdx,
        action = Battle.pendingAction,
        grade = grade,
        mult = mult,
        apGain = apGain,
        offsetMs = (not timedOut) and offsetMs or nil,
    })

    -- 6.2 광폭 연타: 첫 타 즉시 적중 후 0.4초 박자 리듬 연타로 진입!
    if Battle.pendingAction == "BERSERK_COMBO" then
        local active = GetActiveHero()
        local targetEnemy = GetSelectedEnemy()
        local baseDmg = math.max(1, math.floor(GetHeroEffectiveAtk(active) * mult + 0.5))
        local dealt = ApplyHeroDamageWithBuffs(Battle.activeSlot, targetEnemy, baseDmg, "BERSERK_FIRST", false, grade)
        SetBattleAnim(GetSlotActor(Battle.activeSlot), "DoSkill", true)
        SafePlayVFX(Actors.BattleVFX_Enemy, GetEnemyPos(targetEnemy) + FVector(0, 0, 1.45), 1.7)
        if grade == "MISS" then
            SafePlaySound(SOUNDS.hit, 0.7, 1.0)
            StartCameraShake(0.35)
        else
            View.AttackImpact(Battle, grade, targetEnemy.idx)
        end
        SetBattleBanner(string.format("광폭 연타 첫 타 %s (-%d)!", grade, dealt), 0.75)
        RefreshBattleUI()

        if AreAllEnemiesDead() or (targetEnemy and targetEnemy.hp <= 0) then
            active.acted = true
            Run.totalTurns = Run.totalTurns + 1
            SetChildVisible(W.Battle, "TimingPanel", false)
            CheckPostDamageFlow(false)
            return
        end
        StartBerserkRhythm(dealt, grade)
        return
    end

    -- 마법사 2번 마법 낙뢰: 타이밍 바에 맞춰 누를 때마다 즉시 번개 낙하 (기본 3회)
    if Battle.pendingAction == "LIGHTNING_STRIKE" then
        local active = GetActiveHero()
        local targetEnemy = GetSelectedEnemy()
        local lCfg = SKILL_CFG.lightningStrike or {}
        local maxHits = Battle.lightningMaxHits or lCfg.maxHits or 3
        Battle.lightningHits = (Battle.lightningHits or 0) + 1

        if grade ~= "MISS" and targetEnemy then
            Battle.lightningSuccess = (Battle.lightningSuccess or 0) + 1
            Launch3DRangedProjectile(Battle.activeSlot, targetEnemy, "LIGHTNING", 0.24)
            local perHitMult = (active and active.skill2Mult) or lCfg.perHitMult or 0.70
            local baseDmg = math.max(1, math.floor(GetHeroEffectiveAtk(active) * perHitMult * mult + 0.5))
            local dealt = ApplyHeroDamageWithBuffs(
                Battle.activeSlot, targetEnemy, baseDmg, "LIGHTNING_STRIKE", lCfg.isAoe ~= false, grade
            )
            Battle.lightningTotalDmg = (Battle.lightningTotalDmg or 0) + dealt
            if S.HasEvoFeature("anim") then
                SetBattleAnim(GetSlotActor(Battle.activeSlot), "DoSkill", true)
            end
            SafePlayVFX(Actors.BattleVFX_Enemy, GetEnemyPos(targetEnemy) + FVector(0, 0, 1.55), 1.8)
            View.AttackImpact(Battle, grade, targetEnemy.idx)
            SetBattleBanner(string.format("낙뢰 %d/%d타 %s (-%d)!", Battle.lightningHits, maxHits, grade, dealt), 0.75)
        else
            SafePlaySound(SOUNDS.step, 0.5, 0.7)
            SetBattleBanner(string.format("낙뢰 %d/%d타 MISS! (불발)", Battle.lightningHits, maxHits), 0.65)
        end
        RefreshBattleUI()

        if AreAllEnemiesDead() or Battle.lightningHits >= maxHits then
            active.acted = true
            Run.totalTurns = Run.totalTurns + 1
            SetChildVisible(W.Battle, "TimingPanel", false)
            SetBattleAnim(GetSlotActor(Battle.activeSlot), "IsCasting", false)
            Battle.log1 = string.format("[%s] 낙뢰 완료! (%d/%d 적중 · 총 %d DMG)",
                active.name, Battle.lightningSuccess or 0, maxHits, Battle.lightningTotalDmg or 0)
            Battle.log2 = string.format("AP: %d/%d", Battle.ap or 0, Battle.maxAp or 5)
            SetBattleBanner(string.format("낙뢰 완료! %d/%d 적중 · 총 %d DMG",
                Battle.lightningSuccess or 0, maxHits, Battle.lightningTotalDmg or 0), 1.1)
            RefreshBattleUI()
            WaitSkillVfxThenAdvance((Battle.lightningSuccess or 0) > 0 and SKILL_VFX_TAIL_SEC.LIGHTNING_STRIKE or SKILL_VFX_TAIL_SEC.MISS)
            return
        end

        -- 다음 낙뢰 타수 준비 (마름모 타이밍바 새 바퀴 + 새 위치)
        Battle.timingPos = 0.05
        S.InputLock = 0.14
        SetChildText(W.Battle, "TimingPrompt",
            string.format("[낙뢰 %d/%d] 번개가 떨어질 타이밍에 [SPACE / 클릭]!", Battle.lightningHits + 1, maxHits))
        SetChildText(W.Battle, "TimingResult",
            string.format("누적 피해: %d  |  적중: %d / %d", Battle.lightningTotalDmg or 0, Battle.lightningSuccess or 0, maxHits))
        View.AttackTimingStart()
        return
    end

    -- 마법사 3번 마법 얼음: 판정 1회, 고른 적 1명에게 ATK x skill3Mult x 등급 배율 (MISS는 불발)
    if Battle.pendingAction == "ICE_SPEAR" then
        local active = GetActiveHero()
        local targetEnemy = GetSelectedEnemy()
        local iCfg = SKILL_CFG.iceSpear or {}
        active.acted = true
        Run.totalTurns = Run.totalTurns + 1
        SetChildVisible(W.Battle, "TimingPanel", false)
        SetBattleAnim(GetSlotActor(Battle.activeSlot), "IsCasting", false)
        if grade ~= "MISS" and targetEnemy then
            Launch3DRangedProjectile(Battle.activeSlot, targetEnemy, "ICE", 0.28)
            local perMult = active.skill3Mult or iCfg.mult or 1.8
            local baseDmg = math.max(1, math.floor(GetHeroEffectiveAtk(active) * perMult * mult + 0.5))
            local dealt = ApplyHeroDamageWithBuffs(Battle.activeSlot, targetEnemy, baseDmg, "ICE_SPEAR", iCfg.isAoe == true, grade)
            if S.HasEvoFeature("anim") then
                SetBattleAnim(GetSlotActor(Battle.activeSlot), "DoSkill", true)
            end
            View.AttackImpact(Battle, grade, targetEnemy.idx)
            BattleCam.Punch(0.22, 0.04, 0.11, 0.24)
            Battle.log1 = string.format("[%s] %s %s! (-%d)", active.name, active.skill3Name or "얼음", grade, dealt)
            SetBattleBanner(string.format("%s %s! (-%d)", active.skill3Name or "얼음", grade, dealt), 1.0)
        else
            SafePlaySound(SOUNDS.step, 0.5, 0.7)
            Battle.log1 = string.format("[%s] %s MISS! (불발)", active.name, active.skill3Name or "얼음")
            SetBattleBanner(string.format("%s MISS! (불발)", active.skill3Name or "얼음"), 0.9)
        end
        Battle.log2 = string.format("AP: %d/%d", Battle.ap or 0, Battle.maxAp or 5)
        RefreshBattleUI()
        WaitSkillVfxThenAdvance(grade ~= "MISS" and SKILL_VFX_TAIL_SEC.ICE_SPEAR or SKILL_VFX_TAIL_SEC.MISS)
        return
    end

    Run.totalTurns = Run.totalTurns + 1
    Battle.pendingJudge = grade
    ExecutePlayerDamage(mult, label)
end

-- 6.3 정밀사격 조준 판정 (칸 맞추면 배율 피해, 벗어나면 0 DMG)
local function ConfirmSnipeAim(timedOut)
    if S.State ~= "BATTLE" or Battle.subState ~= "SNIPE_AIM" then return end
    local active = GetActiveHero()
    local targetEnemy = GetSelectedEnemy()
    local tier = Battle.snipeTier or { halfMs = 120.0, mult = 2.0, label = "차징 없음 (x2.0)" }
    local hasSoftSkill = (Battle.softSkillTurns and Battle.softSkillTurns > 0)
    local allowedHalfMs = BattleClock.ClampHalfWindowMs(
        (tier.halfMs or 120.0) * (hasSoftSkill and (JUDGE_CFG.softSkillMult or 1.3) or 1.0)
    )
    local signedMs = GetTimingOffsetMs()
    local offsetMs = math.abs(signedMs)

    SetChildVisible(W.Battle, "TimingPanel", false)
    View.SnipeEnd(not timedOut)
    Run.totalTurns = Run.totalTurns + 1

    if (not timedOut) and offsetMs <= allowedHalfMs then
        Run.perfectHits = Run.perfectHits + 1
        local effAtk = GetHeroEffectiveAtk(active)
        local mult = tier.mult or 2.0
        if S.HasEvoFeature("anim") then
            SetBattleAnim(GetSlotActor(Battle.activeSlot), "DoShoot", true)
        end
        Emit("Battle.AttackJudge", {
            slotIdx = Battle.activeSlot, enemyIdx = Battle.selectedEnemyIdx, action = "SNIPE", grade = "PERFECT",
            mult = mult, apGain = 0, offsetMs = signedMs,
        })
        Battle.pendingJudge = "PERFECT"
        ExecutePlayerDamage(mult, string.format("정밀사격 명중!! (x%.1f · 오차 %.0fms)", mult, offsetMs), effAtk, true)
    else
        active.acted = true
        Emit("Battle.AttackJudge", {
            slotIdx = Battle.activeSlot, enemyIdx = Battle.selectedEnemyIdx, action = "SNIPE", grade = "MISS",
            mult = 0.0, apGain = 0, offsetMs = (not timedOut) and signedMs or nil,
        })
        Battle.log1 = string.format("[%s] 정밀사격 빗나감!! (허용 ±%.0fms / 오차 %.0fms → 0 DMG)",
            active.name, allowedHalfMs, offsetMs)
        Battle.log2 = "다음 턴으로 넘어갑니다..."
        SetBattleBanner("정밀사격 MISS! (0 DMG)", 1.05)
        RefreshBattleUI()
        Battle.subState = "POST_SUPPORT"
        Battle.stateTimer = 0.80
    end
end

-- 광폭 연타가 끝나는 모든 경우 (완주, 적 처치, 박자 이탈, 박자 놓침)
local function EndBerserkCombo(log, banner, bannerSec, pressOutGrade)
    local heroActor = GetSlotActor(Battle.activeSlot)
    if heroActor and heroActor:IsValid() then
        local graph = heroActor.GetAnimGraph and heroActor:GetAnimGraph() or nil
        if graph then pcall(graph.SetFloat, graph, "ComboHit", 0) end
        local base = SLOT_POSITIONS[Battle.activeSlot]
        if base then
            heroActor.Location = base
            SetActionHome(heroActor)
        end
    end
    GetActiveHero().acted = true
    Run.totalTurns = Run.totalTurns + 1
    SetChildVisible(W.Battle, "TimingPanel", false)
    if pressOutGrade then
        UI.PlayDiamondKeyPressOut(pressOutGrade)
    else
        UI.HideDiamondTiming()
    end
    View.RhythmEnd()
    Battle.log1 = log
    SetBattleBanner(banner, bannerSec)
    RefreshBattleUI()
    WaitSkillVfxThenAdvance(SKILL_VFX_TAIL_SEC.BERSERK_COMBO)
end

-- 6.2 광폭 연타 리듬 입력 판정
local function ConfirmBerserkBeatInput()
    if S.State ~= "BATTLE" or Battle.subState ~= "BERSERK_RHYTHM" then return end
    local active = GetActiveHero()
    local targetEnemy = GetSelectedEnemy()
    local bCfg = SKILL_CFG.berserkCombo or {}
    local nowMs = Battle.rhythmClock:NowMs()
    local targetMs = GetBerserkBeatTargetMs(Battle.rhythmBeatIdx)
    local offsetMs = nowMs - targetMs

    if math.abs(offsetMs) <= Battle.rhythmHalfMs then
        Battle.rhythmExtraHits = Battle.rhythmExtraHits + 1
        Run.perfectHits = Run.perfectHits + 1
        local extraDmg = math.max(1, math.floor(GetHeroEffectiveAtk(active) * (bCfg.extraHitMult or 0.60) + 0.5))
        local dealt = ApplyHeroDamageWithBuffs(Battle.activeSlot, targetEnemy, extraDmg, "BERSERK_EXTRA", false)
        Battle.rhythmTotalDmg = Battle.rhythmTotalDmg + dealt

        local heroActor = GetSlotActor(Battle.activeSlot)
        if heroActor and heroActor:IsValid() then
            local graph = heroActor.GetAnimGraph and heroActor:GetAnimGraph() or nil
            if graph then pcall(graph.SetFloat, graph, "ComboHit", Battle.rhythmExtraHits) end
            PlayAction(heroActor, "Attack", { Target = GetEnemyActor(targetEnemy), Distance = 0.85, On = true })
        end
        Emit("Battle.AttackJudge", {
            slotIdx = Battle.activeSlot,
            enemyIdx = targetEnemy and targetEnemy.idx or Battle.selectedEnemyIdx or 1,
            action = "BERSERK_EXTRA",
            grade = "PERFECT",
            mult = bCfg.extraHitMult or 0.60,
            apGain = 0,
            offsetMs = nil,
        })
        SafePlayVFX(Actors.BattleVFX_Enemy, GetEnemyPos(targetEnemy) + FVector(0, 0, 1.4), 1.5)
        SafePlaySound(SOUNDS.hit, 0.8, math.min(1.6, 1.0 + Battle.rhythmExtraHits * 0.1))
        StartCameraShake(0.32)
        SetBattleBanner(string.format("광폭 연타 +%d타!! (-%d DMG)", Battle.rhythmExtraHits, dealt), 0.7)
        RefreshBattleUI()

        if AreAllEnemiesDead() or (targetEnemy and targetEnemy.hp <= 0) or Battle.rhythmExtraHits >= Battle.rhythmMaxHits then
            EndBerserkCombo(
                string.format("[%s] 광폭 연타 완료!! 추가 %d타 · 총 %d DMG!",
                    active.name, Battle.rhythmExtraHits, Battle.rhythmTotalDmg),
                string.format("광폭 연타 완주! 총 %d DMG!", Battle.rhythmTotalDmg), 1.1, "PERFECT")
            return
        end

        Battle.rhythmBeatIdx = Battle.rhythmBeatIdx + 1
        UI.RelocateDiamondTiming(Battle.activeSlot)
        SetChildText(W.Battle, "TimingPrompt",
            string.format("광폭 연타 리듬! [%d/%d타] 0.4초 박자에 [SPACE / 클릭]!", Battle.rhythmBeatIdx, Battle.rhythmMaxHits))
        SetChildText(W.Battle, "TimingResult",
            string.format("누적 피해: %d  |  추가 타격: %d / %d", Battle.rhythmTotalDmg, Battle.rhythmExtraHits, Battle.rhythmMaxHits))
    else
        -- 박자 이탈 -> 즉시 종료
        SafePlaySound(SOUNDS.step, 0.5, 0.7)
        EndBerserkCombo(
            string.format("[%s] 광폭 연타 종료 (추가 %d타 · 총 %d DMG, 박자 오차 %+dms)",
                active.name, Battle.rhythmExtraHits, Battle.rhythmTotalDmg, math.floor(offsetMs + 0.5)),
            string.format("광폭 연타 종료 (추가 %d타 · %d DMG)", Battle.rhythmExtraHits, Battle.rhythmTotalDmg), 1.0, "MISS")
    end
end

-- ============================================================================
-- 실시간 적 턴: jrpg_battle_judge + jrpg_battle_clock 연동 (A/D/W/S 회피, E 쳐내기)
-- ============================================================================
-- 예고 방식마다 필요한 진화 기능. 앞에 있는 것부터 하나만 안내한다
local TELEGRAPH_TAGS = {
    { key = "flash",   feature = "light",       tag = "[눈부심!] " },
    { key = "feint",   feature = "anim",        tag = "[페인트 주의!] " },
    { key = "shadow",  feature = "shadow",      tag = "[공중낙하!] " },
    { key = "audio",   feature = "audio",       tag = "[소리큐] " },
    { key = "weapon",  feature = "static_mesh", tag = "[무기예고] " },
    { key = "pattern", feature = "texture",     tag = "[무늬예고] " },
}

local INPUT_LOCK_REASONS = {
    out_of_window    = "타이밍이 어긋남",
    unsafe_direction = "공격받는 칸",
    element_blocked  = "이 속성은 막을 수 없는 키",
}

-- 연타 중인 적의 위치. signedMs = 타격까지 남은 시간(음수), leadMs = 앞 타격이 끝난 뒤부터 이 타격까지의 시간
-- 간격이 짧으면 동작을 빠르게 줄여서 처음부터 끝까지 보여 준다. 반환: 대상 쪽으로 나간 거리, 높이
local ENEMY_RECOVER_MS = 160.0
local ENEMY_MOTION_MS  = 550.0
local function EnemyAttackOffset(signedMs, leadMs, useFeint, useShadowDrop)
    if signedMs > 0.0 then
        return 1.9 * math.max(0.0, 1.0 - signedMs / ENEMY_RECOVER_MS), 0.0
    end
    local ms = signedMs / math.max(0.1, math.min(1.0, leadMs / ENEMY_MOTION_MS))
    if useShadowDrop then
        if ms < -ENEMY_MOTION_MS then return 0.0, 0.0 end
        local t = (ms + ENEMY_MOTION_MS) / ENEMY_MOTION_MS
        return t * 1.9, math.sin(t * math.pi) * 4.2
    end
    if ms >= -120.0 then
        return -0.65 + 2.55 * math.sin((ms + 120.0) / 120.0 * math.pi * 0.5), 0.0
    elseif ms >= -340.0 then
        return -0.65 * math.sin((ms + 340.0) / 220.0 * math.pi * 0.5), 0.0
    elseif useFeint and ms >= -540.0 then
        return 1.15 * math.sin((ms + 540.0) / 200.0 * math.pi), 0.0   -- 가짜 돌진
    end
    return 0.0, 0.0
end

local function GetSafeHintText(preset, allowVertical, hit)
    local elem = hit and hit.element or "none"
    local tag = ""
    for _, t in ipairs(TELEGRAPH_TAGS) do
        if HasTelegraph(hit, t.key) and HasBattleFeature(t.feature) then
            tag = t.tag
            break
        end
    end

    if elem == "fire" then
        if preset == "VERTICAL" then return tag .. "화염! 좌/우 [A/D] 회피만 가능 (쳐내기 불가!)" end
        if preset == "HORIZONTAL" then return tag .. (allowVertical and "화염! 상/하 [W/S] 회피만 가능!" or "화염! 2D 구간 회피 불가!") end
        return tag .. (allowVertical and "화염! [A/D/W/S] 회피만 가능 (쳐내기 불가!)" or "화염! [A/D] 회피만 가능!")
    elseif elem == "electric" then
        return tag .. "전기! [E] 쳐내기만 가능 (회피 불가!)"
    end

    if preset == "VERTICAL" then
        return tag .. "좌/우 회피 [A / D]  또는  [E] 쳐내기"
    elseif preset == "HORIZONTAL" then
        return tag .. (allowVertical and "상/하 회피 [W / S]  또는  [E] 쳐내기" or "2D 구간: [E] 쳐내기만 가능!")
    elseif preset == "SINGLE" then
        return tag .. (allowVertical and "아무 방향 [A/D/W/S] 회피  또는  [E] 쳐내기" or "좌/우 [A / D] 회피  또는  [E] 쳐내기")
    elseif preset == "ALL_CELLS" then
        return tag .. "전칸 위험! [E] 쳐내기만 가능!!"
    end
    return tag .. "[A/D/W/S] 회피  또는  [E] 쳐내기"
end

-- ── 적 공격 모션 ↔ 판정 시각 맞추기 (EVO-08) ─────────────────────────────
-- 타격 하나에 틀 공격 bool. nil이면 모션 없음(순차 브레스의 2타 이후 등)
local function EnemyAnimBoolFor(h, index, pat, hitCount, isAoe, g)
    local want = h.anim or pat.animAction
    if want == "None" then return nil end
    if want == "Skill" or (want == nil and isAoe) then return "DoSkill" end
    local has2 = g and g:GetBool("AnimSet_HasAttack2", false)
    local has3 = g and g:GetBool("AnimSet_HasAttack3", false)
    if want == "Attack2" and has2 then return "DoAttack2" end
    if want == "Attack3" and has3 then return "DoAttack3" end
    -- 같은 동작 연타("Attack" 반복)도 타격마다 다른 상태로 넣어야 앞 휘두름을 끊고 새로 휘두른다
    if hitCount >= 2 and (want == nil or want == "Attack") and (has2 or has3) then
        local cyc = ((index - 1) % (has3 and 3 or 2)) + 1
        if cyc == 2 and has2 then return "DoAttack2" end
        if cyc == 3 and has3 then return "DoAttack3" end
    end
    return "DoAttack"
end

-- 신호를 켠 뒤 실제로 맞는 순간까지(ms). 스켈레탈 모델은 클립에서 잰 값(jrpg_evo_enemy BuildGraph), 없으면 데이터·기본값
local ENEMY_TWEEN_LEAD_MS = { DoSkill = 380.0, Default = 270.0, FloatCast = 420.0 }
local function EnemyAnimLeadMs(g, animBool, h, pat, enemy)
    local fromClip = g and g:GetFloat("AnimSet_HitMs_" .. animBool, -1) or -1
    if fromClip > 0 then return fromClip end
    if h.animLeadMs or pat.animLeadMs then return h.animLeadMs or pat.animLeadMs end
    if enemy and enemy.isFinalBoss then return ENEMY_TWEEN_LEAD_MS.FloatCast end
    return animBool == "DoSkill" and ENEMY_TWEEN_LEAD_MS.DoSkill or ENEMY_TWEEN_LEAD_MS.Default
end

-- 클립이 맞는 순간보다 판정이 먼저 오지 않게 타격 시각을 뒤로 민다 (패턴 원본은 그대로, 복사본을 돌려준다)
--   첫 타: 턴 시작 뒤에 모션을 시작할 수 있게. 다음 타: 앞 타격이 맞은 뒤에 다음 휘두름을 시작하게
local ENEMY_ANIM_GAP_MS = 60.0
local function AlignHitsToClips(pat, enemy, isAoe)
    local actor = GetEnemyActor(enemy)
    local g = actor and actor:IsValid() and actor.GetAnimGraph and actor:GetAnimGraph()
    local src = pat.hits or {}
    local hits, shift, prevTime = {}, 0.0, 0.0
    for i, h in ipairs(src) do
        local copy = {}
        for k, v in pairs(h) do copy[k] = v end
        local t = (h.timeMs or 0) + shift
        local animBool = EnemyAnimBoolFor(h, i, pat, #src, isAoe, g)
        if animBool then
            local need = prevTime + EnemyAnimLeadMs(g, animBool, h, pat, enemy) + ENEMY_ANIM_GAP_MS
            if t < need then shift, t = shift + (need - t), need end
        end
        copy.timeMs, prevTime = t, t
        hits[i] = copy
    end
    if shift <= 0 then return pat end
    local out = {}
    for k, v in pairs(pat) do out[k] = v end
    out.hits = hits
    return out
end

local function ApplyDefenseJudgeEvent(payload)
    local enemy = GetActiveEnemy()
    -- 타격마다 대상이 다를 수 있다 (순차 전체 공격은 한 타에 한 명). 판정 이벤트가 알려준 대상만 맞는다
    local targetSlots = payload.targetSlots or Battle.rtTargetSlots or { 1 }
    local isAoe = (#targetSlots > 1)
    local primarySlot = targetSlots[1] or 1
    local primaryHero = Run.party[primarySlot]

    if payload.result == "PARRY" then
        Run.parryCount = (Run.parryCount or 0) + 1
        Run.perfectHits = (Run.perfectHits or 0) + 1
        Battle.rtParryCount = (Battle.rtParryCount or 0) + 1
        if Battle.stats then Battle.stats.parry = (Battle.stats.parry or 0) + 1 end
        local apGain = 0
        local perGain = payload.apGain or AP_CFG.parryGain or 1
        for _, slot in ipairs(targetSlots) do
            local defender = Run.party[slot]
            if defender and defender.hp > 0 then
                local g = AddHeroAP(defender, perGain, "PARRY")
                if g > apGain then apGain = g end
            end
        end
        for _, slot in ipairs(targetSlots) do
            if Run.party[slot] and Run.party[slot].hp > 0 then
                PlayAction(GetSlotActor(slot), "Parry", { Target = GetEnemyActor(enemy) })
                SafePlayVFX(Actors.BattleVFX_Hero, SLOT_POSITIONS[slot] + FVector(0, 0, 1.3), 1.8)
            end
        end

        -- COMBAT-09 (확정 1A): 연타의 모든 타격을 쳐냈을 때(단발은 즉시) 시퀀스 종료 직후 0.2초 뒤 대형 카운터 반격 발동
        local totalHits = payload.hitTotal or #(Battle.rtSeq and Battle.rtSeq.hits or {})
        local hitIdx = payload.hitIdx or 1
        if totalHits > 0 and hitIdx >= totalHits and (Battle.rtParryCount or 0) >= totalHits then
            local counterSlots = {}
            for _, s in ipairs(targetSlots) do
                if Run.party[s] and Run.party[s].hp > 0 then table.insert(counterSlots, s) end
            end
            if #counterSlots > 0 and enemy and enemy.hp > 0 then
                Battle.rtPendingCounter = {
                    slots     = counterSlots,
                    enemyIdx  = enemy.idx,
                    totalHits = totalHits,
                }
            end
        end

        Battle.rtResultText = string.format("PARRY!! AP +%d (오차 %+dms)",
            apGain, math.floor((payload.offsetMs or 0) + 0.5))
        SetBattleBanner(string.format("PARRY!! AP +%d", apGain), 0.75)
        Battle.log1 = string.format("[%d/%d타] 쳐내기 성공! (%s AP %d/%d)",
            hitIdx, totalHits,
            primaryHero and primaryHero.name or "아군",
            primaryHero and (primaryHero.ap or 0) or 0,
            primaryHero and (primaryHero.maxAp or AP_CFG.max or 9) or (AP_CFG.max or 9))

    elseif payload.result == "DODGE" then
        Run.dodgeCount = (Run.dodgeCount or 0) + 1
        Run.perfectHits = (Run.perfectHits or 0) + 1
        if Battle.stats then Battle.stats.dodge = (Battle.stats.dodge or 0) + 1 end
        Battle.rtDodgeRecenterTimer = 0.28
        Battle.rtDodgeKey = payload.dir or "A"
        local dk = Battle.rtDodgeKey
        for _, slot in ipairs(targetSlots) do
            if Run.party[slot] and Run.party[slot].hp > 0 then
                local ha = GetSlotActor(slot)
                if dk == "A" then
                    PlayAction(ha, "Dodge", { Dir = "Left" })
                elseif dk == "D" then
                    PlayAction(ha, "Dodge", { Dir = "Right" })
                elseif dk == "W" then
                    PlayAction(ha, "Jump")
                elseif dk == "S" then
                    PlayAction(ha, "Crouch")
                else
                    PlayAction(ha, "Dodge", { Dir = "Left" })
                end
                SafePlayVFX(Actors.BattleVFX_Hero, SLOT_POSITIONS[slot] + FVector(0, 0, 1.2), 1.35)
            end
        end

        Battle.rtResultText = string.format("DODGE [%s]!! 0 DMG (오차 %+dms)",
            payload.dir or "?", math.floor((payload.offsetMs or 0) + 0.5))
        SetBattleBanner(string.format("DODGE [%s]! (0 DMG)", payload.dir or ""), 0.75)
        Battle.log1 = string.format("[%d/%d타] 완벽 회피! (0 DMG)",
            payload.hitIdx or 1, payload.hitTotal or #(Battle.rtSeq and Battle.rtSeq.hits or {}))

    else -- HIT
        local rawDmg = math.max(1, payload.damage or (enemy and enemy.atk or 14))
        local totalDealt = 0
        local targetStillAlive = false
        for _, slot in ipairs(targetSlots) do
            local m = Run.party[slot]
            if m and m.hp > 0 then
                local dmg = math.max(1, rawDmg + math.random(-1, 2))
                m.hp = math.max(0, m.hp - dmg)
                Run.totalDamageTaken = Run.totalDamageTaken + dmg
                if Battle.stats then Battle.stats.taken = (Battle.stats.taken or 0) + dmg end
                totalDealt = totalDealt + dmg
                if m.hp > 0 then targetStillAlive = true end
                SetBattleAnim(GetSlotActor(slot), m.hp <= 0 and "IsDead" or "DoHit", true)
                SafePlayVFX(Actors.BattleVFX_Hero, SLOT_POSITIONS[slot] + FVector(0, 0, 1.3), 1.5)
                Emit("Battle.DamageApplied", {
                    side = "ALLY",
                    slotIdx = slot,
                    amount = dmg,
                    isHeal = false,
                    isCounter = false,
                    isDead = (m.hp <= 0),
                    element = (payload.element and payload.element ~= "none") and payload.element or nil,
                })
            end
        end
        local targetName = isAoe and "파티 전원" or (primaryHero and primaryHero.name or "아군")
        Battle.rtResultText = string.format("HIT!! %s -%d HP", targetName, totalDealt)
        SetBattleBanner(string.format("피격! %s -%d HP", targetName, totalDealt), 0.85)
        Battle.log1 = string.format("[%d/%d타] %s 피격 -%d HP!",
            payload.hitIdx or 1, payload.hitTotal or #(Battle.rtSeq and Battle.rtSeq.hits or {}), targetName, totalDealt)

        -- 단일 대상이 쓰러지면 남은 연타 중단 (순차 전체 브레스는 남은 아군에게 계속 진행)
        if (not isAoe) and (not Battle.rtIsSeqAllies) and (not targetStillAlive) and Battle.rtSeq then
            Battle.rtSeq:Abort()
        end
    end

    SetChildText(W.Battle, "TimingResult", Battle.rtResultText or "")
    RefreshBattleUI()
end

BeginEnemyTurn = function(enemyIdx)
    local e = Battle.enemies and Battle.enemies[enemyIdx or Battle.activeEnemyIdx or 1]
    if not e or e.hp <= 0 then
        AdvanceTurn()
        return
    end
    Battle.activeEnemyIdx = e.idx
    e.acted = true
    PositionBattleTurnMarker(true, false)

    -- 보스 페이즈 2 짝수 라운드 예고(차지)
    if e.usesPrototypePhase and Battle.bossPhase == 2 and not Battle.enemyCharged and (Battle.round % 2 == 0) then
        Battle.subState = "ENEMY_CHARGE"
        Battle.stateTimer = 1.05
        Battle.enemyCharged = true
        SetBattleAnim(GetEnemyActor(e), "DoSkill", true)
        SafePlayVFX(Actors.BattleVFX_Enemy, GetEnemyPos(e) + FVector(0, 0, 1.8), 2.3)
        StartCameraShake(0.6)
        SafePlaySound(SOUNDS.heavy, 0.7, 0.75)
        Battle.log1 = e.name .. "가 심연의 마력을 응축하고 있다!!"
        Battle.log2 = "다음 행동에서 파티 전체 3연타 메테오 발동! [E] 쳐내기 준비!"
        SetBattleBanner("⚠ 보스 전체 3연타 예고! [E] 쳐내기 준비!", 1.25)
        RefreshBattleUI()
        return
    end

    local alive = GetAliveActiveSlots()
    if #alive == 0 then
        AdvanceTurn()
        return
    end

    -- 패턴 선택
    local pattern
    if e.usesPrototypePhase and Battle.enemyCharged then
        Battle.enemyCharged = false
        pattern = DEFAULT_PATTERNS.boss_aoe
    else
        pattern = PickPattern(e)
    end

    local isAoe = (pattern.targetRule == "all_allies")
    local isSeqAllies = (pattern.targetRule == "seq_allies")
    local targetSlots = PickTargetSlots(pattern, alive)

    -- 순차 전체 공격(예: 9보스 드래곤 브레스): 살아 있는 아군 1→2→3번에게 순차적으로 회피/쳐내기 판정 생성
    local runPattern = pattern
    if isSeqAllies then
        local tpl = (pattern.hits and pattern.hits[1]) or {}
        local baseMs = pattern.seqBaseMs or tpl.timeMs or 960
        local stepMs = pattern.seqStepMs or 680
        local seqHits = {}
        for i, slot in ipairs(targetSlots) do
            seqHits[i] = {
                timeMs      = baseMs + (i - 1) * stepMs,
                cells       = tpl.cells or "HORIZONTAL",
                dmgMult     = tpl.dmgMult or 1.0,
                telegraph   = tpl.telegraph or { "grid", "particle" },
                element     = tpl.element or "none",
                vfx         = tpl.vfx or pattern.vfx,
                targetSlots = { slot },
                anim        = (i == 1) and (pattern.animAction or "Skill") or "None",
                animLeadMs  = (i == 1) and (pattern.animLeadMs or 680) or nil,
                windowMult  = tpl.windowMult,
            }
        end
        runPattern = {
            id         = pattern.id,
            name       = pattern.name,
            targetRule = pattern.targetRule,
            warnLeadMs = pattern.warnLeadMs or 600,
            windowMult = pattern.windowMult,
            animAction = pattern.animAction,
            animLeadMs = pattern.animLeadMs,
            vfx        = pattern.vfx,
            hits       = seqHits,
        }
    end

    runPattern = AlignHitsToClips(runPattern, e, isAoe)

    local primaryHero = Run.party[targetSlots[1]]
    local hasSoftSkill = (Battle.softSkillTurns and Battle.softSkillTurns > 0)
    local hasBlind = (Battle.enemyBlindTurns and Battle.enemyBlindTurns > 0)
    local softMult = hasSoftSkill and (JUDGE_CFG.softSkillMult or 1.3) or 1.0
    local blindMult = hasBlind and (JUDGE_CFG.blindMult or 1.2) or 1.0
    local patWinMult = runPattern.windowMult or 1.0
    local dodgeMult = ((not isAoe) and (not isSeqAllies) and primaryHero and (primaryHero.dodgeMult or 1.0) or 1.0) * softMult * blindMult * patWinMult
    local parryMult = softMult * blindMult * patWinMult
    local allowVertical = S.HasEvoFeature("3d")

    local atkVal = e.atk
    if e.usesPrototypePhase and Battle.bossPhase == 2 then
        atkVal = math.floor(atkVal * 1.20)
    end

    Battle.rtTargetSlots = targetSlots
    Battle.rtIsSeqAllies = isSeqAllies
    Battle.rtIsAoe = isAoe
    Battle.rtPattern = runPattern
    Battle.rtDodgeVisualTimer = 0.0
    Battle.rtDodgeKey = nil
    Battle.gridHitIdx = nil
    Battle.rtCuePlayed = {}
    Battle.rtFlashPlayed = {}
    Battle.rtAnimPlayed = {}
    Battle.rtParryCount = 0
    Battle.rtPendingCounter = nil
    Battle.enemyApproached = false
    Battle.enemyApproachPos = nil
    Battle.rtResultText = isAoe
        and "파티 전원 일괄 방어! 성공 시 전원 회피/쳐내기, 실패 시 전원 피격!"
        or "중앙(노랑=쳐내기 [E] · 하늘=회피 [A/D/W/S])에 맞춰 입력!"

    Battle.rtSeq = Judge.NewSequence({
        pattern       = runPattern,
        enemyAtk      = atkVal,
        targetSlots   = targetSlots,
        allowVertical = allowVertical,
        allowElement  = HasBattleFeature("particle"),
        dodgeMult     = dodgeMult,
        parryMult     = parryMult,
        counterAtk    = primaryHero and GetHeroEffectiveAtk(primaryHero) or 20,
        config        = JUDGE_CFG,
        emit          = function(evName, payload)
            Emit(evName, payload)
            if evName == "Battle.DefenseJudge" then
                ApplyDefenseJudgeEvent(payload)
            elseif evName == "Battle.InputBlocked2D" then
                SafePlaySound(SOUNDS.step, 0.4, 0.6)
                Battle.rtResultText = string.format("2D 구간(진화 %d): [%s] 상/하 회피 잠김! A/D 또는 [E] 쳐내기!",
                    S.GetEvoStage(), payload.key or "W/S")
                SetChildText(W.Battle, "TimingResult", Battle.rtResultText)
            elseif evName == "Battle.InputLocked" then
                SafePlaySound(SOUNDS.step, 0.45, 0.65)
                Battle.rtResultText = string.format("오입력 [%s]! %.0fms 입력 잠금 (%s)",
                    payload.key or "?", payload.lockMs, INPUT_LOCK_REASONS[payload.reason])
                SetChildText(W.Battle, "TimingResult", Battle.rtResultText)
            end
        end,
    })

    S.InputLock = 0.08
    SetChildVisible(W.Battle, "CommandPanel", false)
    SetChildVisible(W.Battle, "TimingPanel", false)
    SetTimingZoneVisual(false)

    -- COMBAT-09 (참고 9): 상단 행동 선언 배너 ("<적 이름>이(가) 공격합니다." / 빠르게 공격합니다.)
    local patName = runPattern.name
    local actionMsg
    if patName and patName ~= "" and patName ~= "공격" and patName ~= "기본 공격" then
        actionMsg = string.format("%s [%s] 공격합니다.", SubjectGa(e.name), patName)
    else
        actionMsg = SubjectGa(e.name) .. " 공격합니다."
    end
    SetBattleBanner(actionMsg, 1.85)

    local targetName = (isAoe or isSeqAllies) and "파티 전원" or (primaryHero and primaryHero.name or "아군")
    local firstHit = Battle.rtSeq.hits[1]
    SetChildText(W.Battle, "TimingPrompt",
        string.format("%s [%s] -> %s | %s",
            e.name, runPattern.name or "연타", targetName,
            GetSafeHintText(firstHit and firstHit.cellPreset or "SINGLE", allowVertical, firstHit)))
    SetChildText(W.Battle, "TimingResult", Battle.rtResultText)

    -- COMBAT-09 (참고 9): 단일 근접 적은 타겟 아군 앞으로 먼저 접근한 뒤 방어 판정 시작
    local shouldApproach = (not isAoe) and (not isSeqAllies) and (not e.isFinalBoss) and (targetSlots[1] ~= nil)
    if shouldApproach then
        local hPos = SLOT_POSITIONS[targetSlots[1]]
        local eBase = GetEnemyPos(e)
        local dirFromHero = Dir2DToPos(hPos, eBase)
        Battle.enemyApproachPos = hPos + FVector(dirFromHero.x * 1.95, dirFromHero.y * 1.95, 0.0)
        Battle.enemyApproached = true
        Battle.subState = "ENEMY_APPROACH"
        Battle.enemyApproachDur = 0.55   -- 간격 2배: 약 7m 접근
        Battle.stateTimer = 0.55
        local ea = GetEnemyActor(e)
        if ea and ea:IsValid() then SetBattleAnim(ea, "IsRunning", true) end
        BattleCam.CloseTwoShot(GetSlotActor(targetSlots[1]), ea, { dist = 2.75, side = -1.10, up = 1.40, blend = 0.34 })
    else
        Battle.subState = "ENEMY_REALTIME"
        SetChildVisible(W.Battle, "TimingPanel", true)   -- 회피·쳐내기 타이밍 바는 적 판정 구간에서 항상 보인다
        if isAoe then BattleCam.WideShot()
        elseif isSeqAllies then BattleCam.Shot("EnemyTurn")
        else BattleCam.CloseTwoShot(GetSlotActor(targetSlots[1] or 1), GetEnemyActor(e), { dist = 2.65, side = -1.10, up = 1.38, blend = 0.30 }) end
    end

    Battle.log1 = string.format("%s의 [%s] (%d연타) -> %s!", e.name, runPattern.name or "공격", #Battle.rtSeq.hits, targetName)
    Battle.log2 = allowVertical and "회피: A/D/W/S  |  쳐내기: E (AP +1 + 반격)" or "2D 단계: A/D 회피 (W/S 잠김)  |  E 쳐내기"
    RefreshBattleUI()
end

-- ============================================================================
-- 전멸 시 대기 파티원 긴급 출전 / 승리 복귀
-- ============================================================================
local function EmergencyTagInReservesIfWiped()
    if #GetAliveActiveSlots() > 0 then return false end
    local subbedNames = {}
    local slotIdx = 1
    for r = 1, #Run.reserve do
        if slotIdx <= 3 and Run.reserve[r] and Run.reserve[r].hp > 0 and S.IsHeroJoined(Run.reserve[r]) then
            local outgoing = Run.party[slotIdx]
            Run.party[slotIdx] = Run.reserve[r]
            Run.reserve[r] = outgoing
            Run.party[slotIdx].acted = false
            SyncBattleSlotActorScale(slotIdx)
            SafePlayVFX(Actors.BattleVFX_Hero, SLOT_POSITIONS[slotIdx] + FVector(0, 0, 1.5), 2.0)
            table.insert(subbedNames, Run.party[slotIdx].display)
            slotIdx = slotIdx + 1
        end
    end
    if #subbedNames > 0 then
        SafePlaySound(SOUNDS.chime, 0.85, 1.3)
        Battle.log1 = "전열 붕괴! 대기 파티원 긴급 출전: " .. table.concat(subbedNames, ", ")
        Battle.log2 = "새로 투입된 동료들이 전선을 이어받습니다!"
        SetBattleBanner("대기 파티원 긴급 출전!!", 1.4)
        return true
    end
    return false
end

-- 기획서 5.1 / AGENTS.md 4장: 레벨업·골드 없음. 쓰러진 아군 HP=1 복귀, 보스 격파 시 전원 완전 회복
local function FinishBattleVictory()
    if Battle.subState == "EVO_REVEAL" or Battle.subState == "DONE" then return end
    ClearRangedProjectile()
    Battle.subState = "DONE"
    local encounterId = Battle.encounterId or "goblin"
    local primary = Battle.enemies and Battle.enemies[1]
    local isBoss = Battle.isBoss
    -- 필드 액터 이름은 조우(ENCOUNTER_DB)에 있다. 없으면 예전처럼 적 템플릿에서 찾는다 (STAGE-03)
    local encounter = EnemyData.ENCOUNTER_DB and EnemyData.ENCOUNTER_DB[encounterId]
    local tmpl = (encounter and encounter.actorName and encounter) or EnemyData.ENEMY_DB[encounterId] or primary

    Battle.summonTurns = 0
    SyncSummonActorVisual()
    for i = 1, 3 do ResetAction(GetSlotActor(i)) end
    for _, e in ipairs(Battle.enemies or {}) do ResetAction(GetEnemyActor(e)) end

    if encounterId == "tutorial" then
        Run.tutorialDone = true
    else
        Run.enemiesDefeated = Run.enemiesDefeated + 1
        Run.defeated[encounterId] = true
        if tmpl and tmpl.actorName and Actors[tmpl.actorName] and Actors[tmpl.actorName]:IsValid() then
            -- 빈 액터(정글 캠퍼스 Enc_ 조우, STAGE-09)는 스켈레탈이 없어 GetAnimGraph가 에러를 낸다
            local okGraph, g = pcall(Actors[tmpl.actorName].GetAnimGraph, Actors[tmpl.actorName])
            if okGraph and g then g:SetBool("IsDefeated", true) end
            Actors[tmpl.actorName].Location = FVector(0, 0, -50.0)
        end
    end

    if isBoss then
        ForEachAllHeroes(function(m)
            m.hp = m.maxHp
        end)
    end
    if Battle.isFinalBoss then
        View.Leave(true)
        BattleCam.Exit()
        M.Flow.EnterEndingCutscene()
    else
        ForEachAllHeroes(function(m)
            if m.hp <= 0 then
                m.hp = 1
            end
        end)
        if Battle.unlockEvo and M.Flow.PlayBossEvolution then
            Battle.subState = "EVO_REVEAL"
            local stats = {
                rounds = Battle.round,
                parry  = (Run.parryCount or 0) - (Battle.statBase and Battle.statBase.parry or 0),
                dodge  = (Run.dodgeCount or 0) - (Battle.statBase and Battle.statBase.dodge or 0),
            }
            local frame = BattleCam.GetFrame()
            local started = M.Flow.PlayBossEvolution(Battle.unlockEvo, {
                bossName = primary and primary.name or "보스",
                stats = stats,
                -- 연출 카메라에서 돌아올 때 전투 카메라로 (결과 요약까지는 아직 전투 화면)
                returnTarget = frame and frame.Camera or nil,
                onField = function()
                    View.Leave(true)
                    BattleCam.Exit()
                    M.Flow.EnterField(false)
                    Run.encounterCooldown = 1.5
                    if M.Flow.PlayFadeTransition then
                        M.Flow.PlayFadeTransition(nil, { fadeOutSec = 0.0, holdSec = 0.06, fadeInSec = 0.55 })
                    end
                end,
            })
            if started then return end
            Battle.subState = "DONE"
        end
        local function ReturnToFieldAfterVictory()
            View.Leave(true)
            BattleCam.Exit()
            M.Flow.EnterField(false)
            if encounterId == "tutorial" then
                ShowToast("튜토리얼 승리! 동쪽 안개의 초원으로 나아가세요!", 4.0)
            else
                ShowToast(string.format("%s 격파! (쓰러진 동료는 HP 1로 복귀)", primary and primary.name or "적"), 3.8)
            end
            Run.encounterCooldown = 1.5
            -- 승리 연출 중에 올리면 진화 장면이 전투 화면에 끼어든다
            if Battle.unlockEvo and M.Flow.UnlockEvo then M.Flow.UnlockEvo(Battle.unlockEvo) end
        end
        if M.Flow.PlayFadeTransition then
            M.Flow.PlayFadeTransition(ReturnToFieldAfterVictory, {
                fadeOutSec = 0.38,
                holdSec    = 0.14,
                fadeInSec  = 0.55,
            })
        else
            ReturnToFieldAfterVictory()
        end
    end
end

function M.OnPartySlotClicked(slotIdx)
    if Battle.subState == "PALADIN_TARGET" then
        ConfirmPaladinBuffTarget(slotIdx)
        return
    end
    if Battle.activeSlot == slotIdx then OpenReserveSwapMenu() end
end

-- 디버그: 마나(캐릭터별 AP + 파티 MP) 최대 충전 ([F3])
function M.DebugFillMana()
    local maxAp = AP_CFG.max or 5
    ForEachAllHeroes(function(m)
        if m.maxMp then m.mp = m.maxMp end
        m.maxAp = m.maxAp or maxAp
        m.ap = m.maxAp
    end)
    if S.State == "BATTLE" then
        SyncActiveAP()
        Emit("Battle.ApChanged", {
            ap = Battle.ap or maxAp,
            maxAp = Battle.maxAp or maxAp,
            delta = maxAp,
            reason = "DEBUG_FILL_MANA",
        })
        SafePlaySound(SOUNDS.chime, 0.65, 1.45)
        SetBattleBanner(string.format("[DEBUG] 전원 AP / MP 최대 충전! (AP %d/%d)", Battle.ap or maxAp, Battle.maxAp or maxAp), 1.0)
        RefreshBattleUI()
    else
        ShowToast("[DEBUG] 파티 전원 AP / MP 최대 충전!", 1.8)
    end
end

-- 디버그: 현재 선택한 적 1마리 즉시 처치 ([F4])
function M.DebugKillSelectedEnemy()
    if S.State ~= "BATTLE" or not Battle.enemies then return end
    if Battle.subState == "VICTORY" or Battle.subState == "DEFEAT"
       or Battle.subState == "EVO_REVEAL" or Battle.subState == "DONE" then return end
    local target = GetSelectedEnemy()
    if not target or target.hp <= 0 then return end
    if Battle.rtSeq then
        Battle.rtSeq:Abort()
        Battle.rtSeq = nil
    end
    View.CancelInput()
    SetChildVisible(W.Battle, "TimingPanel", false)
    SetChildVisible(W.Battle, "QtePanel", false)
    SetChildVisible(W.Battle, "SwapPanel", false)
    UI.HideDodgeGrid()
    ApplyDamageToEnemy(target, target.hp, "DEBUG_KILL")
    SetBattleBanner(string.format("[DEBUG] %s 즉시 처치!", target.name or "적"), 1.0)
    RefreshBattleUI()
    CheckPostDamageFlow(false)
end

-- 디버그: 적 전원 즉시 처치 / 전투 즉시 승리 ([F5])
function M.DebugForceWin()
    if S.State ~= "BATTLE" or not Battle.enemies then return end
    if Battle.subState == "VICTORY" or Battle.subState == "DEFEAT"
       or Battle.subState == "EVO_REVEAL" or Battle.subState == "DONE" then return end
    if Battle.rtSeq then
        Battle.rtSeq:Abort()
        Battle.rtSeq = nil
    end
    View.CancelInput()
    SetChildVisible(W.Battle, "CommandPanel", false)
    SetChildVisible(W.Battle, "TimingPanel", false)
    SetChildVisible(W.Battle, "QtePanel", false)
    SetChildVisible(W.Battle, "SwapPanel", false)
    UI.HideDodgeGrid()
    for _, e in ipairs(Battle.enemies) do
        if e.hp > 0 then
            ApplyDamageToEnemy(e, e.hp, "DEBUG_WIN")
        end
    end
    SetBattleBanner("[DEBUG] 전투 즉시 승리!", 1.2)
    CheckPostDamageFlow(false)
end

-- 디버그: 판정 창(±ms) 표시 토글 ([F10])
function M.ToggleDebugJudgeWindow()
    Run.debugJudgeWindow = not (Run.debugJudgeWindow or false)
    ShowToast("[디버그 판정 창] " .. (Run.debugJudgeWindow and "ON (±ms 수치 표시)" or "OFF"), 2.0)
    return Run.debugJudgeWindow
end

-- ============================================================================
-- 전투 시작
-- ============================================================================
function M.Start(enemyId, opts)
    local encounterId = enemyId or "goblin"
    local encounter = EnemyData.ENCOUNTER_DB and EnemyData.ENCOUNTER_DB[encounterId]
    local template = encounter or EnemyData.ENEMY_DB[encounterId] or {}
    S.State = "BATTLE"
    S.InputLock = 0.25
    Run.lastBattleId = encounterId

    if Actors.Player and Actors.Player:IsValid() then
        Actors.Player:StopPathFollowing()
        S.LockedPlayerPos = Actors.Player.Location
    end

    -- 이식형 3종 전투 아레나 선택 (막보스 = 일식 대지, 보스 = 고대 신전, 잡몹 = 유적 꽃밭 들판)
    local peekBoss = (encounter and encounter.isBoss) or (template and template.isBoss) or false
    local peekFinal = (encounterId == "final_boss_grad") or (template and template.kind == "final_boss") or false
    if encounter and encounter.enemies then
        for _, eid in ipairs(encounter.enemies) do
            local et = EnemyData.ENEMY_DB and EnemyData.ENEMY_DB[eid]
            if et then
                if et.isBoss then peekBoss = true end
                if et.kind == "final_boss" or et.id == "final_boss_grad" then peekFinal = true end
            end
        end
    end
    local okArena, EvoArena = pcall(require, "jrpg_evo_arena")
    if okArena and EvoArena and EvoArena.SetActiveTheme then
        local theme = peekFinal and "final" or (peekBoss and "boss" or "mob")
        ApplyBattleArenaCenter(EvoArena.SetActiveTheme(theme))
    end

    local isPreemptive = (opts and opts.preemptive == true) and (not peekBoss) and (not peekFinal)
    local startAp = (AP_CFG.start or 2) + (isPreemptive and (AP_CFG.preemptiveBonus or 1) or 0)
    local maxAp = AP_CFG.max or 9
    startAp = math.min(maxAp, startAp)
    ForEachAllHeroes(function(m)
        m.ap = startAp
        m.maxAp = maxAp
    end)

    for i = 1, 3 do
        local m = Run.party[i]
        m.acted = false
        m.guarding = false
        local a = GetSlotActor(i)
        if a and a:IsValid() then
            ResetAction(a)
            a.Location = SLOT_POSITIONS[i]
            a.Rotation = FRotator(0, SLOT_YAWS[i] or 0.0, 0)
            SetActionHome(a)
            SetBattleAnim(a, "IsVictory", false)
            SetBattleAnim(a, "IsGuarding", false)
            SetBattleAnim(a, "IsRunning", false)
            SetBattleAnim(a, "IsCasting", false)
            -- COMBAT-09 (참고 3): 전투 시작 암전 해제와 함께 출전 캐릭터 전원 준비 동작 재생
            if m and m.hp > 0 then SetBattleAnim(a, "DoReady", true) end
        end
        SyncBattleSlotActorScale(i)
    end
    -- COMBAT-09 (영상 00:03~00:04): 3D 파편 전환(StartScreenShatter) 중에는 검은 페이드를 덮지 않고 파편 아래로 와이드 샷이 바로 드러나게 한다
    local shattering = (type(IsScreenShattering) == "function") and IsScreenShattering() or false
    if (not shattering) and type(StartCameraFade) == "function" then
        pcall(StartCameraFade, 1.0, 0.0, 0.48, 0.0, 0.0, 0.0, false)
    end

    local enemies = BuildEncounterEnemies(encounterId)
    local isBoss = (encounter and encounter.isBoss) or false
    local isFinalBoss = false
    local unlockEvo = nil
    for _, e in ipairs(enemies) do
        isFinalBoss = isFinalBoss or e.isFinalBoss
        isBoss = isBoss or e.isBoss
        unlockEvo = unlockEvo or e.unlockFeature
    end

    Battle = {
        encounterId      = encounterId,
        isBoss           = isBoss,
        isFinalBoss      = isFinalBoss,
        preemptive       = isPreemptive,
        preemptiveBannerShown = false,
        unlockEvo        = unlockEvo,
        statBase         = {
            parry       = Run.parryCount or 0,
            dodge       = Run.dodgeCount or 0,
            damageTaken = Run.totalDamageTaken or 0,
        },
        enemies          = enemies,
        selectedEnemyIdx = 1,
        activeEnemyIdx   = nil,
        enemy            = enemies[1],
        enemyHp          = enemies[1] and enemies[1].hp or 0,
        ap               = startAp,
        maxAp            = maxAp,
        bossPhase        = 1,
        enemyCharged     = false,
        round            = 1,
        activeSlot       = 1,
        turnQueue        = {},
        turnCursor       = 0,
        subState         = "INTRO",
        introDuration    = 1.55,
        stateTimer       = 1.55,
        bannerTimer      = 0.0,
        timingPos        = 0.5,
        timingSpeed      = 1.2,
        softSkillTurns   = 0,
        tauntSlot        = nil,
        tauntTurns       = 0,
        summonTurns      = 0,
        summonPower      = 0,
        rtSeq            = nil,
        rtTargetSlots    = nil,
        rtDodgeVisualTimer = 0.0,
        stats            = { maxHit = 0, dealt = 0, taken = 0, parry = 0, dodge = 0, maxStreak = 0, startTime = GetTime(), pausedSec = 0.0, pauseStart = nil },
        log1             = template.introMsg or "전투가 시작되었다!",
        log2             = string.format("적 %d체 출현! AP %d/%d · [←/→] 대상 전환 · [A/D/W/S] 회피 · [E] 쳐내기",
            #enemies, AP_CFG.start or 1, AP_CFG.max or 5),
    }

    BuildRoundTurnQueue()
    ApplyBossExceptions()
    SyncEnemyActorsVisual()
    SyncSummonActorVisual()

    ShowOnlyScreen(W.Battle, 12)
    SetChildVisible(W.Battle, "CommandPanel", false)
    SetChildVisible(W.Battle, "TimingPanel", false)
    SetChildVisible(W.Battle, "QtePanel", false)
    SetChildVisible(W.Battle, "SwapPanel", false)
    SetChildVisible(W.Battle, "BannerPanel", false)
    UI.HideDodgeGrid()
    PositionBattleTurnMarker(false, true)

    -- 연출 쪽이 화면을 초기화하므로 첫 화면 갱신보다 먼저 보낸다
    Emit("Battle.Started", {
        encounterId = encounterId,
        isBoss = isBoss,
        enemyCount = #enemies,
        tutorialId = template.tutorialId,
    })
    RefreshBattleUI()

    -- 아군·적 위치로 전투 틀을 잡는다. 2D면 전장 탑뷰, 3D 전환 직후 첫 전투면 탑뷰에서 아군 뒤로 내려온다
    local camAllies, camEnemies = {}, {}
    for i = 1, 3 do camAllies[i] = GetSlotActor(i) end
    for _, en in ipairs(Battle.enemies or {}) do table.insert(camEnemies, GetEnemyActor(en)) end
    local first3D = BattleCam.Enter({ Camera = Actors.BattleCamera, Allies = camAllies, Enemies = camEnemies })
    if first3D then
        Battle.introDuration = BattleCam.FirstBlendTime
        Battle.stateTimer = BattleCam.FirstBlendTime
        SetBattleBanner("세계에 높이가 생겼다! 이제 점프·숙이기로 피할 수 있다", BattleCam.FirstBlendTime)
    end
    SetViewTargetWithBlend(Actors.BattleCamera, 0.50, "EaseInOut", 2.0)
    StartCameraFade(0.85, 0.0, 0.50, 0.0, 0.0, 0.0, false)
    StartCameraShake(isBoss and 0.45 or 0.18)
    SafePlaySound(isBoss and SOUNDS.heavy or SOUNDS.hit, 0.7, isBoss and 0.85 or 1.0)
end

-- A2 / B6: 일시정지 진입/해제 시 누적 일시정지 시간 기록 + BGM 덕킹 강제 복원
function M.OnPauseChanged(isPaused)
    if isPaused then
        if S.State == "BATTLE" and Battle and Battle.stats and not Battle.stats.pauseStart then
            Battle.stats.pauseStart = GetTime()
        end
        local okFx, FX = pcall(require, "jrpg_fx")
        if okFx and FX and FX.RestoreBgmDuck then FX.RestoreBgmDuck() end
    else
        if Battle and Battle.stats and Battle.stats.pauseStart then
            Battle.stats.pausedSec = (Battle.stats.pausedSec or 0.0) + math.max(0, GetTime() - Battle.stats.pauseStart)
            Battle.stats.pauseStart = nil
        end
    end
end

-- ============================================================================
-- 매 프레임 Tick
-- ============================================================================
function M.Tick(dt, pressed)
    View.TickStage2D(RealDt(dt), Battle)
    Update3DRangedProjectile(RealDt(dt))
    if Battle.bannerTimer and Battle.bannerTimer > 0 then
        Battle.bannerTimer = Battle.bannerTimer - dt
        if Battle.bannerTimer <= 0 then
            SetChildVisible(W.Battle, "BannerPanel", false)
        end
    end

    if Battle.subState == "INTRO" then
        Battle.stateTimer = Battle.stateTimer - dt
        local dur = Battle.introDuration or 1.55
        local rawT = math.max(0.0, math.min(1.0, 1.0 - Battle.stateTimer / dur))
        local t = 1.0 - (1.0 - rawT) * (1.0 - rawT) * (1.0 - rawT)
        BattleCam.Intro(t)
        if Battle.stateTimer <= 0 then
            AdvanceTurn()
        end

    elseif Battle.subState == "PLAYER_CHOICE" then
        if S.InputLock <= 0 then
            if pressed["1"] then M.TriggerCommand("ATTACK")
            elseif pressed["2"] then M.TriggerCommand("SKILL")
            elseif pressed["4"] then M.TriggerCommand("ITEM")
            elseif pressed["5"] or pressed["Q"] then M.TriggerCommand("SWITCH")
            elseif pressed["Left"] or pressed["A"] then M.CycleTarget(-1)
            elseif pressed["Right"] or pressed["D"] or pressed["Tab"] then M.CycleTarget(1)
            end
        end

    elseif Battle.subState == "ITEM_MENU" then
        if S.InputLock <= 0 then
            if pressed["1"] then M.TriggerCommand("ATTACK")
            elseif pressed["2"] then M.TriggerCommand("SKILL")
            elseif pressed["3"] then M.TriggerCommand("SKILL2")
            elseif pressed["4"] then M.TriggerCommand("ITEM")
            elseif pressed["Backspace"] or pressed["Q"] or pressed["5"] or pressed["Escape"] then M.TriggerCommand("BACK")
            end
        end

    elseif Battle.subState == "SKILL_MENU" then
        if S.InputLock <= 0 then
            if pressed["1"] then M.TriggerCommand("ATTACK")
            elseif pressed["2"] then M.TriggerCommand("SKILL")
            elseif pressed["3"] then M.TriggerCommand("SKILL2")
            elseif pressed["Left"] or pressed["A"] then M.CycleTarget(-1)
            elseif pressed["Right"] or pressed["D"] or pressed["Tab"] then M.CycleTarget(1)
            elseif pressed["Backspace"] or pressed["Q"] or pressed["5"] or pressed["Escape"] then M.TriggerCommand("BACK")
            end
        end

    -- P1 #5 (영상 01:25~01:27): 단일 대상 기술 선택 후 대상 확인 단계 (확정 시 AP 차감 및 시전)
    elseif Battle.subState == "SKILL_TARGET" then
        if S.InputLock <= 0 then
            if pressed["Left"] or pressed["A"] then
                M.CycleTarget(-1)
            elseif pressed["Right"] or pressed["D"] or pressed["Tab"] then
                M.CycleTarget(1)
            elseif pressed["Space"] or pressed["Enter"] or pressed["F"] or pressed["MouseClick"] then
                local info = Battle.pendingSkillTarget
                Battle.pendingSkillTarget = nil
                if UI.RefreshSkillTargetPanel then UI.RefreshSkillTargetPanel(false) end
                if info and info.pick then
                    Battle.subState = "PLAYER_CHOICE"
                    RunCommand(info.pick, true)
                    if Battle.subState == "PLAYER_CHOICE" then
                        SetChildVisible(W.Battle, "CommandPanel", true)
                        Battle.subState = "SKILL_MENU"
                    else
                        SafePlaySound(SOUNDS.skillCue, 0.50, 1.15)
                    end
                else
                    SetChildVisible(W.Battle, "CommandPanel", true)
                    Battle.subState = "SKILL_MENU"
                end
            elseif pressed["Q"] or pressed["Backspace"] or pressed["Escape"] then
                Battle.pendingSkillTarget = nil
                if UI.RefreshSkillTargetPanel then UI.RefreshSkillTargetPanel(false) end
                SetChildVisible(W.Battle, "CommandPanel", true)
                Battle.subState = "SKILL_MENU"
                S.InputLock = 0.12
                BattleCam.Shot("SkillMenu", GetSlotActor(Battle.activeSlot))
                SafePlaySound(SOUNDS.uiBack, 0.55, 1.0)
                RefreshBattleUI()
            end
        end

    elseif Battle.subState == "PALADIN_TARGET" then
        if S.InputLock <= 0 then
            if pressed["1"] then ConfirmPaladinBuffTarget(1)
            elseif pressed["2"] then ConfirmPaladinBuffTarget(2)
            elseif pressed["3"] then ConfirmPaladinBuffTarget(3)
            elseif pressed["Backspace"] or pressed["Q"] or pressed["Escape"] then
                Battle.subState = "PLAYER_CHOICE"
                S.InputLock = 0.14
                SetChildVisible(W.Battle, "CommandPanel", true)
                SetBattleBanner("", 0)
                SafePlaySound(SOUNDS.step, 0.35, 0.9)
            end
        end

    elseif Battle.subState == "SWAP_MENU" then
        if S.InputLock <= 0 then
            if pressed["1"] then M.ConfirmReserveSwap(1)
            elseif pressed["2"] then M.ConfirmReserveSwap(2)
            elseif pressed["3"] then M.ConfirmReserveSwap(3)
            elseif pressed["Backspace"] or pressed["Q"] or pressed["Escape"] then M.CloseReserveSwapMenu()
            end
        end

    elseif Battle.subState == "SWAP_OUT" then
        Battle.stateTimer = Battle.stateTimer - dt
        local slotIdx = Battle.swapSlot or Battle.activeSlot
        local base = SLOT_POSITIONS[slotIdx]
        local dir = Dir2DToEnemy(base)
        local rawT = math.max(0.0, math.min(1.0, 1.0 - Battle.stateTimer / math.max(0.05, Battle.swapDur or 0.40)))
        local easeIn = rawT * rawT
        local backDist = 0.55 - easeIn * 7.2
        local heroActor = GetSlotActor(slotIdx)
        if heroActor and heroActor:IsValid() then
            heroActor.Location = base + FVector(dir.x * backDist, dir.y * backDist, 0.0)
            heroActor.Rotation = FRotator(0, (SLOT_YAWS[slotIdx] or 0.0) + 180.0, 0)
        end

        if Battle.stateTimer <= 0 then
            local outgoing = Battle.swapOutgoing
            local incoming = Battle.swapIncoming
            local resIdx = Battle.swapReserveIdx
            local buffCleared = false
            if Battle.tauntSlot == slotIdx then
                Battle.tauntSlot = nil
                Battle.tauntTurns = 0
                buffCleared = true
            end
            if Battle.paladinBuff and Battle.paladinBuff.slot == slotIdx then
                Battle.paladinBuff = nil
                buffCleared = true
            end
            if buffCleared then EmitBuffChanged() end
            Run.party[slotIdx] = incoming
            Run.reserve[resIdx] = outgoing
            -- 기획서 5.4: 전투 중 교체는 해당 턴을 소모
            incoming.acted = true
            incoming.guarding = false

            SyncBattleSlotActorScale(slotIdx)
            if heroActor and heroActor:IsValid() then
                heroActor.Location = base - FVector(dir.x * 6.8, dir.y * 6.8, 0.0)
                heroActor.Rotation = FRotator(0, SLOT_YAWS[slotIdx] or 0.0, 0)
                SetBattleAnim(heroActor, "IsRunning", true)
            end
            SafePlaySound(SOUNDS.step, 0.75, 1.35)
            Battle.subState = "SWAP_IN"
            Battle.swapDur = 0.44
            Battle.stateTimer = Battle.swapDur
            RefreshBattleUI()
        end

    elseif Battle.subState == "SWAP_IN" then
        Battle.stateTimer = Battle.stateTimer - dt
        local slotIdx = Battle.swapSlot or Battle.activeSlot
        local base = SLOT_POSITIONS[slotIdx]
        local dir = Dir2DToEnemy(base)
        local rawT = math.max(0.0, math.min(1.0, 1.0 - Battle.stateTimer / math.max(0.05, Battle.swapDur or 0.44)))
        local easeOut = 1.0 - (1.0 - rawT) * (1.0 - rawT) * (1.0 - rawT)
        local posDist = -6.8 + easeOut * (6.8 + 0.55)
        local hopZ = math.sin(rawT * math.pi) * 0.45
        local heroActor = GetSlotActor(slotIdx)
        if heroActor and heroActor:IsValid() then
            heroActor.Location = base + FVector(dir.x * posDist, dir.y * posDist, hopZ)
            heroActor.Rotation = FRotator(0, SLOT_YAWS[slotIdx] or 0.0, 0)
        end

        if Battle.stateTimer <= 0 then
            local incoming = Battle.swapIncoming
            local outgoing = Battle.swapOutgoing
            if heroActor and heroActor:IsValid() then
                ResetAction(heroActor)
                heroActor.Location = base + FVector(dir.x * 0.55, dir.y * 0.55, 0.0)
                heroActor.Rotation = FRotator(0, SLOT_YAWS[slotIdx] or 0.0, 0)
                SetActionHome(heroActor)
                SetBattleAnim(heroActor, "IsRunning", false)
                SetBattleAnim(heroActor, "DoLand", true)
            end
            SafePlayVFX(Actors.BattleVFX_Hero, base + FVector(dir.x * 0.55, dir.y * 0.55, 1.2), 2.1)
            SafePlaySound(SOUNDS.chime, 0.85, 1.35)
            StartCameraShake(0.30)

            Run.totalTurns = Run.totalTurns + 1
            Battle.log1 = string.format("교체 완료! [%s] → [%s] 투입! (턴 소모)", outgoing.display, incoming.display)
            Battle.log2 = "다음 순서로 넘어갑니다..."
            SetBattleBanner("전장 투입 :  " .. incoming.display .. "!!", 1.1)
            S.InputLock = 0.16
            AdvanceTurn()
        end

    -- COMBAT-09 (참고 5~7): 근접 공격 전 적 앞으로 먼저 달려간 뒤 2인 클로즈업에서 타이밍 입력
    elseif Battle.subState == "PLAYER_APPROACH" then
        Battle.stateTimer = Battle.stateTimer - dt
        local dur = math.max(0.05, Battle.approachDur or MELEE_APPROACH_SEC)
        local u = math.min(1.0, math.max(0.0, 1.0 - Battle.stateTimer / dur))
        local ease = 1.0 - (1.0 - u) * (1.0 - u)
        local targetEnemy = Battle.enemies and Battle.enemies[Battle.approachTargetIdx or Battle.selectedEnemyIdx or 1]
        local heroActor = GetSlotActor(Battle.activeSlot)
        local base = SLOT_POSITIONS[Battle.activeSlot]
        if heroActor and heroActor:IsValid() and targetEnemy then
            local ePos = GetEnemyPos(targetEnemy)
            local dx, dy = ePos.x - base.x, ePos.y - base.y
            local dist = math.sqrt(dx * dx + dy * dy)
            local maxLunge = math.max(1.5, dist - 1.65)
            local dir = Dir2DToEnemy(base, targetEnemy)
            local lunge = 0.55 + ease * math.max(0.3, maxLunge - 0.55)
            heroActor.Location = base + FVector(dir.x * lunge, dir.y * lunge, 0.0)
        end
        if Battle.stateTimer <= 0 then
            local active = GetActiveHero()
            local hasSoftSkill = (Battle.softSkillTurns and Battle.softSkillTurns > 0)
            local goodMs = BattleClock.ClampHalfWindowMs(JUDGE_CFG.attackGoodMs * (hasSoftSkill and (JUDGE_CFG.softSkillMult or 1.3) or 1.0))
            Battle.heroAtMelee = true
            Battle.subState = "TIMING_INPUT"
            Battle.timingPos = 0.05
            Battle.timingSpeed = DiamondTimingSpeed(goodMs)
            S.InputLock = 0.10
            if heroActor and heroActor:IsValid() then
                SetBattleAnim(heroActor, "IsRunning", false)
                local act = (Battle.pendingAction == "BERSERK_COMBO") and "Skill" or "Attack"
                PlayAction(heroActor, act, { Target = GetEnemyActor(targetEnemy), Distance = 0 })
            end
            BattleCam.CloseTwoShot(heroActor, GetEnemyActor(targetEnemy), { dist = 2.55, side = -1.10, up = 1.32, blend = 0.18 })
            SetChildVisible(W.Battle, "TimingPanel", Run.debugJudgeWindow and true or false)
            SetTimingZoneVisual(false)
            if Battle.pendingAction == "BERSERK_COMBO" then
                SetChildText(W.Battle, "TimingPrompt",
                    string.format("[%s] 광폭 연타 첫 타 -> %s! [SPACE/클릭] 후 박자 연타!",
                        active and active.name or "아군", targetEnemy and targetEnemy.name or "적"))
                SetChildText(W.Battle, "TimingResult", "첫 타 판정 후 박자에 맞춰 최대 5회 추가 타격 (x0.6)")
            else
                SetChildText(W.Battle, "TimingPrompt",
                    string.format("[%s] 일반 공격 -> %s! [SPACE/클릭] (AP +1)%s",
                        active and active.name or "아군", targetEnemy and targetEnemy.name or "적",
                        hasSoftSkill and " (소프트 스킬 완화)" or ""))
                SetChildText(W.Battle, "TimingResult", "MISS x1.0  |  GOOD x1.2  |  PERFECT x1.5  (기본 공격 AP +1)")
            end
            View.AttackTimingStart()
        end

    elseif Battle.subState == "TIMING_INPUT" then
        -- 누른 순간에 화면에 보이던 바늘 위치로 판정한다 (바늘을 움직이기 전)
        if S.InputLock <= 0 and (pressed["Space"] or pressed["Enter"] or pressed["MouseClick"]) then
            ConfirmTimingInput(false)
            return
        end
        local reachedEnd = AdvanceTimingNeedle(RealDt(dt))
        if Run.debugJudgeWindow then
            local hasSoftSkill = (Battle.softSkillTurns and Battle.softSkillTurns > 0)
            local multWin = hasSoftSkill and (JUDGE_CFG.softSkillMult or 1.3) or 1.0
            local offMs = GetTimingOffsetMs()
            local pHalf = BattleClock.ClampHalfWindowMs((JUDGE_CFG.attackPerfectMs or 65.0) * multWin)
            local gHalf = BattleClock.ClampHalfWindowMs((JUDGE_CFG.attackGoodMs or 145.0) * multWin)
            SetChildText(W.Battle, "TimingResult",
                string.format("[DBG] 오차 %+.0fms | PERFECT ±%.0fms | GOOD ±%.0fms", offMs, pHalf, gHalf))
        end

        if reachedEnd then ConfirmTimingInput(true) end

    -- 6.2 바바리안 광폭 연타: 첫 박자 준비 여유(leadInMs) + 0.58초 박자(±130ms) 최대 5회 추가 타격
    elseif Battle.subState == "BERSERK_RHYTHM" then
        local realDt = RealDt(dt)
        Battle.rhythmClock:Update(realDt)
        if (Battle.rhythmUiDelay or 0) > 0 then
            Battle.rhythmUiDelay = Battle.rhythmUiDelay - realDt   -- 첫 타 마름모가 사라지는 중: 리듬 UI·입력 대기
            return
        end

        local nowMs = Battle.rhythmClock:NowMs()
        local beatMs = GetBerserkBeatTargetMs(Battle.rhythmBeatIdx)
        local signedMs = nowMs - beatMs
        View.NeedleRhythm(signedMs, Battle.rhythmHalfMs, "SPACE",
            string.format("광폭 연타 %d/%d타", Battle.rhythmBeatIdx or 1, Battle.rhythmMaxHits or 5), Battle.activeSlot)

        -- 박자 깜빡임과 박자음. 첫 박자 준비 시간(leadInMs) 이후부터 시계로 센다
        local leadMs = Battle.rhythmLeadInMs or 750.0
        if nowMs + 10.0 >= leadMs then
            local beat = math.floor((nowMs + 10.0 - leadMs) / Battle.rhythmIntervalMs) + 1
            if beat > Battle.rhythmLastBeat then
                Battle.rhythmLastBeat = beat
                View.RhythmBeat(Battle.rhythmExtraHits, Battle.rhythmMaxHits)
            end
        end

        if S.InputLock <= 0 and (pressed["Space"] or pressed["Enter"] or pressed["MouseClick"]) then
            ConfirmBerserkBeatInput()
        elseif signedMs > Battle.rhythmHalfMs then
            -- 박자를 놓침 -> 즉시 종료
            SafePlaySound(SOUNDS.step, 0.5, 0.7)
            EndBerserkCombo(
                string.format("[%s] 광폭 연타 종료 (박자 놓침 · 추가 %d타 · 총 %d DMG)",
                    GetActiveHero().name, Battle.rhythmExtraHits, Battle.rhythmTotalDmg),
                string.format("광폭 연타 종료 (총 %d DMG)", Battle.rhythmTotalDmg), 1.0)
        end

    -- 6.3 활 딜러 정밀사격: Space 또는 마우스 홀드 차징 -> 떼면 조준 시작
    elseif Battle.subState == "SNIPE_CHARGE" then
        local realDt = RealDt(dt)

        local sCfg = SKILL_CFG.snipe or {}
        local holdDown = false
        pcall(function()
            holdDown = IsInputKeyDown("Space")
                or IsLeftMouseButtonPressed()
                or (type(IsGamepadButtonDown) == "function" and IsGamepadButtonDown("A"))
        end)
        if S.InputLock <= 0 and (holdDown or pressed["Space"] or pressed["MouseClick"]) then
            Battle.snipeHolding = true
            Battle.snipeHoldSec = math.min(sCfg.maxHoldSec or 1.5, (Battle.snipeHoldSec or 0.0) + realDt)
            local tiers = sCfg.tiers or {}
            local curTier, tierIdx = tiers[1] or Battle.snipeTier, 1
            for i, t in ipairs(tiers) do
                if Battle.snipeHoldSec >= (t.minHoldSec or 0.0) then
                    curTier, tierIdx = t, i
                end
            end
            Battle.snipeTier = curTier
            Battle.snipeTierIdx = tierIdx
            local ratio = math.min(1.0, Battle.snipeHoldSec / 1.2)
            View.SnipeCharge(tierIdx, ratio, curTier.mult, Battle.activeSlot)
            SetChildSlider(W.Battle, "TimingSlider", math.max(0.02, math.min(0.98, ratio)))
            SetChildText(W.Battle, "TimingResult",
                string.format("차징 %.2fs → %s (손을 떼면 조준 시작!)", Battle.snipeHoldSec, curTier.label or ""))
        elseif Battle.snipeHolding and not holdDown then
            -- 손을 뗌 -> 차징 UI를 지우고 FOLLOWUP_UI_GAP_SEC 뒤에 조준 바늘 시작! (12시에서 등속 1바퀴)
            Battle.subState = "SNIPE_AIM"
            Battle.snipeUiDelay = FOLLOWUP_UI_GAP_SEC
            View.SnipeEnd(false, true)   -- 차징 링·오라는 끄고 시위 당긴 자세는 조준 끝까지 유지
            Battle.timingPos = 0.05
            local tier = Battle.snipeTier or { halfMs = 180.0, mult = 2.0, label = "차징 없음 (x2.0)" }
            local snipeHalf = BattleClock.ClampHalfWindowMs((tier.halfMs or 180.0) * SoftSkillMult())
            Battle.timingSpeed = DiamondTimingSpeed(snipeHalf)
            S.InputLock = 0.16
            SetChildVisible(W.Battle, "TimingPanel", Run.debugJudgeWindow and true or false)
            SetChildText(W.Battle, "TimingPrompt",
                string.format("정밀사격 조준! %s — 중앙에서 [SPACE / 클릭]!", tier.label or ""))
            SetChildText(W.Battle, "TimingResult",
                string.format("허용 오차: ±%.0fms  |  명중 시 x%.1f  |  이탈 시 0 DMG!", tier.halfMs or 180.0, tier.mult or 2.0))
            SafePlaySound(SOUNDS.step, 0.5, 1.35)
            View.AttackTimingStart()
        end

    -- 6.3 활 딜러 정밀사격: 조준 바늘
    elseif Battle.subState == "SNIPE_AIM" then
        if (Battle.snipeUiDelay or 0) > 0 then
            Battle.snipeUiDelay = Battle.snipeUiDelay - RealDt(dt)   -- 차징 UI가 사라진 뒤 쉬는 중: 바늘·입력 대기
            return
        end
        -- 누른 순간에 화면에 보이던 바늘 위치로 판정한다 (바늘을 움직이기 전)
        if S.InputLock <= 0 and (pressed["Space"] or pressed["Enter"] or pressed["MouseClick"]) then
            ConfirmSnipeAim(false)
            return
        end
        local reachedEnd = AdvanceTimingNeedle(RealDt(dt))
        if Run.debugJudgeWindow then
            local hasSoftSkill = (Battle.softSkillTurns and Battle.softSkillTurns > 0)
            local multWin = hasSoftSkill and (JUDGE_CFG.softSkillMult or 1.3) or 1.0
            local offMs = GetTimingOffsetMs()
            local pHalf = BattleClock.ClampHalfWindowMs((JUDGE_CFG.attackPerfectMs or 50.0) * multWin)
            local gHalf = BattleClock.ClampHalfWindowMs((JUDGE_CFG.attackGoodMs or 120.0) * multWin)
            SetChildText(W.Battle, "TimingResult",
                string.format("[DBG] 오차 %+.0fms | PERFECT ±%.0fms | GOOD ±%.0fms", offMs, pHalf, gHalf))
        end

        if reachedEnd then ConfirmSnipeAim(true) end

    -- 6.4 마법사 주문 캐스팅: 3초 내 W/A/S/D 10개 순서 입력 (키당 ATK ×0.4, 오입력 시 진행 안 됨)
    elseif Battle.subState == "MAGE_QTE" then
        local realDt = RealDt(dt)
        if (Battle.qteUiDelay or 0) > 0 then
            Battle.qteUiDelay = Battle.qteUiDelay - realDt
            if Battle.qteUiDelay > 0 then return end
            SetChildVisible(W.Battle, "QtePanel", true)
            RefreshQteUI()
            return
        end
        Battle.qteTimer = Battle.qteTimer - realDt
        RefreshQteUI()

        local seq = Battle.qteSeq or {}
        local idx = Battle.qteIdx or 1
        local curItem = seq[idx]
        if S.InputLock <= 0 and curItem then
            if pressed[curItem.key] then
                Battle.qteHits = (Battle.qteHits or 0) + 1
                Battle.qteIdx = idx + 1
                Run.perfectHits = Run.perfectHits + 1
                SafePlaySound(SOUNDS.chime, 0.72, math.min(1.9, 1.0 + Battle.qteHits * 0.09))
                SafePlayVFX(Actors.BattleVFX_Hero, SLOT_POSITIONS[Battle.activeSlot] + FVector(0, 0, 1.5), 1.0 + math.min(1.2, Battle.qteHits * 0.12))

                Battle.qteCurrent = seq[Battle.qteIdx]
                SetChildText(W.Battle, "QteFeedbackText", string.format("%d/%d 성공!", Battle.qteHits, #seq))
                RefreshQteUI()
            else
                for _, item in ipairs(PartyData.QTE_KEY_POOL) do
                    if item.key ~= curItem.key and pressed[item.key] then
                        SafePlaySound(SOUNDS.step, 0.45, 0.65)
                        SetChildText(W.Battle, "QteFeedbackText",
                            string.format("⚠ 오입력! [%s] 를 누르세요! (%d/%d)", curItem.label, Battle.qteHits or 0, #seq))
                        break
                    end
                end
            end
        end

        if Battle.qteTimer <= 0 or (Battle.qteIdx or 1) > #seq then
            local mCfg = SKILL_CFG.mageCast or {}
            local hits = Battle.qteHits or 0
            local mult = hits * (mCfg.perKeyMult or 0.40)
            local active = GetActiveHero()
            Run.totalTurns = Run.totalTurns + 1
            if hits <= 0 then
                active.acted = true
                SetChildVisible(W.Battle, "QtePanel", false)
                SetBattleAnim(GetSlotActor(Battle.activeSlot), "IsCasting", false)
                Battle.log1 = string.format("[%s] %s 실패 (0/%d 입력 → 0 DMG)", active.name, active.skillName or "주문 캐스팅", #seq)
                SetBattleBanner(string.format("%s 실패 (0 DMG)", active.skillName or "주문 캐스팅"), 1.0)
                RefreshBattleUI()
                Battle.subState = "POST_SUPPORT"
                Battle.stateTimer = 0.75
            else
                Battle.pendingForceAoe = mCfg.isAoe or false
                ExecutePlayerDamage(mult, string.format("%s %d/%d (x%.1f)", active.skillName or "주문 캐스팅", hits, #seq, mult), GetHeroEffectiveAtk(active), true)
            end
        end

    elseif Battle.subState == "PLAYER_ACTION" then
        Battle.stateTimer = Battle.stateTimer - dt
        local dur = Battle.actionDur or 0.95
        local hitAt = Battle.actionHitAt or 0.48
        local elapsed = math.max(0, dur - Battle.stateTimer)
        local targetEnemy = Battle.enemies and Battle.enemies[Battle.pendingTargetEnemyIdx or Battle.selectedEnemyIdx or 1]
        local heroActor = GetSlotActor(Battle.activeSlot)
        if heroActor and heroActor:IsValid() and not Battle.pendingRanged then
            local base = SLOT_POSITIONS[Battle.activeSlot]
            local ePos = GetEnemyPos(targetEnemy)
            local dx, dy = ePos.x - base.x, ePos.y - base.y
            local dist = math.sqrt(dx * dx + dy * dy)
            local maxLunge = math.max(1.5, dist - 1.65)
            local lungeFrac
            if Battle.heroAtMelee then
                -- 이미 적 앞에서 준비 동작 중: 타격 순간(hitAt)까지 근접 유지 후 원위치로 복귀
                if elapsed <= hitAt then
                    lungeFrac = 1.0
                else
                    local u = math.min(1.0, (elapsed - hitAt) / math.max(0.05, dur - hitAt))
                    lungeFrac = math.cos(u * math.pi * 0.5)
                end
            else
                if elapsed <= hitAt then
                    local u = math.min(1.0, elapsed / math.max(0.05, hitAt))
                    lungeFrac = math.sin(u * math.pi * 0.5)
                else
                    local u = math.min(1.0, (elapsed - hitAt) / math.max(0.05, dur - hitAt))
                    lungeFrac = math.cos(u * math.pi * 0.5)
                end
            end
            local lunge = 0.55 + lungeFrac * math.max(0.3, maxLunge - 0.55)
            local dir = Dir2DToEnemy(base, targetEnemy)
            heroActor.Location = base + FVector(dir.x * lunge, dir.y * lunge, 0.0)
        end

        if not Battle.actionApplied and elapsed >= hitAt then
            Battle.actionApplied = true
            if targetEnemy then
                ApplyHeroDamageWithBuffs(
                    Battle.activeSlot,
                    targetEnemy,
                    Battle.pendingDamage,
                    (Battle.pendingAction == "LIGHTNING_STRIKE") and "LIGHTNING_STRIKE"
                        or (Battle.pendingIsSkill and "SKILL" or "ATTACK"),
                    Battle.pendingForceAoe or false,
                    Battle.pendingJudge
                )
            end
            Battle.pendingForceAoe = false
            local isBig = (string.find(Battle.pendingGrade or "", "PERFECT") ~= nil)
                or (string.find(Battle.pendingGrade or "", "캐스팅") ~= nil)
                or (string.find(Battle.pendingGrade or "", "정밀사격") ~= nil)
            local vfxScale = isBig and 2.3 or (Battle.pendingIsSkill and 1.85 or 1.25)
            SafePlayVFX(Actors.BattleVFX_Enemy, GetEnemyPos(targetEnemy) + FVector(0, 0, 1.5), vfxScale)
            if Battle.pendingJudge == "PERFECT" or Battle.pendingJudge == "GOOD" or Battle.pendingJudge == "MISS" then
                View.AttackImpact(Battle, Battle.pendingJudge, targetEnemy and targetEnemy.idx)
            else
                -- 타이밍 바가 없는 주문 캐스팅/스킬 등: 전 타격 슬로모션 일관 적용
                SafePlaySound(isBig and SOUNDS.heavy or SOUNDS.hit, isBig and 0.85 or 0.7, isBig and 1.15 or 1.0)
                StartCameraShake(isBig and 0.85 or 0.35)
                if type(StartHitStop) == "function" then
                    pcall(StartHitStop, isBig and 0.12 or 0.065, isBig and 0.08 or 0.20)
                end
            end
            Battle.pendingJudge = nil
            RefreshBattleUI()
        end

        if Battle.stateTimer <= 0 then
            Battle.heroAtMelee = false
            -- 6.5 성기사 강화(스켈레탈+애니메이션 해금): 기본 공격 시 같은 턴에 1회 추가 기본 공격!
            local pBuff = GetPaladinBuffForSlot(Battle.activeSlot)
            if pBuff and pBuff.hasAnim and Battle.pendingAction == "ATTACK"
               and not Battle.usedPaladinExtraAttack and not AreAllEnemiesDead() then
                Battle.usedPaladinExtraAttack = true
                local active = GetActiveHero()
                if active then active.acted = false end
                Battle.subState = "PLAYER_CHOICE"
                SetBattleBanner("성기사 강화! 기본 공격 1회 추가 발동!!", 0.95)
                M.TriggerCommand("ATTACK")
                return
            end
            if Battle.pendingIsSkill and not AreAllEnemiesDead() then
                WaitSkillVfxThenAdvance(SKILL_VFX_TAIL_SEC.SKILL)
            else
                CheckPostDamageFlow(true)
            end
        end

    elseif Battle.subState == "SUMMON_FOLLOWUP" then
        Battle.stateTimer = Battle.stateTimer - dt
        local targetEnemy = Battle.enemies and Battle.enemies[Battle.summonTargetIdx or Battle.selectedEnemyIdx or 1]
        local sActor = Actors.BattleSummon
        if sActor and sActor:IsValid() then
            local progress = 1.0 - math.max(0, Battle.stateTimer / 0.72)
            local lunge = math.sin(progress * math.pi) * 2.2
            local dir = Dir2DToEnemy(SUMMON_POS, targetEnemy)
            sActor.Location = SUMMON_POS + FVector(dir.x * lunge, dir.y * lunge, math.sin(progress * math.pi) * 0.35)
        end
        if not Battle.summonApplied and Battle.stateTimer <= 0.36 then
            Battle.summonApplied = true
            if targetEnemy and targetEnemy.hp > 0 then
                ApplyDamageToEnemy(targetEnemy, Battle.summonDmg or 24, "SUMMON")
                SafePlayVFX(Actors.BattleVFX_Enemy, GetEnemyPos(targetEnemy) + FVector(0, 0, 1.4), 1.8)
            end
            SafePlaySound(SOUNDS.hit, 0.8, 1.3)
            StartCameraShake(0.45)
            RefreshBattleUI()
        end
        if Battle.stateTimer <= 0 then
            SyncSummonActorVisual()
            CheckPostDamageFlow(false)
        end

    elseif Battle.subState == "POST_SUPPORT" then
        Battle.stateTimer = Battle.stateTimer - dt
        if Battle.stateTimer <= 0 then
            AdvanceTurn()
        end

    elseif Battle.subState == "BOSS_PHASE2" then
        Battle.stateTimer = Battle.stateTimer - dt
        if Battle.stateTimer <= 0 then
            AdvanceTurn()
        end

    elseif Battle.subState == "PRE_ENEMY" then
        Battle.stateTimer = Battle.stateTimer - dt
        if Battle.stateTimer <= 0 then
            BeginEnemyTurn(Battle.activeEnemyIdx)
        end

    elseif Battle.subState == "ENEMY_CHARGE" then
        Battle.stateTimer = Battle.stateTimer - dt
        if Battle.stateTimer <= 0 then
            AdvanceTurn()
        end

    elseif Battle.subState == "ENEMY_APPROACH" then
        Battle.stateTimer = Battle.stateTimer - dt
        local enemy = GetActiveEnemy()
        local enemyActor = GetEnemyActor(enemy)
        local eBasePos = GetEnemyPos(enemy)
        local goalPos = Battle.enemyApproachPos or eBasePos
        local dur = math.max(0.05, Battle.enemyApproachDur or 0.55)
        local u = math.min(1.0, math.max(0.0, 1.0 - Battle.stateTimer / dur))
        local ease = 1.0 - (1.0 - u) * (1.0 - u)
        if enemyActor and enemyActor:IsValid() then
            enemyActor.Location = FVector(
                eBasePos.x + (goalPos.x - eBasePos.x) * ease,
                eBasePos.y + (goalPos.y - eBasePos.y) * ease,
                eBasePos.z
            )
        end
        if Battle.stateTimer <= 0 then
            if enemyActor and enemyActor:IsValid() then
                enemyActor.Location = goalPos
                SetBattleAnim(enemyActor, "IsRunning", false)
            end
            Battle.subState = "ENEMY_REALTIME"
            SetChildVisible(W.Battle, "TimingPanel", true)   -- 접근이 끝난 뒤 판정 시작과 함께 타이밍 바를 띄운다
            local tSlot = Battle.rtTargetSlots and Battle.rtTargetSlots[1] or 1
            BattleCam.CloseTwoShot(GetSlotActor(tSlot), enemyActor, { dist = 2.65, side = -1.10, up = 1.38, blend = 0.22 })
        end

    -- Step 5 핵심: 실시간 연타 판정 (GetDeltaTime() 실제 시간 + BattleClock)
    elseif Battle.subState == "ENEMY_REALTIME" then
        local seq = Battle.rtSeq
        if not seq then
            AdvanceTurn()
            return
        end

        local realDt = RealDt(dt)

        local inputMap = (S.InputLock <= 0) and {
            A = pressed["A"] or pressed["Left"],
            D = pressed["D"] or pressed["Right"],
            W = pressed["W"] or pressed["Up"],
            S = pressed["S"] or pressed["Down"],
            E = pressed["E"],
        } or {}

        local finished = seq:Update(realDt, inputMap)
        View.UpdateDodgeGrid(Battle)

        -- 슬라이더 및 3D 적 예비동작/돌진을 다음 미판정 타격의 timeMs에 직접 동기화
        local nowMs = seq.clock:NowMs()
        local nextHit = nil
        for _, h in ipairs(seq.hits) do
            if not h.resolved then
                nextHit = h
                break
            end
        end
        local enemy = GetActiveEnemy()
        local enemyActor = GetEnemyActor(enemy)
        local eBasePos = GetEnemyPos(enemy)
        local allowVertical = S.HasEvoFeature("3d")

        if nextHit then
            local signedMs = nowMs - nextHit.timeMs
            View.NeedleTwoZones(signedMs, nextHit.parryHalfMs, nextHit.dodgeHalfMs, REALTIME_TRACK_HALF_MS)

            local lockRemainMs = math.max(0.0, (seq.inputLockUntil or 0.0) - nowMs)
            local lockTag = (lockRemainMs > 0) and string.format(" [잠금 %.0fms]", lockRemainMs) or ""
            local targetTag = ""
            if Battle.rtIsSeqAllies and nextHit.targetSlots and nextHit.targetSlots[1] then
                local th = Run.party[nextHit.targetSlots[1]]
                targetTag = th and (" → " .. th.name) or ""
            elseif Battle.rtIsAoe then
                targetTag = " [파티 일괄 방어]"
            end
            SetChildText(W.Battle, "TimingPrompt",
                string.format("[%d/%d타%s] %s%s",
                    nextHit.index, #seq.hits, targetTag,
                    GetSafeHintText(nextHit.cellPreset or "SINGLE", allowVertical, nextHit),
                    lockTag))
            if Run.debugJudgeWindow then
                SetChildText(W.Battle, "TimingResult",
                    string.format("[DBG] 시계 %.0fms | 오차 %+.0fms | 회피 ±%.0fms | 쳐내기 ±%.0fms | 잠금 %.0fms",
                        nowMs, signedMs, nextHit.dodgeHalfMs or JUDGE_CFG.dodgeHalfMs, nextHit.parryHalfMs or JUDGE_CFG.parryHalfMs, lockRemainMs))
            end

        else
            SetChildSlider(W.Battle, "TimingSlider", 0.5)
        end

        -- 공격 모션 타이밍 동기화: 각 타격의 timeMs 직전(animLeadMs)에 맞춰 스켈레탈 공격/스킬 클립을 재생한다
        if enemyActor and enemyActor:IsValid() then
            local pat = Battle.rtPattern or seq.pattern or {}
            local g = enemyActor.GetAnimGraph and enemyActor:GetAnimGraph()
            local prevTimeMs = 0.0
            for _, h in ipairs(seq.hits) do
                if not Battle.rtAnimPlayed[h.index] then
                    local animBool = EnemyAnimBoolFor(h, h.index, pat, #seq.hits, Battle.rtIsAoe, g)
                    local leadMs = animBool and EnemyAnimLeadMs(g, animBool, h, pat, enemy) or 0.0
                    -- 앞 타격이 맞기 전에는 다음 휘두름을 시작하지 않는다 (앞 동작이 끊기지 않게)
                    if nowMs >= math.max(h.timeMs - leadMs, prevTimeMs) then
                        Battle.rtAnimPlayed[h.index] = true
                        if animBool then
                            if g then
                                g:SetBool("DoAttack", false)
                                g:SetBool("DoAttack2", false)
                                g:SetBool("DoAttack3", false)
                                g:SetBool("DoSkill", false)
                            end
                            SetBattleAnim(enemyActor, animBool, true)
                        end
                    end
                end
                prevTimeMs = h.timeMs
            end
        end

        -- 예고음, 눈부심, 적의 동작은 판정 여부가 아니라 시계만 따른다.
        -- 앞 타격의 판정 창이 닫히기를 기다리면 간격이 짧은 연타에서 다음 예고가 늦게 시작된다.
        local cueHit, motionHit, motionLeadMs
        local prevEndMs = 0.0
        for _, h in ipairs(seq.hits) do
            if not cueHit and not h.resolved and nowMs < h.timeMs then cueHit = h end
            if not motionHit and nowMs < h.timeMs + ENEMY_RECOVER_MS then
                motionHit, motionLeadMs = h, h.timeMs - prevEndMs
            end
            prevEndMs = h.timeMs + ENEMY_RECOVER_MS
        end

        if cueHit then
            local cueMs = nowMs - cueHit.timeMs
            -- 3단계 오디오 사운드 큐 예고 (타격 220ms 전)
            if HasTelegraph(cueHit, "audio") and HasBattleFeature("audio")
               and cueMs >= -220.0 and not Battle.rtCuePlayed[cueHit.index] then
                Battle.rtCuePlayed[cueHit.index] = true
                SafePlaySound(SOUNDS.chime, 0.85, 1.85)
            end
            -- 6단계 빛 눈부심 공격 (타격 280ms 전 백색 번쩍임)
            if HasTelegraph(cueHit, "flash") and HasBattleFeature("light")
               and cueMs >= -280.0 and not Battle.rtFlashPlayed[cueHit.index] then
                Battle.rtFlashPlayed[cueHit.index] = true
                StartCameraFade(0.82, 0.0, 0.28, 1.0, 1.0, 0.94, false)
            end
        end

        -- 적 돌진 / 5단계 페인트(가짜 동작) / 7단계 그림자 공중 낙하 (원거리 부유 보스·순차 브레스는 제자리 유지)
        if enemyActor and enemyActor:IsValid() then
            local skipLunge = (enemy and enemy.isFinalBoss) or Battle.rtIsSeqAllies
            if not skipLunge then
                local offset, zLift = 0.0, 0.0
                if motionHit then
                    offset, zLift = EnemyAttackOffset(nowMs - motionHit.timeMs, motionLeadMs,
                        HasTelegraph(motionHit, "feint") and HasBattleFeature("anim"),
                        HasTelegraph(motionHit, "shadow") and HasBattleFeature("shadow"))
                end
                local mSlots = (motionHit and motionHit.targetSlots) or Battle.rtTargetSlots
                local primarySlot = (mSlots and mSlots[1]) or 1
                local anchorPos = (Battle.enemyApproached and Battle.enemyApproachPos) or eBasePos
                -- 이미 아군 앞에 접근한 상태면 과도한 전진 대신 짧은 스윙 스텝(최대 0.45m)만 보태 모션과 타격 시점을 일치시킨다
                local step = Battle.enemyApproached and math.max(-0.25, math.min(0.45, offset * 0.22)) or offset
                local dirToHero = Dir2DToPos(anchorPos, SLOT_POSITIONS[primarySlot])
                enemyActor.Location = anchorPos + FVector(dirToHero.x * step, dirToHero.y * step, zLift)
            end
        end

        -- 아군 회피/점프/숙이기 후 중앙 복귀 (Action.PlayAction Recenter)
        if Battle.rtDodgeRecenterTimer and Battle.rtDodgeRecenterTimer > 0 then
            Battle.rtDodgeRecenterTimer = Battle.rtDodgeRecenterTimer - realDt
            if Battle.rtDodgeRecenterTimer <= 0 then
                for _, slot in ipairs(Battle.rtTargetSlots or {}) do
                    PlayAction(GetSlotActor(slot), "Recenter")
                end
            end
        end

        if finished or seq.finished then
            for _, slot in ipairs(Battle.rtTargetSlots or {}) do
                PlayAction(GetSlotActor(slot), "Recenter")
            end
            Battle.rtDodgeRecenterTimer = 0.0
            Battle.rtSeq = nil
            SetChildVisible(W.Battle, "TimingPanel", false)
            UI.HideDodgeGrid()

            -- COMBAT-09 (참고 10~12, 확정 1A·2B): 전 타격 쳐내기 성공 시 0.2초 뒤 전원 근접 대시 카운터 시퀀스!
            local pendingC = Battle.rtPendingCounter
            Battle.rtPendingCounter = nil
            local cEnemy = pendingC and Battle.enemies and Battle.enemies[pendingC.enemyIdx]
            if pendingC and cEnemy and cEnemy.hp > 0 then
                Battle.counterSeq = {
                    phase     = "WAIT",
                    timer     = 0.20,
                    slots     = pendingC.slots,
                    enemyIdx  = pendingC.enemyIdx,
                    totalHits = pendingC.totalHits or 1,
                    enemyPos  = (enemyActor and enemyActor:IsValid()) and enemyActor.Location or eBasePos,
                }
                Battle.subState = "PARRY_COUNTER_SEQ"
                return
            end

            if enemyActor and enemyActor:IsValid() then
                enemyActor.Location = eBasePos
                SetActionHome(enemyActor)
            end
            Battle.enemyApproached = false
            Battle.enemyApproachPos = nil

            if AreAllEnemiesDead() then
                CheckPostDamageFlow(false)
            elseif #GetAliveActiveSlots() == 0 then
                if HasAnyAliveReserve() and EmergencyTagInReservesIfWiped() then
                    BuildRoundTurnQueue()
                    AdvanceTurn()
                else
                    Battle.subState = "DEFEAT"
                    Battle.stateTimer = 1.35
                    StartCameraFade(0.0, 0.75, 1.1, 0.35, 0.02, 0.04, true)
                    Battle.log1 = "출전·대기 원정대원 전원이 쓰러지고 말았다..."
                    Battle.log2 = "체크포인트에서 다시 도전할 수 있습니다."
                    SetBattleBanner("DEFEAT...", 1.3)
                    EmitBattleEnded("DEFEAT")
                    RefreshBattleUI()
                end
            else
                CheckPostDamageFlow(false)
            end
        end

    -- COMBAT-09 (참고 10~12, 확정 1A·2B): 쳐내기 파장 후 0.2초 대기 → 전원(원거리 포함) 근접 대시 → 준비 슬로모 → 기본 공격 모션 반격 → 복귀
    elseif Battle.subState == "PARRY_COUNTER_SEQ" then
        local cs = Battle.counterSeq
        local realDt = RealDt(dt)
        local enemy = cs and Battle.enemies and Battle.enemies[cs.enemyIdx]
        local enemyActor = enemy and GetEnemyActor(enemy)
        local eBasePos = enemy and GetEnemyPos(enemy) or FVector(0, 0, 0)
        local ePos = (cs and cs.enemyPos) or eBasePos
        -- 반격으로 적이 쓰러져도 STRIKE·RETURN은 끝까지 돌려 아군을 제자리로 데려온다 (쓰러진 적은 그 자리에 둔다)
        local enemyDown = not (enemy and enemy.hp > 0)
        if not cs or not enemy or (enemyDown and cs.phase ~= "STRIKE" and cs.phase ~= "RETURN") then
            Battle.counterSeq = nil
            Battle.enemyApproached = false
            Battle.enemyApproachPos = nil
            for _, s in ipairs((cs and cs.slots) or {}) do
                local ha = GetSlotActor(s)
                if ha and ha:IsValid() then
                    SetBattleAnim(ha, "IsRunning", false)
                    ha.Location = SLOT_POSITIONS[s]
                    SetActionHome(ha)
                end
            end
            if enemyActor and enemyActor:IsValid() and not enemyDown then
                enemyActor.Location = eBasePos
                SetActionHome(enemyActor)
            end
            CheckPostDamageFlow(false)
            return
        end

        -- 준비 동작(WINDUP)은 공격 애니메이션과 같은 게임 시간으로 센다: 슬로모션 동안 모션과 함께 느려져야 타격 프레임에 맞는다
        cs.timer = (cs.timer or 0) - ((cs.phase == "WINDUP") and dt or realDt)
        local primarySlot = cs.slots[1] or 1
        local primaryHero = Run.party[primarySlot]
        local primaryActor = GetSlotActor(primarySlot)

        if cs.phase == "WAIT" then
            if cs.timer <= 0 then
                cs.phase = "DASH"
                cs.dur = 0.32
                cs.timer = cs.dur
                local title = (#cs.slots > 1)
                    and "원정대가 카운터를 수행합니다."
                    or (SubjectGa(primaryHero and primaryHero.name or "아군") .. " 카운터를 수행합니다.")
                -- #12: 카운터 2인샷을 가리지 않도록 중앙 스플래시 없이 상단 행동 배너만 출력
                SetBattleBanner(title, 1.4)
                cs.starts = {}
                cs.goals = {}
                for idx, s in ipairs(cs.slots) do
                    local ha = GetSlotActor(s)
                    local base = SLOT_POSITIONS[s]
                    local startPos = (ha and ha:IsValid()) and ha.Location or base
                    local dirToE = Dir2DToPos(base, ePos)
                    local right = FVector(-dirToE.y, dirToE.x, 0)
                    local lat = (#cs.slots > 1) and ((idx - (#cs.slots + 1) * 0.5) * 0.95) or 0.0
                    local goalPos = ePos - FVector(dirToE.x * 1.70, dirToE.y * 1.70, 0) + FVector(right.x * lat, right.y * lat, 0)
                    cs.starts[s] = startPos
                    cs.goals[s] = goalPos
                    if ha and ha:IsValid() then SetBattleAnim(ha, "IsRunning", true) end
                end
                SafePlaySound(SOUNDS.step, 0.7, 1.35)
                BattleCam.CloseTwoShot(primaryActor, enemyActor, { dist = 2.35, side = -1.05, up = 1.32, blend = 0.16 })
            end

        elseif cs.phase == "DASH" then
            local u = math.min(1.0, math.max(0.0, 1.0 - cs.timer / math.max(0.05, cs.dur or 0.32)))
            local ease = 1.0 - (1.0 - u) * (1.0 - u)
            for _, s in ipairs(cs.slots) do
                local ha = GetSlotActor(s)
                local p0, p1 = cs.starts and cs.starts[s], cs.goals and cs.goals[s]
                if ha and ha:IsValid() and p0 and p1 then
                    ha.Location = FVector(p0.x + (p1.x - p0.x) * ease, p0.y + (p1.y - p0.y) * ease, p0.z)
                end
            end
            if cs.timer <= 0 then
                cs.phase = "WINDUP"
                -- 반격 피해는 대표 아군 기본 공격 모션의 실제 적중 시점(HERO_ACTION_TIMING.hitAt)에 들어간다
                local pTiming = primaryHero and HERO_ACTION_TIMING[primaryHero.id]
                cs.timer = math.max(0.30, math.min(0.80, (pTiming and pTiming.hitAt) or 0.48))
                for _, s in ipairs(cs.slots) do
                    local ha = GetSlotActor(s)
                    if ha and ha:IsValid() then
                        if cs.goals and cs.goals[s] then ha.Location = cs.goals[s] end
                        SetBattleAnim(ha, "IsRunning", false)
                        -- 기본 공격 모션으로 통일
                        PlayAction(ha, "Attack", { Target = enemyActor, Distance = 0 })
                    end
                end
                -- 준비 동작에서 잠깐의 슬로모션으로 반격 임팩트 예고
                if type(StartHitStop) == "function" then pcall(StartHitStop, 0.18, 0.25) end
                BattleCam.CloseTwoShot(primaryActor, enemyActor, { dist = 2.15, side = -0.98, up = 1.28, blend = 0.12 })
            end

        elseif cs.phase == "WINDUP" then
            if cs.timer <= 0 then
                cs.phase = "STRIKE"
                cs.timer = 0.42
                local bonusMult = 0.50 + 0.15 * math.max(0, (cs.totalHits or 1) - 1)
                local totalCounter = 0
                for _, s in ipairs(cs.slots) do
                    local m = Run.party[s]
                    if m and m.hp > 0 and enemy.hp > 0 then
                        local dmg = math.max(8, math.floor(GetHeroEffectiveAtk(m) * bonusMult + 0.5))
                        totalCounter = totalCounter + ApplyDamageToEnemy(enemy, dmg, "PARRY_COUNTER", m)
                    end
                end
                if type(StartHitStop) == "function" then pcall(StartHitStop, 0.18, 0.05) end
                StartCameraShake(0.68)
                BattleCam.Punch(0.24, 0.04, 0.14, 0.24)
                SafePlaySound(SOUNDS.heavy, 0.90, 0.95)
                Battle.log1 = string.format("카운터 성공! %s에게 총 %d 반격 피해!", enemy.name, totalCounter)
                RefreshBattleUI()
            end

        elseif cs.phase == "STRIKE" then
            if cs.timer <= 0 then
                cs.phase = "RETURN"
                cs.dur = 0.34
                cs.timer = cs.dur
                cs.retStarts = {}
                for _, s in ipairs(cs.slots) do
                    local ha = GetSlotActor(s)
                    if ha and ha:IsValid() then cs.retStarts[s] = ha.Location end
                end
                cs.enemyRetStart = (enemyActor and enemyActor:IsValid()) and enemyActor.Location or ePos
            end

        elseif cs.phase == "RETURN" then
            local u = math.min(1.0, math.max(0.0, 1.0 - cs.timer / math.max(0.05, cs.dur or 0.34)))
            local ease = 1.0 - (1.0 - u) * (1.0 - u)
            for _, s in ipairs(cs.slots) do
                local ha = GetSlotActor(s)
                local p0 = cs.retStarts and cs.retStarts[s]
                local p1 = SLOT_POSITIONS[s]
                if ha and ha:IsValid() and p0 and p1 then
                    ha.Location = FVector(p0.x + (p1.x - p0.x) * ease, p0.y + (p1.y - p0.y) * ease, p1.z)
                end
            end
            if enemyActor and enemyActor:IsValid() and cs.enemyRetStart and not enemyDown then
                local ep0 = cs.enemyRetStart
                enemyActor.Location = FVector(
                    ep0.x + (eBasePos.x - ep0.x) * ease,
                    ep0.y + (eBasePos.y - ep0.y) * ease,
                    eBasePos.z
                )
            end
            if cs.timer <= 0 then
                for _, s in ipairs(cs.slots) do
                    local ha = GetSlotActor(s)
                    if ha and ha:IsValid() then
                        ha.Location = SLOT_POSITIONS[s]
                        SetActionHome(ha)
                    end
                end
                if enemyActor and enemyActor:IsValid() and not enemyDown then
                    enemyActor.Location = eBasePos
                    SetActionHome(enemyActor)
                end
                Battle.counterSeq = nil
                Battle.enemyApproached = false
                Battle.enemyApproachPos = nil
                CheckPostDamageFlow(false)
            end
        end

    -- P0 #4 (영상 01:56~02:01): 막타 처치 로우앵글 + 슬로모션 0.85s 실제 시간 홀드 후 VICTORY 전환
    elseif Battle.subState == "FINISHER_HOLD" then
        Battle.stateTimer = Battle.stateTimer - RealDt(dt)
        if Battle.stateTimer <= 0 then
            CheckPostDamageFlow(false)
        end

    elseif Battle.subState == "VICTORY" then
        Battle.stateTimer = Battle.stateTimer - RealDt(dt)
        Battle.victoryElapsed = (Battle.victoryElapsed or 0) + RealDt(dt)
        if Battle.stateTimer <= 0 then
            if pressed["Space"] or pressed["Enter"] or pressed["MouseClick"] then
                if UI.HideBattleResultPanel then UI.HideBattleResultPanel() end
                FinishBattleVictory()
            end
        end

    elseif Battle.subState == "DEFEAT" then
        Battle.stateTimer = Battle.stateTimer - dt
        if Battle.stateTimer <= 0 then
            View.Leave(false)
            BattleCam.Exit()
            M.Flow.EnterGameOver()
        end
    end
end

return M
