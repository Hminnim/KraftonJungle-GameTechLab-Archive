-- ============================================================================
-- jrpg_evo_vfx.lua — 전투·진화·무기 리본 파티클 통합 헬퍼 (담당: B, EVO-04)
-- ============================================================================
-- 씬에 파티클 액터를 미리 배치하지 않아도, 어떤 액터나 위치에서든 한 줄로 재생할 수 있다.
-- 모든 에셋은 Content/Evo/Effects/<이름>/ 규칙을 따르며, 진화 8단계(Particle) 전에는
-- Evo.HasFor(actor, "Particle") 검사로 자동 숨김된다 (보스 8 예외는 통과).
--
-- [주요 API]
--   VFX.PlayFireMagic(actorOrPos, opts)       불속성 마법 공격 폭발
--   VFX.PlayParry(defenderActor, opts)        캐릭터 정면(로컬 +X) 물결 파동 쳐내기
--   VFX.PlayDodge(actor, opts)                캐릭터 하얀 잔상 + 회피 리본
--   VFX.PlayHeal(actor, opts)                 신성한 힐/축복 연출 (순백 + 밝은 노란색 + 성광 십자 + 치유 안개)
--   VFX.PlayTaunt(caster, targetOrList, opts) 도발 (시전자 주변 붉은 기운 + 상대 머리 위 빠직 분노 마크)
--   VFX.PlayEvolution(actorOrPos, opts)       레벨업 느낌 진화 연출
--   VFX.StartWeaponTrail(actor, heroId, opts) 무기/화살 액터에 직업 고유색 리본 켜기
--   VFX.StopWeaponTrail(actor)                리본 스폰 중단 (꼬리는 자연 소멸)
--   VFX.PlayWeaponSlash(actor, heroId, opts)  캐릭터 앞에서 호를 그리는 검기/마법 리본 1회 재생
--   VFX.PlayArrowTrail(fromPos, toPos, heroId, duration)  화살 직선 궤적 리본 1회 재생
--   VFX.Play(key, actorOrPos, opts)           VFX.Templates 키로 범용 재생
-- ============================================================================

local Evo = require("jrpg_evolution")

local VFX = {}

-- COMBAT-09 #8 / #21: 필드 → 전투 전환 꽃잎 소용돌이 거리(m) 및 파편 깨짐 지연(SHATTER_CRACK_TIME 0.35s × 0.8)
VFX.PetalVortexForward = 2.0
VFX.PetalVortexDelay   = 0.28

