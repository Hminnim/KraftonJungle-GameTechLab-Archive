-- ============================================================================
-- jrpg_evo_battlevfx.lua — 전투 이벤트 → 파티클 연결 (담당: B, EVO-04)
-- ============================================================================
-- 전투 코드(A, jrpg_battle)는 고치지 않고 이벤트 버스(Battle.Subscribe)만 듣는다. 파티클은 jrpg_evo_vfx가 틀고,
-- 진화 8단계(Particle) 전에는 jrpg_evo_vfx가 알아서 숨긴다.
--   근접 공격 판정             → 타격 직전 스윙 구간에만 직업색 무기 리본 1회     Battle.AttackJudge (타격 시점에 맞춰 대기)
--   근접 공격·광폭 연타 적중   → 적에 붓 베기 히트(HitSlash), 연타 추가 타는 리본도   Battle.DamageApplied (적)
--   사제 공격 판정             → 사제가 성광탄을 쏘고 적에 신성 폭발 (판정 순간 발사)   Battle.AttackJudge
--     준원(바바리안) 적중       → 적 발밑에 묵직한 충격 먼지 추가
--   궁수 공격·정밀사격 판정    → 대상 적을 향하는 화살 궤적 (타격 시점에 꽂히게), 적중하면 꿰뚫는 히트(HitPierce)
--   마법사 기본 공격 판정      → 지팡이에서 불덩이가 날아가 타격 시점에 불 폭발      Battle.AttackJudge (action ATTACK)
--   마법사 스킬·낙뢰 적중      → 낙뢰만 (불과 겹치지 않는다)                     Battle.DamageApplied (적, source)
--   쳐내기 반격 적중           → 적에 붓 베기 히트                         Battle.DamageApplied (적, isCounter)
--   적 처치                    → 쓰러진 적에 소멸 연출                   Battle.DamageApplied (적, isDead)
--   사제 회복                  → 시전자 앞에 직업색 리본 + 회복받은 아군마다 힐   Battle.DamageApplied (아군, isHeal)
--   사제 소프트 스킬           → 살아있는 아군 전원 힐(축복)             Battle.BuffChanged (새로 생긴 버프)
--   성기사 강화                → 대상 아군에 성기사 강화 스킬 (+ 빛 기능 뒤에는 빛 버프 오라)   Battle.BuffChanged (paladin)
--   성민 도발                  → 시전자 붉은 기운 + 살아있는 적마다 분노 마크   Battle.BuffChanged (taunt)
--   진화 단계가 오를 때          → 아군(전투 3명 + 필드 플레이어)에 진화 빛기둥   Evo.OnChanged (기능 획득 연출·디버그 키 모두)
--     진화 연출은 세계가 바뀌는 순간이라 파티클 기능 전에도 보인다 (force)
--   6단계 빛: 적 눈부심         → 살아있는 적마다 눈부심 섬광             Battle.BuffChanged (enemy_blind)
--   적 공격 판정               → 쳐내기 파동 / 회피 잔상+발밑 먼지 / 피격 타격 임팩트   Battle.DefenseJudge
--     속성 공격(8단계)         → 전기 = 번개, 불 = 불 마법 폭발 (판정과 상관없이 공격 자체 연출)
-- 광폭 연타 애니: 추가 타격이 맞을 때마다 그 아군 그래프의 ComboHit(몇 번째 타)을 넣는다 → jrpg_evo_animset의 Combo<N> 상태.
--   턴이 바뀌거나 전투가 시작·끝나면 0으로 되돌린다
--
--   BattleVFX.Tick(dt)  매 프레임 (디렉터가 부른다). jrpg_battle이 로드되면 한 번 구독한다
-- 직업 판단은 heroId로: Hero.Ranged / Hero.Mage 표만 바꾸면 된다.
-- ============================================================================

local VFX = require("jrpg_evo_vfx")
local Evo = require("jrpg_evolution")
local BattleCam = require("jrpg_battle_camera")

local BattleVFX = {}

BattleVFX.ArcherIds = { jonggon = true }   -- 화살 궤적
BattleVFX.MageIds   = { seokwon = true }   -- 불 마법 폭발
BattleVFX.PriestIds = { seunghyun = true } -- 성광탄
BattleVFX.HeavyIds  = { junwon = true }    -- 강타 충격 먼지
BattleVFX.CasterCooldown = 0.4             -- 한 번의 주문·광역 회복이 여러 번 이벤트를 내도 시전자 리본은 한 번만
BattleVFX.ArrowHeight = 1.35
BattleVFX.ArrowTravel = 0.24               -- 화살 궤적 비행 시간 (VFX.PlayArrowTrail 기본값과 같게)
BattleVFX.FireballTravel = 0.30            -- 마법사 불덩이 비행 시간 (타격 시점에 꽂히도록 그만큼 먼저 쏜다)
BattleVFX.SlashLead = 0.24                 -- 근접 무기 리본: 타격 몇 초 전부터 켤지
BattleVFX.SlashTrailSec = 0.40             -- 근접 무기 리본 길이 (타격 뒤 0.16초까지 이어진다)
-- 히트스톱 담당: 판정(PERFECT·GOOD·쳐내기·회피)은 D의 jrpg_fx가 건다. 여기서는 D가 안 거는 두 경우만 건다.
-- 엔진 히트스톱은 마지막 호출의 배율로 덮이므로, D의 히트스톱과 같은 순간에 부르지 않는다.
BattleVFX.AllyHitSlowMo = { dur = 0.16, scale = 0.24 }   -- 적 공격의 마지막 타격이 아군에게 들어갈 때
BattleVFX.KillSlowMo    = { dur = 0.32, scale = 0.14, delay = 0.14 }  -- 일반 처치
BattleVFX.FinisherSlowMo = { dur = 0.85, scale = 0.14, delay = 0.10 }  -- P0 #4: 판정 히트스톱 뒤 0.10s 지연해 막타 피니시 슬로모션
BattleVFX.ParryScaleStep = 0.12                          -- P0 #2: 쳐내기 연타마다 링 스케일 ×(1 + 0.12·(n-1))
BattleVFX.EnemyTelegraph = {                             -- P0 #1 / #7 / #16 / B4: 연속 리본 띠(0.25s) + 끝점 섬광 + 대상 아군 발밑 붉은 링
    ribbonDur = 0.25, ribbonRadius = 1.35, arcHeight = 1.35,
    leadFrac = 0.72, reactLeadMs = 160,
    flashScaleNormal = 0.66, flashScaleHeavy = 0.81,
    targetRingScale = 0.42, targetRingHeight = 0.08,
}
BattleVFX.EnemyDeathAnim = {                             -- B5: 적 사망 프리즈(0.12s) + 흰색 블링크 2회 + 0.3m 가라앉기(0.50s) 후 숨김
    freezeSec  = 0.12,
    sinkDur    = 0.50,
    sinkMeters = 0.30,
    blinkCount = 2,
    hideOffsetZ = -50.0,
}
BattleVFX.ImpactCooldown = 0.15            -- 광역 다중 피격 시 중복 슬로모 방지

