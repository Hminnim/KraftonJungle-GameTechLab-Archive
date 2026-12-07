-- 3D 해금 전(진화 0~1단계) 전용 2D 사이드뷰 배틀 스테이지 뷰
-- 기존 jrpg_battle.lua의 턴제 규칙·AP·스킬·판정은 100% 공유하고,
-- JRPG_Battle.widget(ZOrder 15) 아래 레이어(ZOrder 10)에 2D 전장 화면을 그린다.
--   - 진화 0단계(텍스처 해금 전): 단색 기하 도형 + 직업/적 텍스트 태그 (레트로 플랫 2D)
--   - 진화 1단계(텍스처 해금 후): 초상화(T_Portrait_*.png) + 적 문양 텍스처 + 색감 강화
local S         = require("jrpg_session")
local UI        = require("jrpg_ui")
local PartyData = require("jrpg_data_party")

local M = {}

local function IsMeleeHeroId(heroId)
    if not heroId or not PartyData or not PartyData.ROSTER_TEMPLATE then return true end
    for _, tpl in ipairs(PartyData.ROSTER_TEMPLATE) do
        if tpl.id == heroId then return tpl.melee == true end
    end
    return true
end

local STAGE_Z = 10

local HERO_BASE_POS = {
    { 320.0, 355.0 },
    { 400.0, 495.0 },
    { 320.0, 635.0 },
}

local ENEMY_MULTI_POS = {
    { 1540.0, 355.0 },
    { 1440.0, 495.0 },
    { 1540.0, 635.0 },
}

local ENEMY_SINGLE_POS = { 1460.0, 485.0 }

-- 직업별 단색(0단계) / 테두리 색상 (jrpg_data_party.lua 기준)
local JOB_COLORS = {
    junwon    = { 0.85, 0.30, 0.24 }, -- 바바리안
    seongmin  = { 0.36, 0.56, 0.86 }, -- 회피 탱커
    jonggon   = { 0.28, 0.72, 0.42 }, -- 활 딜러
    seokwon   = { 0.45, 0.36, 0.88 }, -- 마법사
    seunghyun = { 0.32, 0.78, 0.88 }, -- 사제
    jeonghwan = { 0.92, 0.76, 0.26 }, -- 성기사
}

local JOB_SHORT_TAG = {
    junwon    = "전사",
    seongmin  = "탱커",
    jonggon   = "궁수",
    seokwon   = "마법",
    seunghyun = "사제",
    jeonghwan = "성기",
}

local SPRITE_FRAMES = {
    junwon = {
        idle1  = "Content/UI/JRPG/Sprites/T_Sprite2D_junwon_idle1.png",
        idle2  = "Content/UI/JRPG/Sprites/T_Sprite2D_junwon_idle2.png",
        attack = "Content/UI/JRPG/Sprites/T_Sprite2D_junwon_attack.png",
        hit    = "Content/UI/JRPG/Sprites/T_Sprite2D_junwon_hit.png",
    },
    seongmin = {
        idle1  = "Content/UI/JRPG/Sprites/T_Sprite2D_seongmin_idle1.png",
        idle2  = "Content/UI/JRPG/Sprites/T_Sprite2D_seongmin_idle2.png",
        attack = "Content/UI/JRPG/Sprites/T_Sprite2D_seongmin_attack.png",
        hit    = "Content/UI/JRPG/Sprites/T_Sprite2D_seongmin_hit.png",
    },
    jonggon = {
        idle1  = "Content/UI/JRPG/Sprites/T_Sprite2D_jonggon_idle1.png",
        idle2  = "Content/UI/JRPG/Sprites/T_Sprite2D_jonggon_idle2.png",
        attack = "Content/UI/JRPG/Sprites/T_Sprite2D_jonggon_attack.png",
        hit    = "Content/UI/JRPG/Sprites/T_Sprite2D_jonggon_hit.png",
    },
    seokwon = {
        idle1  = "Content/UI/JRPG/Sprites/T_Sprite2D_seokwon_idle1.png",
        idle2  = "Content/UI/JRPG/Sprites/T_Sprite2D_seokwon_idle2.png",
        attack = "Content/UI/JRPG/Sprites/T_Sprite2D_seokwon_attack.png",
        hit    = "Content/UI/JRPG/Sprites/T_Sprite2D_seokwon_hit.png",
    },
    seunghyun = {
        idle1  = "Content/UI/JRPG/Sprites/T_Sprite2D_seunghyun_idle1.png",
        idle2  = "Content/UI/JRPG/Sprites/T_Sprite2D_seunghyun_idle2.png",
        attack = "Content/UI/JRPG/Sprites/T_Sprite2D_seunghyun_attack.png",
        hit    = "Content/UI/JRPG/Sprites/T_Sprite2D_seunghyun_hit.png",
    },
    jeonghwan = {
        idle1  = "Content/UI/JRPG/Sprites/T_Sprite2D_jeonghwan_idle1.png",
        idle2  = "Content/UI/JRPG/Sprites/T_Sprite2D_jeonghwan_idle2.png",
        attack = "Content/UI/JRPG/Sprites/T_Sprite2D_jeonghwan_attack.png",
        hit    = "Content/UI/JRPG/Sprites/T_Sprite2D_jeonghwan_hit.png",
    },
}