-- Content 기준 .particle 에셋 경로 표
VFX.Templates = {
    FireMagic       = "Evo/Effects/FireMagic/PS_FireMagic.particle",
    ElectricMagic   = "Evo/Effects/ElectricMagic/PS_ElectricMagic.particle",
    LightningMagic  = "Evo/Effects/LightningMagic/PS_LightningMagic.particle",
    IceMagic        = "Evo/Effects/IceMagic/PS_IceMagic.particle",
    HitImpact       = "Evo/Effects/HitImpact/PS_HitImpact.particle",
    Parry           = "Evo/Effects/Parry/PS_Parry.particle",
    Dodge           = "Evo/Effects/Dodge/PS_Dodge.particle",
    Heal            = "Evo/Effects/Heal/PS_Heal.particle",
    TauntAura       = "Evo/Effects/Taunt/PS_TauntAura.particle",
    TauntAnger      = "Evo/Effects/Taunt/PS_TauntAnger.particle",
    DustPuff        = "Evo/Effects/Dust/PS_DustPuff.particle",
    HeavyImpactDust = "Evo/Effects/Dust/PS_HeavyImpactDust.particle",
    DazzleFlash          = "Evo/Effects/LightGimmick/PS_DazzleFlash.particle",
    PaladinBuff          = "Evo/Effects/LightGimmick/PS_PaladinBuff.particle",
    PaladinSkill         = "Evo/Effects/PaladinSkill/PS_PaladinSkill.particle",
    PriestAttackProj     = "Evo/Effects/PriestAttack/PS_PriestAttackProjectile.particle",
    PriestAttackHit      = "Evo/Effects/PriestAttack/PS_PriestAttackHit.particle",
    FieldFire            = "Evo/Effects/FieldGimmick/PS_FieldFire.particle",
    FieldWind       = "Evo/Effects/FieldGimmick/PS_FieldWind.particle",
    ArcherChargeAura = "Evo/Effects/ArcherCharge/PS_ArcherChargeAura.particle",
    -- EVO-06: 무기별 히트와 마법사 불덩이 (회화풍: 반투명 먹·연기 결 + 뜨거운 심 + 길게 늘어난 불똥 + 금빛 조각)
    HitSlash        = "Evo/Effects/HitSlash/PS_HitSlash.particle",
    HitPierce       = "Evo/Effects/HitPierce/PS_HitPierce.particle",
    FireBall        = "Evo/Effects/FireMagic/PS_FireBall.particle",
    EnemyDeath      = "Evo/Effects/EnemyDeath/PS_EnemyDeath.particle",
    Evolution       = "Evo/Effects/Evolution/PS_Evolution.particle",

    -- 직업 ID(jrpg_data_party.lua / UI.CLASS_COLORS) 및 영문 직업명 둘 다 지원
    Ribbon_junwon    = "Evo/Effects/WeaponRibbon/PS_Ribbon_Barbarian.particle",
    Ribbon_seongmin  = "Evo/Effects/WeaponRibbon/PS_Ribbon_Tank.particle",
    Ribbon_jonggon   = "Evo/Effects/WeaponRibbon/PS_Ribbon_Archer.particle",
    Ribbon_seokwon   = "Evo/Effects/WeaponRibbon/PS_Ribbon_Mage.particle",
    Ribbon_seunghyun = "Evo/Effects/WeaponRibbon/PS_Ribbon_Priest.particle",
    Ribbon_jeonghwan = "Evo/Effects/WeaponRibbon/PS_Ribbon_Paladin.particle",

    Ribbon_Barbarian = "Evo/Effects/WeaponRibbon/PS_Ribbon_Barbarian.particle",
    Ribbon_Tank      = "Evo/Effects/WeaponRibbon/PS_Ribbon_Tank.particle",
    Ribbon_Archer    = "Evo/Effects/WeaponRibbon/PS_Ribbon_Archer.particle",
    Ribbon_Mage      = "Evo/Effects/WeaponRibbon/PS_Ribbon_Mage.particle",
    Ribbon_Priest    = "Evo/Effects/WeaponRibbon/PS_Ribbon_Priest.particle",
    Ribbon_Paladin   = "Evo/Effects/WeaponRibbon/PS_Ribbon_Paladin.particle",

    BossParticleAura = "Evo/Effects/BossAura/PS_BossParticleAura.particle",
    FinalBossAura    = "Evo/Effects/BossAura/PS_FinalBossAura.particle",
    IceBossDeath     = "Evo/Effects/IceBossDeath/PS_IceBossDeath.particle",
    FinalGroundBurst = "Evo/Effects/FinalGroundBurst/PS_FinalGroundBurst.particle",
    -- EVO-08: 최종 보스 전기 (가지 번개 플립북: 차지 구체 / 번개 고리 폭발 / 낙뢰)
    ElectricOrb       = "Evo/Effects/Electric/PS_ElectricOrb.particle",
    ElectricRingBurst = "Evo/Effects/Electric/PS_ElectricRingBurst.particle",
    ElectricStrike    = "Evo/Effects/Electric/PS_ElectricStrike.particle",
    -- COMBAT-09: 마법사 방사형 폭발, 쳐내기/카운터 대형 파장, 필드 선제 파동, 예고·꽃잎 전환
    MageRadialBurst       = "Evo/Effects/Combat09/PS_MageRadialBurst.particle",
    CounterBurst          = "Evo/Effects/Combat09/PS_CounterBurst.particle",
    FieldStrikeWave       = "Evo/Effects/Combat09/PS_FieldStrikeWave.particle",
    EnemyTelegraphRed     = "Evo/Effects/Combat09/PS_EnemyTelegraphRed.particle",
    EnemyTelegraphGold    = "Evo/Effects/Combat09/PS_EnemyTelegraphGold.particle",
    Ribbon_EnemyRed       = "Evo/Effects/Combat09/PS_Ribbon_EnemyRed.particle",
    Ribbon_EnemyGold      = "Evo/Effects/Combat09/PS_Ribbon_EnemyGold.particle",
    TransitionPetalVortex = "Evo/Effects/Combat09/PS_TransitionPetalVortex.particle",
}

-- 진화 8단계(Particle) 여부 검사. opts.force = true면 테스트 씬 등에서 단계 무관하게 재생
local function IsAllowed(actor, opts)
    if opts and opts.force then return true end
    if actor and actor.IsValid and actor:IsValid() then
        return Evo.HasFor(actor, "Particle")
    end
    return Evo.Has("Particle")
end

-- 캐릭터 로컬 X(전방), Y(오른쪽), Z(위) 오프셋을 액터 로컬 좌표로 변환해 컴포넌트 부착
local function EnsureComp(actor, compName, templatePath)
    local comp = actor:AddParticleSystemComponent(compName, templatePath, false)
    if comp.ParticleTemplate ~= templatePath then
        comp.ParticleTemplate = templatePath
    end
    return comp
end

-- 범용 원샷 재생: actor에 지정 이름의 파티클 컴포넌트를 붙이고 즉시 1회 재생
function VFX.Play(key, actor, opts)
    if not (actor and actor.IsValid and actor:IsValid()) then return nil end
    local path = VFX.Templates[key] or key
    if not path then return nil end

    local compName = (opts and opts.compName) or ("EvoVFX_" .. tostring(key))
    local comp = EnsureComp(actor, compName, path)
    local ox = (opts and opts.forward) or 0
    local oy = (opts and opts.right) or 0
    local oz = (opts and opts.height) or 0
    comp.Location = FVector(ox, oy, oz)

    if opts and opts.scale then
        local s = opts.scale
        actor:SetComponentRelativeScale(compName, FVector(s, s, s))
    end

    local allowed = IsAllowed(actor, opts)
    comp.Visible = allowed
    if allowed then
        comp:ActivateParticle(true)
    end
    return comp
end

