-- 직업 데이터 (소유: A). jrpg_battle.lua / jrpg_session.lua가 require로 불러온다.
-- 기획서 5.4 / 5.5 / 6.0 ~ 6.6 수치는 코드에 박지 않고 이 데이터 파일에 둔다.

-- 캐릭터별 AP 설정 (COMBAT-09 확정: 시작 2, 선제 +1, 최대 9, 기본 공격 +1, 쳐내기 +1)
-- 자기 턴이 올 때마다 +1 (turnStartGain, 같은 턴에 메뉴로 돌아와도 한 번만)
local AP_CONFIG = {
    start           = 2,
    max             = 9,
    turnStartGain   = 1,
    basicAttackGain = 1,
    perfectGain     = 0,
    parryGain       = 1,
    preemptiveBonus = 1,
}

-- 판정 창 기준값 (ms, 기획서 5.5 + COMBAT-08/09 확정 수치)
-- 히트스톱/타임스톱 길이는 jrpg_fx.lua(D)와 정확히 동기화한다.
local JUDGE_CONFIG = {
    attackPerfectMs            = 65.0,
    attackGoodMs               = 145.0,
    dodgeHalfMs                = 175.0,
    parryHalfMs                = 105.0,
    inputLockMs                = 260.0,
    -- jrpg_fx.lua 동기화: DODGE 0.12s, PARRY 0.18s, PERFECT 0.13s, GOOD 0.085s, MISS 0.055s
    dodgeTimestopMs            = 120.0,
    parryTimestopMs            = 180.0,
    perfectHitstopMs           = 130.0,
    goodHitstopMs              = 85.0,
    missHitstopMs              = 55.0,
    softSkillMult              = 1.3,
    blindMult                  = 1.2,
    -- COMBAT-08 확정 규칙 (AGENTS.md 5장 8항목 확정)
    clampWindowToHalfInterval  = true,   -- 연타 간격 절반 이하로 판정 창 제한
    confirmDamageAtWindowClose = true,   -- 판정 창이 닫힐 때 피해 확정
    parryAoeApPerInput         = true,   -- 전체 공격 쳐내기 시 입력 1회당 AP +1
    abortOnEnemyDeath          = true,   -- 반격으로 적 사망 시 남은 연타 중단
    abortOnTargetDeath         = true,   -- 단일 대상 사망 시 남은 연타 중단
    skillPerfectGrantsAp       = false,  -- 기술 Perfect는 AP 미지급
}

-- 진화 단계별 기능 해금 표 (기획서 3.4: 0=시작, 1~9=보스 처치 해금)
local EVO_STAGES = {
    texture     = 1,
    ["3d"]      = 2,
    audio       = 3,
    static_mesh = 4,
    anim        = 5,
    light       = 6,
    shadow      = 7,
    particle    = 8,
    terrain     = 9,
}

