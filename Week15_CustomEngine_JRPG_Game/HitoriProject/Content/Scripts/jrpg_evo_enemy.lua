-- ============================================================================
-- jrpg_evo_enemy.lua — 적 겉모습: 도형 ↔ 메시 (담당: B, EVO-04)
-- ============================================================================
-- 스태틱 메시 기능(보스 4 처치) 전에는 적이 기본 도형을 조합한 모양으로 보이고, 이후에는 적 모델(Enemy.Models)이 보인다.
--   보스 N은 기능 N에 맞춘 모델, 잡몹은 적 종류마다 잡몹 모델 중 하나를 무작위로 (한 판 동안 유지).
--   리깅된 모델은 적 스켈레탈 메시를 바꾸고 적 전용 애니 그래프를 만든다. 리깅 없는 모델은 스태틱 메시를 붙인다.
-- 보스 4는 "실제 모델을 가진 적"이라 보스 예외(Evo.SetAlwaysOn)로 처음부터 메시가 보인다.
--   일반 몹   : 회색 막대 두 개를 엇갈린 X자 + 가운데 검은 상자
--               2D(탑뷰)에서는 바닥에 눕힌 X, 3D부터는 아군 쪽을 보고 선 X (어느 카메라에서든 X로 읽히게)
--   보스      : 검은 구 + 사방 가시 4개 + 위로 솟은 뿔 3개 (가시 박힌 기뢰 같은 모양)
--   최종 보스 : 보스 모양에 가시가 8개, 몸은 짙은 보라 (빨강은 위험 칸 전용이라 쓰지 않는다)
-- 색은 기획 3.3 규칙대로 회색·검정 톤. 피격 깜빡임·쓰러짐 회색은 jrpg_evo_look이 도형에도 칠한다.
--
-- 씬은 고치지 않는다. 실행 중에 적 액터에 "EvoEnemy_<n>" 스태틱 메시 컴포넌트를 붙인다.
--   전투  BattleEnemy / BattleEnemy_2 / BattleEnemy_3  ← jrpg_battle의 Battle.enemies[1~3] (읽기만)
--   필드  ENCOUNTER_DB[].actorName 액터 (Enemy_Goblin 등) ← jrpg_data_enemy (읽기만, 모습은 조우의 대표 적)
--
--   Enemy.InitScene()            씬 시작 때 한 번 (디렉터가 부른다)
--   Enemy.Tick(dt)               매 프레임 (디렉터가 부른다). 자리의 적이 바뀌거나 2D↔3D가 바뀌면 다시 입힌다
--   Enemy.Apply(actor, kind, scale, model)   이 액터를 이 모양·모델로 (kind = "mob" | "boss" | "final", model = Enemy.Models 키, 테스트용)
--   Enemy.Models / BossModels / MobModels   모델 표 (크기·방향·텍스처·애니)
--   Enemy.Layouts                모양 표 (크기 m, 적 scale이 곱해진다)
-- ============================================================================

local Evo = require("jrpg_evolution")
local Look = require("jrpg_evo_look")

local Enemy = {}

Enemy.PartPrefix = "EvoEnemy_"

-- 기본 도형 메시의 원래 크기 (jrpg_evo_hero와 같다). Cone은 바닥 가운데가 원점이고 +Z로 솟는다
local MeshInfo = {
    Cube     = { W = 1, H = 1 },
    Sphere   = { W = 2, H = 2 },
    Cylinder = { W = 2, H = 1 },
    Cone     = { W = 2, H = 1 },
    Capsule  = { W = 1, H = 2 },
}

local Gray  = { 0.40, 0.40, 0.42 }
local Black = { 0.06, 0.06, 0.07 }
local Spike = { 0.55, 0.55, 0.58 }
local Pale  = { 0.80, 0.80, 0.84 }
local Violet = { 0.26, 0.12, 0.38 }

-- 부품: Mesh, Size = { X, Y, Z } m, Z = 부품 원점 높이(발바닥 기준), Rot = { pitch, yaw, roll }, Color
-- 모든 부품의 원점이 몸 가운데 축(X=Y=0)에 있어서 액터와 같이 돌 때 위치는 그대로 둬도 된다.
-- 가시(Cone)는 바닥을 몸 가운데에 두고 마주 보는 쌍으로만 놓는다 → 회전 부호가 어느 쪽이든 같은 모양이 된다
local function Spikes(count, startYaw, size, z, color)
    local list = {}
    for i = 0, count - 1 do
        table.insert(list, { Mesh = "Cone", Size = size, Z = z, Rot = { 90, startYaw + i * 360 / count, 0 }, Color = color })
    end
    return list
end

local function Join(...)
    local out = {}
    for _, list in ipairs({ ... }) do for _, p in ipairs(list) do table.insert(out, p) end end
    return out
end

local BossCoreZ = 1.15
local Boss01Tex = "Content/Evo/Enemies/Boss01/T_Boss01_Pattern.png"
local White = { 1.0, 1.0, 1.0 }
local ToneDark = { 0.22, 0.23, 0.27 }
local ToneMid  = { 0.52, 0.55, 0.62 }
local ToneLit  = { 0.86, 0.90, 0.96 }

local function BossLayout(coreColor, spikeCount, spikeColor, baseTex)
    local parts = Join(
        { { Mesh = "Sphere", Size = { 1.4, 1.4, 1.4 }, Z = BossCoreZ, Rot = { 0, 0, 0 }, Color = coreColor, BaseTex = baseTex } },
        Spikes(spikeCount, 45, { 0.5, 0.5, 1.75 }, BossCoreZ, spikeColor),
        {
            { Mesh = "Cone", Size = { 0.55, 0.55, 1.65 }, Z = BossCoreZ, Rot = { 0, 0, 0 },    Color = Pale, BaseTex = baseTex },   -- 정수리 뿔
            { Mesh = "Cone", Size = { 0.38, 0.38, 1.45 }, Z = BossCoreZ, Rot = { 35, 90, 0 },  Color = Pale, BaseTex = baseTex },   -- 양옆 뿔 (좌우 쌍)
            { Mesh = "Cone", Size = { 0.38, 0.38, 1.45 }, Z = BossCoreZ, Rot = { -35, 90, 0 }, Color = Pale, BaseTex = baseTex },
        })
    if baseTex then
        for _, p in ipairs(parts) do p.BaseTex = baseTex end
    end
    return parts
end