-- AUDIO-04 효과음: 키는 D의 jrpg_fx FX.SFX 표. 진화 3단계(Audio) 전에는 엔진 오디오 게이트가 막는다
BattleVFX.FemaleIds = { seunghyun = true, jonggon = true }   -- 쓰러질 때 여성 목소리 (사제·궁수)
BattleVFX.RoarBossIds = {                                     -- 기본 공격이 아닌 패턴을 시작할 때 포효
    s6_boss_light = true, s7_boss_shadow = true, s8_boss_particle = true, s9_boss_terrain = true,
}
BattleVFX.SfxJitter = 0.06                 -- 자주 나는 타격음은 피치를 ±6% 흔들어 반복감을 줄인다
-- 마법사 영창: 마법사의 타이밍 입력(스페이스바)·주문 QTE 동안 계속 들린다. 2D 소리는 중간에 끊을 수 없어서
-- 원본의 이어지는 0.6초 조각 10개를 0.55초 간격으로 겹쳐 튼다 (입력이 끝나면 늦어도 0.6초 안에 멈춘다)
BattleVFX.ChantStates = { TIMING_INPUT = true, MAGE_QTE = true }
BattleVFX.ChantStep = 0.55                 -- 실시간 초 (타이밍 입력 슬로모와 상관없이)
BattleVFX.ChantVolume = 0.60
BattleVFX.ChantSegments = {}
for i = 1, 10 do
    BattleVFX.ChantSegments[i] = string.format("Content/Sounds/SFX/SFX_MageChant_%02d.wav", i)
end

local Session
local function Sess()
    if Session == nil then
        local ok, S = pcall(require, "jrpg_session")
        Session = (ok and type(S) == "table") and S or false
    end
    return Session or nil
end

local BattleModule
local function State()
    return BattleModule and BattleModule.GetBattleState and BattleModule.GetBattleState() or nil
end

local function HeroActor(slot)
    if not slot then return nil end
    local S = Sess()
    local a = S and S.Actors and S.Actors["BattleHero_" .. slot]
    if not (a and a:IsValid()) then a = GetActorByName("BattleHero_" .. slot) end
    return (a and a:IsValid()) and a or nil
end

local function HeroId(slot)
    local S = Sess()
    local m = S and S.Run and S.Run.party and S.Run.party[slot]
    return m and m.id or nil
end

local function EnemyActor(enemyIdx)
    local B = State()
    local e = B and B.enemies and B.enemies[enemyIdx or 1]
    local a = e and e.actor
    if not (a and a:IsValid()) then
        local S = Sess()
        a = S and S.Actors and S.Actors.BattleEnemy
    end
    return (a and a:IsValid()) and a or nil
end

-- 효과음: jrpg_fx는 처음 쓸 때 불러온다 (로드 순서와 무관하게). key별 cooldown초 안의 중복은 막는다
local FXModule
local SfxAt = {}
local SfxClock = 0
local function GetFX()
    if FXModule == nil then
        local ok, F = pcall(require, "jrpg_fx")
        FXModule = (ok and type(F) == "table") and F or false
    end
    return FXModule or nil
end
local function Sfx(key, opts)
    if not GetFX() then return end
    local cd = opts and opts.cooldown
    if cd and SfxAt[key] and SfxClock - SfxAt[key] < cd then return end
    SfxAt[key] = SfxClock
    local pitch = nil
    if opts and opts.jitter then pitch = 1.0 + (math.random() * 2 - 1) * BattleVFX.SfxJitter end
    pcall(FXModule.PlaySfx, key, { pitch = pitch, volume = opts and opts.volume })
end
BattleVFX.PlaySfx = Sfx

local function Dist2D(a, b)
    local d = b.Location - a.Location
    return math.sqrt(d.x * d.x + d.y * d.y)
end

-- ── 이벤트별 연출 ──
local Handlers = {}

local Clock = 0
local CasterAt = {}   -- 자리 → 마지막으로 시전자 리본을 튼 시각

-- 시전자(마법사·사제) 앞에 직업색 리본을 한 번 튼다 (광역 회복·광역 주문은 대상마다 이벤트가 와서 막아 둔다)
local function PlayCaster(slot)
    if not slot or (CasterAt[slot] and Clock - CasterAt[slot] < BattleVFX.CasterCooldown) then return end
    local hero, heroId = HeroActor(slot), HeroId(slot)
    if not (hero and heroId) then return end
    CasterAt[slot] = Clock
    VFX.PlayWeaponSlash(hero, heroId)