local Active = false
local Elapsed = 0.0
local LastTextureUnlocked = nil
local LastBattleRef = nil
local LastHeroSpritePath = {}

-- 슬롯별 2D 연출 상태
local HeroAnim = {}
local EnemyAnim = {}
local SlashFx = nil
local ProjectileFx = nil
local GuardFx = nil
local HitFlash = nil

local function ResetSlotAnims()
    for i = 1, 3 do
        HeroAnim[i]  = { lunge = 0.0, lungeDur = 0.32, lungeTargetX = 0.0, lungeTargetY = 0.0, shake = 0.0, dodge = 0.0, dodgeDir = -1.0, flash = 0.0 }
        EnemyAnim[i] = { lunge = 0.0, lungeDur = 0.30, lungeTargetX = 0.0, lungeTargetY = 0.0, shake = 0.0, flash = 0.0 }
    end
    SlashFx = nil
    ProjectileFx = nil
    GuardFx = nil
    HitFlash = nil
    LastHeroSpritePath = {}
end

local function PickHeroSpritePath(heroId, alive, anim, slotIdx)
    local frames = SPRITE_FRAMES[heroId]
    if not frames then return nil end
    if not alive then
        return frames.hit
    end
    if anim then
        if anim.flash > 0 or anim.shake > 0 then
            return frames.hit
        elseif anim.lunge > 0 then
            return frames.attack
        end
    end
    local phase = math.floor((Elapsed + slotIdx * 0.17) / 0.42) % 2
    return (phase == 0) and frames.idle1 or frames.idle2
end

local function StageWidget()
    local w = UI.W and UI.W.Battle2DStage
    if w and w:IsValid() then return w end
    return nil
end

local function SetPos(root, name, x, y)
    local child = root:Find(name)
    if child then pcall(function() child:SetPosition(x, y) end) end
end

local function SetSize(root, name, x, y, w, h)
    local child = root:Find(name)
    if child then pcall(function() child:SetOffsets(x, y, w, h) end) end
end

local function ApplyBackdropTheme(root, hasTex)
    if hasTex then
        -- 1단계(텍스처 해금): 색감과 대비가 살아난 클래식 2D 전장
        UI.SetChildColor(root, "Stage2D_Sky",        0.09, 0.12, 0.22, 1.0)
        UI.SetChildColor(root, "Stage2D_Horizon",    0.26, 0.36, 0.56, 1.0)
        UI.SetChildColor(root, "Stage2D_Floor",      0.13, 0.16, 0.23, 1.0)
        UI.SetChildColor(root, "Stage2D_GridH1",     0.26, 0.33, 0.48, 0.55)
        UI.SetChildColor(root, "Stage2D_GridH2",     0.26, 0.33, 0.48, 0.55)
        UI.SetChildColor(root, "Stage2D_GridH3",     0.26, 0.33, 0.48, 0.55)
        UI.SetChildColor(root, "Stage2D_CenterLine", 0.38, 0.46, 0.64, 0.50)
    else
        -- 0단계(텍스처 해금 전): 레트로 단색 기하 도형 전장
        UI.SetChildColor(root, "Stage2D_Sky",        0.05, 0.06, 0.08, 1.0)
        UI.SetChildColor(root, "Stage2D_Horizon",    0.28, 0.30, 0.34, 1.0)
        UI.SetChildColor(root, "Stage2D_Floor",      0.08, 0.09, 0.11, 1.0)
        UI.SetChildColor(root, "Stage2D_GridH1",     0.20, 0.21, 0.25, 0.50)
        UI.SetChildColor(root, "Stage2D_GridH2",     0.20, 0.21, 0.25, 0.50)
        UI.SetChildColor(root, "Stage2D_GridH3",     0.20, 0.21, 0.25, 0.50)
        UI.SetChildColor(root, "Stage2D_CenterLine", 0.26, 0.28, 0.32, 0.40)
    end
