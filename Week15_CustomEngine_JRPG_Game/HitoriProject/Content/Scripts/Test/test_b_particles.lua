-- ============================================================================
-- test_b_particles.lua — EVO-04 파티클 테스트 씬 컨트롤러 (Test_B_Particles.scene)
-- ============================================================================
-- PIE 실행 후 숫자 키로 모든 파티클과 리본 이펙트를 바로 확인할 수 있다.
--   1 : 마법사 불덩이 → 적 불 폭발 (EVO-06)
--   2 : 타격 쳐내기 물결 파동 (HeroDummy 정면)
--   3 : 회피 하얀 잔상 + 리본 (HeroDummy가 옆으로 피했다 복귀)
--   4 : 진화/레벨업 연출 (HeroDummy)
--   5 : 바바리안 주황 검기 리본
--   6 : 회피 탱커 파랑 검기 리본
--   7 : 활 딜러 초록 화살 궤적 리본 (Hero -> Enemy)
--   8 : 마법사 보라 마법 호 리본
--   9 : 사제 흰색 성광 호 리본
--   0 : 성기사 노랑 성검 호 리본
--   G : 검 베기 히트 (EVO-06)       C : 근접 콤보 (무기 리본 + 타격 순간 베기 히트)
--   A : 화살 콤보 (적을 향한 화살 + 꿰뚫기 히트)   Q : 아군 피격 히트 (붉은 타격)
--   M : 마법사 낙뢰 (스킬)            V : 궁수 차징 초록 오라 켜기/끄기
--   [EVO-08 최종 보스 전기] N : 전기 구체 차지 (EnemyDummy)   O : 번개 고리 폭발 (EnemyDummy)
--   U : 낙뢰 (HeroDummy)   Y : 전체 연출 (구체 차지 → 고리 폭발 → 영웅 낙뢰)
--   Space : 전체 자동 순차 쇼케이스
--   R : HeroDummy 위치 초기화
-- ============================================================================

local VFX = require("jrpg_evo_vfx")

local Hero, Enemy, Cam
local HeroOrigin = FVector(0, 0, 0)
local ShowcaseRunning = false
local DodgeRunning = false
local FieldGimmickOn = false
local ArcherAuraOn = false

local function KeyJustPressed(key)
    return IsKeyPressed(key)
end

local function RunDodgeDemo()
    if DodgeRunning or not (Hero and Hero:IsValid()) then return end
    DodgeRunning = true
    StartCoroutine(function()
        Hero.Location = HeroOrigin
        VFX.PlayDodge(Hero, { force = true })
        local t = 0
        local outDur = 0.16
        while t < outDur do
            if not Hero:IsValid() then DodgeRunning = false return end
            local a = t / outDur
            local e = 1 - (1 - a) * (1 - a)
            Hero.Location = FVector(HeroOrigin.x, HeroOrigin.y - 2.0 * e, HeroOrigin.z)
            t = t + GetDeltaTime()
            coroutine.yield()
        end
        wait(0.28)
        t = 0
        local backDur = 0.20
        while t < backDur do
            if not Hero:IsValid() then DodgeRunning = false return end
            local a = t / backDur
            Hero.Location = FVector(HeroOrigin.x, HeroOrigin.y - 2.0 * (1 - a), HeroOrigin.z)
            t = t + GetDeltaTime()
            coroutine.yield()
        end
        if Hero:IsValid() then Hero.Location = HeroOrigin end
        DodgeRunning = false
    end)
end