-- 6장 직업별 기술 상세 수치 (기획서 6.1 ~ 6.5)
local SKILL_CONFIG = {
    -- 6.1 바바리안 패시브 (벼랑 끝)
    berserkPassive = {
        midHpRatio = 0.50, midBonus = 0.20,
        lowHpRatio = 0.25, lowBonus = 0.40,
    },
    -- 6.2 광폭 연타 (바바리안) — 플레이 테스트 보정: 첫 박자 준비 시간 + 여유 있는 박자/판정 창
    berserkCombo = {
        leadInMs       = 750.0,   -- 첫 타 직후 1번 박자까지 준비 여유 시간
        beatIntervalMs = 580.0,   -- 박자 간격 (0.58초)
        beatHalfMs     = 130.0,   -- 허용 판정 창 (±130ms)
        maxExtraHits   = 5,       -- 추가 타격 최대 5회
        extraHitMult   = 0.60,    -- 공격력 ×0.6
        audioEvoStage  = 3,       -- 기획서 3.4: 3단계 오디오 해금 시 박자음 재생
    },
    -- 6.3 정밀사격 (활 딜러) — 플레이 테스트 보정: 바늘 감속 + 체감 가능한 판정 창
    snipe = {
        baseGoodHalfMs = 180.0,
        tiers = {
            { minHoldSec = 0.0, halfMs = 180.0, mult = 2.0, label = "차징 없음 (x2.0 · ±180ms)" },
            { minHoldSec = 0.4, halfMs = 130.0, mult = 2.5, label = "1단계 차징 (x2.5 · ±130ms)" },
            { minHoldSec = 0.8, halfMs = 90.0,  mult = 3.5, label = "2단계 차징 (x3.5 · ±90ms)" },
            { minHoldSec = 1.2, halfMs = 55.0,  mult = 5.0, label = "최대 차징!! (x5.0 · ±55ms)" },
        },
        maxHoldSec     = 1.5,
        sweepSpeed     = 0.72,    -- 조준 바늘 이동 속도 (천천히 읽고 맞출 수 있도록)
    },
    -- 6.4 주문 캐스팅 (마법사) — COMBAT-08 확정: 단일 대상 AP 2
    mageCast = {
        seqLength      = 10,      -- W/A/S/D 무작위 10개
        durationSec    = 3.0,     -- 제한 시간 3초
        perKeyMult     = 0.40,    -- 맞게 입력한 키 1개당 공격력 ×0.4
        isAoe          = false,   -- COMBAT-08 확정: 단일 대상 (AP 2로 조정)
    },
    -- 마법사 2번 마법: 낙뢰 (타이밍바 3회 연속 광역 번개)
    lightningStrike = {
        apCost         = 4,
        maxHits        = 3,       -- 타이밍바 3회 시도
        perHitMult     = 0.70,    -- 적중 1회당 기본 배율 (PERFECT x1.5 / GOOD x1.2, MISS 불발)
        isAoe          = true,    -- 살아있는 적 전원 타격
    },
    -- 마법사 3번 마법: 얼음 (다른 공격과 같은 마름모 타이밍 1회, 맞히면 얼음 창 3발 + 파편 폭발)
    iceSpear = {
        apCost         = 3,
        mult           = 1.8,     -- ATK 배율 (PERFECT x1.5 / GOOD x1.2를 곱한다, MISS 불발)
        isAoe          = false,   -- 고른 적 1명
    },
    -- 6.5 강화 (성기사) — 기획서 3.4 진화 단계에 따라 효과 누적
    paladinBuff = {
        durationRounds  = 2,
        blindRounds     = 2,
        stage3D         = 2,      -- 2단계 3D 해금: 전체 공격
        stageAnim       = 5,      -- 5단계 스켈레탈+애니메이션 해금: 같은 턴 기본 공격 1회 추가
        stageLight      = 6,      -- 6단계 빛 해금: 적 전원 2라운드 실명 (회피·쳐내기 창 ×1.2)
        stageParticle   = 8,      -- 8단계 파티클 해금: 버프 아군 피해 ×1.3
        aoePrimaryMult  = 1.0,    -- COMBAT-08 확정: 주 대상 ×1.0, 나머지 ×0.6
        aoeSplashMult   = 0.6,
        particleDmgMult = 1.3,
    },
    -- 6.1 도발 / 소프트 스킬 (COMBAT-08 확정: 2라운드 지속)
    tauntRounds     = 2,
    softSkillRounds = 2,
}