end

local function EnemyBasePos(enemies, idx)
    local count = enemies and #enemies or 1
    if count <= 1 then
        return ENEMY_SINGLE_POS[1], ENEMY_SINGLE_POS[2]
    end
    local p = ENEMY_MULTI_POS[idx] or ENEMY_MULTI_POS[1]
    return p[1], p[2]
end

-- #15 / 5차 B7: 2D 아군 턴 표시(화살표·전진 배치) 공용 상태 표 (UI.Combat09.PLAYER_TURN_STATES와 공유)
local okUiShared, UiShared = pcall(require, "jrpg_ui")
local PLAYER_TURN_STATES = (okUiShared and UiShared and UiShared.Combat09 and UiShared.Combat09.PLAYER_TURN_STATES) or {
    PLAYER_CHOICE       = true,
    PLAYER_APPROACH     = true,
    TIMING_INPUT        = true,
    BERSERK_RHYTHM      = true,
    SNIPE_CHARGE        = true,
    SNIPE_AIM           = true,
    MAGE_QTE            = true,
    SKILL_MENU          = true,
    SKILL_TARGET        = true,
    PALADIN_TARGET      = true,
    PALADIN_BUFF_TARGET = true,
    PLAYER_ACTION       = true,
}

local function SyncUnits(root, Battle)
    local hasTex = S.HasEvoFeature("texture")
    if LastTextureUnlocked ~= hasTex then
        LastTextureUnlocked = hasTex
        ApplyBackdropTheme(root, hasTex)
    end

    local party = S.Run and S.Run.party or {}
    local activeSlot = Battle and Battle.activeSlot or 1
    local isPlayerTurn = Battle and PLAYER_TURN_STATES[Battle.subState] or false

    for i = 1, 3 do
        local hero = party[i]
        local panelName = "Hero2D_" .. i
        if hero then
            UI.SetChildVisible(root, panelName, true)
            local alive = (hero.hp or 0) > 0
            local col = JOB_COLORS[hero.id] or { 0.45, 0.58, 0.82 }
            local isAct = isPlayerTurn and (activeSlot == i) and alive

            UI.SetChildText(root, "Hero2D_Name_" .. i, hero.name or ("영웅" .. i))
            UI.SetChildVisible(root, "Hero2D_TurnArrow_" .. i, isAct)

            local anim = HeroAnim[i]
            local spritePath = hasTex and PickHeroSpritePath(hero.id, alive, anim, i) or nil

            if spritePath then
                -- 진화 1단계(텍스처 해금): 사각 프레임 없이 도트 캐릭터 스프라이트 직접 표시 + 프레임 애니메이션
                UI.SetChildVisible(root, "Hero2D_Frame_" .. i, false)
                UI.SetChildVisible(root, "Hero2D_Body_" .. i, false)
                UI.SetChildVisible(root, "Hero2D_ShapeTag_" .. i, false)
                UI.SetChildVisible(root, "Hero2D_Portrait_" .. i, true)
                SetSize(root, "Hero2D_Portrait_" .. i, 0.0, -10.0, 148.0, 148.0)

                if LastHeroSpritePath[i] ~= spritePath then
                    LastHeroSpritePath[i] = spritePath
                    UI.SetChildTexture(root, "Hero2D_Portrait_" .. i, spritePath)
                end

                if anim and anim.flash > 0 then
                    UI.SetChildColor(root, "Hero2D_Portrait_" .. i, 1.0, 0.42, 0.42, 1.0)
                else
                    UI.SetChildColor(root, "Hero2D_Portrait_" .. i, 1.0, 1.0, 1.0, 1.0)
                end
            else
                -- 진화 0단계(텍스처 해금 전): 레트로 단색 기하 도형
                LastHeroSpritePath[i] = nil
                UI.SetChildVisible(root, "Hero2D_Frame_" .. i, true)
                UI.SetChildVisible(root, "Hero2D_Body_" .. i, true)
                UI.SetChildVisible(root, "Hero2D_Portrait_" .. i, false)
                UI.SetChildVisible(root, "Hero2D_ShapeTag_" .. i, true)
                UI.SetChildText(root, "Hero2D_ShapeTag_" .. i, JOB_SHORT_TAG[hero.id] or "영웅")
                UI.SetChildColor(root, "Hero2D_Body_" .. i, col[1] * 0.72, col[2] * 0.72, col[3] * 0.72, 1.0)

                if anim and anim.flash > 0 then
                    UI.SetChildColor(root, "Hero2D_Frame_" .. i, 1.0, 0.28, 0.28, 1.0)
                elseif isAct then
                    UI.SetChildColor(root, "Hero2D_Frame_" .. i, 1.0, 0.90, 0.35, 1.0)
                else
                    UI.SetChildColor(root, "Hero2D_Frame_" .. i, col[1], col[2], col[3], alive and 0.92 or 0.35)
                end
            end

            UI.SetChildOpacity(root, panelName, alive and 1.0 or 0.28)
        else
            UI.SetChildVisible(root, panelName, false)
        end
    end

    local enemies = Battle and Battle.enemies or {}
    local selectedIdx = Battle and Battle.selectedEnemyIdx or 1
    local isEnemyActing = Battle and (Battle.subState == "ENEMY_REALTIME" or Battle.subState == "ENEMY_ACTION")
    local activeEnemyIdx = Battle and Battle.activeEnemyIdx or 1

    for i = 1, 3 do
        local e = enemies[i]
        local panelName = "Enemy2D_" .. i
        if e then
            UI.SetChildVisible(root, panelName, true)
            local alive = (e.hp or 0) > 0
            local isBoss = (e.isBoss == true)
            local isTarget = alive and (selectedIdx == i)
            local isWindup = isEnemyActing and alive and (activeEnemyIdx == i)

            -- 보스는 크고 묵직하게 표시
            local frameSize = isBoss and 172.0 or 126.0
            local bodySize  = isBoss and 154.0 or 110.0
            local embSize   = isBoss and 118.0 or 86.0
            SetSize(root, "Enemy2D_Frame_" .. i,  0.0, 0.0, frameSize, frameSize)
            SetSize(root, "Enemy2D_Body_" .. i,   0.0, 0.0, bodySize, bodySize)
            SetSize(root, "Enemy2D_Emblem_" .. i, 0.0, 0.0, embSize, embSize)
            SetSize(root, "Enemy2D_Shadow_" .. i, 0.0, frameSize * 0.5 + 10.0, frameSize + 12.0, 18.0)
            SetSize(root, "Enemy2D_Name_" .. i,   0.0, frameSize * 0.5 + 28.0, 240.0, 26.0)
            SetSize(root, "Enemy2D_TargetArrow_" .. i, -(frameSize * 0.5 + 34.0), 0.0, 44.0, 30.0)

            UI.SetChildText(root, "Enemy2D_Name_" .. i, e.name or ("적 " .. i))
            UI.SetChildVisible(root, "Enemy2D_TargetArrow_" .. i, isTarget)

            local anim = EnemyAnim[i]
            if anim and anim.flash > 0 then
                UI.SetChildColor(root, "Enemy2D_Frame_" .. i, 1.0, 0.96, 0.85, 1.0)
            elseif isWindup then
                UI.SetChildColor(root, "Enemy2D_Frame_" .. i, 1.0, 0.72, 0.18, 1.0)
            elseif isTarget then
                UI.SetChildColor(root, "Enemy2D_Frame_" .. i, 1.0, 0.86, 0.32, 1.0)
            else
                UI.SetChildColor(root, "Enemy2D_Frame_" .. i, isBoss and 0.95 or 0.82, 0.28, 0.30, alive and 0.95 or 0.3)
            end

            if hasTex then
                UI.SetChildVisible(root, "Enemy2D_Emblem_" .. i, true)
                UI.SetChildTexture(root, "Enemy2D_Emblem_" .. i,
                    isBoss and "Content/UI/JRPG/Textures/T_UI_RankCrest.png"
                           or  "Content/UI/JRPG/Textures/T_UI_ApDiamond.png")
                UI.SetChildColor(root, "Enemy2D_Emblem_" .. i, 1.0, isBoss and 0.72 or 0.45, 0.45, 0.95)
                UI.SetChildVisible(root, "Enemy2D_Glyph_" .. i, false)
                UI.SetChildColor(root, "Enemy2D_Body_" .. i, isBoss and 0.24 or 0.20, 0.08, 0.12, 1.0)
            else
                UI.SetChildVisible(root, "Enemy2D_Emblem_" .. i, false)
                UI.SetChildVisible(root, "Enemy2D_Glyph_" .. i, true)
                UI.SetChildText(root, "Enemy2D_Glyph_" .. i, isBoss and "BOSS" or "ENEMY")
                UI.SetChildColor(root, "Enemy2D_Body_" .. i, isBoss and 0.46 or 0.34, 0.12, 0.15, 1.0)
            end

            UI.SetChildOpacity(root, panelName, alive and 1.0 or 0.20)
        else
            UI.SetChildVisible(root, panelName, false)
        end
    end