-- 월드 좌표(worldPos)에 원샷 재생: 기준 액터(anchorActor)의 로컬 좌표로 변환해 컴포넌트를 부착한다
function VFX.PlayAtWorldPos(key, anchorActor, worldPos, opts)
    if not (anchorActor and anchorActor.IsValid and anchorActor:IsValid() and worldPos) then return nil end
    local c = anchorActor.Location
    local dx, dy, dz = worldPos.x - c.x, worldPos.y - c.y, worldPos.z - c.z
    local yaw = math.rad(anchorActor.Rotation.yaw or 0)
    local cy, sy = math.cos(yaw), math.sin(yaw)
    local lx = dx * cy + dy * sy
    local ly = -dx * sy + dy * cy
    local o = {
        compName = (opts and opts.compName) or ("EvoVFX_Pos_" .. tostring(key)),
        forward  = lx,
        right    = ly,
        height   = dz,
        scale    = opts and opts.scale,
        force    = opts and opts.force,
    }
    return VFX.Play(key, anchorActor, o)
end

-- 1) 불속성 마법 공격 (대상 중심 높이 1.1m)
function VFX.PlayFireMagic(targetActor, opts)
    local o = {
        compName = "EvoVFX_FireMagic",
        forward  = (opts and opts.forward) or 0.0,
        right    = (opts and opts.right) or 0.0,
        height   = (opts and opts.height) or 1.1,
        scale    = opts and opts.scale,
        force    = opts and opts.force,
    }
    return VFX.Play("FireMagic", targetActor, o)
end

-- COMBAT-09 (참고 8): 마법사 평타/폭발 방사형 버스트
function VFX.PlayMageRadialBurst(targetActor, opts)
    return VFX.Play("MageRadialBurst", targetActor, {
        compName = "EvoVFX_MageRadialBurst",
        forward  = (opts and opts.forward) or 0.0,
        right    = (opts and opts.right) or 0.0,
        height   = (opts and opts.height) or 1.15,
        scale    = (opts and opts.scale) or 1.15,
        force    = opts and opts.force,
    })
end

-- COMBAT-09 (참고 10, 12, 13): 쳐내기·카운터·강타용 파장+잉크 버스트
function VFX.PlayCounterBurst(targetActor, opts)
    return VFX.Play("CounterBurst", targetActor, {
        compName = (opts and opts.compName) or "EvoVFX_CounterBurst",
        forward  = (opts and opts.forward) or 0.0,
        right    = (opts and opts.right) or 0.0,
        height   = (opts and opts.height) or 1.15,
        scale    = (opts and opts.scale) or 1.10,
        force    = opts and opts.force,
    })
end

-- COMBAT-09 (참고 2): 필드 좌클릭 선제 타격 파동 (전 단계에서 보이도록 force 기본 true)
function VFX.PlayFieldStrikeWave(playerActor, opts)
    return VFX.Play("FieldStrikeWave", playerActor, {
        compName = "EvoVFX_FieldStrikeWave",
        forward  = (opts and opts.forward) or 1.45,
        right    = (opts and opts.right) or 0.0,
        height   = (opts and opts.height) or 1.05,
        scale    = (opts and opts.scale) or 1.15,
        force    = (opts and opts.force ~= nil) and opts.force or true,
    })
end

-- COMBAT-09 #16: 적 공격 예고 연속 리본 띠 (붉은 일반 / 금색 마지막·강타, 0.25s 호 스윙)
function VFX.PlayEnemyTelegraphRibbon(enemyActor, isHeavy, opts)
    if not (enemyActor and enemyActor.IsValid and enemyActor:IsValid()) then return nil end
    if not IsAllowed(enemyActor, opts) then return nil end
    local key = isHeavy and "EnemyGold" or "EnemyRed"
    return VFX.PlayWeaponSlash(enemyActor, key, {
        compName = "EvoVFX_EnemyTeleRibbon",
        forceArc = true,
        duration = (opts and opts.duration) or 0.25,
        radius   = (opts and opts.radius)   or 1.35,
        height   = (opts and opts.height)   or 1.35,
        startDeg = (opts and opts.startDeg) or -110,
        endDeg   = (opts and opts.endDeg)   or 110,
        tilt     = (opts and opts.tilt)     or 0.35,
        force    = opts and opts.force,
    })
end

-- COMBAT-09 P0 #1 / #16: 적 공격 예고 끝점 섬광 (붉은색 일반, 노란색 강타/막타)
function VFX.PlayEnemyTelegraphAt(enemyActor, worldPos, isHeavy, idx, opts)
    local key = isHeavy and "EnemyTelegraphGold" or "EnemyTelegraphRed"
    return VFX.PlayAtWorldPos(key, enemyActor, worldPos, {
        compName = "EvoVFX_EnemyTele_" .. tostring(idx or 1),
        scale    = (opts and opts.scale) or (isHeavy and 1.15 or 0.90),
        force    = opts and opts.force,
    })
end

-- COMBAT-09 #8: 필드 → 전투 전환 꽃잎 소용돌이 (현재 카메라 앞 forwardDist m 정중앙, 로컬 공간 정렬)
function VFX.PlayTransitionPetalVortex(camActor, opts)
    if not (camActor and camActor.IsValid and camActor:IsValid()) then return nil end
    return VFX.Play("TransitionPetalVortex", camActor, {
        compName = "EvoVFX_PetalVortex",
        forward  = (opts and opts.forward) or VFX.PetalVortexForward,
        right    = 0.0,
        height   = 0.0,
        scale    = (opts and opts.scale) or 1.0,
    })
end

