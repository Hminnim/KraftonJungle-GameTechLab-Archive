-- 필드 탐험 (소유: C): 이동 중 HUD, 오브젝트 상호작용, 적 조우, 필드 파티 교체

local S    = require("jrpg_session")
local Util = require("jrpg_util")
local UI   = require("jrpg_ui")
local Text = require("jrpg_text")
local Evo  = require("jrpg_evolution")
local Checkpoint = require("jrpg_checkpoint")
local EnemyData = require("jrpg_data_enemy")
local VFX = require("jrpg_evo_vfx")
local AnimSet = require("jrpg_evo_animset")  -- 좌클릭 파동 공격 중 이동 잠금
local Gates = require("jrpg_field_gates")  -- 정글 캠퍼스 스테이지 관문·숨은 길 (STAGE-10)

local M = {}

-- 다른 모듈로 넘어가는 함수. jrpg_main.lua가 채운다.
--   StartBattle(enemyId)
M.Flow = {}

local Actors, Run, W, SOUNDS = S.Actors, S.Run, UI.W, Util.SOUNDS
local SafePlaySound = Util.SafePlaySound
local SafePlayVFX = Util.SafePlayVFX
local Dist2D = Util.Dist2D
local SetChildText = UI.SetChildText
local SetChildVisible = UI.SetChildVisible
local ShowOnlyScreen = UI.ShowOnlyScreen
local ShowToast = UI.ShowToast
local ForEachAllHeroes = S.ForEachAllHeroes
local ApplyFieldLeaderVisual = S.ApplyFieldLeaderVisual

local CurrentInteractTarget = nil
local checkpointLevel
local checkpointCapsuleHalfHeight
local CheckpointEncounterClearance = 0.5
local CheckpointProbeBelowFeet = 0.5
local CheckpointGroundClearance = 0.02
local Encounters = {
    { id = "goblin", actorName = "Enemy_Goblin", radius = 2.8 },
    { id = "knight", actorName = "Enemy_Knight", radius = 2.8 },
    { id = "boss", actorName = "Enemy_Boss", radius = 5.2 },
}

-- ── 스테이지 조우 (정글 캠퍼스 단일 월드, STAGE-09) ──
-- 에디터에서 빈 액터를 놓고 이름을 "Enc_<조우 id>"로 짓는다 (예: Enc_s1_mob_1, Enc_s3_boss, Enc_final_boss).
--   조우 id와 스테이지는 jrpg_data_enemy.lua ENCOUNTER_DB에 있다. 모습은 jrpg_evo_enemy.lua가 입힌다.
--   지금 스테이지(진화 단계 + 1)의 잡몹과 보스만 제자리에 나오고, 다른 스테이지와 쓰러뜨린 조우는 땅 밑으로 치운다.
--   그래서 다른 스테이지 적은 보이지도, 막지도, 전투를 걸지도 않는다.
local STAGE_ENC_PREFIX = "Enc_"
local STAGE_MOB_RADIUS = 2.8
local STAGE_BOSS_RADIUS = 5.2
local HIDDEN_POS = FVector(0, 0, -50)
-- 조우·필드 파동은 XY 거리에 더해 높이 차이도 이 안이어야 한다 (다른 층·옥상 아래 적과 싸우지 않게, BUG-encounter-height).
-- 플레이어 위치는 캡슐 가운데(발 + 캡슐 반높이 0.96m), Enc_ 액터는 발 위치 → 발끼리 비교한다
local ENCOUNTER_MAX_HEIGHT = 1.5
local PLAYER_FEET_OFFSET = 0.96

local function WithinEncounterHeight(playerPos, enemyPos)
    return math.abs(playerPos.z - PLAYER_FEET_OFFSET - enemyPos.z) <= ENCOUNTER_MAX_HEIGHT
end
local StageEncountersBuilt = false

-- 스켈레탈 메시가 없는 액터(에디터에 놓은 빈 Enc_ 액터 등)에서는 GetAnimGraph가 에러를 낸다 → nil
local function AnimGraphOf(actor)
    local ok, graph = pcall(actor.GetAnimGraph, actor)
    return ok and graph or nil
end

local function CurrentStage()
    return Evo.GetStage() + 1   -- 진화 0단계 = 1스테이지, 9단계 = 최종 보스(10)