end

local function TriggerSlash(x, y, col)
    SlashFx = {
        x = x, y = y,
        elapsed = 0.0, dur = 0.22,
        col = col or { 0.95, 0.98, 1.0 },
    }
end

local function TriggerProjectile(sx, sy, tx, ty, col, impactCol)
    ProjectileFx = {
        sx = sx, sy = sy,
        tx = tx, ty = ty,
        elapsed = 0.0, dur = 0.18,
        col = col or { 0.45, 0.96, 0.55 },
        impactCol = impactCol,
    }
end

local RANGED_ACTIONS = {
    ICE_SPEAR = true,
    LIGHTNING_STRIKE = true,
    MAGE_QTE = true,
    SNIPE = true,
}

local function TriggerGuard(x, y)
    GuardFx = {
        x = x, y = y,
        elapsed = 0.0, dur = 0.26,
    }
end

local function TriggerHitFlash(r, g, b, peakAlpha)
    HitFlash = {
        r = r, g = g, b = b,
        peak = peakAlpha or 0.22,
        elapsed = 0.0, dur = 0.16,
    }
end

function M.IsActive()
    return Active
end

function M.Enter(Battle)
    if S.HasEvoFeature("3d") then
        M.Leave()
        return false
    end
    local root = StageWidget()
    if not root then return false end

    Active = true
    Elapsed = 0.0
    LastTextureUnlocked = nil
    LastBattleRef = Battle
    ResetSlotAnims()

    root:AddToViewport(STAGE_Z)
    root.Visible = true
    UI.SetChildVisible(root, "Stage2D_SlashFx", false)
    UI.SetChildVisible(root, "Stage2D_GuardFx", false)
    UI.SetChildOpacity(root, "Stage2D_HitFlash", 0.0)
    SyncUnits(root, Battle)
    return true