end

-- 궁수는 판정 순간 화살이 날아간다 (MISS여도 쏜다)
local function AliveEnemies()
    local B = State()
    local list = {}
    for _, e in ipairs(B and B.enemies or {}) do
        if e.hp and e.hp > 0 and e.actor and e.actor:IsValid() then table.insert(list, e.actor) end
    end
    return list
end

-- 전투의 타격 시점(Battle.actionHitAt)보다 lead초 앞에서 fn을 부른다. 전투 시계를 따라가므로 슬로모·히트스톱에도 맞는다
-- (실시간 대기로 맞추면 어긋난다). 행동 단계로 안 넘어가면(빗나감 등) 0.3초 뒤 곧바로 부른다.
local function BeforeHit(lead, fn)
    StartCoroutine(function()
        local waited = 0
        while waited < 2.0 do
            local B = State()
            if not B or B.subState ~= "PLAYER_ACTION" then
                if waited > 0.3 then break end
            else
                local hitAt = B.actionHitAt or 0.48
                local elapsed = (B.actionDur or 0.95) - (B.stateTimer or 0)
                if elapsed >= hitAt - lead then break end
            end
            waited = waited + GetDeltaTime()
            wait_frame()
        end
        fn()
    end)
end

local FireballAt = {}   -- 자리 → 마지막으로 불덩이를 쏜 시각 (불덩이가 폭발까지 맡으면 DamageApplied에서 또 터뜨리지 않는다)