end

-- 씬에 놓인 Enc_ 액터를 조우 목록에 더한다. 처음 한 번 (액터는 BeginPlay 뒤에 다 있다)
local function BuildStageEncounters()
    if StageEncountersBuilt then return end
    StageEncountersBuilt = true
    local ok, EnemyData = pcall(require, "jrpg_data_enemy")
    if not ok or type(EnemyData) ~= "table" then return end
    local count = 0
    for id, enc in pairs(EnemyData.ENCOUNTER_DB or {}) do
        local name = enc.actorName   -- 이름 규칙은 jrpg_data_enemy.lua 끝에서 정한다 ("Enc_<id>")
        local actor = name and name:sub(1, #STAGE_ENC_PREFIX) == STAGE_ENC_PREFIX and GetActorByName(name)
        if actor and actor:IsValid() then
            Actors[name] = actor   -- 전투 모듈이 쓰러뜨린 적을 치울 때 같은 표를 본다
            table.insert(Encounters, {
                id = id, actorName = name, stage = enc.stage, isBoss = enc.isBoss,
                radius = enc.isBoss and STAGE_BOSS_RADIUS or STAGE_MOB_RADIUS,
                homePos = actor.Location, homeRot = actor.Rotation,
            })
            count = count + 1
        end
    end
    if count > 0 then print(string.format("[Field] stage encounters placed: %d", count)) end
end

-- 스테이지 조우인데 지금 스테이지가 아니면 false (예전 고정 조우는 늘 true)
local function IsEncounterActive(enc)
    return enc.stage == nil or enc.stage == CurrentStage()
end

-- 지금 스테이지의 살아 있는 조우만 제자리, 나머지는 땅 밑
local function SyncStageEncounters()
    for _, enc in ipairs(Encounters) do
        if enc.homePos then
            local actor = Actors[enc.actorName]
            if actor and actor:IsValid() then
                local show = IsEncounterActive(enc) and not Run.defeated[enc.id]
                if show ~= enc.shown then
                    enc.shown = show
                    actor.Location = show and enc.homePos or HIDDEN_POS
                    if show then
                        actor.Rotation = enc.homeRot
                        local anim = AnimGraphOf(actor)
                        if anim then anim:SetBool("IsDefeated", false) end
                    end
                end
            end
        end
    end
end

-- 지금 스테이지 보스 조우 (없으면 nil)
local function CurrentStageBoss()
    for _, enc in ipairs(Encounters) do
        if enc.homePos and enc.isBoss and IsEncounterActive(enc) and not Run.defeated[enc.id] then
            return enc
        end
    end
    return nil
end

function M.SetCheckpointLevel(levelName, capsuleHalfHeight)
    checkpointLevel = levelName
    checkpointCapsuleHalfHeight = capsuleHalfHeight
end

local function GetEncounterReturnPosition(pos, enemyPos, radius, distance)
    local halfHeight = checkpointCapsuleHalfHeight
    if not halfHeight then return nil end
    if distance <= 0.0001 then return S.PlayerStartPos end

    local offset = (radius + CheckpointEncounterClearance) / distance
    local head = FVector(
        enemyPos.x + (pos.x - enemyPos.x) * offset,
        enemyPos.y + (pos.y - enemyPos.y) * offset,
        pos.z + halfHeight)
    local hit = PhysicsRaycast(head, FVector(0, 0, -1), 2 * halfHeight + CheckpointProbeBelowFeet)
    if hit and head.z - hit.z > 0.0001 then
        return FVector(head.x, head.y, hit.z + halfHeight + CheckpointGroundClearance)
    end
    return S.PlayerStartPos
end

function M.SaveCheckpoint(encounterId, returnPosition)
    local player = Actors.Player
    if not player or not player:IsValid() then return false end
    return Checkpoint.Save(encounterId, returnPosition or player.Location, checkpointLevel)
end

local function RestorePlayer(restoreRun)
    local player = Actors.Player
    if not player or not player:IsValid() then return nil end
    local encounterId, position = restoreRun(checkpointLevel)
    if not encounterId then return nil end
    player:StopPathFollowing()
    player.Location = position
    S.LockedPlayerPos = position
    return encounterId
end

function M.RestoreCheckpoint()
    local encounterId = RestorePlayer(Checkpoint.Restore)
    if encounterId then ApplyFieldLeaderVisual() end
    return encounterId
end

-- 타이틀 이어하기 버튼을 보일지 (이 레벨에서 저장한 체크포인트가 있을 때만, UI-03)
function M.HasContinueCheckpoint()
    return Checkpoint.HasContinue(checkpointLevel)
end

function M.RestoreContinueCheckpoint()
    if not RestorePlayer(Checkpoint.RestoreForContinue) then return false end

    -- Returning to the title reset the field actors. Reapply the saved defeats.
    for _, encounter in ipairs(Encounters) do
        local actor = Actors[encounter.actorName]
        if Run.defeated[encounter.id] and actor and actor:IsValid() then
            local anim = AnimGraphOf(actor)
            if anim then anim:SetBool("IsDefeated", true) end
            actor.Location = FVector(0, 0, -50)
        end
        encounter.shown = nil   -- 스테이지 조우는 다음 Tick에 다시 맞춘다
    end
    Gates.Invalidate()
    Run.encounterCooldown = 1.5
    return true
end

local function StartEncounter(encounterId, returnPosition, opts)
    M.SaveCheckpoint(encounterId, returnPosition)
    M.Flow.StartBattle(encounterId, opts)
end

-- COMBAT-09 (참고 1~2, 확정 4): 필드 좌클릭 전방 파동 선제 타격 (일반 잡몹 전용)
local FieldWaveCooldown = 0.0
local FieldWavePending = false

local function IsBossEncounter(encId)
    if encId == "boss" or encId == "final_boss_grad" then return true end
    local enc = EnemyData.ENCOUNTER_DB and EnemyData.ENCOUNTER_DB[encId]
    if enc then
        if enc.isBoss then return true end
        for _, eid in ipairs(enc.enemies or {}) do
            local et = EnemyData.ENEMY_DB and EnemyData.ENEMY_DB[eid]
            if et and (et.isBoss or et.kind == "boss" or et.kind == "final_boss") then return true end
        end
    end
    local et = EnemyData.ENEMY_DB and EnemyData.ENEMY_DB[encId]
    return (et and (et.isBoss or et.kind == "boss" or et.kind == "final_boss")) and true or false
end

local function CollectFieldMobTargets()
    local list = {}
    local seen = {}
    for _, enc in ipairs(Encounters) do
        if not IsBossEncounter(enc.id) and not Run.defeated[enc.id] then
            local a = Actors[enc.actorName] or GetActorByName(enc.actorName)
            if a and a:IsValid() then
                seen[enc.id] = true
                table.insert(list, { id = enc.id, actor = a, radius = enc.radius or 2.8 })
            end
        end
    end
    for encId, enc in pairs(EnemyData.ENCOUNTER_DB or {}) do
        if not seen[encId] and enc.actorName and not IsBossEncounter(encId) and not Run.defeated[encId] then
            local a = Actors[enc.actorName] or GetActorByName(enc.actorName)
            if a and a:IsValid() then
                table.insert(list, { id = encId, actor = a, radius = enc.radius or 2.8 })
            end
        end
    end
    return list
end

local function TriggerFieldStrikeWave(player)
    if FieldWavePending or FieldWaveCooldown > 0 or S.State ~= "FIELD" then return end
    FieldWaveCooldown = 0.55

    -- 캐릭터 전방 파동 모션 + VFX + 사운드
    local g = player.GetAnimGraph and player:GetAnimGraph()
    if g then
        g:SetBool("IsAttacking", true)
        AnimSet.LockFieldMoveDuringAttack(player)
        StartCoroutine(function()
            local t = 0
            while t < 0.35 do t = t + GetDeltaTime(); wait_frame() end
            if player:IsValid() then
                local gg = player:GetAnimGraph()
                if gg then gg:SetBool("IsAttacking", false) end
            end
        end)
    end
    pcall(VFX.PlayFieldStrikeWave, player, { forward = 1.55, height = 1.05, scale = 1.20, force = true })
    SafePlaySound(SOUNDS.heavy, 0.65, 1.35)
    StartCameraShake(0.22)

    if Run.encounterCooldown > 0 then return end

    local pPos = player.Location
    local yawRad = math.rad((player.Rotation and player.Rotation.yaw) or 0)
    local fx, fy = math.cos(yawRad), math.sin(yawRad)
    local waveCenter = FVector(pPos.x + fx * 1.9, pPos.y + fy * 1.9, pPos.z)
    local hitRadius = 2.75

    local bestMob, bestDist = nil, 999
    for _, mob in ipairs(CollectFieldMobTargets()) do
        local d = Dist2D(waveCenter, mob.actor.Location)
        if d <= hitRadius and d < bestDist and WithinEncounterHeight(pPos, mob.actor.Location) then
            bestDist = d
            bestMob = mob
        end
    end

    if bestMob then
        FieldWavePending = true
        S.InputLock = 0.55
        -- P2 #9 (영상 00:00~00:04): 파동 적중 순간 붉은/청록 충격파 + 꽃잎 소용돌이 + 0.25s 적 방향 돌진 펀치 + 히트스톱
        pcall(VFX.PlayFieldStrikeWave, bestMob.actor, { forward = 0.0, height = 1.10, scale = 1.35, force = true })
        pcall(VFX.PlayCounterBurst, bestMob.actor, { scale = 1.25, force = true })
        SafePlaySound(SOUNDS.chime, 0.85, 1.25)
        StartCameraShake(0.52)
        if type(StartHitStop) == "function" then pcall(StartHitStop, 0.20, 0.12) end
        local mobActor = bestMob.actor
        local mobOrig = mobActor.Location
        local kbDx, kbDy = mobOrig.x - pPos.x, mobOrig.y - pPos.y
        local kbLen = math.sqrt(kbDx * kbDx + kbDy * kbDy)
        local retPos = GetEncounterReturnPosition(pPos, mobOrig, bestMob.radius, Dist2D(pPos, mobOrig))
        local hitId = bestMob.id
        -- 3D에서는 StartScreenShatter가 얼어붙은 파동·꽃잎 프레임을 그대로 깨뜨리도록 검은 페이드를 생략한다
        local is2D = not Evo.Has("3D")
        if is2D and type(StartCameraFade) == "function" then
            pcall(StartCameraFade, 0.0, 1.0, 0.25, 0.0, 0.0, 0.0, true)
        end
        -- #9: 0.12s 이즈아웃 몹 넉백(0.45m) + 0.25s 적 쪽 짧은 돌진 펀치를 같은 코루틴에서 부드럽게 보간
        StartCoroutine(function()
            local t = 0
            local dur = 0.25
            local kbDur = 0.12
            while t < dur do
                t = t + GetDeltaTime()
                if kbLen > 0.01 then
                    local nx, ny = kbDx / kbLen, kbDy / kbLen
                    if mobActor and mobActor:IsValid() then
                        local ku = math.min(1.0, t / kbDur)
                        local kEase = 1.0 - (1.0 - ku) * (1.0 - ku)
                        mobActor.Location = FVector(mobOrig.x + nx * 0.45 * kEase, mobOrig.y + ny * 0.45 * kEase, mobOrig.z)
                    end
                    if player and player:IsValid() then
                        local u = math.min(1.0, t / dur)
                        local step = 0.30 * math.sin(u * math.pi * 0.5)
                        player.Location = FVector(pPos.x + nx * step, pPos.y + ny * step, pPos.z)
                    end
                end
                wait_frame()
            end
            FieldWavePending = false
            if S.State == "FIELD" then
                StartEncounter(hitId, retPos, { preemptive = true })
            else
                -- P2 #9 버그 수정: 그사이 상태가 바뀌어 전투가 안 열렸으면 밀어 둔 몹과 플레이어 위치를 복원한다
                if mobActor and mobActor:IsValid() then mobActor.Location = mobOrig end
                if player and player:IsValid() then player.Location = pPos end
                if is2D and type(StartCameraFade) == "function" then
                    pcall(StartCameraFade, 1.0, 0.0, 0.2, 0.0, 0.0, 0.0, false)
                end
            end
        end)
    end
end

function M.Enter(showWelcomeToast)
    S.State = "FIELD"
    BuildStageEncounters()
    for _, enc in ipairs(Encounters) do enc.shown = nil end   -- 전투·이어하기 뒤 위치를 다시 맞춘다
    SyncStageEncounters()
    Gates.Invalidate()
    Gates.Sync()
    S.InputLock = 0.20
    ShowOnlyScreen(W.FieldHUD, 10)
    -- 필드 이동 중에는 2D·3D 모두 마우스를 숨기고 화면 중앙에 잠근다 (시점 회전은 3D에서만, jrpg_main Tick)
    SetMouseCursorVisible(false)
    if Actors.Player and Actors.Player:IsValid() then
        S.LockedPlayerPos = Actors.Player.Location
        -- 좌클릭 공격·우클릭 테스트 이동(엔진 데모 입력)은 JRPG 필드에서 끈다
        if Actors.Player.SetDemoActionsEnabled then Actors.Player:SetDemoActionsEnabled(false) end
        -- 우클릭 지점 이동(TopDownPlayerController)도 JRPG에서는 끈다 (WASD 이동만)
        if type(SetClickMoveEnabled) == "function" then SetClickMoveEnabled(false) end
        SetViewTargetWithBlend(Actors.Player, 0.55, "EaseInOut", 2.0)
    end
    ApplyFieldLeaderVisual()
    if showWelcomeToast then
        ShowToast(Text.FIELD_WELCOME_TOAST, 4.8)
    end
end

-- Field: Select active slot (1..3)
function M.SelectSlot(idx)
    if S.State ~= "FIELD" or S.HelpOpen then return end
    local m = Run.party[idx]
    if not m then return end
    if Run.leaderIndex == idx then
        -- Clicking an already selected slot swaps it with Reserve #1 right away!
        local outgoing = Run.party[idx]
        local incoming = Run.reserve[1]
        if incoming then
            Run.party[idx] = incoming
            for r = 1, #Run.reserve - 1 do
                Run.reserve[r] = Run.reserve[r + 1]
            end
            Run.reserve[#Run.reserve] = outgoing
            ApplyFieldLeaderVisual()
            SafePlaySound(SOUNDS.chime, 0.65, 1.3)
            if Actors.Player and Actors.Player:IsValid() then
                SafePlayVFX(Actors.FieldVFX, Actors.Player.Location + FVector(0, 0, 0.5), 1.5)
            end
            ShowToast(string.format("파티원 교체! [%s] → 대기  /  [%s] 출전 합류!", outgoing.display, incoming.display), 3.4)
        end
        return
    end
    Run.leaderIndex = idx
    ApplyFieldLeaderVisual()
    SafePlaySound(SOUNDS.step, 0.45, 1.2)
    ShowToast(string.format("슬롯 %d 선택: %s  ([Q] 또는 다시 클릭하면 대기 파티원과 교체!)", idx, m.display), 2.8)
end

-- Field: [Q] Swap currently selected slot with Reserve #1 (rotating 3-person bench!)
local function SwapFieldSlotWithReserve()
    if S.State ~= "FIELD" or S.HelpOpen then return end
    local idx = Run.leaderIndex or 1
    local outgoing = Run.party[idx]
    local incoming = Run.reserve[1]
    if not outgoing or not incoming then return end
    Run.party[idx] = incoming
    for r = 1, #Run.reserve - 1 do
        Run.reserve[r] = Run.reserve[r + 1]
    end
    Run.reserve[#Run.reserve] = outgoing
    ApplyFieldLeaderVisual()
    SafePlaySound(SOUNDS.chime, 0.65, 1.3)
    if Actors.Player and Actors.Player:IsValid() then
        SafePlayVFX(Actors.FieldVFX, Actors.Player.Location + FVector(0, 0, 0.5), 1.5)
    end
    ShowToast(string.format("파티원 교체! [%s] → 대기  /  [%s] 출전 합류!", outgoing.display, incoming.display), 3.4)
end

-- 보스 둘레(조우 반경 바로 밖)에서 보스와 같은 높이의 바닥이 있는 자리를 찾는다 (BUG-boss-warp-floor).
-- 지하 식당(B1)·3층 보스는 -X 쪽이 건물 밖이라 바닥이 없다 → 방향을 돌려 가며 아래로 쏴 본다.
local BOSS_WARP_DIRS = { {-1, 0}, {1, 0}, {0, 1}, {0, -1}, {-0.7071, 0.7071}, {-0.7071, -0.7071}, {0.7071, 0.7071}, {0.7071, -0.7071} }
local BOSS_WARP_PROBE_UP = 1.5        -- 보스 발 위 이 높이에서 아래로 쏜다 (B1 천장·벽 윗면에 걸리지 않게 낮게)
local BOSS_WARP_PROBE_LEN = 3.0
local BOSS_WARP_FLOOR_TOLERANCE = 0.6 -- 보스 발 높이와 바닥 차이가 이 안이어야 같은 층

local function FindBossWarpPos(enc)
    local b = enc.homePos
    local dist = enc.radius + 1.5
    for _, d in ipairs(BOSS_WARP_DIRS) do
        local head = FVector(b.x + d[1] * dist, b.y + d[2] * dist, b.z + BOSS_WARP_PROBE_UP)
        local hit = PhysicsRaycast(head, FVector(0, 0, -1), BOSS_WARP_PROBE_LEN)
        if hit and math.abs(hit.z - b.z) <= BOSS_WARP_FLOOR_TOLERANCE then
            return FVector(head.x, head.y, hit.z + PLAYER_FEET_OFFSET + 0.05)
        end
    end
    return FVector(b.x - dist, b.y, b.z + 1.2)   -- 바닥을 못 찾으면 예전 자리
end

function M.WarpToBoss()
    if S.State ~= "FIELD" then return end
    if not Actors.Player or not Actors.Player:IsValid() then return end
    Run.level = math.max(Run.level, 3)
    ForEachAllHeroes(function(m)
        m.maxHp = m.maxHp + 35
        m.hp = m.maxHp
        m.maxMp = m.maxMp + 15
        m.mp = m.maxMp
        m.atk = m.atk + 9
    end)
    Run.potions = math.max(Run.potions, 4)
    Run.saveActivated = true
    Run.checkpointName = "보스방 앞 세이브 크리스탈"
    Run.checkpointPos = S.BossGateCheckpointPos

    Actors.Player:StopPathFollowing()
    -- 9단계 지형 해금(최종 보스 단계): 북쪽 2단 대계단 입구 앞(Y=57.5)으로 바로 워프
    if Evo.Has("Terrain") then
        local tx, ty = -14.0, 57.5
        local hit = PhysicsRaycast(FVector(tx, ty, 4.0), FVector(0, 0, -1), 10.0)
        local tz = hit and (hit.z + PLAYER_FEET_OFFSET + 0.05) or 1.0
        local warp = FVector(tx, ty, tz)
        Actors.Player.Location = warp
        Actors.Player.Rotation = FRotator(0, 90, 0)
        if type(SetControlYaw) == "function" then pcall(SetControlYaw, 90) end
        S.LockedPlayerPos = warp
        SafePlaySound(SOUNDS.chime, 0.6, 1.3)
        SafePlayVFX(Actors.FieldVFX, FVector(warp.x, warp.y, warp.z + 0.3), 1.6)
        StartCameraFade(0.7, 0.0, 0.4, 0.1, 0.15, 0.35, false)
        ShowToast("[시연 워프] 최종 보스 계단 지형 앞으로 이동!", 3.5)
        return
    end

    -- 정글 캠퍼스: 지금 스테이지 보스 앞(조우 반경 바로 밖)으로 보낸다
    local stageBoss = CurrentStageBoss()
    if stageBoss then
        local warp = FindBossWarpPos(stageBoss)
        Actors.Player.Location = warp
        S.LockedPlayerPos = warp
        SafePlaySound(SOUNDS.chime, 0.6, 1.3)
        SafePlayVFX(Actors.FieldVFX, FVector(warp.x, warp.y, warp.z + 0.3), 1.6)
        StartCameraFade(0.7, 0.0, 0.4, 0.4, 0.1, 0.6, false)
        ShowToast(string.format("[시연 워프] %d스테이지 보스 앞으로 이동!", CurrentStage()), 3.5)
        return
    end
    Actors.Player.Location = FVector(-14.0, 57.5, 1.0)
    S.LockedPlayerPos = Actors.Player.Location
    SafePlaySound(SOUNDS.chime, 0.6, 1.3)
    SafePlayVFX(Actors.FieldVFX, FVector(-14.0, 57.5, 1.3), 1.6)
    StartCameraFade(0.7, 0.0, 0.4, 0.4, 0.1, 0.6, false)
    ShowToast("[시연 워프] 최종 보스 계단 지형 앞으로 이동!", 3.5)
end

local function ExecuteFieldInteraction(target)
    if not target or S.State ~= "FIELD" then return end

    if target.kind == "CHEST" then
        if Run.chestOpened then
            ShowToast("이미 열어본 보물 상자입니다.", 2.2)
            return
        end
        Run.chestOpened = true
        Run.gold = Run.gold + 150
        Run.potions = Run.potions + 2
        ForEachAllHeroes(function(m) m.atk = m.atk + 5 end)
        if Actors.Prop_ChestBeacon and Actors.Prop_ChestBeacon:IsValid() then
            Actors.Prop_ChestBeacon.Location = FVector(4.5, 6.5, -20.0)
        end
        SafePlayVFX(Actors.FieldVFX, FVector(4.5, 6.5, 1.5), 1.8)
        SafePlaySound(SOUNDS.chime, 0.7, 1.4)
        ShowToast("보물 상자 획득! 출전+대기 5인 전원 ATK +5, 포션 +2, +150 Gold!", 4.2)

    elseif target.kind == "HEAL" then
        ForEachAllHeroes(function(m) m.hp = m.maxHp; m.mp = m.maxMp end)
        SafePlayVFX(Actors.FieldVFX, FVector(8.5, -6.5, 1.6), 2.0)
        SafePlaySound(SOUNDS.chime, 0.7, 1.2)
        ShowToast("회복의 샘의 축복! 5인 원정대 전원 HP·MP 100% 완전 회복!", 3.5)

    elseif target.kind == "VENDING" then
        -- 정글 시그니처 음료 자판기 (STAGE-08). 효과는 회복의 샘과 같고 위치는 자판기 액터를 따른다
        ForEachAllHeroes(function(m) m.hp = m.maxHp; m.mp = m.maxMp end)
        local p = target.actor.Location
        SafePlayVFX(Actors.FieldVFX, FVector(p.x, p.y, p.z + 1.2), 2.0)
        SafePlaySound(SOUNDS.chime, 0.7, 1.2)
        ShowToast("정글 시그니처 음료 한 잔! 5인 원정대 전원 HP·MP 100% 완전 회복!", 3.5)

    elseif target.kind == "SAVE" then
        Run.saveActivated = true
        ForEachAllHeroes(function(m) m.hp = m.maxHp; m.mp = m.maxMp end)
        Run.checkpointName = "보스방 앞 세이브 크리스탈"
        Run.checkpointPos = S.BossGateCheckpointPos
        SafePlayVFX(Actors.FieldVFX, FVector(15.8, -4.0, 1.8), 2.1)
        SafePlaySound(SOUNDS.chime, 0.75, 1.05)
        ShowToast("세이브 포인트 기록 완료! 5인 전원 완전 회복! 동쪽 '마왕의 제단'으로!", 4.0)
    end
end

-- 지금 [E]로 상호작용할 수 있는 대상을 실행한다
function M.InteractCurrent()
    if CurrentInteractTarget then ExecuteFieldInteraction(CurrentInteractTarget) end
end

function M.Tick(dt, pressed)
    local player = Actors.Player
    if not player or not player:IsValid() then return end

    Run.elapsedTime = Run.elapsedTime + dt
    if Run.encounterCooldown > 0 then
        Run.encounterCooldown = Run.encounterCooldown - dt
    end
    if FieldWaveCooldown > 0 then
        FieldWaveCooldown = math.max(0.0, FieldWaveCooldown - dt)
    end

    if S.InputLock <= 0 then
        if pressed["1"] then M.SelectSlot(1)
        elseif pressed["2"] then M.SelectSlot(2)
        elseif pressed["3"] then M.SelectSlot(3)
        elseif pressed["PadPrevSlot"] and #Run.party > 0 then
            local cur = Run.leaderIndex or 1
            M.SelectSlot(((cur - 2) % #Run.party) + 1)
        elseif pressed["PadNextSlot"] and #Run.party > 0 then
            local cur = Run.leaderIndex or 1
            M.SelectSlot((cur % #Run.party) + 1)
        elseif pressed["Q"] then SwapFieldSlotWithReserve()
        elseif pressed["PadFieldStrike"] then
            TriggerFieldStrikeWave(player)
            if FieldWavePending then return end
        elseif pressed["MouseClick"] then
            local nx, ny = Util.GetNormalizedMouse()
            local slot = Util.HitTestNormRects(UI.FIELD_PARTY_RECTS, nx, ny)
            if slot then
                M.SelectSlot(slot)
            else
                TriggerFieldStrikeWave(player)
                if FieldWavePending then return end
            end
        end
    end

    local pos = player.Location
    S.LockedPlayerPos = pos

    UI.RefreshFieldHUD(pos)
    UI.TickToast(dt)

    local candidates = {
        { kind = "CHEST",      actor = Actors.Prop_Chest,     radius = 3.0, label = Run.chestOpened and "[E / X] 빈 보물 상자" or "[E / X] 황금 보물 상자 열기" },
        { kind = "HEAL",       actor = Actors.Prop_HealFountain, radius = 3.2, label = "[E / X] 회복의 샘 마시기 (5인 전원 100%)" },
        { kind = "VENDING",    actor = Actors.Prop_VendingMachine, radius = 2.6, label = "[E / X] 정글 음료 자판기 (파티 전원 회복)" },
        { kind = "SAVE",       actor = Actors.Prop_SaveCrystal,  radius = 3.2, label = "[E / X] 세이브 크리스탈 기록 (보스전 대비)" },
    }

    local bestTarget, bestDist = nil, 999
    for _, c in ipairs(candidates) do
        if c.actor and c.actor:IsValid() then
            local d = Dist2D(pos, c.actor.Location)
            if d <= c.radius and d < bestDist then
                bestDist = d
                bestTarget = c
            end
        end
    end

    CurrentInteractTarget = bestTarget
    if bestTarget then
        SetChildText(W.FieldHUD, "InteractLabel", bestTarget.label)
        SetChildVisible(W.FieldHUD, "BtnInteract", true)
        if S.InputLock <= 0 and pressed["E"] then
            ExecuteFieldInteraction(bestTarget)
            return
        end
    else
        SetChildVisible(W.FieldHUD, "BtnInteract", false)
    end

    SyncStageEncounters()   -- 진화 단계가 바뀌면(보스 처치·디버그 키) 그 스테이지 적으로 바꾼다
    Gates.Sync()            -- 같은 때 관문·숨은 길도 맞춘다
    if Run.encounterCooldown <= 0 then
        for _, enc in ipairs(Encounters) do
            local actor = Actors[enc.actorName]
            if not Run.defeated[enc.id] and IsEncounterActive(enc) and actor and actor:IsValid() then
                local enemyPos = actor.Location
                local distance = Dist2D(pos, enemyPos)
                if distance <= enc.radius and WithinEncounterHeight(pos, enemyPos) then
                    StartEncounter(enc.id, GetEncounterReturnPosition(pos, enemyPos, enc.radius, distance))
                    return
                end
            end
        end

        -- 10스테이지(9단계 지형 해금 후): 계단 끝 정상 제단의 보라색 공허 링에 닿으면 최종 보스전 시작
        if Evo.Has("Terrain") and not Run.defeated["final_boss"] then
            local ringX, ringY, ringZ = -14.0, 99.0, 5.18
            local okA, Atmo = pcall(require, "jrpg_evo_atmosphere")
            if okA and type(Atmo) == "table" and Atmo.VoidRift and Atmo.VoidRift.pos then
                ringX = Atmo.VoidRift.pos[1]
                ringY = Atmo.VoidRift.pos[2] - 1.0
                if Atmo.BossPath and Atmo.BossPath.maxZ then ringZ = Atmo.BossPath.maxZ end
            end
            local dx, dy = pos.x - ringX, pos.y - ringY
            local distSq = dx * dx + dy * dy
            if distSq <= (4.2 * 4.2) and math.abs(pos.z - ringZ) <= 3.5 then
                StartEncounter("final_boss", FVector(ringX, ringY - 6.0, ringZ + 0.1))
                return
            end
        end
    end

    if S.InputLock <= 0 and pressed["F9"] then
        M.WarpToBoss()
    end
end

return M