-- COMBAT-09 P2 #11: 시전 손 위치 (소켓 hand_r 우선, 없으면 전방 0.5m · 높이 1.3m)
function VFX.GetHandWorldPos(actor)
    if not (actor and actor.IsValid and actor:IsValid()) then return nil end
    if actor.GetBoneWorldLocation then
        local ok, pos = pcall(actor.GetBoneWorldLocation, actor, "hand_r")
        if ok and pos then return pos end
    end
    local p = actor.Location
    local yaw = math.rad((actor.Rotation and actor.Rotation.yaw) or 0)
    return FVector(p.x + math.cos(yaw) * 0.5, p.y + math.sin(yaw) * 0.5, p.z + 1.3)
end

-- #11: 속성별 시전 손 버스트 템플릿 표 (얼음은 IceMagic 파편을 0.4 스케일로 재생)
VFX.HandCastTemplates = {
    fire     = { key = "MageRadialBurst",   scale = 0.55 },
    electric = { key = "ElectricRingBurst", scale = 0.55 },
    ice      = { key = "IceMagic",          scale = 0.40 },
}

function VFX.PlayHandCastBurst(actor, element, opts)
    local pos = VFX.GetHandWorldPos(actor)
    if not pos then return nil end
    local entry = VFX.HandCastTemplates[element] or VFX.HandCastTemplates.fire
    return VFX.PlayAtWorldPos(entry.key, actor, pos, {
        compName = "EvoVFX_HandCastBurst",
        scale    = (opts and opts.scale) or entry.scale,
        force    = opts and opts.force,
    })
end

-- 1b) 전기(번개) 속성 공격 (8단계 쳐내기 전용 기믹)
function VFX.PlayElectricMagic(targetActor, opts)
    local o = {
        compName = "EvoVFX_ElectricMagic",
        forward  = (opts and opts.forward) or 0.0,
        right    = (opts and opts.right) or 0.0,
        height   = (opts and opts.height) or 0.0,
        scale    = opts and opts.scale,
        force    = opts and opts.force,
    }
    return VFX.Play("ElectricMagic", targetActor, o)
end

-- 1b-2) 마법사 낙뢰/번개 마법 파티클 (하늘에서 지면으로 내리꽂히는 굵은 낙뢰 + 지면 스파크)
function VFX.PlayLightningMagic(targetActor, opts)
    local o = {
        compName = "EvoVFX_LightningMagic",
        forward  = (opts and opts.forward) or 0.0,
        right    = (opts and opts.right) or 0.0,
        height   = (opts and opts.height) or 0.0,
        scale    = (opts and opts.scale) or 1.15,
        force    = opts and opts.force,
    }
    return VFX.Play("LightningMagic", targetActor, o)
end

-- 1b-3) 마법사 얼음 마법 (얼음 창 3발이 기울어진 방향으로 날아와 원뿔 모양으로 꽂힌 뒤 파편으로 터진다, 대상 발밑 기준)
function VFX.PlayIceMagic(targetActor, opts)
    local o = {
        compName = "EvoVFX_IceMagic",
        forward  = (opts and opts.forward) or 0.0,
        right    = (opts and opts.right) or 0.0,
        height   = (opts and opts.height) or 0.0,
        scale    = (opts and opts.scale) or 1.0,
        force    = opts and opts.force,
    }
    return VFX.Play("IceMagic", targetActor, o)
end

-- 1c) 아군이 적에게 맞을 때 (붉은 타격 + 먹빛 터짐)
function VFX.PlayHitImpact(targetActor, opts)
    local o = {
        compName = "EvoVFX_HitImpact",
        forward  = (opts and opts.forward) or 0.0,
        right    = (opts and opts.right) or 0.0,
        height   = (opts and opts.height) or 1.15,
        scale    = (opts and opts.scale) or 1.0,
        force    = opts and opts.force,
    }
    return VFX.Play("HitImpact", targetActor, o)
end

-- 1c-2) 검·도끼 적중: 붓으로 그은 초승달 베기 + 먹 잔상 + 불똥 + 금빛 조각 (EVO-06)
function VFX.PlayHitSlash(targetActor, opts)
    return VFX.Play("HitSlash", targetActor, {
        compName = "EvoVFX_HitSlash",
        forward  = (opts and opts.forward) or 0.0,
        right    = (opts and opts.right) or 0.0,
        height   = (opts and opts.height) or 1.15,
        scale    = (opts and opts.scale) or 1.0,
        force    = opts and opts.force,
    })
end

-- 1c-3) 화살 적중: 꿰뚫는 섬광 + 민트빛 바람 결 + 불똥 (EVO-06)
function VFX.PlayHitPierce(targetActor, opts)
    return VFX.Play("HitPierce", targetActor, {
        compName = "EvoVFX_HitPierce",
        forward  = (opts and opts.forward) or 0.0,
        right    = (opts and opts.right) or 0.0,
        height   = (opts and opts.height) or 1.25,
        scale    = (opts and opts.scale) or 1.0,
        force    = opts and opts.force,
    })
end

-- 시전자 로컬 좌표로 본 대상의 위치 (x 전방, y 오른쪽, z 위). 대상이 없으면 정면 fallback 거리
local function LocalTargetOffset(caster, target, heightAtTarget, fallbackX)
    if not (target and target.IsValid and target:IsValid()) then return fallbackX, 0.0, heightAtTarget end
    local c, t = caster.Location, target.Location
    local dx, dy = t.x - c.x, t.y - c.y
    local yaw = math.rad(caster.Rotation.yaw or 0)
    local cy, sy = math.cos(yaw), math.sin(yaw)
    return dx * cy + dy * sy, -dx * sy + dy * cy, (t.z + heightAtTarget) - c.z
