-- ============================================================================
-- jrpg_evo_animset.lua — 캐릭터 애니메이션 세트와 그래프 만들기 (담당: B, EVO-04)
-- ============================================================================
-- 같은 상태 머신(상태 이름·bool 이름)을 두 스켈레톤에 쓴다. 상태마다 어떤 클립을 틀지만 세트가 다르다.
--   UAL    : 마네킹 (Models/UAL1_Standard, Quaternius) — 씬 기본 메시
--   Mixamo : 아군 영웅 6명 (FBX/Hero_*, 공용 스켈레톤 FBX/Hero_Archer/Hero_Archer.skeleton) — 공용 애니는 FBX/Anim/, 전용 애니는 각 FBX/Hero_*/
-- 메시 경로로 세트를 고른다 (AnimSet.SetForMesh). 그래서 액터 스크립트가 BeginPlay에서 만들든,
-- jrpg_evo_hero가 메시를 바꾼 뒤 다시 만들든 같은 결과가 된다.
--
--   AnimSet.BuildBattle(actor, heroId)   전투 그래프 (BattleHero/BattleEnemy). bool: jrpg_action.lua의 AnimBool 표
--   AnimSet.BuildField(actor, heroId)    필드 그래프 (Player). GroundSpeed 블렌드 + IsAttacking/IsInteracting/IsHit
--   AnimSet.SetForMesh(path)     "Mixamo" 또는 "UAL"
--   AnimSet.IsBuiltFor(actor, set, heroId)  지금 그래프가 그 세트(·파티원)로 만들어졌는지 (다른 스크립트가 다시 만들면 false)
--
-- 직업마다 다른 동작(공격)은 AnimSet.HeroOverrides에 heroId로 적는다. 그래프를 만들 때 heroId를 주면 그 칸을 바꿔 쓴다.
-- 새 애니를 받아 임포트하면 이 표의 이름만 바꾸면 된다.
-- ============================================================================

local AnimSet = {}

local function UAL(name) return "Content/Models/UAL1_Standard/UAL1_Standard_Armature_" .. name .. ".anim.bin" end
local function Mixamo(name) return "Content/FBX/Anim/Anim_" .. name .. ".anim.bin" end
local function HeroAnim(folder, name) return "Content/FBX/" .. folder .. "/Anim_" .. name .. ".anim.bin" end