-- 보스 2(3D 보스) 및 보스 3(1+2 결합)용 입체 다면체 도형:
-- 2D 직교 탑뷰에서도 3면의 밝기 차이와 대각선 기울기(Pitch/Roll 35도)로 확연한 3D 입체감이 드러난다.
local function Boss3DLayout(baseTex)
    local c1 = baseTex and { 0.65, 0.68, 0.75 } or ToneDark
    local c2 = baseTex and { 0.90, 0.92, 0.96 } or ToneMid
    local c3 = baseTex and White or ToneLit
    return {
        -- 하단 어두운 받침 (비스듬히 눕힌 다각형 베이스)
        { Mesh = "Cube", Size = { 1.55, 1.55, 0.42 }, Z = 0.42, Rot = { 12, 22, 12 },  Color = c1, BaseTex = baseTex },
        -- 중단 입체 다이아몬드 큐브 (3축 대각선 기울기 → 2D 탑뷰에서도 3면이 동시에 보임)
        { Mesh = "Cube", Size = { 1.25, 1.25, 1.25 }, Z = 1.20, Rot = { 35, 45, 35 },  Color = c2, BaseTex = baseTex, Spin = 26 },
        -- 중단 교차 큐브 (반대 각도로 겹쳐 복합 팔면체 실루엣)
        { Mesh = "Cube", Size = { 1.05, 1.05, 1.05 }, Z = 1.20, Rot = { -35, 0, 35 },  Color = c1, BaseTex = baseTex, Spin = -20 },
        -- 상단 밝은 코어 결정체 (명암 대비로 높이감 강조)
        { Mesh = "Cube", Size = { 0.68, 0.68, 0.68 }, Z = 1.98, Rot = { 45, 45, 45 },  Color = c3, BaseTex = baseTex, Spin = 42 },
        -- 사방 입체 모서리 돌기 (원뿔 4개)
        { Mesh = "Cone", Size = { 0.42, 0.42, 1.55 }, Z = 1.20, Rot = { 65, 45, 0 },   Color = c3, BaseTex = baseTex, Spin = 26 },
        { Mesh = "Cone", Size = { 0.42, 0.42, 1.55 }, Z = 1.20, Rot = { 65, 135, 0 },  Color = c3, BaseTex = baseTex, Spin = 26 },
        { Mesh = "Cone", Size = { 0.42, 0.42, 1.55 }, Z = 1.20, Rot = { 65, 225, 0 },  Color = c3, BaseTex = baseTex, Spin = 26 },
        { Mesh = "Cone", Size = { 0.42, 0.42, 1.55 }, Z = 1.20, Rot = { 65, 315, 0 },  Color = c3, BaseTex = baseTex, Spin = 26 },
    }
end

-- Flat = 2D 탑뷰 (위에서 보이는 모양), Stand = 3D (아군 쪽에서 보이는 모양)
Enemy.Layouts = {
    mob = {
        Flat = {
            { Mesh = "Cube", Size = { 1.7, 0.34, 0.5 },   Z = 0.25, Rot = { 0, 45, 0 },  Color = Gray },
            { Mesh = "Cube", Size = { 1.7, 0.34, 0.5 },   Z = 0.25, Rot = { 0, -45, 0 }, Color = Gray },
            { Mesh = "Cube", Size = { 0.46, 0.46, 0.62 }, Z = 0.31, Rot = { 0, 45, 0 },  Color = Black },
        },
        Stand = {
            { Mesh = "Cube", Size = { 0.34, 0.34, 1.7 },  Z = 0.95, Rot = { 0, 0, 45 },  Color = Gray },
            { Mesh = "Cube", Size = { 0.34, 0.34, 1.7 },  Z = 0.95, Rot = { 0, 0, -45 }, Color = Gray },
            { Mesh = "Cube", Size = { 0.48, 0.48, 0.48 }, Z = 0.95, Rot = { 0, 0, 45 },  Color = Black },
        },
    },
    boss       = { Flat = BossLayout(Black, 4, Spike), Stand = BossLayout(Black, 4, Spike) },
    boss_tex   = { Flat = BossLayout(White, 4, White, Boss01Tex), Stand = BossLayout(White, 4, White, Boss01Tex) },
    boss_3d    = { Flat = Boss3DLayout(nil), Stand = Boss3DLayout(nil) },
    boss_audio = { Flat = Boss3DLayout(Boss01Tex), Stand = Boss3DLayout(Boss01Tex) },
    final      = { Flat = BossLayout(Violet, 8, Pale), Stand = BossLayout(Violet, 8, Pale) },
}

-- 적 데이터 → 모양 (보스 1=텍스처, 보스 2=3D 입체 도형, 보스 3=1+2 결합)
local function BossKindFor(t)
    local key = t and (t.bossException or t.unlockFeature)
    if key == "texture" then return "boss_tex" end
    if key == "3d"      then return "boss_3d" end
    if key == "audio"   then return "boss_audio" end
    return "boss"
end

local function KindOf(t)
    if not t then return "mob" end
    if t.isFinalBoss ~= nil then                       -- 전투 인스턴스: 전투 코드가 이미 정해 둔 값
        return t.isFinalBoss and "final" or (t.isBoss and BossKindFor(t) or "mob")
    end
    if t.kind == "final_boss" then return "final" end   -- 적 데이터 템플릿
    if t.kind == "boss" then return BossKindFor(t) end
    if t.isBoss then return "final" end
    return "mob"
end


-- ── 적 모델 (스태틱 메시 기능부터) ──
-- Skeletal = 적 액터의 스켈레탈 메시를 이 메시로 바꾼다 / Static = 스태틱 메시 컴포넌트를 붙이고 스켈레탈은 숨긴다
-- Size     = 모델의 가장 긴 변을 이 길이(m)로 맞춘다 (모델마다 단위가 달라 실행 중에 크기를 재서 맞춘다)
-- Yaw      = 모델 정면을 액터 정면(+X)에 맞추는 각도. 임포트한 모델이 옆이나 뒤를 보면 여기만 고친다
-- Color    = 텍스처에 곱할 색 (보스 7 거미는 어둡게)
-- Textures = 임포트 때 빠진 텍스처 채우기. Slot = 머티리얼 슬롯 이름(없으면 모든 빈 슬롯), Base/Normal = 텍스처
-- Clips    = 애니 (5단계 애니메이션 기능부터 재생). 없으면 기본 자세로 서 있고, 이동·피격은 대체 연출이 맡는다
local F = "Content/FBX/"
local PhobosClip = "FBX/Boss_Phobos/Boss_Phobos_zbs_phobos_qc_skeleton_"
local SpiderTextures = {
    { Slot = "brain", Base = F .. "Mob_Spider/Textures/T_spiderBrain_A.png", Normal = F .. "Mob_Spider/Textures/T_spiderBrain_N.png" },
    { Base = F .. "Mob_Spider/Textures/T_spider_A.png", Normal = F .. "Mob_Spider/Textures/T_spider_N.png" },
}
local SpiderClips = { Idle = "FBX/Mob_Spider/Mob_Spider_Walk.anim.bin", IdleRate = 0.35, Attack = "FBX/Mob_Spider/Mob_Spider_Attack.anim.bin" }