end

-- 1c-4) 마법사 불덩이: 지팡이 쪽에서 출발해 대상까지 날아가 꽂히며 불 폭발 (EVO-06)
--   opts: { duration=0.30, arc=0.35, noExplode=bool, force=bool }
function VFX.PlayFireBall(casterActor, targetActor, opts)
    if not (casterActor and casterActor.IsValid and casterActor:IsValid()) then return end
    if not IsAllowed(casterActor, opts) then return end
    local comp = EnsureComp(casterActor, "EvoVFX_FireBall", VFX.Templates.FireBall)
    comp.Visible = true
    local duration = (opts and opts.duration) or 0.30
    local arc      = (opts and opts.arc) or 0.35
    local sx, sy, sz = 0.65, 0.30, 1.45   -- 오른손 지팡이 앞
    local ex, ey, ez = LocalTargetOffset(casterActor, targetActor, 1.1, 5.0)
    comp.Location = FVector(sx, sy, sz)
    comp:ResetParticles()
    comp:ActivateParticle(true)
    StartCoroutine(function()
        local elapsed = 0
        while elapsed < duration do
            if not (casterActor:IsValid() and comp:IsValid()) then return end
            local t = elapsed / duration
            local e = t * t * (3 - 2 * t) * 0.35 + t * 0.65   -- 살짝 가속하며 날아간다
            comp.Location = FVector(sx + (ex - sx) * e, sy + (ey - sy) * e, sz + (ez - sz) * e + math.sin(t * math.pi) * arc)
            elapsed = elapsed + GetDeltaTime()
            coroutine.yield()
        end
        if comp:IsValid() then comp:DeactivateParticle() end
        if not (opts and opts.noExplode) and targetActor and targetActor.IsValid and targetActor:IsValid() then
            VFX.PlayFireMagic(targetActor, opts)
        end
    end)
end

-- 1d) 발밑 가벼운 먼지 (점프 착지 / 회피 출발 / 달리기)
function VFX.PlayDustPuff(actor, opts)
    local o = {
        compName = "EvoVFX_DustPuff",
        forward  = (opts and opts.forward) or 0.0,
        right    = (opts and opts.right) or 0.0,
        height   = (opts and opts.height) or 0.0,
        scale    = opts and opts.scale,
        force    = opts and opts.force,
    }
    return VFX.Play("DustPuff", actor, o)
end

-- 1e) 묵직한 충격 먼지 (7단계 공중 낙하 공격 / 바바리안 강타)
function VFX.PlayHeavyImpactDust(actor, opts)
    local o = {
        compName = "EvoVFX_HeavyImpactDust",
        forward  = (opts and opts.forward) or 0.0,
        right    = (opts and opts.right) or 0.0,
        height   = (opts and opts.height) or 0.0,
        scale    = opts and opts.scale,
        force    = opts and opts.force,
    }
    return VFX.Play("HeavyImpactDust", actor, o)
end

-- 1f) 6단계 눈부심 섬광 공격 (적 앞/얼굴 높이 번쩍임)
function VFX.PlayDazzleFlash(actor, opts)
    local o = {
        compName = "EvoVFX_DazzleFlash",
        forward  = (opts and opts.forward) or 0.65,
        right    = (opts and opts.right) or 0.0,
        height   = (opts and opts.height) or 1.45,
        scale    = opts and opts.scale,
        force    = opts and opts.force,
    }
    return VFX.Play("DazzleFlash", actor, o)
end

-- 1g) 6단계 성기사 빛 버프 오라 / 성기사 스킬("강화")
function VFX.PlayPaladinBuff(actor, opts)
    local o = {
        compName = "EvoVFX_PaladinBuff",
        forward  = (opts and opts.forward) or 0.0,
        right    = (opts and opts.right) or 0.0,
        height   = (opts and opts.height) or 0.0,
        scale    = opts and opts.scale,
        force    = opts and opts.force,
    }
    return VFX.Play("PaladinBuff", actor, o)
end

function VFX.PlayPaladinSkill(targetAllyActor, opts)
    local o = {
        compName = "EvoVFX_PaladinSkill",
        forward  = (opts and opts.forward) or 0.0,
        right    = (opts and opts.right) or 0.0,
        height   = (opts and opts.height) or 0.0,
        scale    = opts and opts.scale,
        force    = opts and opts.force,
    }
    return VFX.Play("PaladinSkill", targetAllyActor, o)
end

-- 1g2) 사제 기본 공격: 성광탄이 시전자 -> 대상으로 날아가 명중 순간 신성 폭발
function VFX.PlayPriestAttackHit(targetActor, opts)
    local o = {
        compName = "EvoVFX_PriestAttackHit",
        forward  = (opts and opts.forward) or 0.0,
        right    = (opts and opts.right) or 0.0,
        height   = (opts and opts.height) or 1.15,
        scale    = opts and opts.scale,
        force    = opts and opts.force,
    }
    return VFX.Play("PriestAttackHit", targetActor, o)
end