AnimSet.Sets = {
    UAL = {
        Idle = UAL("Sword_Idle"), Attack = UAL("Sword_Attack"), Skill = UAL("Spell_Simple_Shoot"),
        Cast = UAL("Spell_Simple_Idle_Loop"), Shoot = UAL("Pistol_Shoot"), Support = UAL("Interact"),
        Guard = UAL("Crouch_Idle_Loop"), Evade = UAL("Roll"), EvadeLeft = UAL("Roll"), EvadeRight = UAL("Roll"),
        Parry = UAL("Sword_Attack"), Run = UAL("Sprint_Loop"), Land = UAL("Jump_Land"),
        Hit = UAL("Hit_Chest"), Death = UAL("Death01"), Victory = UAL("Dance_Loop"), Jump = UAL("Jump_Loop"),
        Crouch = UAL("Crouch_Idle_Loop"),
        FieldIdle = UAL("Idle_Loop"), FieldWalk = UAL("Walk_Loop"), FieldJog = UAL("Jog_Fwd_Loop"),
        FieldAttack = UAL("Sword_Attack"), FieldInteract = UAL("Interact"), FieldHit = UAL("Hit_Chest"),
        FieldJumpStart = UAL("Jump_Start"), FieldFall = UAL("Jump_Loop"),
        FieldLand = UAL("Jump_Land"), FieldLandRun = UAL("Jump_Land"),
    },
    Mixamo = {
        Idle    = Mixamo("StandingIdle01"),
        Attack  = Mixamo("TankerAttack"),               -- 직업별 공격은 AnimSet.HeroOverrides
        Skill   = Mixamo("MageCastShoot"),
        Cast    = Mixamo("MageCastLoop"),
        Shoot   = HeroAnim("Hero_Archer", "StandingAimRecoil"),
        Support = Mixamo("PushButton"),
        Guard   = Mixamo("StandingBlock"),
        Parry   = Mixamo("ParryBlock"),
        Evade   = Mixamo("StandingDodgeBackward"),
        EvadeLeft  = Mixamo("StandingDodgeLeft"),
        EvadeRight = Mixamo("StandingDodgeRight"),
        Run     = Mixamo("StandingRunForward"),
        Land    = Mixamo("FallALandToStandingIdle01"),
        Hit     = Mixamo("HitReact"),
        HitFallback = Mixamo("StandingReactSmallFromFront"),
        Death   = Mixamo("StandingDeathBackward01"),
        Victory = Mixamo("Victory"),
        Jump    = Mixamo("FallALoop"),
        Crouch  = Mixamo("CrouchIdle"),
        -- 필드 이동 공용 (EVO-07): 바바리안·궁수를 뺀 모두가 같은 대기·걷기(Walking)·달리기(사제)를 쓴다 (필드에서는 무기를 들지 않으므로 맨손 동작)
        FieldIdle = Mixamo("FieldIdle03"), FieldWalk = Mixamo("FieldWalk"),
        FieldJog = Mixamo("ClericRun"), FieldAttack = Mixamo("TankerAttack"),
        FieldInteract = Mixamo("PickUp"), FieldHit = Mixamo("StandingReactSmallFromFront"),
        -- 필드 점프 (EVO-07): 뛰어오름 → 공중 루프 → 착지 (서서 / 달리며)
        FieldJumpStart = Mixamo("JumpStart"), FieldFall = Mixamo("FallALoop"),
        FieldLand = Mixamo("FallALandToStandingIdle01"), FieldLandRun = Mixamo("FallALandToRunForward"),
    },
}
-- 필드 이동 속도 (cm/s, EVO-07): 기본은 걷기, Shift를 누르는 동안 질주. 블렌드 스페이스 샘플도 같은 값을 쓴다
AnimSet.FieldMove = {
    Walk = 220,          -- 걷기 속도 = Walk 클립 샘플 위치
    Sprint = 650,        -- 질주 속도 = Jog(달리기) 클립 샘플 위치 (예전 필드 기본 속도)
    LandRunSpeed = 300,  -- 이보다 빠르게 착지하면 달리며 착지 클립
    JumpPlayRate = 1.25, -- 뛰어오름 클립을 조금 빠르게 (실제 체공 시간에 맞춘다)
    -- 캐릭터는 Space를 누르는 순간 떠오르므로, 클립의 웅크리는 준비 동작을 건너뛰고 발이 떨어지는 순간부터 튼다 (초)
    JumpStartAt = 0.30,  -- 공용 뛰어오름 (Jumping Up)
    JumpHoldSec = 0.40,  -- 뛰어오름을 이만큼만 보고 공중 루프로 넘어간다
    -- 착지 클립 앞부분(아직 공중에 떠 있는 자세)을 건너뛰어 발이 닿는 순간에 바로 무릎을 굽힌다
    LandStartAt = 0.12, LandPlayRate = 1.3,
    -- 필드 좌클릭 파동 공격: 공격 클립이 도는 동안 이동을 잠근다 (발이 미끄러지지 않게)
    AttackLockSpeed = 1.0,     -- 잠금 중 최대 속도 (cm/s). 0이면 엔진이 질주 설정을 꺼 버리므로 아주 작은 값
    AttackLockFallbackSec = 0.90, -- 공격 클립 길이를 모를 때 잠금 시간 (초)
    AttackLockMaxSec = 2.50,      -- 아주 긴 클립이라도 이 시간 뒤에는 푼다
    AttackLockEarlySec = 0.0,     -- 클립 끝보다 이만큼 일찍 풀어 마무리 동작과 걷기를 겹친다 (0 = 끝까지 잠금)
    AttackBlendIn = 0.08,      -- 이동 → 공격 크로스페이드 (초)
    AttackBlendOut = 0.18,     -- 공격 → 이동 크로스페이드 (초)
}
-- 필드 플레이어 공격 클립 길이 (액터 이름 → 초). 이동 잠금 시간에 쓴다.
-- 상태 머신 참조는 액터 스크립트가 그래프를 다시 만들면 낡으므로 상태 이름 대신 클립 길이로 잠근다
local FieldAttackLength = {}
local FieldAttackLockToken = {}