Enemy.Models = {
    -- 보스
    Boss_Orc     = { Static = "FBX/Boss_Orc/Boss_Orc_Static.fbx.bin", Size = 2.8,
                     Textures = { { Base = F .. "Boss_Orc/Textures/texture_0.png" } } },
    Boss_Phobos  = { Skeletal = "FBX/Boss_Phobos/Boss_Phobos.fbx.bin", Size = 3.0,
                     Textures = { { Slot = "b01", Base = F .. "Boss_Phobos/Textures/boss_b01.png" },
                                  { Slot = "b02", Base = F .. "Boss_Phobos/Textures/boss_b02.png" },
                                  { Slot = "b03", Base = F .. "Boss_Phobos/Textures/boss_b03.png" },
                                  { Base = F .. "Boss_Phobos/Textures/boss_b01.png" } },
                     Clips = { Idle = PhobosClip .. "zbs_idle1.anim.bin", Attack = PhobosClip .. "zbs_attack_justiceSwing.anim.bin",
                               Skill = PhobosClip .. "zbs_attack_shockwave.anim.bin", Hit = PhobosClip .. "gutshot.anim.bin" } },
    Boss_Slasher = { Skeletal = "FBX/Boss_Slasher/Boss_Slasher.fbx.bin", Size = 2.8,
                     Textures = { { Slot = "saw1", Base = F .. "Boss_Slasher/Textures/saw1.png" },
                                  { Slot = "saw2", Base = F .. "Boss_Slasher/Textures/saw2.png" },
                                  { Base = F .. "Boss_Slasher/Textures/Slasher_D.png", Normal = F .. "Boss_Slasher/Textures/Slasher_N.png" } },
                     Clips = { Idle    = "FBX/Boss_Slasher/Boss_Slasher_Attack1.anim.bin", IdleRate = 0.0,
                               Attack  = "FBX/Boss_Slasher/Boss_Slasher_Attack1.anim.bin",
                               Attack2 = "FBX/Boss_Slasher/Boss_Slasher_Attack2.anim.bin",
                               Attack3 = "FBX/Boss_Slasher/Boss_Slasher_Attack3.anim.bin",
                               Skill   = "FBX/Boss_Slasher/Boss_Slasher_StrongAttack.anim.bin",
                               Death   = "FBX/Boss_Slasher/Boss_Slasher_Death.anim.bin" },
                     -- 대기 클립이 없다: Attack1 첫 자세에 상체 숨쉬기 흔들림을 얹는다 (대기 클립을 구하면 Clips.Idle만 바꾸고 이 줄을 지운다)
                     ProcIdle = { Bone = "Spine1", Amp = 4.0, SideAmp = 2.0, Speed = 1.8 } },
    Boss_Warrok  = { Skeletal = "FBX/Boss_Warrok/Boss_Warrok.fbx.bin", Size = 6.4,   -- 그림자 군주: 3.2에서 2배
                     Textures = { { Base = F .. "Boss_Warrok/Textures/bear_diffuse.png", Normal = F .. "Boss_Warrok/Textures/bear_normal.png" } },
                     Clips = { Idle   = "FBX/Boss_Warrok/Boss_Warrok_Idle1.anim.bin",
                               Attack = "FBX/Boss_Warrok/Boss_Warrok_Swipe.anim.bin",
                               Skill  = "FBX/Boss_Warrok/Boss_Warrok.anim.bin",
                               Death  = "FBX/Boss_Warrok/Boss_Warrok_Death.anim.bin" } },
    Boss_IceElemental = { Skeletal = "FBX/Boss_IceElemental/Boss_IceElemental.fbx.bin", Size = 3.2, DissolveFx = 2,
                          Textures = { { Base = F .. "Boss_IceElemental/Textures/albedo2.png", Normal = F .. "Boss_IceElemental/Textures/normal.png" } },
                          Aura = "Evo/Effects/BossAura/PS_BossParticleAura.particle",
                          Clips = { Idle    = "FBX/Boss_IceElemental/Boss_IceElemental_Idle.anim.bin",
                                    Attack  = "FBX/Boss_IceElemental/Boss_IceElemental_Attack1.anim.bin",
                                    Attack2 = "FBX/Boss_IceElemental/Boss_IceElemental_Attack2.anim.bin",
                                    Attack3 = "FBX/Boss_IceElemental/Boss_IceElemental_Attack3.anim.bin",
                                    Skill   = "FBX/Boss_IceElemental/Boss_IceElemental_Attack3.anim.bin" } },
    Boss_Dragon  = { Skeletal = "FBX/Boss_Dragon/Boss_Dragon.fbx.bin", Size = 9.2, DissolveFx = 3,   -- 대지의 조율자: 4.6에서 2배
                     Textures = { { Slot = "head", Base = F .. "Boss_Dragon/Textures/head_Base_Color.png", Normal = F .. "Boss_Dragon/Textures/head_Normal.png" },
                                  { Slot = "horn", Base = F .. "Boss_Dragon/Textures/horn_Base_Color.png", Normal = F .. "Boss_Dragon/Textures/horn_Normal.png" },
                                  { Base = F .. "Boss_Dragon/Textures/body_Base_Color.png", Normal = F .. "Boss_Dragon/Textures/body_Normal.png" } },
                     Clips = { Idle    = "FBX/Boss_Dragon/Boss_Dragon_Idle.anim.bin",
                               Attack  = "FBX/Boss_Dragon/Boss_Dragon_Attack1.anim.bin",
                               Attack2 = "FBX/Boss_Dragon/Boss_Dragon_Attack2.anim.bin",
                               Attack3 = "FBX/Boss_Dragon/Boss_Dragon_Attack3.anim.bin",
                               SkillIntro = "FBX/Boss_Dragon/Boss_Dragon_Roar.anim.bin",   -- 스킬 = 포효 → 날며 브레스
                               Skill   = "FBX/Boss_Dragon/Boss_Dragon_Skill.anim.bin" },
                     MouthBone = "mouse1" },                                           -- 브레스가 나오는 입 본
    Boss_Final   = { Static = "FBX/Boss_Final/Boss_Final_Static.fbx.bin", Size = 3.4,
                     DissolveFx = 2,
                     FloatIdle = { Height = 0.70, Amp = 0.22, Speed = 2.0 },
                     RangedFloat = true,
                     Aura = "Evo/Effects/BossAura/PS_FinalBossAura.particle",
                     Textures = { { Base = F .. "Boss_Final/Textures/Boss_Final_D.png", Normal = F .. "Boss_Final/Textures/Boss_Final_N.png" } } },
    -- 잡몹 (5종: 공격 클립이 없는 몹은 jrpg_action의 몸통박치기 트윈으로 자동 대체)
    Mob_Spider   = { Skeletal = "FBX/Mob_Spider/Mob_Spider.fbx.bin", Size = 4.8, BackOffset = 1.6, Textures = SpiderTextures, Clips = SpiderClips },
    Mob_Puppet   = { Skeletal = "FBX/Mob_Puppet/Mob_Puppet.fbx.bin", Size = 2.0,
                     Textures = { { Base = F .. "Mob_Puppet/Textures/CHAR_TEX_Marrionette__BaseColor.png",
                                    Normal = F .. "Mob_Puppet/Textures/CHAR_TEX_Marrionette__Normal.png" } },
                     Clips = { Idle   = "FBX/Mob_Puppet/Mob_Puppet_RIG_Marionette_Puppet_Walk_01_RIG_Marionette.anim.bin", IdleRate = 0.55,
                               Attack = "FBX/Mob_Puppet/Mob_Puppet_RIG_Marionette_Puppet_Jumpscare_01_RIG_Marionette.anim.bin" } },
    Mob_Beetle   = { Skeletal = "FBX/Mob_Beetle/Mob_Beetle.fbx.bin", Size = 1.7,
                     Textures = { { Base = F .. "Mob_Beetle/Textures/Image_0.png", Normal = F .. "Mob_Beetle/Textures/Image_2.png" } },
                     Clips = { Idle = "FBX/Mob_Beetle/Mob_Beetle.anim.bin", IdleRate = 0.6 } },
    Mob_Yellow   = { Skeletal = "FBX/Mob_Yellow/Mob_Yellow.fbx.bin", Size = 1.8,
                     Textures = { { Base = F .. "Mob_Yellow/Textures/creature1Albedo.png" } },
                     Clips = { Idle   = "FBX/Mob_Yellow/Mob_Yellow_creature1Idle.anim.bin",
                               Attack = "FBX/Mob_Yellow/Mob_Yellow_creature1Attack1.anim.bin",
                               Death  = "FBX/Mob_Yellow/Mob_Yellow_creature1Die.anim.bin" } },
    Mob_Rocky    = { Skeletal = "FBX/Mob_Rocky/Mob_Rocky.fbx.bin", Size = 1.9,
                     Textures = { { Base = F .. "Mob_Rocky/Textures/DefaultMaterial_Base_color_1001.png",
                                    Normal = F .. "Mob_Rocky/Textures/DefaultMaterial_Normal_1001.png" } },
                     Clips = { Idle   = "FBX/Mob_Rocky/Mob_Rocky_Idle.anim.bin",
                               Attack = "FBX/Mob_Rocky/Mob_Rocky_Attack.anim.bin",
                               Death  = "FBX/Mob_Rocky/Mob_Rocky_Death.anim.bin" } },
}