function VFX.PlayPriestAttack(casterActor, targetActor, opts)
    if not (casterActor and casterActor.IsValid and casterActor:IsValid()) then return end
    if not IsAllowed(casterActor, opts) then return end

    local compName = (opts and opts.compName) or "EvoVFX_PriestAttackProj"
    local comp = EnsureComp(casterActor, compName, VFX.Templates.PriestAttackProj)
    comp.Visible = true

    local duration = (opts and opts.duration) or 0.26
    local startX   = (opts and opts.startX) or 0.55
    local height   = (opts and opts.height) or 1.32
    local arc      = (opts and opts.arc) or 0.30

    -- 대상 액터가 있으면 실제 거리·방향을 로컬 좌표로 변환, 없으면 정면 4.8m
    local endX, endY, endZ = 4.8, 0.0, height
    if targetActor and targetActor.IsValid and targetActor:IsValid() then
        local cPos = casterActor.Location
        local tPos = targetActor.Location
        local dx, dy, dz = tPos.x - cPos.x, tPos.y - cPos.y, (tPos.z + 1.15) - cPos.z
        local yawRad = math.rad(casterActor.Rotation.yaw or 0)
        local cy, sy = math.cos(yawRad), math.sin(yawRad)
        endX = dx * cy + dy * sy
        endY = -dx * sy + dy * cy
        endZ = dz
    end

    comp.Location = FVector(startX, 0, height)
    comp:ResetParticles()
    comp:ActivateParticle(true)

    StartCoroutine(function()
        local elapsed = 0
        while elapsed < duration do
            if not (casterActor:IsValid() and comp:IsValid()) then return end
            local t = elapsed / duration
            local x = startX + (endX - startX) * t
            local y = endY * t
            local z = height + (endZ - height) * t + math.sin(t * math.pi) * arc
            comp.Location = FVector(x, y, z)
            elapsed = elapsed + GetDeltaTime()
            coroutine.yield()
        end
        if comp:IsValid() then
            comp:DeactivateParticle()
        end
        if targetActor and targetActor.IsValid and targetActor:IsValid() then
            VFX.PlayPriestAttackHit(targetActor, opts)
        end
    end)
end

-- 1h) 적 처치 소멸 연출 (어두운 먹물 연기 + 빛가루 승천)
function VFX.PlayEnemyDeath(enemyActor, opts)
    local o = {
        compName = "EvoVFX_EnemyDeath",
        forward  = (opts and opts.forward) or 0.0,
        right    = (opts and opts.right) or 0.0,
        height   = (opts and opts.height) or 0.0,
        scale    = opts and opts.scale,
        force    = opts and opts.force,
    }
    return VFX.Play("EnemyDeath", enemyActor, o)
end

-- 1i) 8단계 필드 기믹 루프 (불꽃 / 길 안내 바람) 켜기/끄기
function VFX.StartFieldFire(actor, opts)
    return VFX.Play("FieldFire", actor, { compName = "EvoVFX_FieldFire", force = opts and opts.force })
end
function VFX.StopFieldFire(actor)
    if actor and actor:IsValid() then
        local c = actor:GetComponent("EvoVFX_FieldFire")
        if c and c:IsValid() then c:DeactivateParticle() end
    end
end
function VFX.StartFieldWind(actor, opts)
    return VFX.Play("FieldWind", actor, { compName = "EvoVFX_FieldWind", force = opts and opts.force })
end
function VFX.StopFieldWind(actor)
    if actor and actor:IsValid() then
        local c = actor:GetComponent("EvoVFX_FieldWind")
        if c and c:IsValid() then c:DeactivateParticle() end
    end
end

-- 1j) 궁수 정밀사격 차징 동안 몸 주변 초록 기운 (루프, StopArcherChargeAura로 끈다)
function VFX.StartArcherChargeAura(actor, opts)
    -- AUDIO-04: 차징 시작에 시위 당기는 소리 (소리는 파티클 단계와 상관없이 Audio 단계부터 난다)
    local okB, BattleVFX = pcall(require, "jrpg_evo_battlevfx")
    if okB and type(BattleVFX) == "table" and BattleVFX.PlaySfx then BattleVFX.PlaySfx("bow_draw") end
    return VFX.Play("ArcherChargeAura", actor, {
        compName = "EvoVFX_ArcherChargeAura",
        height   = (opts and opts.height) or 0.0,
        scale    = opts and opts.scale,
        force    = opts and opts.force,
    })
end
function VFX.StopArcherChargeAura(actor)
    if actor and actor:IsValid() then
        local c = actor:GetComponent("EvoVFX_ArcherChargeAura")
        if c and c:IsValid() then c:DeactivateParticle() end
    end
end

-- 2) 타격 쳐내기(패리): 캐릭터 정면(로컬 +X 0.95m, 높이 1.15m)에 물결 파동
function VFX.PlayParry(defenderActor, opts)
    local o = {
        compName = "EvoVFX_Parry",
        forward  = (opts and opts.forward) or 0.95,
        right    = (opts and opts.right) or 0.0,
        height   = (opts and opts.height) or 1.15,
        scale    = opts and opts.scale,
        force    = opts and opts.force,
    }
    return VFX.Play("Parry", defenderActor, o)
end

-- 3) 회피: 캐릭터 중심에 하얀색 잔상 + 회피 리본 (캐릭터가 움직이면서 호출하면 잔상이 자연스럽게 남음)
function VFX.PlayDodge(actor, opts)
    local o = {
        compName = "EvoVFX_Dodge",
        forward  = (opts and opts.forward) or 0.0,
        right    = (opts and opts.right) or 0.0,
        height   = (opts and opts.height) or 0.0,
        scale    = opts and opts.scale,
        force    = opts and opts.force,
    }
    return VFX.Play("Dodge", actor, o)