-- 파티원(heroId)별로 세트 칸을 바꾼다. 믹사모 세트에만 적용 (UAL 마네킹은 공용)
AnimSet.HeroOverrides = {
    -- 바바리안: 광폭 연타 첫 타(DoSkill)도 공격 동작. 첫 박자까지(0.75초) 안에 끝나게 빨리 튼다
    -- Ready: 자기 턴 시작(카메라가 그 캐릭터로 확대될 때) 한 번 트는 준비 동작 (DoReady)
    -- Field*: 바바리안·궁수만 필드 대기·걷기·달리기가 따로 있다 (EVO-07). 점프는 모두 공용
    junwon   = { Attack = HeroAnim("Hero_Barbarian", "BarbarianAttack"), FieldAttack = HeroAnim("Hero_Barbarian", "BarbarianAttack"),
                 Skill = HeroAnim("Hero_Barbarian", "BarbarianAttack"), SkillFitSec = 0.75, Ready = HeroAnim("Hero_Barbarian", "BarbarianReady"),
                 FieldIdle = HeroAnim("Hero_Barbarian", "BarbarianIdle"), FieldWalk = HeroAnim("Hero_Barbarian", "BarbarianWalk"),
                 FieldJog = HeroAnim("Hero_Barbarian", "BarbarianRun") },               -- 무겁고 거친 걸음
    seongmin = { Attack = Mixamo("TankerAttack"), Support = HeroAnim("Hero_WarriorTanker", "TankerTaunt"), Ready = Mixamo("TankerPaladinReady") },           -- 회피 탱커 (스킬 도발 = DoSupport)
    jonggon  = { Attack = HeroAnim("Hero_Archer", "BowAttack"), FieldAttack = HeroAnim("Hero_Archer", "BowAttack"), Ready = HeroAnim("Hero_Archer", "ArcherReady"),
                 Cast = HeroAnim("Hero_Archer", "StandingAimOverdraw"),     -- 활 딜러 (Cast = 정밀사격 차징 중 시위 당기기, IsCasting)
                 FieldIdle = Mixamo("FieldIdle02"), FieldWalk = HeroAnim("Hero_Archer", "ArcherWalk"), FieldJog = Mixamo("StandingRunForward") },                         -- 가볍고 날렵하게
    seokwon  = { Attack = Mixamo("MageCastShoot"), FieldAttack = Mixamo("MageCastShoot"), Ready = Mixamo("MageClericReady") },      -- 마법사
    seunghyun = { Attack = HeroAnim("Hero_Cleric", "ClericAttack"), FieldAttack = HeroAnim("Hero_Cleric", "ClericAttack"), Ready = Mixamo("MageClericReady") },     -- 사제
    jeonghwan = { Attack = Mixamo("TankerAttack"), FieldAttack = Mixamo("TankerAttack"), Ready = Mixamo("TankerPaladinReady") },     -- 성기사 (성민 공격과 같은 동작)
}

-- 광폭 연타(바바리안) 추가 타격: 맞힌 박자마다 공격 동작을 한 번씩 다시 튼다.
--   그래프 변수 ComboHit = 몇 번째 추가 타격인지 (jrpg_evo_combo가 전투 이벤트를 듣고 넣는다, 0이면 연타 아님)
--   N번째 타는 Combo<N> 상태: 공격 클립을 한 박자(BeatSec) 안에 끝나는 속도로, 뒤로 갈수록 Speedup만큼 더 빠르게
--   박자 간격은 jrpg_data_party SKILL_CONFIG.berserkCombo.beatIntervalMs를 읽는다 (없으면 BeatSec)
AnimSet.Combo = { BeatSec = 0.58, MaxHits = 5, Speedup = 0.10 }

local function ComboConfig()
    local beat, hits = AnimSet.Combo.BeatSec, AnimSet.Combo.MaxHits
    local ok, PartyData = pcall(require, "jrpg_data_party")
    local cfg = ok and type(PartyData) == "table" and PartyData.SKILL_CONFIG and PartyData.SKILL_CONFIG.berserkCombo
    if cfg then
        beat = (cfg.beatIntervalMs or beat * 1000) / 1000
        hits = cfg.maxExtraHits or hits
    end
    return beat, hits
end

-- 그래프에 남기는 표시. CreateAnimGraph가 다시 불리면 변수가 지워지므로 다른 스크립트가 다시 만든 것을 알 수 있다
local MarkBool = { UAL = "AnimSet_UAL", Mixamo = "AnimSet_Mixamo" }

local function FirstSkeletal(actor)
    for _, name in ipairs(actor:GetComponentNames()) do
        local comp = actor:GetComponent(name)
        if comp and comp:IsSkeletal() then return comp end
    end
end

function AnimSet.SetForMesh(path)
    if type(path) == "string" and path:find("FBX/Hero_", 1, true) then return "Mixamo" end
    return "UAL"