-- 보스 N = 기능 N (적 데이터의 bossException / unlockFeature 키)
Enemy.BossModels = {
    static_mesh = "Boss_Orc",          -- 보스 4 실제 모델 (애니 기능 전이라 정지 모델)
    anim        = "Boss_Phobos",       -- 보스 5 애니메이션
    light       = "Boss_Slasher",      -- 보스 6 빛·노멀 맵
    shadow      = "Boss_Warrok",       -- 보스 7 그림자 군주 (점프 어택)
    particle    = "Boss_IceElemental", -- 보스 8 이펙트 휘감기 (원소 폭풍)
    terrain     = "Boss_Dragon",       -- 보스 9 지형
}
Enemy.BossFallback = { "Boss_Orc", "Boss_Phobos", "Boss_Slasher", "Boss_Warrok", "Boss_IceElemental", "Boss_Dragon" }
Enemy.FinalModel = "Boss_Final"
-- 보스 바닥 맞춤 (대기 애니메이션 자세 기준). 모델별로 FootSink를 두면 그 값이 우선한다
Enemy.GroundSnap = {
    WaitFrames = 6,     -- 메시를 맞춘 뒤 대기 클립이 자세를 잡을 때까지 기다리는 프레임
    SampleFrames = 20,  -- 이 프레임 동안 가장 낮은 본 높이를 모은다 (대기 클립의 오르내림 중 가장 낮은 값)
    FootSink = 0.0,     -- 가장 낮은 본(발목·발가락)에서 발바닥까지 두께만큼 더 내린다 (m). 파묻히면 줄인다
}
Enemy.MobModels = { "Mob_Spider", "Mob_Puppet", "Mob_Beetle", "Mob_Yellow", "Mob_Rocky" }
Enemy.MobById = {
    s4_mob_echo   = "Mob_Yellow",
    s5_mob_blade  = "Mob_Beetle",
    s6_mob_feint  = "Mob_Puppet",
    s7_mob_glare  = "Mob_Yellow",
    s8_mob_drop   = "Mob_Spider",
    s9_mob_elem   = "Mob_Rocky",
}
Enemy.DefaultHitFrac = 0.45   -- 클립 안에서 맞는 순간을 모를 때: 길이의 45% 지점 (Models.<이름>.HitSec로 클립마다 고친다)
Enemy.MobSizeJitter = 0.12                                      -- 같은 모델끼리도 덜 똑같아 보이게 크기 ±12%
Enemy.ModelCompName = "EvoEnemyModel"

local function StringHash(s)
    local h = 0
    for i = 1, #s do h = (h * 31 + s:byte(i)) % 2147483647 end
    return h
end