Handlers["Battle.AttackJudge"] = function(p)
    local heroId = HeroId(p.slotIdx)
    local hero, enemy = HeroActor(p.slotIdx), EnemyActor(p.enemyIdx)
    if not hero then return end
    -- 사제는 판정 순간 성광탄을 쏜다. 날아가서 대상에 신성 폭발 (MISS여도 쏜다)
    if BattleVFX.PriestIds[heroId] then
        VFX.PlayPriestAttack(hero, enemy)
        return
    end
    if BattleVFX.ArcherIds[heroId] then
        local dist = enemy and math.max(1.0, Dist2D(hero, enemy) - 0.6) or 6.5
        BeforeHit(BattleVFX.ArrowTravel, function()
            Sfx("arrow_shot", { jitter = true, cooldown = 0.05 })   -- 화살이 시위를 떠나는 순간
            if hero:IsValid() then
                VFX.PlayArrowTrail(hero, heroId, { distance = dist, height = BattleVFX.ArrowHeight, duration = BattleVFX.ArrowTravel, target = enemy })
            end
        end)
        return
    end
    -- 마법사 기본 공격 및 스킬: 시전 손 위치 버스트(P2 #11) + 불덩이 발사
    if BattleVFX.MageIds[heroId] then
        local elem = (p.action == "LIGHTNING_STRIKE") and "electric" or (p.action == "ICE_SPEAR") and "ice" or "fire"
        VFX.PlayHandCastBurst(hero, elem)
        if p.action == "ATTACK" and enemy then
            FireballAt[p.slotIdx] = Clock
            local miss = p.grade == "MISS"
            BeforeHit(BattleVFX.FireballTravel, function()
                Sfx("fireball_cast", { jitter = true })
                if hero:IsValid() then
                    VFX.PlayFireBall(hero, enemy, { duration = BattleVFX.FireballTravel, noExplode = miss })
                end
            end)
        end
        return
    end
    -- 근접 무기(바바리안·탱커·성기사): 무기가 실제로 휘둘리는 구간(타격 직전 ~ 직후)에만 무기 끝 리본을 한 번 켠다
    BeforeHit(BattleVFX.SlashLead, function()
        if hero:IsValid() then VFX.PlayWeaponSlash(hero, heroId, { duration = BattleVFX.SlashTrailSec }) end
    end)
end

-- 광폭 연타: 전투 코드가 DoAttack을 켜기 직전에 불린다 (피해를 먼저 넣고 애니 bool을 켠다)
local function SetComboHit(slot, n)
    local hero = HeroActor(slot)
    local graph = hero and hero:GetAnimGraph()
    if graph then graph:SetFloat("ComboHit", n) end
end

local function ResetCombo()
    for i = 1, 3 do SetComboHit(i, 0) end
end

local LastImpactAt = -1
local function TriggerImpactSlowMo(cfg, force)
    if not force and Clock - LastImpactAt < BattleVFX.ImpactCooldown then return end
    LastImpactAt = Clock
    if type(StartHitStop) ~= "function" then return end
    if not cfg.delay or cfg.delay <= 0 then
        pcall(StartHitStop, cfg.dur, cfg.scale)
        return
    end
    StartCoroutine(function()
        local t = 0
        while t < cfg.delay do t = t + GetDeltaTime(); wait_frame() end
        pcall(StartHitStop, cfg.dur, cfg.scale)
    end)
end

-- 적 연속 공격의 몇 번째 타격인지 (DefenseJudge가 DamageApplied보다 먼저 온다)
local LastDefenseHit = nil   -- { idx, total }
local function IsLastEnemyHit()
    local h = LastDefenseHit
    return not h or not h.total or not h.idx or h.idx >= h.total
end

Handlers["Battle.DamageApplied"] = function(p)
    if p.side == "ENEMY" and not p.isCounter then
        local B = State()
        if B and B.subState == "BERSERK_RHYTHM" then SetComboHit(B.activeSlot, B.rhythmExtraHits or 0) end
    end
    if p.side == "ALLY" then
        if p.isDead then
            Sfx(BattleVFX.FemaleIds[HeroId(p.slotIdx)] and "hero_death_f" or "hero_death_m")
        end
        if p.isHeal and (p.amount or 0) > 0 then
            local hero = HeroActor(p.slotIdx)
            if hero then VFX.PlayHeal(hero) end
            local B = State()
            PlayCaster(B and B.activeSlot)
        elseif not p.isHeal and (p.amount or 0) > 0 then
            -- 적 공격 적중: 연속 공격 중간 타격에는 카메라를 안 움직인다 (다음 타격 예고를 읽어야 하므로).
            -- 마지막 타격에만 공격하는 적+피격 아군 동시 프레이밍 + 짧은 슬로 모션
            if IsLastEnemyHit() then
                local B = State()
                local hero = HeroActor(p.slotIdx)
                local enemy = EnemyActor(B and B.activeEnemyIdx or 1)
                if hero and enemy then BattleCam.HitShot(hero, enemy) end   -- 맞는 아군 뒤에서 아군+적을 함께
                TriggerImpactSlowMo(BattleVFX.AllyHitSlowMo)
            end
        end
        return
    end
    -- 적이 맞음: 캐릭터 확대에서 공격자+적이 함께 보이는 구도로 전환.
    -- 일반 타격의 히트스톱은 D(jrpg_fx 판정 연출)와 전투(강타)가 이미 건다. 여기서는 막타 피니시만 더한다
    local B = State()
    local slot = B and B.activeSlot
    local hero = HeroActor(slot)
    local enemy = EnemyActor(p.slotIdx)
    -- P0 #4: 마지막 적 막타 처치 시 KillSlowMo와 합쳐 0.85s 로우앵글 피니시 컷 1회만 실행
    local allDead = p.isDead and (#AliveEnemies() == 0)
    if allDead and enemy then
        BattleCam.FinisherShot(hero, enemy)
        TriggerImpactSlowMo(BattleVFX.FinisherSlowMo, true)
    elseif (p.amount or 0) > 0 and not p.isCounter then
        if hero and enemy then BattleCam.ImpactShot(hero, enemy) end
        if p.isDead then TriggerImpactSlowMo(BattleVFX.KillSlowMo, true) end
    end
    if p.isDead then Sfx("enemy_death", { cooldown = 0.1 }) end
    if enemy and p.isDead then
        VFX.PlayEnemyDeath(enemy)
        -- B5: 적 사망 프리즈(0.12s, ApplyDamageToEnemy IsDead 지연) → Look.SetTint 흰색 블링크 2회 + Action.Sink 0.3m 가라앉기(0.50s) → 숨김
        local dCfg = BattleVFX.EnemyDeathAnim
        local targetIdx = p.slotIdx
        local okLook, Look = pcall(require, "jrpg_evo_look")
        local okAct, Action = pcall(require, "jrpg_action")
        StartCoroutine(function()
            -- 1) 0.12s 프리즈 구간 대기 (피격 자세 유지)
            local ft = 0.0
            while ft < dCfg.freezeSec do
                if not enemy:IsValid() then return end
                local dt = (type(GetDeltaTime) == "function") and GetDeltaTime() or 0.016
                ft = ft + math.min(math.max(dt, 0.001), 0.05)
                wait_frame()
            end
            if not enemy:IsValid() then return end
            local B2 = State()
            local e2 = B2 and B2.enemies and B2.enemies[targetIdx]
            if not (e2 and (e2.hp or 0) <= 0) then return end
            -- 2) 0.50s 동안 Action.Sink(Slide 채널 Z 오프셋) + Look.SetTint 흰색 블링크 2회
            local dur = math.max(0.05, dCfg.sinkDur)
            if okAct and Action and Action.PlayAction then
                pcall(Action.PlayAction, enemy, "Sink", { Depth = dCfg.sinkMeters, Duration = dur })
            end
            local st = 0.0
            local lastBright = false
            while st < dur do
                if not enemy:IsValid() then return end
                local B3 = State()
                local e3 = B3 and B3.enemies and B3.enemies[targetIdx]
                if not (e3 and (e3.hp or 0) <= 0) then break end
                local dt = (type(GetDeltaTime) == "function") and GetDeltaTime() or 0.016
                st = st + math.min(math.max(dt, 0.001), 0.05)
                local u = math.min(1.0, st / dur)
                local bright = (math.sin(u * math.pi * 2.0 * dCfg.blinkCount) > 0)
                if bright ~= lastBright and okLook and Look and Look.SetTint then
                    lastBright = bright
                    if bright then Look.SetTint(enemy, 2.4, 2.4, 2.6)
                    else Look.SetTint(enemy, 1.0, 1.0, 1.0) end
                end
                wait_frame()
            end
            if enemy:IsValid() then
                if okLook and Look and Look.SetTint then Look.SetTint(enemy, 1.0, 1.0, 1.0) end
                local B4 = State()
                local e4 = B4 and B4.enemies and B4.enemies[targetIdx]
                if e4 and (e4.hp or 0) <= 0 and okAct and Action and Action.PlayAction then
                    pcall(Action.PlayAction, enemy, "Sink", { Depth = math.abs(dCfg.hideOffsetZ or 50.0), Duration = 0.01 })
                end
            end
        end)
    end
    -- 쳐내기 반격: 대형 파장 버스트 + 베기 히트 (참고 12, 13)
    if p.isCounter then
        if enemy then
            VFX.PlayCounterBurst(enemy, { scale = 1.25 })
            VFX.PlayHitSlash(enemy)
        end
        return
    end
    local heroId = HeroId(slot)
    if not heroId then return end
    if BattleVFX.MageIds[heroId] then
        -- 주문 소리는 파티클과 달리 적 액터가 없어도 튼다 (광역은 대상마다 이벤트가 와서 쿨다운으로 한 번만)
        if p.source == "LIGHTNING_STRIKE" then Sfx("electric_attack", { cooldown = 0.5 })
        elseif p.source == "ICE_SPEAR" then Sfx("ice_magic", { cooldown = 2.0, volume = 1.3 }) end
        if enemy then
            if p.source == "LIGHTNING_STRIKE" then
                VFX.PlayLightningMagic(enemy, { scale = 1.25 })
                VFX.PlayCounterBurst(enemy, { compName = "EvoVFX_LightningRing", scale = 0.90 })
            elseif p.source == "ICE_SPEAR" then
                VFX.PlayIceMagic(enemy)          -- 얼음 창 3발이 원뿔 모양으로 꽂힌 뒤 파편으로 터진다
                VFX.PlayCounterBurst(enemy, { compName = "EvoVFX_IceBurst", scale = 1.15 })   -- 영상 01:28 얼음 폭발 충격파 보강
            elseif p.source == "SKILL" then
                VFX.PlayFireMagic(enemy, { scale = 1.35 })   -- 1번 마법 "폭발" (주문 캐스팅)
                VFX.PlayMageRadialBurst(enemy, { scale = 1.30 })
            else
                -- COMBAT-09 (참고 8): 마법사 평타 적중 시 방사형 폭발 버스트 레이어링
                VFX.PlayMageRadialBurst(enemy, { scale = 1.10 })
                if not (FireballAt[slot] and Clock - FireballAt[slot] < 2.0) then
                    VFX.PlayFireMagic(enemy)
                end
            end
        end
        return
    end
    -- 사제 공격은 판정 때 쏜 성광탄이 명중 폭발까지 맡는다
    if BattleVFX.PriestIds[heroId] then return end
    if not enemy then return end
    if BattleVFX.ArcherIds[heroId] then
        VFX.PlayHitPierce(enemy)   -- 화살 궤적은 판정 때 이미 쐈다
        VFX.PlayCounterBurst(enemy, { compName = "EvoVFX_HitRing", scale = 0.65 })
        return
    end
    -- 근접 무기: 첫 타의 무기 리본은 AttackJudge에서 스윙에 맞춰 켰다. 광폭 연타의 추가 타는 판정이 없으니 여기서 켠다
    Sfx("sword_hit", { jitter = true, cooldown = 0.05 })
    VFX.PlayHitSlash(enemy)
    VFX.PlayCounterBurst(enemy, { compName = "EvoVFX_HitRing", scale = 0.72 })
    if B and B.subState == "BERSERK_RHYTHM" and hero then VFX.PlayWeaponSlash(hero, heroId, { duration = 0.30 }) end
    if BattleVFX.HeavyIds[heroId] then VFX.PlayHeavyImpactDust(enemy) end