end

local function SetFor(actor)
    local comp = FirstSkeletal(actor)
    return AnimSet.SetForMesh(comp and comp.SkeletalMesh)
end

local function HeroMark(heroId) return "AnimSet_Hero_" .. tostring(heroId) end

-- ── 승리 모션 끝 판단 (전투 승리 후 필드 복귀를 모션이 끝날 때까지 미룬다) ──────
AnimSet.VictoryStartVar  = "AnimSet_VictoryStart"    -- Victory 상태에 들어간 GetTime() (-1 = 아직)
AnimSet.VictoryLengthVar = "AnimSet_VictoryLength"   -- Victory 클립 한 바퀴 길이 (초)

-- IsVictory를 켜기 직전에 부른다 (지난 승리 기록 지움)
function AnimSet.ResetVictory(actor)
    local graph = actor and actor:IsValid() and actor:GetAnimGraph()
    if graph then graph:SetFloat(AnimSet.VictoryStartVar, -1) end
end

-- 승리 모션을 한 바퀴 다 틀었으면 true. BuildBattle 그래프가 아니면(길이 0) 기다릴 것이 없으니 true
function AnimSet.IsVictoryDone(actor)
    local graph = actor and actor:IsValid() and actor:GetAnimGraph()
    if not graph then return true end
    local len = graph:GetFloat(AnimSet.VictoryLengthVar, 0)
    if len <= 0 then return true end
    -- 애니메이션 기능 전(T포즈로 멈춤)이면 상태 머신이 안 돌아 Victory에 못 들어간다 → 기다리지 않는다
    local comp = FirstSkeletal(actor)
    if not comp or comp.AnimationPaused then return true end
    local start = graph:GetFloat(AnimSet.VictoryStartVar, -1)
    return start >= 0 and GetTime() - start >= len
end

function AnimSet.IsBuiltFor(actor, set, heroId)
    local graph = actor:GetAnimGraph()
    if graph == nil or not graph:GetBool(MarkBool[set], false) then return false end
    return heroId == nil or graph:GetBool(HeroMark(heroId), false)
end

-- 세트 표에 파티원 덮어쓰기를 얹는다
local function Clips(set, heroId)
    local over = set == "Mixamo" and heroId and AnimSet.HeroOverrides[heroId]
    if not over then return AnimSet.Sets[set] end
    return setmetatable({}, { __index = function(_, k) return over[k] or AnimSet.Sets[set][k] end })
end

local function Mark(graph, set, heroId)
    graph:SetBool(MarkBool[set], true)
    if heroId then graph:SetBool(HeroMark(heroId), true) end
end

local function Load(graph, path)
    local seq = graph:LoadSequence(path)
    if not seq then error("AnimSet: animation not found: " .. path, 3) end
    return seq
end

