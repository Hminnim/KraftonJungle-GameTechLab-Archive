-- 게임 전체가 함께 쓰는 상태와 파티 (소유: A)
-- 모든 jrpg_* 모듈이 같은 테이블을 본다. Actors와 Run은 다른 테이블로 바꾸지 말고 안의 값만 바꾼다.

local PartyData = require("jrpg_data_party")

local M = {
    State = "BOOT_SPLASH",
    HelpOpen = false,
    InputLock = 0.0,             -- 0보다 크면 입력을 받지 않는다 (초)
    Actors = {},                 -- 이름 -> 액터. 메인의 BeginPlay가 채운다
    SavedEnemyPositions = {},
    LockedPlayerPos = FVector(-18.0, 0.0, 1.2),
    PlayerStartPos = FVector(-18.0, 0.0, 1.2),
    BossGateCheckpointPos = FVector(15.2, -1.0, 1.2),
    Run = {},                    -- 이번 판의 기록과 파티. ResetRunState가 채운다
}
local S, Actors, Run = M, M.Actors, M.Run

local function CloneHero(tpl)
    return {
        id = tpl.id,
        name = tpl.name,
        job = tpl.job,
        display = tpl.display,
        hp = tpl.maxHp,
        maxHp = tpl.maxHp,
        mp = tpl.maxMp,
        maxMp = tpl.maxMp,
        atk = tpl.atk,
        spd = tpl.spd or 10,
        scale = tpl.scale,
        passive = tpl.passive,
        evadeBonus = tpl.evadeBonus or 0.0,
        dodgeMult = tpl.dodgeMult or 1.0,
        skillName = tpl.skillName,
        skillDesc = tpl.skillDesc,
        skillCost = tpl.skillCost,
        apCost = tpl.apCost or 2,
        skillType = tpl.skillType,
        skillMult = tpl.skillMult,
        skill2Name = tpl.skill2Name,
        skill2Desc = tpl.skill2Desc,
        skill2Cost = tpl.skill2Cost,
        skill2ApCost = tpl.skill2ApCost or 3,
        skill2Type = tpl.skill2Type,
        skill2Mult = tpl.skill2Mult,
        skillMenu = tpl.skillMenu,          -- true면 [2] 스킬이 skill / skill2 / skill3 선택 메뉴를 연다
        skill3Name = tpl.skill3Name,
        skill3Desc = tpl.skill3Desc,
        skill3Cost = tpl.skill3Cost,
        skill3ApCost = tpl.skill3ApCost,
        skill3Type = tpl.skill3Type,
        skill3Mult = tpl.skill3Mult,
        joinStage = tpl.joinStage or 0,
        joinedOverride = false,
        guarding = false,
        acted = false,
    }
end

-- 기획서 6.1 바바리안 패시브 (벼랑 끝): HP 50% 이하 +20%, HP 25% 이하 +40%
local function GetBerserkBonus(m)
    if not m or m.passive ~= "BERSERK" or not m.maxHp or m.maxHp <= 0 or m.hp <= 0 then
        return 0.0
    end
    local cfg = PartyData.SKILL_CONFIG and PartyData.SKILL_CONFIG.berserkPassive
    local lowRatio = cfg and cfg.lowHpRatio or 0.25
    local midRatio = cfg and cfg.midHpRatio or 0.50
    local ratio = m.hp / m.maxHp
    if ratio <= lowRatio then
        return cfg and cfg.lowBonus or 0.40
    elseif ratio <= midRatio then
        return cfg and cfg.midBonus or 0.20
    end
    return 0.0
end

function M.GetHeroEffectiveAtk(m)
    if not m then return 10 end
    local bonus = GetBerserkBonus(m)
    if bonus > 0.0 then
        return math.floor(m.atk * (1.0 + bonus) + 0.5)
    end
    return m.atk
end

function M.GetHeroEffectiveSpd(m)
    if not m then return 10 end
    local base = m.spd or 10
    local bonus = GetBerserkBonus(m)
    if bonus > 0.0 then
        return math.floor(base * (1.0 + bonus) + 0.5)
    end
    return base
end

function M.ForEachAllHeroes(fn)
    if not Run.party then return end
    for _, m in ipairs(Run.party) do fn(m) end
    for _, m in ipairs(Run.reserve) do fn(m) end
end

function M.ApplyFieldLeaderVisual()
    if not Actors.Player or not Actors.Player:IsValid() then return end
    local leader = Run.party and Run.party[Run.leaderIndex]
    if not leader then return end
    local s = 0.01 * leader.scale
    pcall(function()
        Actors.Player:SetComponentRelativeScale("SkeletalMeshComponent", FVector(s, s, s))
    end)
end