end

-- 4) 힐/성광 연출: 순백 + 밝은 노란색 + 신성 십자 + 은은한 치유 안개
function VFX.PlayHeal(actor, opts)
    local o = {
        compName = "EvoVFX_Heal",
        forward  = (opts and opts.forward) or 0.0,
        right    = (opts and opts.right) or 0.0,
        height   = (opts and opts.height) or 0.0,
        scale    = opts and opts.scale,
        force    = opts and opts.force,
    }
    return VFX.Play("Heal", actor, o)
end

-- 5) 도발: 시전자 주변 붉은 기운 + 상대(단일 액터 또는 액터 배열) 머리 위 "빠직!" 분노 마크
function VFX.PlayTauntAura(casterActor, opts)
    local o = {
        compName = "EvoVFX_TauntAura",
        forward  = (opts and opts.forward) or 0.0,
        right    = (opts and opts.right) or 0.0,
        height   = (opts and opts.height) or 0.0,
        scale    = opts and opts.scale,
        force    = opts and opts.force,
    }
    return VFX.Play("TauntAura", casterActor, o)
end

function VFX.PlayTauntAnger(targetActor, opts)
    local o = {
        compName = "EvoVFX_TauntAnger",
        forward  = (opts and opts.forward) or 0.0,
        right    = (opts and opts.right) or 0.0,
        height   = (opts and opts.height) or 2.05,
        scale    = opts and opts.scale,
        force    = opts and opts.force,
    }
    return VFX.Play("TauntAnger", targetActor, o)
end

function VFX.PlayTaunt(casterActor, targetOrList, opts)
    VFX.PlayTauntAura(casterActor, opts)
    if not targetOrList then return end
    local delay = (opts and opts.delay) or 0.16
    local targets = {}
    if type(targetOrList) == "table" and not targetOrList.IsValid then
        for _, a in ipairs(targetOrList) do table.insert(targets, a) end
    else
        table.insert(targets, targetOrList)
    end
    StartCoroutine(function()
        if delay > 0 then wait(delay) end
        for _, t in ipairs(targets) do
            if t and t.IsValid and t:IsValid() then
                VFX.PlayTauntAnger(t, opts)
            end
        end
    end)
end

-- 6) 진화 연출: 레벨업 느낌의 빛기둥 + 빛고리 + 별빛 입자
function VFX.PlayEvolution(actor, opts)
    local o = {
        compName = "EvoVFX_Evolution",
        forward  = (opts and opts.forward) or 0.0,
        right    = (opts and opts.right) or 0.0,
        height   = (opts and opts.height) or 0.0,
        scale    = opts and opts.scale,
        force    = opts and opts.force,
    }
    return VFX.Play("Evolution", actor, o)
end

-- 직업 ID / 직업명으로 리본 템플릿 경로 찾기
function VFX.GetRibbonTemplate(heroId)
    if not heroId then return VFX.Templates.Ribbon_Barbarian end
    return VFX.Templates["Ribbon_" .. tostring(heroId)] or VFX.Templates.Ribbon_Barbarian
end

-- 5a) 무기/화살 액터에 직접 리본 트레일 켜기/끄기
function VFX.StartWeaponTrail(actor, heroId, opts)
    if not (actor and actor.IsValid and actor:IsValid()) then return nil end
    local path = VFX.GetRibbonTemplate(heroId)
    local compName = (opts and opts.compName) or "EvoVFX_WeaponRibbon"
    local comp = EnsureComp(actor, compName, path)
    comp.Location = FVector(
        (opts and opts.forward) or 0.0,
        (opts and opts.right) or 0.0,
        (opts and opts.height) or 0.0
    )
    local allowed = IsAllowed(actor, opts)
    comp.Visible = allowed
    if allowed then
        comp:ActivateParticle(true)
    end
    return comp
end

function VFX.StopWeaponTrail(actor, compName)
    if not (actor and actor.IsValid and actor:IsValid()) then return end
    local comp = actor:GetComponent(compName or "EvoVFX_WeaponRibbon")
    if comp and comp:IsValid() then
        comp:DeactivateParticle()
    end
end

-- 직업별 무기 끝(Blade/Staff Tip)의 손바닥 본(mixamorig:RightHandMiddle1) 기준 로컬 오프셋(m)
VFX.WeaponTipOffsets = {
    junwon    = { 0.0, 0.03,  1.05 },   -- 바바리안 도끼날 끝
    seongmin  = { 0.0, 0.03,  0.82 },   -- 탱커 검 끝
    jeonghwan = { 0.0, 0.03,  0.92 },   -- 성기사 검 끝
    seokwon   = { 0.0, 0.01, -0.98 },   -- 마법사 초승달 스태프 끝
    seunghyun = { 0.0, 0.03,  0.98 },   -- 사제 황금 스태프 끝
}

local function FindSkeletalComp(actor)
    for _, name in ipairs(actor:GetComponentNames()) do
        local c = actor:GetComponent(name)
        if c and c:IsSkeletal() then return c end
    end
end