end

-- 보스 9(드래곤 브레스) 및 최종 보스(수료 심사) 전용 원거리 파티클 예고/공격:
--   1) dragon_breath: 드래곤 입에서 화염 브레스가 1→2→3번 아군으로 순차 발사
--   2) final_crimson_aoe: 바닥에서 붉은 결정/광선 폭발이 퉁-퉁-퉁 3단 전진 후 파티 전원 일괄 타격
--   3) final_aoe_burst: 보스 주위 에너지 응집 후 파티 전체 광역 전기/번개 방출
--   4) final_electric_step: 바닥 파란 전기 퉁-퉁-퉁 3단 전진 후 캐릭터 위치 번개 타격
Handlers["Battle.DodgeWarn"] = function(p)
    local B = State()
    local e = B and B.enemies and B.enemies[B.activeEnemyIdx or 1]
    local boss = EnemyActor(B and B.activeEnemyIdx or 1)
    if not (e and boss) then return end
    local slots = p.targetSlots or {}
    local leadMs = math.max(320, p.leadMs or 580)
    local leadSec = math.max(0.42, leadMs / 1000.0)
    local vfxTag = p.vfx

    -- B4: 적 공격 대상 아군 발밑에 작은 빨간 링 표시 (전체 공격이면 전원, Particle 해금 이후)
    if Evo.Has("Particle") and #slots > 0 then
        local tCfg = BattleVFX.EnemyTelegraph
        for _, sIdx in ipairs(slots) do
            local targetHero = HeroActor(sIdx)
            if targetHero then
                pcall(VFX.Play, "EnemyTelegraphRed", targetHero, {
                    compName = "EvoVFX_TargetRing_" .. tostring(sIdx),
                    height   = tCfg.targetRingHeight or 0.08,
                    scale    = tCfg.targetRingScale or 0.42,
                })
            end
        end
    end

    -- P0 #1 (영상 00:27, 01:01, 01:43): 일반·보스 적 공격 예고 호 궤적 + 끝점 섬광 (전투 시계 기준)
    local heroForArc = HeroActor(slots[1] or 1)
    if heroForArc and (not vfxTag or vfxTag == "none") then
        local seq = B and B.rtSeq
        local totalHits = (seq and seq.hits and #seq.hits) or 1
        local hitIdx = p.hitIdx or 1
        local isHeavy = (totalHits > 1 and hitIdx >= totalHits) or (p.element and p.element ~= "none")
        local hitTimeMs = (seq and seq.hits and seq.hits[hitIdx] and seq.hits[hitIdx].timeMs) or ((seq and seq.clock and seq.clock:NowMs() or 0) + leadMs)
        if Evo.HasFor(boss, "Particle") then
            local cfg = BattleVFX.EnemyTelegraph
            StartCoroutine(function()
                local endMs = hitTimeMs - (cfg.reactLeadMs or 160)
                local ribbonStartMs = math.max(hitTimeMs - leadMs * cfg.leadFrac, endMs - (cfg.ribbonDur or 0.25) * 1000.0)
                -- 1) 연속 리본 띠(0.25s): endMs 직전에 걸쳐 적 앞 호를 굵게 그린다
                while true do
                    local B2 = State()
                    local s2 = B2 and B2.rtSeq
                    if not (s2 and not s2.finished and boss:IsValid() and heroForArc:IsValid()) then return end
                    if s2.clock:NowMs() >= ribbonStartMs then break end
                    wait_frame()
                end
                pcall(VFX.PlayEnemyTelegraphRibbon, boss, isHeavy, {
                    duration = cfg.ribbonDur or 0.25,
                    radius   = cfg.ribbonRadius or 1.35,
                    height   = cfg.arcHeight or 1.35,
                })
                -- 2) 끝점 섬광 1개만 타격 reactLeadMs(160ms) 전에 60% 크기로 점등
                while true do
                    local B2 = State()
                    local s2 = B2 and B2.rtSeq
                    if not (s2 and not s2.finished and boss:IsValid() and heroForArc:IsValid()) then return end
                    if s2.clock:NowMs() >= endMs then break end
                    wait_frame()
                end
                local ep, hp = boss.Location, heroForArc.Location
                local dx, dy = hp.x - ep.x, hp.y - ep.y
                local len = math.sqrt(dx * dx + dy * dy)
                if len < 0.01 then dx, dy, len = 1, 0, 1 end
                local fx, fy = dx / len, dy / len
                local pos = FVector(ep.x + fx * 1.15, ep.y + fy * 1.15, ep.z + (cfg.arcHeight or 1.35))
                local sc = isHeavy and (cfg.flashScaleHeavy or 0.81) or (cfg.flashScaleNormal or 0.66)
                pcall(VFX.PlayEnemyTelegraphAt, boss, pos, isHeavy, 1, { scale = sc })
                Sfx("enemy_telegraph", { pitch = isHeavy and 1.15 or 1.00, cooldown = 0.08 })
            end)
        else
            -- 파티클 해금 전 대체 연출: 적 머리 위 UI 섬광 + 오디오 해금 시 예고음
            local okUI, UI = pcall(require, "jrpg_ui")
            if okUI and UI and UI.PlayEnemyTelegraphFlash then
                UI.PlayEnemyTelegraphFlash(boss, isHeavy)
            end
            Sfx("enemy_telegraph", { pitch = isHeavy and 1.15 or 1.00, cooldown = 0.08 })
        end
    end

    -- 9보스 드래곤 브레스: 입(상단 전방)에서 대상 아군까지 화염 브레스 스트림 분사
    if vfxTag == "dragon_breath" and #slots >= 1 then
        local hero = HeroActor(slots[1])
        if not hero then return end
        -- 시작점: 입 본(Models.Boss_Dragon.MouthBone)의 지금 위치. 포효·비행 중 머리가 움직이므로 단계마다 다시 읽는다
        local okE, EvoEnemy = pcall(require, "jrpg_evo_enemy")
        local function MouthPos()
            local m = okE and EvoEnemy.GetMouthPos and EvoEnemy.GetMouthPos(boss)
            return m or (boss.Location + FVector(0, 0, 2.4))
        end
        local p1 = hero.Location + FVector(0, 0, 1.0)
        StartCoroutine(function()
            local steps = {
                { at = leadSec * 0.15, frac = 0.25, scale = 1.15 },
                { at = leadSec * 0.40, frac = 0.55, scale = 1.40 },
                { at = leadSec * 0.65, frac = 0.80, scale = 1.65 },
                { at = leadSec * 0.90, frac = 1.00, scale = 1.85 },
            }
            local elapsed = 0
            for idx, st in ipairs(steps) do
                while elapsed < st.at do elapsed = elapsed + GetDeltaTime(); wait_frame() end
                if not (boss:IsValid() and hero:IsValid()) then return end
                local p0 = MouthPos()
                local pos = FVector(
                    p0.x + (p1.x - p0.x) * st.frac,
                    p0.y + (p1.y - p0.y) * st.frac,
                    p0.z + (p1.z - p0.z) * st.frac)
                pcall(VFX.PlayAtWorldPos, "FireMagic", boss, pos, {
                    compName = "EvoVFX_DragonBreath_" .. tostring(idx),
                    scale = st.scale,
                    force = true,
                })
            end
        end)
        return
    end

    if not e.isFinalBoss then return end

    -- 10보스 기본 광역 공격: 바닥에서 붉은 결정/광선 폭발(PS_FinalGroundBurst)이 퉁-퉁-퉁 3단 전진 -> 파티 전원 일괄 폭발
    if vfxTag == "final_crimson_aoe" then
        local p0 = boss.Location
        local cx, cy, cz, cnt = 0, 0, 0, 0
        for _, sIdx in ipairs(slots) do
            local h = HeroActor(sIdx)
            if h then
                local loc = h.Location
                cx, cy, cz, cnt = cx + loc.x, cy + loc.y, cz + loc.z, cnt + 1
            end
        end
        if cnt == 0 then return end
        local p1 = FVector(cx / cnt, cy / cnt, cz / cnt)
        local groundZ = p1.z + 0.08
        local function StepPos(frac)
            return FVector(p0.x + (p1.x - p0.x) * frac, p0.y + (p1.y - p0.y) * frac, groundZ)
        end
        StartCoroutine(function()
            local steps = {
                { at = 0.00,           frac = 0.28, scale = 0.95, final = false },
                { at = leadSec * 0.30, frac = 0.56, scale = 1.15, final = false },
                { at = leadSec * 0.60, frac = 0.84, scale = 1.35, final = false },
                { at = leadSec * 0.92, frac = 1.00, scale = 1.55, final = true  },
            }
            local elapsed = 0
            for idx, st in ipairs(steps) do
                while elapsed < st.at do elapsed = elapsed + GetDeltaTime(); wait_frame() end
                if not boss:IsValid() then return end
                if st.final then
                    for _, sIdx in ipairs(slots) do
                        local h = HeroActor(sIdx)
                        if h then
                            pcall(VFX.Play, "FinalGroundBurst", h, {
                                compName = "EvoVFX_FinalGroundBurst_Hero",
                                height = 0.08,
                                scale = st.scale,
                                force = true,
                            })
                        end
                    end
                else
                    pcall(VFX.PlayAtWorldPos, "FinalGroundBurst", boss, StepPos(st.frac), {
                        compName = "EvoVFX_FinalGroundBurst_" .. tostring(idx),
                        scale = st.scale,
                        force = true,
                    })
                end
            end
        end)
        return
    end

    if vfxTag == "final_aoe_burst" or #slots >= 2 then
        -- 광역 전기: 보스 앞에 전기 구체가 모였다가 -> 번개 고리로 터지고 -> 파티 전원 머리 위로 낙뢰
        pcall(VFX.Play, "ElectricOrb", boss, { compName = "EvoVFX_FinalCharge", forward = 0.6, height = 1.6, scale = 1.3, force = true })
        StartCoroutine(function()
            local waited = 0
            local burstAt = leadSec * 0.85
            while waited < burstAt do waited = waited + GetDeltaTime(); wait_frame() end
            if boss:IsValid() then
                pcall(VFX.Play, "ElectricRingBurst", boss, { compName = "EvoVFX_FinalBurstCore", forward = 0.6, height = 1.6, scale = 1.6, force = true })
            end
            for _, sIdx in ipairs(slots) do
                local h = HeroActor(sIdx)
                if h then
                    pcall(VFX.Play, "ElectricStrike", h, { compName = "EvoVFX_FinalStrike", scale = 1.1, force = true })
                end
            end
        end)
    elseif #slots == 1 then
        -- 단일/순차 대상: 바닥 파란 전기 퉁-퉁-퉁 3단 전진 -> 타격 시점 캐릭터 위치 번개 타격
        local hero = HeroActor(slots[1])
        if not hero then return end
        local p0 = boss.Location
        local p1 = hero.Location
        local groundZ = p1.z + 0.12
        local function StepPos(frac)
            return FVector(p0.x + (p1.x - p0.x) * frac, p0.y + (p1.y - p0.y) * frac, groundZ)
        end
        StartCoroutine(function()
            local steps = {
                { at = 0.00,           frac = 0.28, scale = 0.50, final = false },
                { at = leadSec * 0.32, frac = 0.56, scale = 0.60, final = false },
                { at = leadSec * 0.64, frac = 0.84, scale = 0.72, final = false },
                { at = leadSec * 0.94, frac = 1.00, scale = 1.50, final = true  },
            }
            local elapsed = 0
            for idx, st in ipairs(steps) do
                while elapsed < st.at do elapsed = elapsed + GetDeltaTime(); wait_frame() end
                if not (boss:IsValid() and hero:IsValid()) then return end
                if st.final then
                    pcall(VFX.Play, "ElectricStrike", hero, { compName = "EvoVFX_FinalStrike", scale = 1.2, force = true })
                else
                    -- 바닥을 따라 작은 낙뢰가 퉁-퉁-퉁 다가온다
                    pcall(VFX.PlayAtWorldPos, "ElectricStrike", boss, StepPos(st.frac), {
                        compName = "EvoVFX_FinalStep_" .. tostring(idx),
                        scale = st.scale,
                        force = true,
                    })
                end
            end
        end)
    end