local function Trigger(index)
    if not (Hero and Hero:IsValid()) then return end
    local target = (Enemy and Enemy:IsValid()) and Enemy or Hero
    if index == 1 then
        print("[VFX Test] 1: FireBall (마법사 불덩이 → 불 폭발)")
        VFX.PlayFireBall(Hero, target, { force = true })
    elseif index == 2 then
        print("[VFX Test] 2: Parry (캐릭터 앞 물결 파동 쳐내기)")
        VFX.PlayParry(Hero, { force = true })
    elseif index == 3 then
        print("[VFX Test] 3: Dodge (회피 하얀 잔상)")
        RunDodgeDemo()
    elseif index == 4 then
        print("[VFX Test] 4: Evolution (진화/레벨업 연출)")
        VFX.PlayEvolution(Hero, { force = true })
    elseif index == 5 then
        print("[VFX Test] 5: Ribbon - Barbarian (주황 검기)")
        VFX.PlayWeaponSlash(Hero, "junwon", { force = true, radius = 0.82, startDeg = -115, endDeg = 115, tilt = 0.24 })
    elseif index == 6 then
        print("[VFX Test] 6: Ribbon - Tank (파랑 방패/검기)")
        VFX.PlayWeaponSlash(Hero, "seongmin", { force = true, radius = 0.80, startDeg = 105, endDeg = -105, tilt = -0.18 })
    elseif index == 7 then
        print("[VFX Test] 7: Ribbon - Archer (초록 화살 궤적)")
        VFX.PlayArrowTrail(Hero, "jonggon", { force = true, distance = 4.6, height = 1.32, arc = 0.25, duration = 0.22 })
    elseif index == 8 then
        print("[VFX Test] 8: Ribbon - Mage (보라 마법 궤적)")
        VFX.PlayWeaponSlash(Hero, "seokwon", { force = true, radius = 0.95, height = 1.28, duration = 0.32, startDeg = -135, endDeg = 135, tilt = 0.28 })
    elseif index == 9 then
        print("[VFX Test] 9: Ribbon - Priest (흰색 성광 궤적)")
        VFX.PlayWeaponSlash(Hero, "seunghyun", { force = true, radius = 0.80, height = 1.32, duration = 0.28, startDeg = -110, endDeg = 110, tilt = 0.16 })
    elseif index == 10 then
        print("[VFX Test] 0: Ribbon - Paladin (노랑 성검 궤적)")
        VFX.PlayWeaponSlash(Hero, "jeonghwan", { force = true, radius = 0.88, height = 1.25, duration = 0.26, startDeg = -120, endDeg = 120, tilt = 0.26 })
    elseif index == 11 then
        print("[VFX Test] H: Heal (신성한 힐 - 순백 + 밝은 노란색 + 십자 + 치유 안개)")
        VFX.PlayHeal(Hero, { force = true })
    elseif index == 12 then
        print("[VFX Test] T: Taunt (도발 - 시전자 붉은 기운 + 상대 머리 위 빠직 마크)")
        VFX.PlayTaunt(Hero, target, { force = true })
    elseif index == 13 then
        print("[VFX Test] E: ElectricMagic (전기/번개 속성 공격 - 8단계 쳐내기 전용)")
        VFX.PlayElectricMagic(target, { force = true })
    elseif index == 14 then
        print("[VFX Test] Q: HitImpact (아군 피격 - 붉은 타격 + 먹빛 터짐)")
        VFX.PlayHitImpact(target, { force = true })
    elseif index == 15 then
        print("[VFX Test] D: DustPuff (가벼운 발밑 먼지)")
        VFX.PlayDustPuff(Hero, { force = true })
    elseif index == 16 then
        print("[VFX Test] F: HeavyImpactDust (묵직한 충격 먼지)")
        VFX.PlayHeavyImpactDust(target, { force = true })
    elseif index == 17 then
        print("[VFX Test] L: DazzleFlash (6단계 눈부심 섬광 공격)")
        VFX.PlayDazzleFlash(target, { force = true })
    elseif index == 18 then
        print("[VFX Test] P: PaladinBuff (6단계 성기사 빛 버프)")
        VFX.PlayPaladinBuff(Hero, { force = true })
    elseif index == 19 then
        print("[VFX Test] X: EnemyDeath (적 처치 소멸 연출)")
        VFX.PlayEnemyDeath(target, { force = true })
    elseif index == 20 then
        FieldGimmickOn = not FieldGimmickOn
        if FieldGimmickOn then
            print("[VFX Test] B: FieldGimmick ON (덩굴 불꽃 + 길 안내 바람)")
            VFX.StartFieldFire(target, { force = true })
            VFX.StartFieldWind(Hero, { force = true })
        else
            print("[VFX Test] B: FieldGimmick OFF")
            VFX.StopFieldFire(target)
            VFX.StopFieldWind(Hero)
        end
    elseif index == 21 then
        print("[VFX Test] K: PaladinSkill (성기사 강화 스킬)")
        VFX.PlayPaladinSkill(Hero, { force = true })
    elseif index == 22 then
        print("[VFX Test] J: PriestAttack (사제 기본 공격 성광탄 -> 명중 폭발)")
        VFX.PlayPriestAttack(Hero, target, { force = true })
    elseif index == 23 then
        print("[VFX Test] G: HitSlash (검 베기 히트)")
        VFX.PlayHitSlash(target, { force = true })
    elseif index == 24 then
        print("[VFX Test] C: 근접 콤보 (무기 리본 → 0.24초 뒤 베기 히트)")
        VFX.PlayWeaponSlash(Hero, "seongmin", { force = true, forceArc = true, radius = 0.85, duration = 0.40 })
        StartCoroutine(function() wait(0.24); if target:IsValid() then VFX.PlayHitSlash(target, { force = true }) end end)
    elseif index == 25 then
        print("[VFX Test] A: 화살 콤보 (적을 향한 화살 → 꿰뚫기 히트)")
        VFX.PlayArrowTrail(Hero, "jonggon", { force = true, distance = 4.6, height = 1.35, duration = 0.24, target = target })
        StartCoroutine(function() wait(0.24); if target:IsValid() then VFX.PlayHitPierce(target, { force = true }) end end)
    elseif index == 26 then
        print("[VFX Test] M: LightningMagic (마법사 낙뢰 스킬)")
        VFX.PlayLightningMagic(target, { force = true, scale = 1.05 })
    elseif index == 27 then
        ArcherAuraOn = not ArcherAuraOn
        print("[VFX Test] V: 궁수 차징 오라 " .. (ArcherAuraOn and "ON" or "OFF"))
        if ArcherAuraOn then VFX.StartArcherChargeAura(Hero, { force = true }) else VFX.StopArcherChargeAura(Hero) end
    elseif index == 28 then
        print("[VFX Test] N: ElectricOrb (최종 보스 전기 구체 차지)")
        VFX.Play("ElectricOrb", Enemy, { compName = "EvoVFX_FinalCharge", forward = 0.6, height = 1.6, scale = 1.3, force = true })
    elseif index == 29 then
        print("[VFX Test] O: ElectricRingBurst (번개 고리 폭발)")
        VFX.Play("ElectricRingBurst", Enemy, { compName = "EvoVFX_FinalBurstCore", forward = 0.6, height = 1.6, scale = 1.6, force = true })
    elseif index == 30 then
        print("[VFX Test] U: ElectricStrike (영웅 머리 위 낙뢰)")
        VFX.Play("ElectricStrike", Hero, { compName = "EvoVFX_FinalStrike", scale = 1.1, force = true })
    elseif index == 31 then
        print("[VFX Test] Y: 최종 보스 광역 전기 전체 (구체 → 고리 폭발 → 낙뢰)")
        StartCoroutine(function()
            Trigger(28)
            wait(1.2)
            Trigger(29)
            Trigger(30)
        end)
    end