end

function M.Leave()
    Active = false
    LastBattleRef = nil
    LastTextureUnlocked = nil
    ResetSlotAnims()
    local root = StageWidget()
    if root then
        root:RemoveFromViewport()
    end
end

function M.OnEvent(eventName, payload, Battle)
    LastBattleRef = Battle or LastBattleRef
    if eventName == "Battle.Started" then
        M.Enter(Battle)
        return
    elseif eventName == "Battle.Ended" then
        -- 승리/패배 연출이 끝난 뒤 View.Leave()에서 M.Leave()를 부르므로 여기서는 2D 무대를 유지한다
        return
    end

    if not Active then return end
    local root = StageWidget()
    if not root then return end

    if eventName == "Battle.AttackJudge" then
        local slot = (payload and payload.slotIdx) or (Battle and Battle.activeSlot) or 1
        local eIdx = (payload and payload.enemyIdx) or (Battle and Battle.selectedEnemyIdx) or 1
        local party = S.Run and S.Run.party or {}
        local hero = party[slot]
        local heroId = hero and hero.id or nil
        local actionName = payload and payload.action or nil
        local isRanged = (not IsMeleeHeroId(heroId)) or (actionName and RANGED_ACTIONS[actionName] == true)
        local ex, ey = EnemyBasePos(Battle and Battle.enemies, eIdx)
        local hBase = HERO_BASE_POS[slot] or HERO_BASE_POS[1]
        local isMiss = (payload and payload.grade == "MISS")

        local hAnim = HeroAnim[slot]
        if hAnim then
            if isRanged then
                -- 원거리(궁수·사제 및 마법 스킬): 적에게 다가가지 않고 제자리 반동 + 공격 도트 포즈
                hAnim.lunge = isMiss and 0.18 or 0.30
                hAnim.lungeDur = hAnim.lunge
                hAnim.lungeTargetX = hBase[1] - 18.0
                hAnim.lungeTargetY = hBase[2]
            else
                -- 근접(바바리안·탱커·성기사·마법사 지팡이 기본공격): 적 앞으로 돌진
                hAnim.lunge = isMiss and 0.18 or 0.34
                hAnim.lungeDur = hAnim.lunge
                hAnim.lungeTargetX = isMiss and (hBase[1] + 95.0) or (ex - 165.0)
                hAnim.lungeTargetY = isMiss and hBase[2] or ey
            end
        end

        local hitCol = nil
        if payload and payload.grade == "PERFECT" then
            hitCol = { 1.0, 0.92, 0.42 }
            TriggerHitFlash(1.0, 0.96, 0.72, 0.20)
        elseif payload and payload.grade == "GOOD" then
            hitCol = { 0.58, 0.94, 1.0 }
        end

        if isRanged then
            local projCol = (heroId == "jonggon") and { 0.42, 0.98, 0.52 }
                or (heroId == "seunghyun") and { 0.52, 0.94, 1.0 }
                or { 0.66, 0.58, 1.0 }
            local ty = isMiss and (ey - 75.0) or ey
            TriggerProjectile(hBase[1] + 68.0, hBase[2] - 8.0, ex, ty, projCol, hitCol)
        elseif hitCol then
            TriggerSlash(ex, ey, hitCol)
        end

    elseif eventName == "Battle.DefenseJudge" then
        local slots = (payload and payload.targetSlots) or { 1 }
        local res = payload and payload.result
        local eIdx = (Battle and Battle.activeEnemyIdx) or 1
        local eAnim = EnemyAnim[eIdx]
        local primarySlot = slots[1] or 1
        local hBase = HERO_BASE_POS[primarySlot] or HERO_BASE_POS[1]
        if eAnim then
            eAnim.lunge = 0.28
            eAnim.lungeDur = 0.28
            eAnim.lungeTargetX = hBase[1] + 170.0
            eAnim.lungeTargetY = hBase[2]
        end

        for _, sIdx in ipairs(slots) do
            local hAnim = HeroAnim[sIdx]
            local hb = HERO_BASE_POS[sIdx] or HERO_BASE_POS[1]
            if hAnim then
                if res == "DODGE" then
                    hAnim.dodge = 0.32
                    hAnim.dodgeDir = (sIdx % 2 == 1) and -1.0 or 1.0
                elseif res == "PARRY" then
                    hAnim.lunge = 0.24
                    hAnim.lungeDur = 0.24
                    hAnim.lungeTargetX = hb[1] + 120.0
                    hAnim.lungeTargetY = hb[2]
                    TriggerGuard(hb[1] + 78.0, hb[2])
                    TriggerHitFlash(1.0, 0.92, 0.45, 0.18)
                elseif res == "HIT" then
                    hAnim.shake = 0.30
                    hAnim.flash = 0.22
                    TriggerHitFlash(1.0, 0.20, 0.20, 0.24)
                end
            end
        end

    elseif eventName == "Battle.DamageApplied" then
        local side = payload and payload.side
        local idx = (payload and payload.slotIdx) or 1
        local isHeal = payload and payload.isHeal
        if side == "ENEMY" then
            local eAnim = EnemyAnim[idx]
            if eAnim then
                eAnim.shake = 0.28
                eAnim.flash = 0.18
            end
            local ex, ey = EnemyBasePos(Battle and Battle.enemies, idx)
            if payload and payload.source == "LIGHTNING_STRIKE" then
                TriggerSlash(ex, ey, { 0.60, 0.92, 1.0 })
                TriggerHitFlash(0.70, 0.92, 1.0, 0.28)
            elseif payload and payload.source == "ICE_SPEAR" then
                TriggerSlash(ex, ey, { 0.72, 0.95, 1.0 })
                TriggerHitFlash(0.80, 0.95, 1.0, 0.22)
            else
                TriggerSlash(ex, ey, { 1.0, 0.95, 0.78 })
            end
        elseif side == "ALLY" and not isHeal then
            local hAnim = HeroAnim[idx]
            if hAnim then
                hAnim.shake = 0.28
                hAnim.flash = 0.20
            end
        end
    end

    SyncUnits(root, Battle)