end

Handlers["Battle.DefenseJudge"] = function(p)
    LastDefenseHit = { idx = p.hitIdx, total = p.hitTotal }
    if p.element == "electric" then Sfx("electric_attack", { cooldown = 0.2 }) end   -- 광역이어도 한 번
    local didParry, didDodge = false, false
    local firstHero = nil
    for _, slot in ipairs(p.targetSlots or {}) do
        local hero = HeroActor(slot)
        if hero then
            if not firstHero then firstHero = hero end
            -- 속성 공격은 판정과 상관없이 공격 자체를 보여 준다 (전기 = 쳐내기만, 불 = 회피만 가능)
            if p.element == "electric" then VFX.PlayElectricMagic(hero)
            elseif p.element == "fire" then VFX.PlayFireMagic(hero) end
            if p.result == "PARRY" then
                local Bparry = State()
                local pCount = ((Bparry and Bparry.rtParryCount) or 0) + 1
                local ringScale = 0.90 * (1.0 + (BattleVFX.ParryScaleStep or 0.12) * (pCount - 1))
                VFX.PlayParry(hero)
                VFX.PlayCounterBurst(hero, { compName = "EvoVFX_ParryRing", forward = 0.45, scale = ringScale })
                didParry = true
            elseif p.result == "DODGE" then
                VFX.PlayDodge(hero)
                VFX.PlayDustPuff(hero)
                didDodge = true
            elseif (p.damage or 0) > 0 and (p.element == nil or p.element == "none") then
                VFX.PlayHitImpact(hero)
            end
        end
    end
    -- 쳐내기·회피 성공 시 전용 카메라 리액션 (타임스톱은 D의 FX.OnDefenseJudge가 건다)
    local B = State()
    local enemy = EnemyActor(B and B.activeEnemyIdx or 1)
    if didParry then
        if firstHero then BattleCam.DefenseShot("PARRY", firstHero, enemy) end
    elseif didDodge then
        if firstHero then BattleCam.DefenseShot("DODGE", firstHero, enemy) end
    end