function M.ResetRunState()
    local activeParty = {
        CloneHero(PartyData.ROSTER_TEMPLATE[1]),
        CloneHero(PartyData.ROSTER_TEMPLATE[2]),
        CloneHero(PartyData.ROSTER_TEMPLATE[3]),
    }
    local reserveParty = {
        CloneHero(PartyData.ROSTER_TEMPLATE[4]),
        CloneHero(PartyData.ROSTER_TEMPLATE[5]),
        CloneHero(PartyData.ROSTER_TEMPLATE[6]),
    }

    local fresh = {
        level = 1,
        leaderIndex = 1,
        party = activeParty,      -- 3 Active Playable Slots
        reserve = reserveParty,   -- 3 Reserve Bench Members (for Substitution!)
        potions = 3,
        gold = 0,
        elapsedTime = 0.0,
        totalTurns = 0,
        totalDamageTaken = 0,
        perfectHits = 0,
        greatHits = 0,
        parryCount = 0,
        dodgeCount = 0,
        evoStage = 9,             -- EvoBridge가 비어 있을 때(테스트 씬)만 쓴다
        enemiesDefeated = 0,
        tutorialDone = false,
        chestOpened = false,
        saveActivated = false,
        checkpointName = "정글 마을",
        checkpointPos = FVector(-18.0, 0.0, 1.2),
        defeated = {},
        heroJoinNotified = {},
        lastBattleId = "tutorial",
        encounterCooldown = 0.0,
    }
    for k in pairs(Run) do Run[k] = nil end
    for k, v in pairs(fresh) do Run[k] = v end

    for _, key in ipairs({ "Enemy_Goblin", "Enemy_Knight", "Enemy_Boss" }) do
        local a = Actors[key]
        if a and a:IsValid() and S.SavedEnemyPositions[key] then
            a.Location = S.SavedEnemyPositions[key]
            local g = a:GetAnimGraph()
            if g then g:SetBool("IsDefeated", false) end
        end
    end

    if Actors.Prop_ChestBeacon and Actors.Prop_ChestBeacon:IsValid() then
        Actors.Prop_ChestBeacon.Location = FVector(4.5, 6.5, 1.45)
    end

    if Actors.Player and Actors.Player:IsValid() then
        Actors.Player:StopPathFollowing()
        Actors.Player.Location = S.PlayerStartPos
        S.LockedPlayerPos = S.PlayerStartPos
    end
    M.ApplyFieldLeaderVisual()
end

function M.ComputeScoreBreakdown()
    local timeScore = math.max(0, 2000 - math.floor(Run.elapsedTime * 5))
    local turnScore = math.max(0, 1800 - Run.totalTurns * 30)
    local dmgPenalty = math.floor(Run.totalDamageTaken * 1.5)
    local perfectBonus = (Run.perfectHits or 0) * 180
    local parryCount = Run.parryCount or 0
    local dodgeCount = Run.dodgeCount or 0
    local parryBonus = parryCount * 220
    local dodgeBonus = dodgeCount * 120
    local goldBonus = Run.gold or 0
    local total = math.max(100, timeScore + turnScore - dmgPenalty + perfectBonus + parryBonus + dodgeBonus + goldBonus)

    local rank, rankTitle = "B", "용감한 정글 도전자"
    if total >= 3800 then
        rank, rankTitle = "S", "전설의 7팀 원정대"
    elseif total >= 2600 then
        rank, rankTitle = "A", "정예 정글 원정대"
    end
    return {
        timeScore = timeScore,
        turnScore = turnScore,
        dmgPenalty = dmgPenalty,
        perfectBonus = perfectBonus,
        parryCount = parryCount,
        dodgeCount = dodgeCount,
        parryBonus = parryBonus,
        dodgeBonus = dodgeBonus,
        goldBonus = goldBonus,
        total = total,
        rank = rank,
        rankTitle = rankTitle,
    }
end

-- 합류 여부 확인 (기획서: 시작 4명, 사제 스테이지 3 이후, 성기사 스테이지 5 이후)
function M.IsHeroJoined(hero)
    if not hero then return false end
    if hero.joinedOverride then return true end
    local req = hero.joinStage or 0
    if req <= 0 then return true end
    return M.GetEvoStage() >= req
end

local function FireHeroJoined(heroId)
    if not heroId then return end
    Run.heroJoinNotified = Run.heroJoinNotified or {}
    if Run.heroJoinNotified[heroId] then return end
    Run.heroJoinNotified[heroId] = true
    if M.EvoBridge.OnHeroJoined then
        pcall(M.EvoBridge.OnHeroJoined, heroId)
    end
end

local function CheckHeroJoinsForStage(stage)
    if not Run.party then return end
    M.ForEachAllHeroes(function(m)
        local req = m.joinStage or 0
        if req > 0 and stage >= req then
            FireHeroJoined(m.id)
        end
    end)
end

-- 진화 연출(EVO-03)이 SetEvoStage(stage, true)로 알림을 미뤘다가 연출이 끝난 뒤 부른다. 이미 알린 동료는 건너뛴다
function M.NotifyHeroJoinsForStage(stage)
    CheckHeroJoinsForStage(stage or M.GetEvoStage())
end

function M.JoinHero(heroId)
    M.ForEachAllHeroes(function(m)
        if m.id == heroId then
            m.joinedOverride = true
            FireHeroJoined(m.id)
        end
    end)
end

-- B의 jrpg_evolution.lua / D의 jrpg_present.lua 연동 브리지. jrpg_main이 채운다
M.EvoBridge = {}

function M.GetEvoStage()
    if M.EvoBridge.GetStage then
        local ok, val = pcall(M.EvoBridge.GetStage)
        if ok and type(val) == "number" then return val end
    end
    return Run.evoStage or 9
end

function M.SetEvoStage(stage, suppressJoinNotify)
    local prev = M.GetEvoStage()
    local clamped = math.max(0, math.min(9, math.floor(stage or 0)))
    Run.evoStage = clamped
    if M.EvoBridge.ApplyStage then
        pcall(M.EvoBridge.ApplyStage, clamped)
    end
    if not suppressJoinNotify and clamped > prev then
        CheckHeroJoinsForStage(clamped)
    end
    return clamped
end

function M.HasEvoFeature(featureKey, bossExceptionKey)
    if bossExceptionKey and bossExceptionKey == featureKey then
        return true
    end
    if M.EvoBridge.HasFeature then
        local ok, val = pcall(M.EvoBridge.HasFeature, featureKey)
        if ok and type(val) == "boolean" then return val end
    end
    local reqStage = PartyData.EVO_STAGES and PartyData.EVO_STAGES[featureKey]
    if not reqStage then return true end
    return M.GetEvoStage() >= reqStage
end

return M