end

local function RunShowcase()
    if ShowcaseRunning then return end
    ShowcaseRunning = true
    print("[VFX Test] 전체 자동 쇼케이스 시작")
    StartCoroutine(function()
        local order = { 24, 25, 1, 26, 14, 19, 2, 3, 11, 12, 4, 13 }
        local delays = { 1.2, 1.2, 1.6, 1.6, 1.0, 1.6, 1.0, 1.1, 1.6, 1.5, 1.8, 1.4 }
        for i, idx in ipairs(order) do
            Trigger(idx)
            wait(delays[i])
        end
        ShowcaseRunning = false
        print("[VFX Test] 전체 자동 쇼케이스 완료")
    end)
end

function BeginPlay()
    Hero = GetActorByName("HeroDummy")
    Enemy = GetActorByName("EnemyDummy")
    Cam = GetActorByName("TestCamera")
    if Hero and Hero:IsValid() then
        HeroOrigin = Hero.Location
    end
    if Cam and Cam:IsValid() then
        SetViewTargetWithBlend(Cam, 0.0)
    end
    print("============================================================")
    print("[Test_B_Particles] 키 조작:")
    print("  1: 불속성 마법 | 2: 쳐내기 파동 | 3: 회피 스피드라인 | 4: 진화 | H: 신성 힐 | T: 도발(빠직)")
    print("  E: 전기 번개 | Q: 물리 타격 | D: 가벼운 먼지 | F: 충격 먼지 | L: 눈부심 | P: 성기사 버프 | X: 적 처치 | B: 필드 불/바람")
    print("  K: 성기사 강화 스킬 | J: 사제 기본 공격(성광탄+명중)")
    print("  [EVO-06] G: 검 베기 히트 | C: 근접 콤보 | A: 화살 콤보 | M: 낙뢰 | V: 궁수 차징 오라 | 1: 불덩이")
    print("  5: 바바리안 | 6: 탱커 | 7: 활 | 8: 마법사 | 9: 사제 | 0: 성기사 (멀티컬러 리본)")
    print("  [EVO-08] N: 전기 구체 | O: 번개 고리 폭발 | U: 낙뢰 | Y: 최종 보스 광역 전기 전체")
    print("  Space: 전체 자동 쇼케이스 | R: 위치 초기화")
    print("============================================================")
    -- PIE 시작 직후 0.4초 뒤 확인용 샘플 1회 재생
    StartCoroutine(function()
        wait(0.4)
        Trigger(1)
    end)