function AnimSet.BuildBattle(actor, heroId)
    local set = SetFor(actor)
    local A = Clips(set, heroId)
    local graph = actor:CreateAnimGraph()
    -- FitSec: 클립이 이 시간보다 길면 이 시간 안에 끝나게 빨리 튼다 (짧으면 그대로)
    local playLength = {}   -- 상태 이름 → 실제 재생 시간(초, 재생 속도 반영)
    local function Player(state, loop, fitSec, speedup, fallbackState)
        local path = A[state]
        local seq = path and graph:LoadSequence(path) or nil
        if not seq and fallbackState then seq = Load(graph, A[fallbackState]) end
        if not seq then error("AnimSet: animation not found: " .. tostring(path), 3) end
        local rate = 1
        if fitSec and fitSec > 0 and seq.Length > fitSec then rate = seq.Length / fitSec end
        playLength[state] = seq.Length / (rate * (speedup or 1))
        return graph:SequencePlayer(seq, { Loop = loop, PlayRate = rate * (speedup or 1) })
    end

    local machine = graph:StateMachine()
    local sIdle    = machine:AddState("Idle", Player("Idle", true))
    local sAttack  = machine:AddState("Attack", Player("Attack", false), { OnExit = { Bool = "DoAttack", Value = false } })
    local sSkill   = machine:AddState("Skill", Player("Skill", false, A.SkillFitSec), { OnExit = { Bool = "DoSkill", Value = false } })
    local sCast    = machine:AddState("Cast", Player("Cast", true))
    local sShoot   = machine:AddState("Shoot", Player("Shoot", false), { OnExit = { Bool = "DoShoot", Value = false } })
    local sSupport = machine:AddState("Support", Player("Support", false), { OnExit = { Bool = "DoSupport", Value = false } })
    local sGuard   = machine:AddState("Guard", Player("Guard", true))
    local sParry   = machine:AddState("Parry", Player("Parry", false, 0.55, 1.15, "Guard"), { OnExit = { Bool = "DoParry", Value = false } })
    local sEvade      = machine:AddState("Evade", Player("Evade", false, 0.50), { OnExit = { Bool = "DoEvade", Value = false } })
    local sEvadeLeft  = machine:AddState("EvadeLeft", Player("EvadeLeft", false, 0.50, 1.0, "Evade"), { OnExit = { Bool = "DoEvadeLeft", Value = false } })
    local sEvadeRight = machine:AddState("EvadeRight", Player("EvadeRight", false, 0.50, 1.0, "Evade"), { OnExit = { Bool = "DoEvadeRight", Value = false } })
    local sRun     = machine:AddState("Run", Player("Run", true))
    local sLand    = machine:AddState("Land", Player("Land", false), { OnExit = { Bool = "DoLand", Value = false } })
    local sHit     = machine:AddState("Hit", Player("Hit", false, nil, 1.0, "HitFallback"), { OnExit = { Bool = "DoHit", Value = false } })
    local sDeath   = machine:AddState("Death", Player("Death", false))
    -- 승리: 들어간 시각을 적어 둔다 → AnimSet.IsVictoryDone이 한 바퀴 다 돌았는지 본다
    local sVictory = machine:AddState("Victory", Player("Victory", true),
        { OnEnter = function() graph:SetFloat(AnimSet.VictoryStartVar, GetTime()) end })
    graph:SetFloat(AnimSet.VictoryLengthVar, playLength.Victory or 0)
    graph:SetFloat(AnimSet.VictoryStartVar, -1)
    local sJump    = machine:AddState("Jump", Player("Jump", true))
    local sCrouch  = machine:AddState("Crouch", Player("Crouch", true))
    -- 준비 동작: 파티원별 클립이 있을 때만 (없으면 DoReady는 아무 일도 안 한다)
    local readySeq = A.Ready and graph:LoadSequence(A.Ready) or nil
    local sReady   = readySeq and machine:AddState("Ready", graph:SequencePlayer(readySeq, { Loop = false, PlayRate = 1 }),
        { OnExit = { Bool = "DoReady", Value = false } }) or nil

    -- 광폭 연타 추가 타격: 어느 상태에서든 N번째 타 상태로 바로 넘어간다 (들어가면 DoAttack을 끈다)
    local beatSec, maxHits = ComboConfig()
    local function ComboHit() return math.floor(graph:GetFloat("ComboHit", 0) + 0.5) end
    for n = 1, maxHits do
        local sCombo = machine:AddState("Combo" .. n,
            Player("Attack", false, beatSec, 1 + AnimSet.Combo.Speedup * (n - 1)),
            { OnEnter = { Bool = "DoAttack", Value = false } })
        machine:AddTransition(nil, sCombo, function()
            return graph:GetBool("DoAttack", false) and ComboHit() == n
        end, { Priority = -1, Crossfade = 0.04 })
        machine:AddTransition(sCombo, sIdle, { Finished = true }, { Crossfade = 0.10 })
    end

    -- 기본 공격·스킬 (연타 중이 아닐 때만 기본 공격)
    machine:AddTransition(sIdle, sAttack, function()
        return graph:GetBool("DoAttack", false) and ComboHit() == 0
    end, { Crossfade = 0.08 })
    machine:AddTransition(sAttack, sIdle, { Finished = true }, { Crossfade = 0.12 })
    machine:AddTransition(sIdle, sSkill, { Bool = "DoSkill", Value = true }, { Crossfade = 0.08 })
    machine:AddTransition(sCast, sSkill, { Bool = "DoSkill", Value = true }, { Crossfade = 0.06 })
    machine:AddTransition(sSkill, sIdle, { Finished = true }, { Crossfade = 0.12 })

    -- 마법사 QTE 채널링
    machine:AddTransition(sIdle, sCast, { Bool = "IsCasting", Value = true }, { Crossfade = 0.10 })
    machine:AddTransition(sCast, sIdle, { Bool = "IsCasting", Value = false }, { Crossfade = 0.12 })

    -- 궁수 연사
    machine:AddTransition(sIdle, sShoot, { Bool = "DoShoot", Value = true }, { Crossfade = 0.05 })
    machine:AddTransition(sShoot, sIdle, { Finished = true }, { Crossfade = 0.08 })

    -- 지원·소환 손짓
    machine:AddTransition(sIdle, sSupport, { Bool = "DoSupport", Value = true }, { Crossfade = 0.08 })
    machine:AddTransition(sSupport, sIdle, { Finished = true }, { Crossfade = 0.12 })

    -- 가드·쳐내기·방향별 회피
    machine:AddTransition(sIdle, sGuard, { Bool = "IsGuarding", Value = true }, { Crossfade = 0.10 })
    machine:AddTransition(sGuard, sIdle, { Bool = "IsGuarding", Value = false }, { Crossfade = 0.10 })
    machine:AddTransition(sIdle, sParry, { Bool = "DoParry", Value = true }, { Crossfade = 0.04 })
    machine:AddTransition(sGuard, sParry, { Bool = "DoParry", Value = true }, { Crossfade = 0.04 })
    machine:AddTransition(sParry, sIdle, { Finished = true }, { Crossfade = 0.10 })
    machine:AddTransition(sIdle, sEvade, { Bool = "DoEvade", Value = true }, { Crossfade = 0.05 })
    machine:AddTransition(sGuard, sEvade, { Bool = "DoEvade", Value = true }, { Crossfade = 0.05 })
    machine:AddTransition(sEvade, sIdle, { Finished = true }, { Crossfade = 0.10 })
    machine:AddTransition(sIdle, sEvadeLeft, { Bool = "DoEvadeLeft", Value = true }, { Crossfade = 0.05 })
    machine:AddTransition(sGuard, sEvadeLeft, { Bool = "DoEvadeLeft", Value = true }, { Crossfade = 0.05 })
    machine:AddTransition(sEvadeLeft, sIdle, { Finished = true }, { Crossfade = 0.10 })
    machine:AddTransition(sIdle, sEvadeRight, { Bool = "DoEvadeRight", Value = true }, { Crossfade = 0.05 })
    machine:AddTransition(sGuard, sEvadeRight, { Bool = "DoEvadeRight", Value = true }, { Crossfade = 0.05 })
    machine:AddTransition(sEvadeRight, sIdle, { Finished = true }, { Crossfade = 0.10 })

    -- 파티 교체: 달려 나가기·달려 들어와 착지
    machine:AddTransition(sIdle, sRun, { Bool = "IsRunning", Value = true }, { Crossfade = 0.06 })
    machine:AddTransition(sGuard, sRun, { Bool = "IsRunning", Value = true }, { Crossfade = 0.06 })
    machine:AddTransition(sRun, sLand, { Bool = "DoLand", Value = true }, { Crossfade = 0.06 })
    machine:AddTransition(sRun, sIdle, { Bool = "IsRunning", Value = false }, { Crossfade = 0.10 })
    machine:AddTransition(sIdle, sLand, { Bool = "DoLand", Value = true }, { Crossfade = 0.06 })
    machine:AddTransition(sLand, sIdle, { Finished = true }, { Crossfade = 0.10 })

    -- 회피 격자: 점프(W)·웅크리기(S) — jrpg_action.lua PlayAction이 켜고 Recenter가 끈다
    machine:AddTransition(sIdle, sJump, { Bool = "IsJumping", Value = true }, { Crossfade = 0.05 })
    machine:AddTransition(sJump, sLand, { Bool = "IsJumping", Value = false }, { Crossfade = 0.06 })
    machine:AddTransition(sIdle, sCrouch, { Bool = "IsCrouching", Value = true }, { Crossfade = 0.05 })
    machine:AddTransition(sCrouch, sIdle, { Bool = "IsCrouching", Value = false }, { Crossfade = 0.10 })
    machine:AddTransition(sCrouch, sHit, { Bool = "DoHit", Value = true }, { Crossfade = 0.06 })
    machine:AddTransition(sJump, sHit, { Bool = "DoHit", Value = true }, { Crossfade = 0.06 })

    -- 자기 턴 준비 동작: 끝나면 Idle. 도중에 행동·피격·교체가 시작되면 바로 Idle로 빠져 그 행동으로 이어진다
    if sReady then
        machine:AddTransition(sIdle, sReady, { Bool = "DoReady", Value = true }, { Crossfade = 0.10 })
        machine:AddTransition(sReady, sIdle, { Finished = true }, { Crossfade = 0.15 })
        local interrupts = { "DoAttack", "DoSkill", "IsCasting", "DoShoot", "DoSupport", "IsGuarding", "DoParry",
            "DoEvade", "DoEvadeLeft", "DoEvadeRight", "IsRunning", "DoHit", "IsJumping", "IsCrouching", "IsVictory" }
        machine:AddTransition(sReady, sIdle, function()
            for _, b in ipairs(interrupts) do if graph:GetBool(b, false) then return true end end
            return false
        end, { Crossfade = 0.06 })
    end

    -- 피격·쓰러짐·승리
    machine:AddTransition(sIdle, sHit, { Bool = "DoHit", Value = true }, { Crossfade = 0.06 })
    machine:AddTransition(sGuard, sHit, { Bool = "DoHit", Value = true }, { Crossfade = 0.06 })
    machine:AddTransition(sHit, sIdle, { Finished = true }, { Crossfade = 0.12 })
    machine:AddTransition(nil, sDeath, { Bool = "IsDead", Value = true }, { Priority = -2, Crossfade = 0.10 })
    machine:AddTransition(sDeath, sIdle, { Bool = "IsDead", Value = false }, { Crossfade = 0.10 })
    machine:AddTransition(sIdle, sVictory, { Bool = "IsVictory", Value = true }, { Crossfade = 0.15 })
    machine:AddTransition(sVictory, sIdle, { Bool = "IsVictory", Value = false }, { Crossfade = 0.15 })

    machine:SetInitialState(sIdle)
    graph:SetRoot(machine)
    Mark(graph, set, heroId)
    return graph, set