end

-- 새로 생기거나 재시전으로 턴이 늘어난 버프만 연출한다 (라운드 종료 시 턴 감소는 무시)
local PrevBuffs = {}
Handlers["Battle.BuffChanged"] = function(p)
    local now = {}
    for _, b in ipairs(p.buffs or {}) do
        local key = b.id .. "/" .. tostring(b.slotIdx)
        local turns = b.turns or 1
        now[key] = turns
        local prev = PrevBuffs[key]
        if (not prev) or (turns > prev) then
            if b.id == "soft_skill" then
                local S = Sess()
                for i = 1, 3 do
                    local m = S and S.Run and S.Run.party and S.Run.party[i]
                    local hero = HeroActor(i)
                    if hero and m and m.hp > 0 then VFX.PlayHeal(hero) end
                end
            elseif b.id == "paladin" then
                local hero = HeroActor(b.slotIdx)
                if hero then
                    VFX.PlayPaladinSkill(hero)
                    if Evo.HasFor(hero, "Light") then VFX.PlayPaladinBuff(hero) end   -- 6단계 빛: 빛 버프 오라를 겹친다
                end
            elseif b.id == "taunt" then
                local hero = HeroActor(b.slotIdx)
                if hero then VFX.PlayTaunt(hero, AliveEnemies()) end
                if HeroId(b.slotIdx) == "seongmin" and type(PlaySound2D) == "function" then
                    -- 원본(15.6s)의 1.5~3.0s 구간만 잘라 둔 파일 (끝 0.08s 페이드)
                    pcall(PlaySound2D, "Content/Sounds/SFX/SFX_TankerTaunt_TakeL_Cut.wav", 0.90, 1.0)
                end
            elseif b.id == "enemy_blind" then
                for _, enemy in ipairs(AliveEnemies()) do VFX.PlayDazzleFlash(enemy) end
            end
        end
    end
    PrevBuffs = now