-- 5b) 무기 끝에서 나오는 검기/마법 리본 잔상 1회 재생 (코루틴)
--   4단계(StaticMesh) 이후 무기/스켈레탈이 있으면 실제 오른손 본의 무기 끝을 실시간 추적하고,
--   그 전(도형 단계)에는 캐릭터 앞 호를 그린다.
function VFX.PlayWeaponSlash(actor, heroId, opts)
    if not (actor and actor.IsValid and actor:IsValid()) then return end
    if not IsAllowed(actor, opts) then return end
    local compName = (opts and opts.compName) or "EvoVFX_WeaponRibbon"
    local comp = VFX.StartWeaponTrail(actor, heroId, { compName = compName, force = opts and opts.force })
    if not comp then return end

    local duration = (opts and opts.duration) or 0.42
    local tipOff = VFX.WeaponTipOffsets[heroId]
    local skel = (not (opts and opts.forceArc)) and tipOff and Evo.HasFor(actor, "StaticMesh") and FindSkeletalComp(actor) or nil

    if skel and comp.SyncToBone then
        local offVec = FVector(tipOff[1], tipOff[2], tipOff[3])
        local zeroRot = FRotator(0, 0, 0)
        local trailScale = FVector(1.45, 1.45, 1.45)
        local boneName = "mixamorig:RightHandMiddle1"
        if not comp:SyncToBone(skel, boneName, offVec, zeroRot, trailScale) then
            boneName = "mixamorig:RightHandIndex1"
            if not comp:SyncToBone(skel, boneName, offVec, zeroRot, trailScale) then
                boneName = "mixamorig:RightHand"
            end
        end
        if comp:SyncToBone(skel, boneName, offVec, zeroRot, trailScale) then
            comp:ResetParticles()
            comp:ActivateParticle(true)
            StartCoroutine(function()
                local elapsed = 0
                while elapsed < duration do
                    if not (actor:IsValid() and comp:IsValid() and skel:IsValid()) then return end
                    comp:SyncToBone(skel, boneName, offVec, zeroRot, trailScale)
                    elapsed = elapsed + GetDeltaTime()
                    coroutine.yield()
                end
                if comp:IsValid() then comp:DeactivateParticle() end
            end)
            return
        end
    end

    local radius   = (opts and opts.radius)   or 1.20
    local height   = (opts and opts.height)   or 1.25
    local startRad = math.rad((opts and opts.startDeg) or -115)
    local endRad   = math.rad((opts and opts.endDeg)   or 115)
    local tilt     = (opts and opts.tilt)     or 0.30

    -- 시작점으로 먼저 옮긴 뒤 리셋·활성화해야 이전 위치에서 선이 긋지 않는다
    local x0 = math.cos(startRad) * radius + 0.40
    local y0 = math.sin(startRad) * radius
    local z0 = height + math.sin(startRad) * tilt
    comp.Location = FVector(x0, y0, z0)
    comp:ResetParticles()
    comp:ActivateParticle(true)

    StartCoroutine(function()
        local elapsed = 0
        while elapsed < duration do
            if not (actor:IsValid() and comp:IsValid()) then return end
            local t = elapsed / duration
            -- 빠른 스윙 감속 이징
            local e = 1 - (1 - t) * (1 - t)
            local a = startRad + (endRad - startRad) * e
            local x = math.cos(a) * radius + 0.40
            local y = math.sin(a) * radius
            local z = height + math.sin(a) * tilt
            comp.Location = FVector(x, y, z)
            elapsed = elapsed + GetDeltaTime()
            coroutine.yield()
        end
        if comp:IsValid() then
            comp:DeactivateParticle()
        end
    end)
end

-- 5c) 화살/투사체 직선(약간 포물선) 리본 잔상 1회 재생 (코루틴)
--   actor: 발사 주체(로컬 좌표 기준), opts: { distance=6.5, height=1.35, arc=0.35, duration=0.24, force=bool }
function VFX.PlayArrowTrail(actor, heroId, opts)
    if not (actor and actor.IsValid and actor:IsValid()) then return end
    if not IsAllowed(actor, opts) then return end
    local compName = (opts and opts.compName) or "EvoVFX_ArrowRibbon"
    local comp = VFX.StartWeaponTrail(actor, heroId or "jonggon", { compName = compName, force = opts and opts.force })
    if not comp then return end

    local startX   = (opts and opts.startX)   or 0.6
    local dist     = (opts and opts.distance) or 6.5
    local height   = (opts and opts.height)   or 1.35
    local arc      = (opts and opts.arc)      or 0.35
    local duration = (opts and opts.duration) or 0.24
    -- opts.target이 있으면 그 적의 가슴으로 향한다 (옆자리 적을 노려도 화살이 정면 허공으로 가지 않게)
    local endX, endY, endZ = startX + dist, 0.0, height
    if opts and opts.target then
        endX, endY, endZ = LocalTargetOffset(actor, opts.target, 1.25, startX + dist)
    end

    comp.Location = FVector(startX, 0, height)
    comp:ResetParticles()
    comp:ActivateParticle(true)

    StartCoroutine(function()
        local elapsed = 0
        while elapsed < duration do
            if not (actor:IsValid() and comp:IsValid()) then return end
            local t = elapsed / duration
            local x = startX + (endX - startX) * t
            local z = height + (endZ - height) * t + math.sin(t * math.pi) * arc
            comp.Location = FVector(x, endY * t, z)
            elapsed = elapsed + GetDeltaTime()
            coroutine.yield()
        end
        if comp:IsValid() then
            comp:DeactivateParticle()
        end
    end)
end

return VFX