-- 앞의 3명은 출전, 뒤의 3명은 대기로 시작한다.
local ROSTER_TEMPLATE = {
    -- Active 1: 고준원 (바바리안 · 물리 딜러)
    {
        id = "junwon",
        name = "준원",
        job = "바바리안",
        display = "준원 (바바리안)",
        maxHp = 145,
        maxMp = 45,
        atk = 25,
        spd = 11,
        scale = 1.10,
        passive = "BERSERK",
        evadeBonus = 0.0,
        dodgeMult = 1.0,
        skillName = "광폭 연타",
        skillDesc = "첫 타 후 0.58초 박자마다 최대 5회 추가 타격 (ATK x0.6)",
        skillCost = 14,
        apCost = 3,
        skillType = "BERSERK_COMBO",
        melee = true,   -- 기본 공격 때 적 앞으로 다가간다 (근접 기사). 없으면 제자리에서 공격 (궁수·마법사·사제)
        skillMult = 1.0,
    },
    -- Active 2: 황성민 (회피 탱커 · 탱커)
    {
        id = "seongmin",
        name = "성민",
        job = "회피 탱커",
        display = "성민 (회피 탱커)",
        maxHp = 185,
        maxMp = 50,
        atk = 19,
        spd = 10,
        scale = 1.06,
        passive = "EVADE_TANK",
        evadeBonus = 0.115,
        dodgeMult = 1.5,
        skillName = "L을 가져가~",
        skillDesc = "2라운드 동안 모든 적의 공격을 자신에게 집중 (도발)",
        skillCost = 12,
        apCost = 1,
        skillType = "TAUNT",
        melee = true,   -- 기본 공격 때 적 앞으로 다가간다 (근접 기사). 없으면 제자리에서 공격 (궁수·마법사·사제)
        skillMult = 1.0,
    },
    -- Active 3: 김종곤 (활 딜러 · 원거리 딜러)
    {
        id = "jonggon",
        name = "종곤",
        job = "활 딜러",
        display = "종곤 (활 딜러)",
        maxHp = 110,
        maxMp = 55,
        atk = 22,
        spd = 15,
        scale = 0.96,
        passive = "SNIPER",
        evadeBonus = 0.02,
        dodgeMult = 1.0,
        skillName = "정밀사격",
        skillDesc = "Space 홀드 차징(최대 x5.0) 후 좁아진 구간에 조준 사격",
        skillCost = 15,
        apCost = 3,
        skillType = "SNIPE_CHARGE",
        skillMult = 2.0,
    },
    -- Reserve 1: 박석원 (마법사 · 마법 딜러)
    {
        id = "seokwon",
        name = "석원",
        job = "마법사",
        display = "석원 (마법사)",
        maxHp = 105,
        maxMp = 75,
        atk = 22,
        spd = 12,
        scale = 0.98,
        passive = "ARCANE_QTE",
        evadeBonus = 0.0,
        dodgeMult = 1.0,
        skillMenu = true,         -- [2] 스킬을 누르면 폭발 / 낙뢰 / 얼음 중에서 고른다
        skillName = "폭발",
        skillDesc = "3초 내 W/A/S/D 10개 순서 입력 (키당 화염 ATK x0.4)",
        skillCost = 18,
        apCost = 3,
        skillType = "MAGE_QTE",
        skillMult = 0.40,
        skill2Name = "낙뢰",
        skill2Desc = "타이밍에 맞춰 3회 연속 광역 번개 낙하 (타당 전기 ATK x0.7)",
        skill2Cost = 20,
        skill2ApCost = 4,
        skill2Type = "LIGHTNING_STRIKE",
        skill2Mult = 0.70,
        skill3Name = "얼음",
        skill3Desc = "타이밍에 맞춰 얼음 창 3발을 꽂아 터뜨린다 (얼음 ATK x1.8)",
        skill3ApCost = 3,
        skill3Type = "ICE_SPEAR",
        skill3Mult = 1.8,
        melee = true,   -- 기본 공격 때 적 앞으로 다가가 지팡이로 근접 공격 (마법 스킬은 제자리 원거리 시전)
    },
    -- Reserve 2: 백승현 코치님 (사제 · 서포터)
    {
        id = "seunghyun",
        name = "승현 코치님",
        job = "사제",
        display = "승현 코치님 (사제)",
        maxHp = 125,
        maxMp = 70,
        atk = 16,
        spd = 13,
        scale = 1.02,
        passive = "MORALE",
        evadeBonus = 0.02,
        dodgeMult = 1.0,
        skillName = "소프트 스킬",
        skillDesc = "2라운드 동안 파티 전체 판정 창 ×1.3",
        joinStage = 3,
        skillCost = 14,
        apCost = 2,
        skillType = "SOFT_SKILL",
        skillMult = 1.0,
        skill2Name = "상점 제출하세요",
        skill2Desc = "살아 있는 파티 전원 최대 HP 40% 회복",
        skill2Cost = 16,
        skill2ApCost = 4,
        skill2Type = "HEAL_ALL",
        skill2Mult = 0.40,
    },
    -- Reserve 3: 임정환 코치님 (성기사 · 서포터)
    {
        id = "jeonghwan",
        name = "정환 코치님",
        job = "성기사",
        display = "정환 코치님 (성기사)",
        maxHp = 115,
        maxMp = 65,
        atk = 18,
        spd = 11,
        scale = 1.00,
        passive = "PALADIN",
        evadeBonus = 0.01,
        dodgeMult = 1.0,
        skillName = "강화",
        skillDesc = "아군 1명에게 2라운드 강화 (진화 기능에 따라 효과 누적!)",
        joinStage = 5,
        skillCost = 16,
        apCost = 2,
        skillType = "PALADIN_BUFF",
        melee = true,   -- 기본 공격 때 적 앞으로 다가간다 (근접 기사). 없으면 제자리에서 공격 (궁수·마법사·사제)
        skillMult = 1.0,
    },
}

-- UI 초상화 위젯 이름에 쓰는 ID
local HERO_PORTRAIT_IDS = { "junwon", "seongmin", "jonggon", "seokwon", "seunghyun", "jeonghwan" }

-- 마법사 주문 캐스팅(6.4)에 나오는 키: W/A/S/D
local QTE_KEY_POOL = {
    { key = "W", label = "W" },
    { key = "A", label = "A" },
    { key = "S", label = "S" },
    { key = "D", label = "D" },
}

return {
    AP_CONFIG = AP_CONFIG,
    JUDGE_CONFIG = JUDGE_CONFIG,
    EVO_STAGES = EVO_STAGES,
    SKILL_CONFIG = SKILL_CONFIG,
    ROSTER_TEMPLATE = ROSTER_TEMPLATE,
    HERO_PORTRAIT_IDS = HERO_PORTRAIT_IDS,
    QTE_KEY_POOL = QTE_KEY_POOL,
}