end

local LastRoarPattern = nil   -- 마지막으로 포효를 검사한 적 패턴 (Battle.rtPattern은 적 공격마다 새로 만들어진다)

Handlers["Battle.Started"] = function()
    PrevBuffs = {}; ResetCombo()
    local B = State()
    LastRoarPattern = B and B.rtPattern   -- 지난 전투의 패턴이 남아 있어도 시작하자마자 포효하지 않게
end
Handlers["Battle.TurnStarted"] = function() ResetCombo() end
Handlers["Battle.Ended"] = function(p)
    PrevBuffs = {}; ResetCombo()
    -- 승리 포즈 동안 승리 BGM. 포즈가 끝나면 D의 Present.OnBattleEnd가 필드 BGM으로 돌린다
    local F = (p.outcome == "VICTORY") and GetFX()
    if F and F.PlayBgm then pcall(F.PlayBgm, "victory") end
end

-- 마법사 영창 이어 틀기 + 스킬 1(주문 캐스팅 QTE) 발동 시 기본 공격과 같은 불덩이 발사음
local ChantIdx, ChantNextAt = 1, 0
local PrevSubState = nil
local function UpdateMageSounds()
    local B = State()
    local sub = B and B.subState
    local isMage = B and BattleVFX.MageIds[HeroId(B.activeSlot)]
    if isMage and BattleVFX.ChantStates[sub] then
        local now = GetTime()
        if now >= ChantNextAt and type(PlaySound2D) == "function" then
            pcall(PlaySound2D, BattleVFX.ChantSegments[ChantIdx], BattleVFX.ChantVolume, 1.0)
            ChantIdx = (ChantIdx % #BattleVFX.ChantSegments) + 1
            ChantNextAt = now + BattleVFX.ChantStep
        end
    else
        ChantIdx, ChantNextAt = 1, 0
    end
    -- QTE는 AttackJudge를 내지 않으므로 QTE → 행동 전환을 보고 타격 시점에 맞춰 튼다
    if isMage and PrevSubState == "MAGE_QTE" and sub == "PLAYER_ACTION" then
        BeforeHit(BattleVFX.FireballTravel, function() Sfx("fireball_cast", { jitter = true }) end)
    end
    PrevSubState = sub
end

-- 보스 6~9가 기본 공격이 아닌 패턴을 시작하면 포효 (전투 코드는 고치지 않고 새 rtPattern을 감지한다)
local function CheckBossRoar()
    local B = State()
    local pat = B and B.rtPattern
    if pat == LastRoarPattern then return end
    LastRoarPattern = pat
    if type(pat) ~= "table" then return end
    if pat.basic == true or (type(pat.id) == "string" and pat.id:find("basic", 1, true)) then return end
    local e = B.enemies and B.enemies[B.activeEnemyIdx or 1]
    if e and BattleVFX.RoarBossIds[e.id] then Sfx("boss_roar") end
end

local function OnEvent(name, payload)
    local fn = Handlers[name]
    if fn and type(payload) == "table" then fn(payload) end
end

-- 진화 단계가 오르면 아군에게 진화 빛기둥 (내려갈 때는 없음)
BattleVFX.EvolutionTargets = { "BattleHero_1", "BattleHero_2", "BattleHero_3", "Player" }
local function OnEvoChanged(new, old)
    if not (new and old) or new <= old then return end
    for _, name in ipairs(BattleVFX.EvolutionTargets) do
        local a = GetActorByName(name)
        if a and a:IsValid() then VFX.PlayEvolution(a, { force = true }) end
    end
end

-- jrpg_battle은 게임 디렉터(jrpg_main)가 불러온다. 먼저 require하지 않고, 불러온 뒤에 한 번만 구독한다
local Subscribed = false
local EvoHooked = false   -- 모듈은 씬이 바뀌어도 남으므로 한 번만 등록한다
function BattleVFX.Tick(dt)
    Clock = Clock + (dt or 0)
    SfxClock = Clock
    if Subscribed then CheckBossRoar(); UpdateMageSounds() end
    if not EvoHooked then
        EvoHooked = true
        Evo.OnChanged(OnEvoChanged)
    end
    if Subscribed then return end
    local ok, BM = pcall(require, "jrpg_battle")
    if not ok or type(BM) ~= "table" or type(BM.Subscribe) ~= "function" then return end
    BattleModule = BM
    BM.Subscribe(OnEvent)
    Subscribed = true
end

return BattleVFX