end

-- jrpg_player_anim.lua(필드 플레이어)와 같은 상태·변수 이름. 그 스크립트가 UAL로 만든 그래프를 믹사모 메시에 맞게 다시 만들 때 쓴다
function AnimSet.BuildField(actor, heroId)
    local set = SetFor(actor)
    local A = Clips(set, heroId)
    local graph = actor:CreateAnimGraph()

    local move = AnimSet.FieldMove
    local locomotion = graph:CreateBlendSpace()
    locomotion:AddSample(Load(graph, A.FieldIdle), 0)
    locomotion:AddSample(Load(graph, A.FieldWalk), move.Walk)
    locomotion:AddSample(Load(graph, A.FieldJog), move.Sprint)
    -- 기본 걷기 + Shift 질주 (AMyCharacter.SetFieldMoveSpeeds, 필드 플레이어만 가진다)
    if actor.SetFieldMoveSpeeds then actor:SetFieldMoveSpeeds(move.Walk, move.Sprint) end

    local machine = graph:StateMachine()
    local sLoco = machine:AddState("Locomotion", graph:BlendSpacePlayer(locomotion, "GroundSpeed"))
    local attackSeq = Load(graph, A.FieldAttack)
    FieldAttackLength[actor.Name] = attackSeq.Length
    local sAttack = machine:AddState("Attack", graph:SequencePlayer(attackSeq, { Loop = false }),
        { OnExit = { Bool = "IsAttacking", Value = false } })
    local sInteract = machine:AddState("Interact", graph:SequencePlayer(Load(graph, A.FieldInteract), { Loop = false }),
        { OnExit = { Bool = "IsInteracting", Value = false } })
    local sHit = machine:AddState("Hit", graph:SequencePlayer(Load(graph, A.FieldHit), { Loop = false }),
        { OnExit = { Bool = "IsHit", Value = false } })

    machine:AddTransition(sLoco, sAttack, { Bool = "IsAttacking" }, { Crossfade = move.AttackBlendIn })
    machine:AddTransition(sAttack, sLoco, { Finished = true }, { Crossfade = move.AttackBlendOut })
    machine:AddTransition(sLoco, sInteract, { Bool = "IsInteracting" })
    machine:AddTransition(sInteract, sLoco, { Finished = true })
    machine:AddTransition(nil, sHit, { Bool = "IsHit" }, { Priority = -1, Crossfade = 0.1 })
    machine:AddTransition(sHit, sLoco, { Finished = true })

    -- 점프 (EVO-07): IsJumping은 AMyCharacter가 Jump에서 켜고 Landed에서 끈다. IsFalling은 엔진이 매 프레임 채운다
    --   Space → JumpStart → (클립 끝) Fall 루프 → 착지하면 Land / LandRun → Locomotion. 절벽에서 떨어지면 바로 Fall
    if A.FieldJumpStart and A.FieldFall and A.FieldLand then
        local sJump = machine:AddState("JumpStart", graph:SequencePlayer(Load(graph, A.FieldJumpStart),
            { Loop = false, PlayRate = move.JumpPlayRate, StartTime = move.JumpStartAt }))
        local sFall = machine:AddState("Fall", graph:SequencePlayer(Load(graph, A.FieldFall), { Loop = true }))
        local sLand = machine:AddState("Land", graph:SequencePlayer(Load(graph, A.FieldLand),
            { Loop = false, PlayRate = move.LandPlayRate, StartTime = move.LandStartAt }))
        local sLandRun = machine:AddState("LandRun", graph:SequencePlayer(Load(graph, A.FieldLandRun or A.FieldLand),
            { Loop = false, PlayRate = move.LandPlayRate, StartTime = move.LandStartAt }))
        local function Landed(anim) return not anim:GetBool("IsJumping") and not anim:GetBool("IsFalling") end
        local function Fast(anim) return anim:GetFloat("GroundSpeed") > move.LandRunSpeed end

        machine:AddTransition(sLoco, sJump, { Bool = "IsJumping" }, { Crossfade = 0.06 })
        machine:AddTransition(sLoco, sFall, { Bool = "IsFalling" }, { Crossfade = 0.15 })
        machine:AddTransition(sJump, sLandRun, function(anim) return Landed(anim) and Fast(anim) end, { Crossfade = 0.08 })
        machine:AddTransition(sJump, sLand, Landed, { Crossfade = 0.08 })
        machine:AddTransition(sJump, sFall, function(_, elapsed) return elapsed > move.JumpHoldSec end, { Crossfade = 0.15 })
        machine:AddTransition(sJump, sFall, { Finished = true }, { Crossfade = 0.12 })
        machine:AddTransition(sFall, sLandRun, function(anim) return Landed(anim) and Fast(anim) end, { Crossfade = 0.06 })
        machine:AddTransition(sFall, sLand, Landed, { Crossfade = 0.06 })
        -- 착지 클립은 끝까지 보지 않는다: 이동을 다시 시작하면 바로 걷기·달리기로
        machine:AddTransition(sLand, sLoco, { Finished = true }, { Crossfade = 0.15 })
        machine:AddTransition(sLand, sLoco, function(anim, elapsed) return elapsed > 0.18 and anim:GetFloat("GroundSpeed") > 40 end, { Crossfade = 0.15 })
        machine:AddTransition(sLandRun, sLoco, function(_, elapsed) return elapsed > 0.30 end, { Crossfade = 0.20 })
        machine:AddTransition(sLand, sJump, { Bool = "IsJumping" }, { Crossfade = 0.06 })
        machine:AddTransition(sLandRun, sJump, { Bool = "IsJumping" }, { Crossfade = 0.06 })
    end
    machine:SetInitialState(sLoco)

    graph:SetRoot(machine)
    Mark(graph, set, heroId)
    return graph, set