end

function Tick(dt)
    if KeyJustPressed("1") then Trigger(1) end
    if KeyJustPressed("2") then Trigger(2) end
    if KeyJustPressed("3") then Trigger(3) end
    if KeyJustPressed("4") then Trigger(4) end
    if KeyJustPressed("5") then Trigger(5) end
    if KeyJustPressed("6") then Trigger(6) end
    if KeyJustPressed("7") then Trigger(7) end
    if KeyJustPressed("8") then Trigger(8) end
    if KeyJustPressed("9") then Trigger(9) end
    if KeyJustPressed("0") then Trigger(10) end
    if KeyJustPressed("h") then Trigger(11) end
    if KeyJustPressed("t") then Trigger(12) end
    if KeyJustPressed("e") then Trigger(13) end
    if KeyJustPressed("q") then Trigger(14) end
    if KeyJustPressed("d") then Trigger(15) end
    if KeyJustPressed("f") then Trigger(16) end
    if KeyJustPressed("l") then Trigger(17) end
    if KeyJustPressed("p") then Trigger(18) end
    if KeyJustPressed("x") then Trigger(19) end
    if KeyJustPressed("b") then Trigger(20) end
    if KeyJustPressed("k") then Trigger(21) end
    if KeyJustPressed("j") then Trigger(22) end
    if KeyJustPressed("g") then Trigger(23) end
    if KeyJustPressed("c") then Trigger(24) end
    if KeyJustPressed("a") then Trigger(25) end
    if KeyJustPressed("m") then Trigger(26) end
    if KeyJustPressed("v") then Trigger(27) end
    if KeyJustPressed("n") then Trigger(28) end
    if KeyJustPressed("o") then Trigger(29) end
    if KeyJustPressed("u") then Trigger(30) end
    if KeyJustPressed("y") then Trigger(31) end
    if KeyJustPressed("space") then RunShowcase() end
    if KeyJustPressed("r") and Hero and Hero:IsValid() then
        Hero.Location = HeroOrigin
    end
end