local function ModelFor(t, kind)
    if kind == "final" then return Enemy.FinalModel end
    local id = tostring(t and t.id or "?")
    if kind == "boss" or kind == "boss_tex" or kind == "boss_3d" or kind == "boss_audio" then
        local key = t and (t.bossException or t.unlockFeature)
        if key and Enemy.BossModels[key] then return Enemy.BossModels[key] end
        return Enemy.BossFallback[StringHash(id) % #Enemy.BossFallback + 1]
    end
    if Enemy.MobById[id] then return Enemy.MobById[id] end
    return Enemy.MobModels[StringHash(id) % #Enemy.MobModels + 1]
end

local function FindSkeletal(actor)
    for _, name in ipairs(actor:GetComponentNames()) do
        local comp = actor:GetComponent(name)
        if comp and comp:IsSkeletal() then return comp end
    end
end

-- 액터 UUID → { Actor, Skeletal, Parts, Kind, Scale, Mode, LockedYaw, Model, ModelComp, Fit, ScaleFix, Jitter }
local Dressed = {}

local function ModeFor(actor)
    return Evo.HasFor(actor, "3D") and "Stand" or "Flat"
end

-- 2D에서는 도형 방향을 화면 축에 고정한다 (jrpg_evo_hero와 같다). 3D부터는 액터와 같이 돈다
local function WantYaw(actor)
    if Evo.HasFor(actor, "3D") then return 0 end
    return (GetTopDownYaw() - actor.Rotation.yaw) % 360
end

local function PlaceParts(entry, spinAngle)
    local layout = Enemy.Layouts[entry.Kind][entry.Mode]
    local yaw = WantYaw(entry.Actor)
    local s = entry.Scale
    local feet = entry.FeetPos or FVector(0, 0, 0)
    local spin = spinAngle or 0
    for i, comp in ipairs(entry.Parts) do
        local p = layout[i]
        if p and comp:IsValid() then
            local info = MeshInfo[p.Mesh]
            entry.Actor:SetComponentRelativeScale(comp.Name, FVector(p.Size[1] * s / info.W, p.Size[2] * s / info.W, p.Size[3] * s / info.H))
            comp.Location = FVector(feet.x, feet.y, feet.z + p.Z * s)
            local extraYaw = p.Spin and (spin * p.Spin) or 0
            comp.Rotation = FRotator(p.Rot[1], p.Rot[2] + yaw + extraYaw, p.Rot[3])
        end
    end
    entry.LockedYaw = yaw
end

-- 모델 컴포넌트: 스켈레탈 모델은 원래 스켈레탈, 스태틱 모델은 새로 붙인 컴포넌트
local function ModelComp(entry)
    local model = entry.Model and Enemy.Models[entry.Model]
    if not model then return nil end
    if model.Static then return entry.ModelComp end
    return entry.Skeletal
end

local function ShowVersion(entry)
    if not entry.Actor:IsValid() then return end
    local mesh = Evo.HasFor(entry.Actor, "StaticMesh")
    local count = #Enemy.Layouts[entry.Kind][entry.Mode]
    for i, comp in ipairs(entry.Parts) do
        local want = (not mesh) and i <= count
        if comp:IsValid() and comp.Visible ~= want then comp.Visible = want end
    end
    local model = entry.Model and Enemy.Models[entry.Model]
    local g = entry.Actor:GetAnimGraph()
    local dissolvedDead = g and g:GetBool("IsDead", false) and (model and (model.DissolveFx or 0) > 0)
    local showSkeletal = mesh and (not dissolvedDead) and (model == nil or model.Skeletal ~= nil)
    if entry.Skeletal and entry.Skeletal:IsValid() and entry.Skeletal.Visible ~= showSkeletal then entry.Skeletal.Visible = showSkeletal end
    if entry.ModelComp and entry.ModelComp:IsValid() then
        local showStatic = mesh and (not dissolvedDead) and model ~= nil and model.Static ~= nil
        if entry.ModelComp.Visible ~= showStatic then entry.ModelComp.Visible = showStatic end
    end
end

-- 명시된 텍스처 규칙을 슬롯 이름(대소문자 무시 부분 일치 + 폴백)으로 강제 적용한다
local function FillTextures(comp, rules)
    if not rules then return end
    local num = comp:GetNumMaterials()
    for slot = 0, num - 1 do
        local slotName = string.lower(tostring(comp.GetMaterialSlotName and comp:GetMaterialSlotName(slot) or ""))
        for _, rule in ipairs(rules) do
            local want = rule.Slot and string.lower(rule.Slot) or nil
            if want == nil or slotName:find(want, 1, true) ~= nil then
                if rule.Base then
                    local ok, err = pcall(comp.SetMaterialTexture, comp, slot, "BaseColorTexture", rule.Base)
                    if not ok then print("[EvoEnemy] BaseColorTexture error: " .. tostring(err)) end
                end
                if rule.Normal then
                    local ok, err = pcall(comp.SetMaterialTexture, comp, slot, "NormalTexture", rule.Normal)
                    if not ok then print("[EvoEnemy] NormalTexture error: " .. tostring(err)) end
                end
                break
            end
        end
    end
end

-- 적 전용 애니 그래프. 전투 코드가 쓰는 변수 이름(DoAttack·DoSkill·DoHit·IsDead)을 그대로 쓴다.
-- 클립이 없는 모델은 빈 그래프 → 기본 자세 (다른 스켈레톤의 UAL 그래프가 남지 않게)
local function GraphMark(name) return "AnimSet_Enemy_" .. name end

local function BuildGraph(actor, name)
    local model = Enemy.Models[name]
    local graph = actor:CreateAnimGraph()
    graph:SetBool(GraphMark(name), true)
    local C = model.Clips
    local deathClip = C and (C.Death or C.Hit) or nil
    graph:SetBool("AnimSet_HasAttack", C ~= nil and C.Attack ~= nil)
    graph:SetBool("AnimSet_HasDeath", deathClip ~= nil)
    graph:SetBool("AnimSet_HasHit", C ~= nil and C.Hit ~= nil)   -- 없으면 jrpg_action이 깜빡임·흔들림·넉백 트윈으로 대신한다
    graph:SetFloat("AnimSet_DissolveFx", model.DissolveFx or 0)
    if not (C and C.Idle) then return end
    local function Player(path, loop, rate)
        local seq = graph:LoadSequence(path)
        if not seq then error("EvoEnemy: animation not found: " .. path) end
        return graph:SequencePlayer(seq, { Loop = loop, PlayRate = rate or 1 }), (seq.Length or 0)
    end
    -- 공격 bool마다 "신호를 켠 뒤 실제로 맞는 순간까지(ms)"를 그래프에 남긴다. 전투(jrpg_battle)가 이만큼 앞서 모션을 튼다
    --   model.HitSec[클립 키] = 클립 안에서 맞는 순간(초). 없으면 클립 길이 × HitFrac (기본 0.45)
    local H = model.HitSec or {}
    local function SetHitMs(boolName, len, key, introSec)
        local sec = H[key] or (len * (model.HitFrac or Enemy.DefaultHitFrac))
        graph:SetFloat("AnimSet_HitMs_" .. boolName, ((introSec or 0) + sec) * 1000)
    end
    -- 어느 상태에서든 (재생 중인 공격을 끊고) 바로 들어간다. 쓰러진 뒤에는 막는다
    local function Signal(boolName)
        return function(anim) return anim:GetBool(boolName) and not anim:GetBool("IsDead") end
    end
    local machine = graph:StateMachine()
    local sIdle = machine:AddState("Idle", (Player(C.Idle, true, C.IdleRate)))
    if C.Attack then
        -- 연타는 타격마다 다른 상태(Attack → Attack2 → Attack3)로 들어가 앞 휘두름을 끊고 바로 시작한다.
        -- 2·3타 클립이 없으면 앞 클립을 다시 써서, 같은 동작 연타도 매 타격 새로 휘두른다
        local key2 = C.Attack2 and "Attack2" or "Attack"
        local key3 = C.Attack3 and "Attack3" or key2
        for _, a in ipairs({ { "Attack", "DoAttack", "Attack" }, { "Attack2", "DoAttack2", key2 }, { "Attack3", "DoAttack3", key3 } }) do
            local node, len = Player(C[a[3]], false)
            local st = machine:AddState(a[1], node, { OnExit = { Bool = a[2], Value = false } })
            machine:AddTransition(nil, st, Signal(a[2]), { Crossfade = 0.08 })
            machine:AddTransition(st, sIdle, { Finished = true }, { Crossfade = 0.12 })
            SetHitMs(a[2], len, a[3])
        end
        graph:SetBool("AnimSet_HasAttack2", true)
        graph:SetBool("AnimSet_HasAttack3", true)
        -- 스킬: SkillIntro(예: 드래곤 포효)가 있으면 먼저 틀고 이어서 스킬 클립
        local skillKey = C.Skill and "Skill" or "Attack"
        local sNode, sLen = Player(C[skillKey], false)
        local sSkill = machine:AddState("Skill", sNode, { OnExit = { Bool = "DoSkill", Value = false } })
        machine:AddTransition(sSkill, sIdle, { Finished = true }, { Crossfade = 0.12 })
        local introSec = 0
        if C.SkillIntro then
            local iNode, iLen = Player(C.SkillIntro, false)
            local sIntro = machine:AddState("SkillIntro", iNode, { OnExit = { Bool = "DoSkill", Value = false } })
            machine:AddTransition(nil, sIntro, Signal("DoSkill"), { Crossfade = 0.08 })
            machine:AddTransition(sIntro, sSkill, { Finished = true }, { Crossfade = 0.10 })
            introSec = iLen
        else
            machine:AddTransition(nil, sSkill, Signal("DoSkill"), { Crossfade = 0.08 })
        end
        SetHitMs("DoSkill", sLen, skillKey, introSec)
    end
    if C.Hit then
        local sHit = machine:AddState("Hit", (Player(C.Hit, false)), { OnExit = { Bool = "DoHit", Value = false } })
        machine:AddTransition(sIdle, sHit, { Bool = "DoHit", Value = true }, { Crossfade = 0.06 })
        machine:AddTransition(sHit, sIdle, { Finished = true }, { Crossfade = 0.12 })
    end
    local deathClip = C.Death or C.Hit
    if deathClip then
        local sDeath = machine:AddState("Death", (Player(deathClip, false, C.Death and 1.0 or 0.6)))
        machine:AddTransition(nil, sDeath, { Bool = "IsDead", Value = true }, { Priority = -2, Crossfade = 0.10 })
        machine:AddTransition(sDeath, sIdle, { Bool = "IsDead", Value = false }, { Crossfade = 0.10 })
    end
    machine:SetInitialState(sIdle)
    graph:SetRoot(machine)
end

local function GraphReady(actor, name)
    local graph = actor:GetAnimGraph()
    return graph ~= nil and graph:GetBool(GraphMark(name), false)
end

-- 모델을 입힌다. 크기 맞추기는 메시 크기를 잴 수 있을 때 Tick에서 한다 (entry.Fit)
local function DressModel(entry, name)
    local model = Enemy.Models[name]
    if not model then return end
    local actor = entry.Actor
    if model.Static then
        local comp = entry.ModelComp
        local isNew = false
        if not (comp and comp:IsValid()) then
            comp = actor:AddStaticMeshComponent(Enemy.ModelCompName, model.Static)
            entry.ModelComp = comp
            isNew = true
        elseif comp.StaticMesh ~= model.Static then
            comp.StaticMesh = model.Static
        end
        FillTextures(comp, model.Textures)
        if isNew then
            Look.AddComponent(actor, comp)
        else
            Look.RescanComponent(actor, comp)
        end
        local c = model.Color or { 1, 1, 1 }
        Look.SetColor(actor, comp, c[1], c[2], c[3])
        comp.Rotation = FRotator(0, model.Yaw or 0, 0)
    elseif entry.Skeletal and entry.Skeletal:IsValid() then
        local comp = entry.Skeletal
        if comp.SkeletalMesh ~= model.Skeletal then
            comp.SkeletalMesh = model.Skeletal     -- 덮어쓴 머티리얼은 엔진이 지운다
        end
        FillTextures(comp, model.Textures)
        Look.RescanComponent(actor, comp)
        local c = model.Color or { 1, 1, 1 }
        Look.SetColor(actor, comp, c[1], c[2], c[3])
        comp.Rotation = FRotator(0, model.Yaw or 0, 0)
        entry.GraphFailed = nil
        local ok, err = pcall(BuildGraph, actor, name)
        if not ok then
            entry.GraphFailed = true
            print("[EvoEnemy] " .. actor.Name .. " anim graph: " .. tostring(err))
        end
    end
    local okAct, Act = pcall(require, "jrpg_action")
    if okAct and Act and Act.SetRangedFloat then
        Act.SetRangedFloat(actor, model.RangedFloat == true)
    end
    -- 메시를 바꾼 프레임에는 스켈레탈 크기가 아직 이전 메시 값일 수 있어 두 프레임 뒤에 잰다
    entry.Model, entry.Fit, entry.FitWait, entry.ScaleFix, entry.BaseZ = name, true, 2, nil, nil
    entry.Jitter = (entry.Kind == "mob") and (1 + (math.random() * 2 - 1) * Enemy.MobSizeJitter) or 1
end

-- 메시 크기를 재서 가장 긴 변을 Size로 맞추고, 발바닥(가장 낮은 점)을 바닥에 놓는다
local function FitModel(entry)
    local comp = ModelComp(entry)
    local model = Enemy.Models[entry.Model]
    if not (comp and comp:IsValid() and comp.GetLocalBounds) then return end
    local mn, mx = comp:GetLocalBounds()
    local dx, dy, dz = mx.x - mn.x, mx.y - mn.y, mx.z - mn.z
    local longest = math.max(dx, dy, dz)
    if longest <= 1e-4 then return end            -- 아직 메시가 준비 안 됨 → 다음 Tick
    local s = model.Size * entry.Jitter / longest
    entry.ScaleFix = FVector(s, s, s)
    entry.Actor:SetComponentRelativeScale(comp.Name, entry.ScaleFix)
    local feet = entry.FeetPos or FVector(0, 0, 0)
    local hoverH = (model.FloatIdle and model.FloatIdle.Height) or 0
    local cx, cy = (mn.x + mx.x) * 0.5, (mn.y + mx.y) * 0.5
    local rad = math.rad(model.Yaw or 0)
    local cosY, sinY = math.cos(rad), math.sin(rad)
    local rx = cx * cosY - cy * sinY
    local ry = cx * sinY + cy * cosY
    entry.BaseX = feet.x - rx * s - (model.BackOffset or 0)
    entry.BaseY = feet.y - ry * s
    entry.BaseZ = feet.z - mn.z * s + hoverH
    comp.Location = FVector(entry.BaseX, entry.BaseY, entry.BaseZ)
    entry.Fit = false
    -- 보스는 메시 기본 자세(바운드)가 아니라 대기 애니메이션 자세의 가장 낮은 본을 바닥에 맞춘다.
    -- 대기 클립이 공중에 뜬 자세(예: 용의 날갯짓 대기)라도 바닥에 서 있게 한다. 둥둥 뜨는 보스(FloatIdle)는 제외
    entry.GroundSnap = nil
    local isBoss = (entry.Kind or ""):sub(1, 4) == "boss"
    if isBoss and model.Skeletal and not model.FloatIdle and comp.GetLowestBoneComponentZ then
        entry.GroundSnap = { Wait = Enemy.GroundSnap.WaitFrames, Left = Enemy.GroundSnap.SampleFrames,
                             Low = nil, Scale = s, FeetZ = feet.z }
    end
end

-- 보스 대기 자세 바닥 맞춤: 대기 클립이 돌기 시작한 뒤 몇 프레임 동안 가장 낮은 본 높이를 모아 한 번 내려놓는다
local function TickGroundSnap(entry)
    local g = entry.GroundSnap
    if not g then return end
    local comp = ModelComp(entry)
    if not (comp and comp:IsValid()) then entry.GroundSnap = nil; return end
    if g.Wait > 0 then g.Wait = g.Wait - 1; return end
    local ok, low = pcall(comp.GetLowestBoneComponentZ, comp)
    if ok and low then g.Low = g.Low and math.min(g.Low, low) or low end
    g.Left = g.Left - 1
    if g.Left > 0 then return end
    entry.GroundSnap = nil
    if not g.Low then return end
    entry.BaseZ = g.FeetZ - g.Low * g.Scale - (Enemy.Models[entry.Model].FootSink or Enemy.GroundSnap.FootSink)
    comp.Location = FVector(entry.BaseX, entry.BaseY, entry.BaseZ)
end

function Enemy.Apply(actor, kind, scale, modelName)
    if not (actor and actor:IsValid()) then return end
    kind = Enemy.Layouts[kind] and kind or "mob"
    scale = scale or 1
    local entry = Dressed[actor.UUID]
    if not entry or not entry.Actor:IsValid() then
        entry = { Actor = actor, Skeletal = FindSkeletal(actor), Parts = {} }
        entry.FeetPos = entry.Skeletal and entry.Skeletal:IsValid() and entry.Skeletal.Location or FVector(0, 0, 0)
        Dressed[actor.UUID] = entry
        -- 캡슐이 게임에서 숨김이면 그 아래 도형도 안 그려진다 (jrpg_evo_hero와 같은 처리)
        for _, name in ipairs(actor:GetComponentNames()) do
            local comp = actor:GetComponent(name)
            if comp and comp.ClassName == "UCapsuleComponent" and comp.HiddenInGame then comp.HiddenInGame = false end
        end
    end
    entry.Kind, entry.Scale, entry.Mode = kind, scale, ModeFor(actor)

    local layout = Enemy.Layouts[kind][entry.Mode]
    local created = false
    if kind == "boss_tex" or kind == "boss_audio" then
        Evo.SetAlwaysOn(actor.Name, "Texture")
    end
    for i, p in ipairs(layout) do
        local comp = entry.Parts[i]
        if not (comp and comp:IsValid()) then
            comp = actor:AddStaticMeshComponent(Enemy.PartPrefix .. i, p.Mesh)
            entry.Parts[i] = comp
            Look.AddComponent(actor, comp)
            created = true
        elseif comp.StaticMesh ~= p.Mesh then
            comp.StaticMesh = p.Mesh
        end
        if p.BaseTex then
            for slot = 0, comp:GetNumMaterials() - 1 do
                comp:SetMaterialTexture(slot, "BaseColorTexture", p.BaseTex)
            end
            Look.RescanComponent(actor, comp)
        end
        Look.SetColor(actor, comp, p.Color[1], p.Color[2], p.Color[3])
    end
    PlaceParts(entry)

    if modelName and modelName ~= entry.Model then
        DressModel(entry, modelName)
        created = true
    end

    -- 보스 8(파티클 보스) 등 모델 전용 상시 오라 휘감기 (예외 기능 Particle 켜고 루프 재생)
    local modelSpec = modelName and Enemy.Models[modelName] or nil
    if modelSpec and modelSpec.Aura and actor.AddParticleSystemComponent then
        Evo.SetAlwaysOn(actor.Name, "Particle")
        local aura = entry.AuraComp
        if not (aura and aura:IsValid()) then
            aura = actor:AddParticleSystemComponent("EvoBossAura", modelSpec.Aura, true)
            entry.AuraComp = aura
        elseif aura.ParticleTemplate ~= modelSpec.Aura then
            aura.ParticleTemplate = modelSpec.Aura
        end
        local feet = entry.FeetPos or FVector(0, 0, 0)
        aura.Location = FVector(feet.x, feet.y, feet.z)
        aura.Visible = true
        aura:ActivateParticle(true)
    elseif entry.AuraComp and entry.AuraComp:IsValid() then
        entry.AuraComp.Visible = false
        entry.AuraComp:DeactivateParticle()
    end

    if created then
        local ok, Shadow = pcall(require, "jrpg_evo_shadow")
        if ok then pcall(Shadow.Apply) end
    end
    ShowVersion(entry)
end

-- ── 자리 ↔ 적 (A의 전투 상태, C의 적 데이터를 읽기만 한다) ──
Enemy.BattleSlots = { "BattleEnemy", "BattleEnemy_2", "BattleEnemy_3" }

-- 필드 적 액터 → 적 템플릿. 액터 이름은 조우(ENCOUNTER_DB)에 있고, 모습은 그 조우의 대표 적(보스가 있으면 보스)을 따른다.
-- 적 템플릿에 actorName이 직접 있으면 그것도 쓴다 (STAGE-03 전 데이터 호환)
local FieldEnemies
local function DB()
    if FieldEnemies == nil then
        FieldEnemies = {}
        local ok, D = pcall(require, "jrpg_data_enemy")
        if ok and type(D) == "table" and type(D.ENEMY_DB) == "table" then
            local seen = {}
            for _, enc in pairs(D.ENCOUNTER_DB or {}) do
                if enc.actorName and not seen[enc.actorName] then
                    local pick
                    for _, id in ipairs(enc.enemies or {}) do
                        local t = D.ENEMY_DB[id]
                        if t and (not pick or (t.kind ~= "mob" and pick.kind == "mob")) then pick = t end
                    end
                    if pick then
                        seen[enc.actorName] = true
                        table.insert(FieldEnemies, { ActorName = enc.actorName, Template = pick })
                    end
                end
            end
            for _, t in pairs(D.ENEMY_DB) do
                if t.actorName and not seen[t.actorName] then
                    seen[t.actorName] = true
                    table.insert(FieldEnemies, { ActorName = t.actorName, Template = t })
                end
            end
        end
    end
    return FieldEnemies
end

local Actors, Missing = {}, {}
local Clock = 0
local function ActorNamed(name)
    local a = Actors[name]
    if a and a:IsValid() then return a end
    if Missing[name] and Clock - Missing[name] < 1.0 then return nil end
    a = GetActorByName(name)
    Actors[name] = a
    Missing[name] = (a == nil) and Clock or nil
    return a
end

local Failed = {}
local function Sync(actor, t, scale)
    if not (actor and actor:IsValid()) then return end
    local kind = KindOf(t)
    local modelName = ModelFor(t, kind)
    local entry = Dressed[actor.UUID]
    if entry and entry.Kind == kind and entry.Scale == scale and entry.Mode == ModeFor(actor) and entry.Model == modelName then return end
    local failKey = actor.UUID .. "/" .. kind .. "/" .. tostring(modelName)
    if Failed[failKey] then return end
    local ok, err = pcall(Enemy.Apply, actor, kind, scale, modelName)
    if not ok then
        Failed[failKey] = true
        print("[EvoEnemy] " .. actor.Name .. " (" .. kind .. ", " .. tostring(modelName) .. "): " .. tostring(err))
    end
end

-- 필드 보스도 전투 아레나와 같은 보스 예외를 건다 (예: 보스 4는 스태틱 메시 단계 전에도 모델로 보인다).
-- 전투 쪽은 jrpg_main의 SetBossExceptions가 아레나 슬롯에만 걸고 지운다. 필드 액터는 한 번 걸고 그대로 둔다 (STAGE-13)
local ExceptionFeature = {
    texture = "Texture", ["3d"] = "3D", audio = "Audio", static_mesh = "StaticMesh", anim = "Animation",
    light = "Light", shadow = "Shadow", particle = "Particle", terrain = "Terrain",
}
local FieldExceptionDone = {}
local function FieldBossException(actor, f)
    if not (actor and actor:IsValid()) or FieldExceptionDone[actor.UUID] then return end
    FieldExceptionDone[actor.UUID] = true
    local feature = ExceptionFeature[f.Template.bossException or ""]
    if feature then Evo.SetAlwaysOn(actor, feature) end
end

local BattleMod
local function BattleEnemies()
    if BattleMod == nil then
        local ok, B = pcall(require, "jrpg_battle")
        BattleMod = (ok and type(B) == "table") and B or false
    end
    local state = BattleMod and BattleMod.GetBattleState and BattleMod.GetBattleState() or nil
    return state and state.enemies or nil
end

local function TickEntry(entry)
    if entry.LockedYaw and math.abs(entry.LockedYaw - WantYaw(entry.Actor)) > 0.25 then PlaceParts(entry) end
    if entry.AuraComp and entry.AuraComp:IsValid() and entry.AuraComp.Visible then
        entry.AuraComp.Rotation = FRotator(0, (Clock * 110) % 360, 0)
    end
    if not entry.Model then return end
    if entry.Fit then
        if (entry.FitWait or 0) > 0 then entry.FitWait = entry.FitWait - 1 else FitModel(entry) end
    end
    if entry.GroundSnap then TickGroundSnap(entry) end
    local model = Enemy.Models[entry.Model]
    -- 부유 대기(예: 최종 보스 Boss_Final): 매 프레임 부드럽게 둥둥 떠다닌다
    if model.FloatIdle and entry.BaseZ then
        local comp = ModelComp(entry)
        if comp and comp:IsValid() then
            local feet = entry.FeetPos or FVector(0, 0, 0)
            local bob = (model.FloatIdle.Amp or 0.2) * math.sin(Clock * (model.FloatIdle.Speed or 2.0))
            comp.Location = FVector(entry.BaseX or feet.x, entry.BaseY or feet.y, entry.BaseZ + bob)
        end
    end
    -- 대기 클립이 없는 모델: 상체를 천천히 앞뒤·좌우로 흔들어 숨쉬는 것처럼 보이게 한다. 쓰러지면 멈춘다
    if model.ProcIdle and model.Skeletal and entry.Skeletal and entry.Skeletal:IsValid() and entry.Skeletal.SetBoneLean then
        local p = model.ProcIdle
        local g = entry.Actor:GetAnimGraph()
        local dead = g and g:GetBool("IsDead", false)
        local t = Clock * (p.Speed or 1.6)
        entry.Skeletal:SetBoneLean(p.Bone or "Spine1", dead and 0 or (p.Amp or 3) * math.sin(t), dead and 0 or (p.SideAmp or 0) * math.sin(t * 0.5))
    end
    -- 전투 코드(A)는 적 스켈레탈 크기를 0.01 × 적 크기로 다시 쓴다 → 맞춘 크기로 되돌린다
    if model.Skeletal and entry.ScaleFix and entry.Skeletal and entry.Skeletal:IsValid() then
        entry.Actor:SetComponentRelativeScale(entry.Skeletal.Name, entry.ScaleFix)
    end
    -- 액터 스크립트(jrpg_battle_actor)가 BeginPlay·리로드에서 UAL 그래프를 다시 만들면 이 모델의 그래프로 되돌린다
    if model.Skeletal and not entry.GraphFailed and not GraphReady(entry.Actor, entry.Model) then
        local ok, err = pcall(BuildGraph, entry.Actor, entry.Model)
        if not ok then
            entry.GraphFailed = true
            print("[EvoEnemy] " .. entry.Actor.Name .. " anim graph: " .. tostring(err))
        end
    end
end

function Enemy.Tick(dt)
    Clock = Clock + (dt or 0)
    local enemies = BattleEnemies()
    if enemies then
        for i, name in ipairs(Enemy.BattleSlots) do
            local e = enemies[i]
            if e then
                local actor = (e.actor and e.actor:IsValid()) and e.actor or ActorNamed(name)
                Sync(actor, e, e.scale or 1)
            end
        end
    end
    for _, f in ipairs(DB()) do
        local actor = ActorNamed(f.ActorName)
        FieldBossException(actor, f)
        Sync(actor, f.Template, 1)
    end
    for key, entry in pairs(Dressed) do
        if entry.Actor:IsValid() then
            if (entry.Kind == "boss_3d" or entry.Kind == "boss_audio") and not Evo.HasFor(entry.Actor, "StaticMesh") then
                pcall(PlaceParts, entry, Clock)
            end
            local ok, err = pcall(TickEntry, entry)
            if not ok and not entry.TickFailed then
                entry.TickFailed = true
                print("[EvoEnemy] " .. entry.Actor.Name .. " tick: " .. tostring(err))
            end
        else
            Dressed[key] = nil
        end
    end
end

-- 입 본의 월드 위치 (Models.<이름>.MouthBone). 입 본이 없거나 스켈레탈이 아니면 nil (EVO-08 브레스 시작점)
function Enemy.GetMouthPos(actor)
    local entry = actor and actor:IsValid() and Dressed[actor.UUID]
    local model = entry and entry.Model and Enemy.Models[entry.Model]
    if not (model and model.MouthBone and entry.Skeletal and entry.Skeletal:IsValid() and entry.Skeletal.GetBoneWorldLocation) then return nil end
    return entry.Skeletal:GetBoneWorldLocation(model.MouthBone)
end

function Enemy.RefreshAll()
    for key, entry in pairs(Dressed) do
        if entry.Actor:IsValid() then
            -- 2D↔3D가 바뀌었으면 다음 Tick의 Sync가 모양을 다시 놓는다. 여기서는 보이기만 맞춘다
            ShowVersion(entry)
        else
            Dressed[key] = nil
        end
    end
end

function Enemy.InitScene()
    Enemy.Tick(0)
    Evo.AddApplier(Enemy.RefreshAll)
end

return Enemy