end

local function SetFieldSpeeds(actor, walk, sprint)
    if actor and actor:IsValid() and actor.SetFieldMoveSpeeds then
        pcall(actor.SetFieldMoveSpeeds, actor, walk, sprint)
    end
end

-- 필드 공격 동안 이동을 잠근다. 공격 클립 길이(+들어가는 보간)만큼 기다린 뒤 원래 속도로 되돌린다.
-- 연타하면 앞선 잠금은 새 잠금에 넘기고 조용히 끝난다.
function AnimSet.LockFieldMoveDuringAttack(actor)
    if not (actor and actor:IsValid() and actor.SetFieldMoveSpeeds) then return end
    local move = AnimSet.FieldMove
    local key = actor.Name
    local clip = FieldAttackLength[key]
    local lockSec = (clip and clip > 0) and (clip + move.AttackBlendIn - move.AttackLockEarlySec)
        or move.AttackLockFallbackSec
    lockSec = math.min(math.max(lockSec, 0.1), move.AttackLockMaxSec)
    local token = {}
    FieldAttackLockToken[key] = token
    SetFieldSpeeds(actor, move.AttackLockSpeed, move.AttackLockSpeed)
    StartCoroutine(function()
        local t = 0.0
        while t < lockSec do
            wait_frame()
            if FieldAttackLockToken[key] ~= token or not actor:IsValid() then return end
            t = t + GetDeltaTime()
        end
        FieldAttackLockToken[key] = nil
        SetFieldSpeeds(actor, move.Walk, move.Sprint)
    end)
end

return AnimSet