end

function M.Tick(dt, Battle)
    if not Active then return end
    if S.HasEvoFeature("3d") then
        M.Leave()
        return
    end
    local root = StageWidget()
    if not root then return end

    Battle = Battle or LastBattleRef
    Elapsed = Elapsed + dt
    SyncUnits(root, Battle)

    local party = S.Run and S.Run.party or {}
    local activeSlot = Battle and Battle.activeSlot or 1
    local isPlayerTurn = Battle and PLAYER_TURN_STATES[Battle.subState] or false

    -- 아군 2D 위치/애니메이션 갱신
    for i = 1, 3 do
        local hero = party[i]
        local anim = HeroAnim[i]
        if hero and anim then
            local alive = (hero.hp or 0) > 0
            local base = HERO_BASE_POS[i]
            local x, y = base[1], base[2]

            if alive then
                y = y + math.sin(Elapsed * 3.1 + i * 1.4) * 5.0
                if isPlayerTurn and activeSlot == i then
                    x = x + 46.0
                end
            else
                y = y + 18.0
            end

            if anim.lunge > 0 then
                anim.lunge = math.max(0.0, anim.lunge - dt)
                local p = 1.0 - (anim.lunge / math.max(0.01, anim.lungeDur))
                local arc = math.sin(p * math.pi)
                x = x + (anim.lungeTargetX - base[1]) * arc
                y = y + (anim.lungeTargetY - base[2]) * arc
            end

            if anim.dodge > 0 then
                anim.dodge = math.max(0.0, anim.dodge - dt)
                local p = anim.dodge / 0.32
                x = x - math.sin(p * math.pi) * 78.0
                y = y + anim.dodgeDir * math.sin(p * math.pi) * 26.0
            end

            if anim.shake > 0 then
                anim.shake = math.max(0.0, anim.shake - dt)
                x = x + math.sin(anim.shake * 72.0) * 14.0 * (anim.shake / 0.30)
            end
            if anim.flash > 0 then
                anim.flash = math.max(0.0, anim.flash - dt)
            end

            SetPos(root, "Hero2D_" .. i, x, y)
        end
    end

    -- 적 2D 위치/애니메이션 갱신
    local enemies = Battle and Battle.enemies or {}
    local isEnemyActing = Battle and (Battle.subState == "ENEMY_REALTIME" or Battle.subState == "ENEMY_ACTION")
    local activeEnemyIdx = Battle and Battle.activeEnemyIdx or 1

    for i = 1, 3 do
        local e = enemies[i]
        local anim = EnemyAnim[i]
        if e and anim then
            local alive = (e.hp or 0) > 0
            local bx, by = EnemyBasePos(enemies, i)
            local x, y = bx, by

            if alive then
                y = y + math.sin(Elapsed * 2.6 + i * 1.9) * 6.0
                if isEnemyActing and activeEnemyIdx == i then
                    x = x - 34.0 + math.sin(Elapsed * 18.0) * 4.0
                end
            else
                y = y + 20.0
            end

            if anim.lunge > 0 then
                anim.lunge = math.max(0.0, anim.lunge - dt)
                local p = 1.0 - (anim.lunge / math.max(0.01, anim.lungeDur))
                local arc = math.sin(p * math.pi)
                x = x + (anim.lungeTargetX - bx) * arc
                y = y + (anim.lungeTargetY - by) * arc
            end

            if anim.shake > 0 then
                anim.shake = math.max(0.0, anim.shake - dt)
                x = x + math.sin(anim.shake * 78.0) * 16.0 * (anim.shake / 0.28)
            end
            if anim.flash > 0 then
                anim.flash = math.max(0.0, anim.flash - dt)
            end

            SetPos(root, "Enemy2D_" .. i, x, y)
        end
    end

    -- 2D 원거리 투사체 (궁수 화살 · 사제 성광 · 마법 스킬)
    if ProjectileFx then
        ProjectileFx.elapsed = ProjectileFx.elapsed + dt
        if ProjectileFx.elapsed >= ProjectileFx.dur then
            local fx = ProjectileFx
            ProjectileFx = nil
            if fx.impactCol then
                TriggerSlash(fx.tx, fx.ty, fx.impactCol)
            else
                UI.SetChildVisible(root, "Stage2D_SlashFx", false)
            end
        else
            local t = ProjectileFx.elapsed / ProjectileFx.dur
            local px = ProjectileFx.sx + (ProjectileFx.tx - ProjectileFx.sx) * t
            local py = ProjectileFx.sy + (ProjectileFx.ty - ProjectileFx.sy) * t
            UI.SetChildVisible(root, "Stage2D_SlashFx", true)
            SetSize(root, "Stage2D_SlashFx", px, py, 96.0, 10.0)
            UI.SetChildColor(root, "Stage2D_SlashFx", ProjectileFx.col[1], ProjectileFx.col[2], ProjectileFx.col[3], 1.0)
        end
    -- 2D 슬래시 이펙트
    elseif SlashFx then
        SlashFx.elapsed = SlashFx.elapsed + dt
        if SlashFx.elapsed >= SlashFx.dur then
            SlashFx = nil
            UI.SetChildVisible(root, "Stage2D_SlashFx", false)
        else
            local t = SlashFx.elapsed / SlashFx.dur
            local w = 120.0 + 180.0 * t
            local h = math.max(4.0, 18.0 * (1.0 - t))
            UI.SetChildVisible(root, "Stage2D_SlashFx", true)
            SetSize(root, "Stage2D_SlashFx", SlashFx.x, SlashFx.y, w, h)
            UI.SetChildColor(root, "Stage2D_SlashFx", SlashFx.col[1], SlashFx.col[2], SlashFx.col[3], 1.0 - t)
        end
    end

    -- 2D 쳐내기 방패 이펙트
    if GuardFx then
        GuardFx.elapsed = GuardFx.elapsed + dt
        if GuardFx.elapsed >= GuardFx.dur then
            GuardFx = nil
            UI.SetChildVisible(root, "Stage2D_GuardFx", false)
        else
            local t = GuardFx.elapsed / GuardFx.dur
            local h = 110.0 + 70.0 * t
            UI.SetChildVisible(root, "Stage2D_GuardFx", true)
            SetSize(root, "Stage2D_GuardFx", GuardFx.x, GuardFx.y, 24.0, h)
            UI.SetChildColor(root, "Stage2D_GuardFx", 1.0, 0.92, 0.42, 1.0 - t)
        end
    end

    -- 2D 화면 임팩트 플래시
    if HitFlash then
        HitFlash.elapsed = HitFlash.elapsed + dt
        if HitFlash.elapsed >= HitFlash.dur then
            HitFlash = nil
            UI.SetChildOpacity(root, "Stage2D_HitFlash", 0.0)
        else
            local a = HitFlash.peak * (1.0 - HitFlash.elapsed / HitFlash.dur)
            UI.SetChildColor(root, "Stage2D_HitFlash", HitFlash.r, HitFlash.g, HitFlash.b, 1.0)
            UI.SetChildOpacity(root, "Stage2D_HitFlash", a)
        end
    end
end

return M
