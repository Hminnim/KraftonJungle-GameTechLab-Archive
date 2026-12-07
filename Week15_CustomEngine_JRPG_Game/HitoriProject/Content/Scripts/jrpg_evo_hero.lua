-- ============================================================================
-- jrpg_evo_hero.lua — 아군 캐릭터 겉모습: 도형 ↔ 마네킹 (담당: B, EVO-04)
-- ============================================================================
-- 스태틱 메시 기능(4단계) 전에는 직업 도형으로, 이후에는 직업 색을 입힌 마네킹으로 보인다 (기획 3.3).
--   바바리안 주황 정육면체 / 회피 탱커 파랑 넓은 상자 / 활 딜러 초록 가는 캡슐
--   마법사 보라 구 / 사제 흰 원기둥 / 성기사 노랑 원뿔        (색은 D의 UI.CLASS_COLORS와 같은 값)
--
-- 씬은 고치지 않는다. 실행 중에 액터에 "EvoHeroShape" 스태틱 메시 컴포넌트를 붙이고(C++ AddStaticMeshComponent),
-- 그 자리에 들어온 파티원에 맞춰 도형·크기·색을 바꾼다. 그래서 어느 스테이지 씬이든 같은 이름의 액터면 된다.
--   전투 슬롯  BattleHero_1~3  ← Run.party[1~3]    (대기 파티원 교체도 따라간다)
--   필드      Player          ← Run.party[Run.leaderIndex]  (리더 교체를 따라간다)
--
--   Hero.InitScene()        씬 시작 때 한 번 (디렉터가 부른다)
--   Hero.Tick(dt)           매 프레임 (디렉터가 부른다). 자리의 파티원이 바뀌면 다시 입히고, 2D에서는 도형 방향을 화면 축에 고정한다
--   Hero.Apply(actor, heroId, scale)   이 액터를 이 파티원 모습으로 (테스트·다른 씬용)
--   Hero.Shapes             직업별 도형 표 (크기는 m, 파티원 scale이 곱해진다)
--
-- 피격 깜빡임·쓰러짐 회색은 jrpg_evo_look이 도형에도 똑같이 칠한다 (Look.AddComponent로 넣어 둔다).
-- 직업 메시: Hero.Meshes에 있는 파티원이면 스켈레탈 메시를 그 영웅 메시(믹사모 리그)로 바꾸고,
--   빠진 텍스처를 채우고, 애니 그래프를 믹사모 세트(jrpg_evo_animset)로 다시 만든다. 그래프는 Tick에서 지켜본다.
-- ============================================================================

local Evo = require("jrpg_evolution")
local Look = require("jrpg_evo_look")
local AnimSet = require("jrpg_evo_animset")

local Hero = {}

-- 이름 끝을 _Shape로 하지 않는다 (진화 버전 전환 규칙 _Shape/_Tex/_Mesh와 섞이지 않게)
Hero.ShapeName = "EvoHeroShape"

-- HD-2D / 페이퍼 마리오 스탠디 (진화 2~3단계: 3D 공간 해금 ~ 4단계 StaticMesh 해금 전)
Hero.StandeeName = "EvoHeroStandee"
Hero.StandeeMesh = "Evo/Standee/SM_HeroStandee.obj"
Hero.StandeeMat  = "Evo/Standee/M_HeroStandee.mat"
Hero.StandeeHeight = 1.95
Hero.StandeeFrames = {
    junwon    = { "UI/JRPG/Sprites/T_Sprite2D_junwon_idle1.png",    "UI/JRPG/Sprites/T_Sprite2D_junwon_idle2.png" },
    seongmin  = { "UI/JRPG/Sprites/T_Sprite2D_seongmin_idle1.png",  "UI/JRPG/Sprites/T_Sprite2D_seongmin_idle2.png" },
    jonggon   = { "UI/JRPG/Sprites/T_Sprite2D_jonggon_idle1.png",   "UI/JRPG/Sprites/T_Sprite2D_jonggon_idle2.png" },
    seokwon   = { "UI/JRPG/Sprites/T_Sprite2D_seokwon_idle1.png",   "UI/JRPG/Sprites/T_Sprite2D_seokwon_idle2.png" },
    seunghyun = { "UI/JRPG/Sprites/T_Sprite2D_seunghyun_idle1.png", "UI/JRPG/Sprites/T_Sprite2D_seunghyun_idle2.png" },
    jeonghwan = { "UI/JRPG/Sprites/T_Sprite2D_jeonghwan_idle1.png", "UI/JRPG/Sprites/T_Sprite2D_jeonghwan_idle2.png" },
}

-- 스탠디 OBJ는 머티리얼 슬롯이 2개다: 0번은 임포터가 늘 넣는 "Default"(면이 안 씀), 1번이 실제로 그리는 "M_HeroStandee".
-- 0번만 바꾸면 화면에는 아무 변화가 없다 → 모든 슬롯에 똑같이 넣는다
local function StandeeSlots(comp)
    local ok, n = pcall(comp.GetNumMaterials, comp)
    n = (ok and type(n) == "number" and n > 0) and n or 1
    local slots = {}
    for s = 0, n - 1 do slots[#slots + 1] = s end
    return slots
end

-- 면이 실제로 쓰는 슬롯 (이름이 M_HeroStandee인 슬롯, 없으면 마지막 슬롯)
local function StandeeDrawSlot(comp)
    local slots = StandeeSlots(comp)
    for _, s in ipairs(slots) do
        local ok, name = pcall(comp.GetMaterialSlotName, comp, s)
        if ok and name == "M_HeroStandee" then return s end
    end
    return slots[#slots]
end

local function SetStandeeTex(comp, relPath)
    local allOk = true
    for _, slot in ipairs(StandeeSlots(comp)) do
        local ok, err = pcall(comp.SetMaterialTexture, comp, slot, "BaseColorTexture", "Content/" .. relPath)
        if not ok then
            ok, err = pcall(comp.SetMaterialTexture, comp, slot, "BaseColorTexture", relPath)
        end
        if not ok then
            allOk = false
            print("[EvoHero] SetStandeeTex failed (slot " .. slot .. ", " .. tostring(relPath) .. "): " .. tostring(err))
        end
    end
    return allOk
end

-- 그리는 슬롯에 지금 실제로 들어 있는 색 텍스처가 relPath인지 (경로 앞부분 "Content/" 차이는 무시하고 파일 이름으로 본다)
local function StandeeTexIs(comp, relPath)
    local ok, cur = pcall(comp.GetMaterialTexture, comp, StandeeDrawSlot(comp), "BaseColorTexture")
    if not ok or type(cur) ~= "string" then return false end
    local file = relPath:match("[^/\\]+$") or relPath
    return cur:sub(-#file) == file
end

-- 스탠디 전용 Masked 머티리얼을 슬롯에 넣는다. 성공해야 투명한 부분이 잘려 나간다 (실패하면 OBJ 기본 머티리얼 = 배경이 보임)
local function ApplyStandeeMaterial(entry)
    local st = entry.Standee
    if not st.SetMaterial then
        if not entry.StandeeMatWarned then
            print("[EvoHero] SetMaterial binding missing (rebuild HitoriEditor needed) -> standee background will show")
            entry.StandeeMatWarned = true
        end
        return false
    end
    local ok, err = true, nil
    for _, slot in ipairs(StandeeSlots(st)) do
        local okS, errS = pcall(st.SetMaterial, st, slot, Hero.StandeeMat)
        if not okS then okS, errS = pcall(st.SetMaterial, st, slot, "Content/" .. Hero.StandeeMat) end
        if not okS then ok, err = false, errS end
    end
    if not ok then
        if not entry.StandeeMatWarned then
            print("[EvoHero] standee SetMaterial failed: " .. tostring(err))
            entry.StandeeMatWarned = true
        end
        return false
    end
    entry.StandeeMatOk = true
    entry.StandeeTex = nil   -- 머티리얼이 바뀌었으니 텍스처를 다시 넣는다
    return true
end

-- 기본 도형 메시의 원래 크기 (엔진 FGeometryGenerator): 지름·높이와 원점 위치
--   Cube 1x1x1 가운데 / Sphere 지름 2 가운데 / Cylinder 지름 2 높이 1 가운데 / Cone 지름 2 높이 1 바닥이 원점 / Capsule 폭 1 높이 2 가운데
local MeshInfo = {
    Cube     = { W = 1, H = 1, Centered = true },
    Sphere   = { W = 2, H = 2, Centered = true },
    Cylinder = { W = 2, H = 1, Centered = true },
    Cone     = { W = 2, H = 1, Centered = false },
    Capsule  = { W = 1, H = 2, Centered = true },
}

-- 직업별 도형. Size = { 앞뒤(X), 좌우(Y), 높이(Z) } m. 마네킹 키가 약 1.8m
Hero.Shapes = {
    junwon    = { Mesh = "Cube",     Size = { 1.25, 1.25, 1.25 } },  -- 바바리안 · 큰 정육면체
    seongmin  = { Mesh = "Cube",     Size = { 0.90, 1.60, 1.15 } },  -- 회피 탱커 · 넓은 상자 (좌우로 넓다)
    jonggon   = { Mesh = "Capsule",  Size = { 0.55, 0.55, 1.80 } },  -- 활 딜러 · 가는 캡슐
    seokwon   = { Mesh = "Sphere",   Size = { 1.25, 1.25, 1.25 } },  -- 마법사 · 구
    seunghyun = { Mesh = "Cylinder", Size = { 0.90, 0.90, 1.55 } },  -- 사제 · 원기둥
    jeonghwan = { Mesh = "Cone",     Size = { 1.20, 1.20, 1.80 } },  -- 성기사 · 원뿔
}
Hero.DefaultShape = { Mesh = "Cube", Size = { 0.9, 0.9, 1.6 } }

-- 직업별 스켈레탈 메시 (4단계 스태틱 메시부터 보인다). 여섯 메시 모두 믹사모 리그 → 공용 스켈레톤 Hero_Archer.skeleton,
-- 애니는 jrpg_evo_animset의 Mixamo 세트. 믹사모 메시는 +X를 보고 cm 단위라 Yaw 0, 크기 0.01 (마네킹 UAL은 Yaw 180)
--   MeshScale: 메시가 원래부터 작게 나온 경우 곱한다 (예전 마법사 Hero_Mage FBX는 1/100 크기라 100이었다)
--   Textures: 임포트 때 텍스처가 안 들어온 슬롯을 채운다. When = 지금 색 텍스처 경로에 든 글자, false = 색 텍스처 없는 슬롯
local Tex = "Content/FBX/"
Hero.Meshes = {
    junwon    = { Mesh = "FBX/Hero_Barbarian/Hero_Barbarian.fbx.bin",
                  Textures = { { When = false, Base = Tex .. "Hero_Barbarian/Textures/Barbare_SHD_albedo.jpg",
                                 Normal = Tex .. "Hero_Barbarian/Textures/Barbare_SHD_normal.png" } } },
    seongmin  = { Mesh = "FBX/Hero_WarriorTanker/Hero_WarriorTanker.fbx.bin" },
    jonggon   = { Mesh = "FBX/Hero_Archer/Hero_Archer.fbx.bin" },
    -- 남자 마법사: Sketchfab "HUMAN BATTLE-MAGE-male" (milakpro, CC-BY 4.0) → 믹사모 리깅
    seokwon   = { Mesh = "FBX/Hero_MageMale/Hero_MageMale.fbx.bin",
                  Textures = { { When = "Material_Pbr_Diffuse", Normal = Tex .. "Hero_MageMale/Textures/Material_Pbr_Normal.png" },
                               { When = false, Base = Tex .. "Hero_MageMale/Textures/Material_Pbr_Diffuse.png",
                                 Normal = Tex .. "Hero_MageMale/Textures/Material_Pbr_Normal.png" } } },
    seunghyun = { Mesh = "FBX/Hero_Cleric/Hero_Cleric.fbx.bin" },
    jeonghwan = { Mesh = "FBX/Hero_Paladin/Hero_Paladin.fbx.bin" },
}
Hero.MeshBaseScale = 0.01
Hero.MeshYaw = 0
Hero.DefaultColor = { 0.86, 0.86, 0.88 }

-- 직업별 무기/방패 (4단계 스태틱 메시부터 캐릭터 손 본에 부착되어 함께 보인다. 활 딜러는 메시에 활이 포함되어 제외)
--   Bone   : 공용 믹사모 스켈레톤 본 이름 ("mixamorig:RightHand" / "mixamorig:LeftHand")
--   Mesh   : 임포트된 스태틱 메시 경로 (Content 기준, Blender FBX라 기본 스케일 0.01)
--   Offset : 본 로컬 오프셋 (m), Rot : 본 로컬 회전 (Pitch, Yaw, Roll 도), Scale : 배율 (기본 1.0 → 0.01 적용)
Hero.WeaponBaseScale = 0.01
Hero.Weapons = {
    junwon = {
        { Slot = "Main", Bone = "mixamorig:RightHandMiddle1",
          Mesh = "FBX/Weapon_BarbarianAxe/Weapon_BarbarianAxe_Static.fbx.bin",
          BaseTex = Tex .. "Weapon_BarbarianAxe/Textures/T_Weapon_BarbarianAxe_Base.jpg",
          Offset = { 0.0, 0.03, 0.02 }, Rot = { 0, 0, 90 }, Scale = 1.0 },
    },
    seongmin = {
        { Slot = "Main", Bone = "mixamorig:RightHandMiddle1",
          Mesh = "FBX/Weapon_TankSword/Weapon_TankSword_Static.fbx.bin",
          BaseTex = Tex .. "Weapon_TankSword/Textures/T_Weapon_TankSword_Base.jpg",
          NormTex = Tex .. "Weapon_TankSword/Textures/T_Weapon_TankSword_Normal.jpg",
          Offset = { 0.02, 0.10, 0.00 }, Rot = { 0, 0, 90 }, Scale = 1.0 },
        { Slot = "Off", Bone = "mixamorig:LeftHand",
          Mesh = "FBX/Weapon_TankShield/Weapon_TankShield_Static.fbx.bin",
          BaseTex = Tex .. "Weapon_TankShield/Textures/T_Weapon_TankShield_Base.jpg",
          NormTex = Tex .. "Weapon_TankShield/Textures/T_Weapon_TankShield_Normal.jpg",
          Offset = { -0.04, 0.02, 0.04 }, Rot = { 0, -90, 0 }, Scale = 0.92 },
    },
    seokwon = {
        { Slot = "Main", Bone = "mixamorig:RightHandIndex1",
          Mesh = "FBX/Weapon_MageStaff/Weapon_MageStaff_Static.fbx.bin",
          BaseTex = Tex .. "Weapon_MageStaff/Textures/T_Weapon_MageStaff_Base.png",
          NormTex = Tex .. "Weapon_MageStaff/Textures/T_Weapon_MageStaff_Normal.png",
          Offset = { 0.0, 0.01, -0.04 }, Rot = { 0, 0, -90 }, Scale = 1.0 },
    },
    seunghyun = {
        { Slot = "Main", Bone = "mixamorig:RightHandMiddle1",
          Mesh = "FBX/Weapon_ClericStaff/Weapon_ClericStaff_Static.fbx.bin",
          BaseTex = Tex .. "Weapon_ClericStaff/Textures/T_Weapon_ClericStaff_Base.png",
          NormTex = Tex .. "Weapon_ClericStaff/Textures/T_Weapon_ClericStaff_Normal.png",
          Offset = { 0.0, 0.03, 0.02 }, Rot = { 0, 0, 90 }, Scale = 1.0 },
    },
    jeonghwan = {
        { Slot = "Main", Bone = "mixamorig:RightHandIndex1",
          Mesh = "FBX/Weapon_PaladinSword/Weapon_PaladinSword_Static.fbx.bin",
          BaseTex = Tex .. "Weapon_PaladinSword/Textures/T_Weapon_PaladinSword_Base.png",
          Offset = { 0.0, 0.03, 0.02 }, Rot = { 0, 0, 90 }, Scale = 1.0 },
        { Slot = "Off", Bone = "mixamorig:LeftHand",
          Mesh = "FBX/Weapon_PaladinShield/Weapon_PaladinShield_Static.fbx.bin",
          Offset = { -0.04, 0.02, 0.04 }, Rot = { -90, 0, 0 }, Scale = 0.92 },
    },
}

-- 직업 색은 D의 UI 표를 그대로 쓴다 (UI가 없는 테스트 씬이면 기본값)
local UIColors
local function HeroColor(heroId)
    if UIColors == nil then
        local ok, UI = pcall(require, "jrpg_ui")
        UIColors = (ok and type(UI) == "table" and UI.CLASS_COLORS) or false
    end
    return (UIColors and UIColors[heroId]) or Hero.DefaultColor
end

local function FindSkeletal(actor)
    for _, name in ipairs(actor:GetComponentNames()) do
        local comp = actor:GetComponent(name)
        if comp and comp:IsSkeletal() then return comp end
    end
end

-- 액터 UUID → { Actor, Shape, Skeletal, HeroId, Scale }
local Dressed = {}

-- 영웅 메시 안에 들어 있는 소품(머티리얼 슬롯 이름으로 고른다, 소문자 부분 일치) (EVO-07)
--   FieldHide : 필드에서 숨긴다 (무기는 전투에서만 든다)   BattleHide : 전투에서도 숨긴다
--   궁수 메시는 활과 발밑 화살이 메시에 붙어 있다. 화살은 전투에서 날아가는 궤적으로만 보인다
Hero.MeshProps = {
    jonggon = { FieldHide = { "bow", "arrow" }, BattleHide = { "arrow" } },
}
Hero.LogMeshSlots = true   -- 메시마다 한 번 슬롯 이름을 Output Log에 남긴다 (규칙 이름을 맞출 때 본다)
local LoggedSlots = {}

local function MatchAny(name, patterns)
    if not patterns then return false end
    for _, p in ipairs(patterns) do
        if name:find(p, 1, true) then return true end
    end
    return false
end

local function ApplyMeshProps(entry)
    local comp = entry.Skeletal
    if not (comp and comp:IsValid() and comp.SetMaterialSlotHidden) then return end
    local rules = Hero.MeshProps[entry.HeroId or ""]
    local hide = rules and (entry.IsField and rules.FieldHide or rules.BattleHide)
    local n = comp:GetNumMaterials()
    if Hero.LogMeshSlots and entry.MeshPath and not LoggedSlots[entry.MeshPath] then
        LoggedSlots[entry.MeshPath] = true
        local names = {}
        for slot = 0, n - 1 do names[#names + 1] = slot .. "=" .. tostring(comp:GetMaterialSlotName(slot)) end
        print("[EvoHero] " .. entry.MeshPath .. " slots: " .. table.concat(names, ", "))
    end
    for slot = 0, n - 1 do
        local name = string.lower(tostring(comp:GetMaterialSlotName(slot) or ""))
        comp:SetMaterialSlotHidden(slot, MatchAny(name, hide))
    end
end

-- 자세 보정 (EVO-07): 애니메이션 회전 위에 본을 조금 더 기울인다. 모든 영웅이 뒤로 젖혀져 보이는 것을 잡는다
--   { 본 이름(접두사 없이), 앞으로 숙임(도), 오른쪽 기울임(도) }. 에디터에서 보며 숫자만 고치면 된다
--   팔은 아래로 늘어져 있어서 음수일수록 손이 앞으로 나온다
--   Default : 항상 (영웅별로 다르게 하려면 Hero.Posture.<heroId> = {...})
--   Idle    : 필드에서 멈춰 있을 때만 더한다. 걷기 시작하면 IdleFadeSpeed(cm/s)까지 서서히 빠진다
Hero.Posture = {
    Default = { { "Spine", 5 }, { "Spine1", 3 } },
    Idle = { { "Spine", 7 }, { "Spine1", 4 }, { "LeftArm", -14 }, { "RightArm", -14 }, { "LeftForeArm", -8 }, { "RightForeArm", -8 } },
    IdleFadeSpeed = 150,
    IdleBlendRate = 6,     -- 초당 섞임 속도
}
local BonePrefixes = { "mixamorig:", "mixamorig1:", "" }

local function SetLean(comp, entry, bone, fwd, side)
    entry.BoneNames = entry.BoneNames or {}
    local name = entry.BoneNames[bone]
    if name == nil then
        name = false
        for _, prefix in ipairs(BonePrefixes) do
            if comp:SetBoneLean(prefix .. bone, fwd, side) then name = prefix .. bone break end
            comp:SetBoneLean(prefix .. bone, 0, 0)   -- 없는 이름은 지운다
        end
        entry.BoneNames[bone] = name
        return
    end
    if name then comp:SetBoneLean(name, fwd, side) end
end

-- Default + Idle × weight 를 본마다 더해 엔진에 넘긴다
local function ApplyPosture(entry, idleWeight)
    local comp = entry.Skeletal
    if not (comp and comp:IsValid() and comp.SetBoneLean) then return end
    if entry.PostureMesh ~= entry.MeshPath then
        comp:ClearBoneLeans()
        entry.PostureMesh, entry.BoneNames = entry.MeshPath, nil
    end
    if not entry.MeshPath then return end   -- 직업 메시가 없는 마네킹은 건드리지 않는다
    idleWeight = idleWeight or entry.IdleWeight or 0
    entry.IdleWeight = idleWeight
    local sum, order = {}, {}
    local function Add(list, w)
        for _, lean in ipairs(list or {}) do
            local s = sum[lean[1]]
            if not s then s = { 0, 0 } sum[lean[1]] = s order[#order + 1] = lean[1] end
            s[1], s[2] = s[1] + (lean[2] or 0) * w, s[2] + (lean[3] or 0) * w
        end
    end
    Add(Hero.Posture[entry.HeroId or ""] or Hero.Posture.Default, 1)
    if entry.IsField then Add(Hero.Posture.Idle, idleWeight) end
    for _, bone in ipairs(order) do SetLean(comp, entry, bone, sum[bone][1], sum[bone][2]) end
end

-- 필드 영웅: 멈춰 있을수록 Idle 자세를 더 섞는다. 바뀐 만큼만 엔진에 넘긴다
local function TickPosture(entry, dt)
    if not (entry.IsField and entry.MeshPath and entry.Actor:IsValid()) then return end
    local graph = entry.Actor.GetAnimGraph and entry.Actor:GetAnimGraph()
    local speed = graph and graph:GetFloat("GroundSpeed", 0) or 0
    local target = math.max(0, math.min(1, 1 - speed / Hero.Posture.IdleFadeSpeed))
    local cur = entry.IdleWeight or 0
    local step = Hero.Posture.IdleBlendRate * (dt or 0)
    local nextW = cur + math.max(-step, math.min(step, target - cur))
    if math.abs(nextW - cur) > 0.005 or (nextW ~= cur and (nextW == 0 or nextW == 1)) then ApplyPosture(entry, nextW) end
end

local function ShowVersion(entry)
    if not entry.Actor:IsValid() then return end
    local mesh = Evo.HasFor(entry.Actor, "StaticMesh")
    local hasTex = Evo.HasFor(entry.Actor, "Texture")
    local hasStandee = entry.Standee and entry.Standee:IsValid() and Hero.StandeeFrames[entry.HeroId] ~= nil
    -- 0단계(텍스처 전): 단색 도형 / 1~3단계(텍스처 해금~메쉬 전): 도트 스탠디 / 4단계+: 3D 스켈레탈 메시 + 무기
    local wantStandee = hasTex and (not mesh) and hasStandee
    local wantShape   = (not mesh) and (not wantStandee)
    if entry.Shape and entry.Shape:IsValid() and entry.Shape.Visible ~= wantShape then
        entry.Shape.Visible = wantShape
    end
    if entry.Standee and entry.Standee:IsValid() and entry.Standee.Visible ~= wantStandee then
        entry.Standee.Visible = wantStandee
    end
    if entry.Skeletal and entry.Skeletal:IsValid() and entry.Skeletal.Visible ~= mesh then
        entry.Skeletal.Visible = mesh
    end
    if entry.WeaponSlots then
        for _, w in pairs(entry.WeaponSlots) do
            local want = mesh and w.Active and not entry.IsField   -- 필드에서는 무기를 들지 않는다 (EVO-07)
            if w.Comp and w.Comp:IsValid() and w.Comp.Visible ~= want then
                w.Comp.Visible = want
            end
        end
    end
end

-- 직업에 맞는 무기/방패 컴포넌트를 붙이고 텍스처·Look을 맞춘다 (없는 슬롯은 숨긴다)
local function DressWeapons(entry, heroId, scale)
    entry.WeaponSlots = entry.WeaponSlots or {}
    for _, w in pairs(entry.WeaponSlots) do w.Active = false end
    local list = Hero.Weapons[heroId]
    if not list then return end

    for _, spec in ipairs(list) do
        local compName = "EvoHeroWeapon_" .. spec.Slot
        local w = entry.WeaponSlots[spec.Slot]
        local created = not (w and w.Comp and w.Comp:IsValid())
        local comp
        if created then
            comp = entry.Actor:AddStaticMeshComponent(compName, spec.Mesh)
            w = { Comp = comp, MeshPath = spec.Mesh }
            entry.WeaponSlots[spec.Slot] = w
        else
            comp = w.Comp
            if w.MeshPath ~= spec.Mesh then
                comp.StaticMesh = spec.Mesh
                w.MeshPath = spec.Mesh
            end
        end
        -- 텍스처가 비어 있으면 복사해 둔 텍스처를 채운다
        if spec.BaseTex or spec.NormTex then
            for slot = 0, comp:GetNumMaterials() - 1 do
                local cur = comp:GetMaterialTexture(slot, "BaseColorTexture")
                if spec.BaseTex and (not cur or cur == "" or cur == "WhiteTexture") then
                    comp:SetMaterialTexture(slot, "BaseColorTexture", spec.BaseTex)
                end
                if spec.NormTex then
                    local curN = comp:GetMaterialTexture(slot, "NormalTexture")
                    if not curN or curN == "" or curN == "FlatNormalTexture" then
                        comp:SetMaterialTexture(slot, "NormalTexture", spec.NormTex)
                    end
                end
            end
        end
        Look.RescanComponent(entry.Actor, comp)
        w.Spec = spec
        w.Scale = Hero.WeaponBaseScale * (spec.Scale or 1.0) * (scale or 1.0)
        w.Active = true
    end
end

local function SyncWeapons(entry)
    if not (entry.WeaponSlots and entry.Actor:IsValid() and entry.Skeletal and entry.Skeletal:IsValid()) then return end
    if not Evo.HasFor(entry.Actor, "StaticMesh") then return end
    for _, w in pairs(entry.WeaponSlots) do
        if w.Active and w.Comp and w.Comp:IsValid() and w.Spec then
            local o = w.Spec.Offset or { 0, 0, 0 }
            local r = w.Spec.Rot or { 0, 0, 0 }
            local s = w.Scale or Hero.WeaponBaseScale
            local ov, rv, sv = FVector(o[1], o[2], o[3]), FRotator(r[1], r[2], r[3]), FVector(s, s, s)
            if not w.Comp:SyncToBone(entry.Skeletal, w.Spec.Bone, ov, rv, sv) then
                -- 일부 리그는 손가락 본(Middle1 등)이 없을 수 있으므로 오른손/왼손 손목 본으로 폴백
                local fallback = (w.Spec.Slot == "Off") and "mixamorig:LeftHand" or "mixamorig:RightHand"
                w.Comp:SyncToBone(entry.Skeletal, fallback, ov, rv, sv)
            end
        end
    end
end

-- 임포트 때 빠진 텍스처를 슬롯에 채운다 (Hero.Meshes[].Textures 규칙)
local function FillTextures(comp, rules)
    if not rules then return end
    for slot = 0, comp:GetNumMaterials() - 1 do
        local cur = comp:GetMaterialTexture(slot, "BaseColorTexture")
        local has = cur ~= nil and cur ~= "" and cur ~= "WhiteTexture"
        for _, rule in ipairs(rules) do
            local hit
            if rule.When == false then hit = not has else hit = has and cur:find(rule.When, 1, true) ~= nil end
            if hit then
                if rule.Base then comp:SetMaterialTexture(slot, "BaseColorTexture", rule.Base) end
                if rule.Normal then comp:SetMaterialTexture(slot, "NormalTexture", rule.Normal) end
                if rule.Color then comp:SetMaterialVector(slot, "BaseColor", rule.Color[1], rule.Color[2], rule.Color[3], 1) end
                break
            end
        end
    end
end

-- 이 액터가 쓸 애니 그래프: 필드 플레이어는 이동 블렌드, 전투 슬롯은 전투 상태 머신
local function BuildGraph(entry)
    if entry.Actor.Name == Hero.FieldActor then AnimSet.BuildField(entry.Actor, entry.GraphHero) else AnimSet.BuildBattle(entry.Actor, entry.GraphHero) end
end

local function DressSkeletal(entry, heroId, heroMesh, scale)
    local comp = entry.Skeletal
    if entry.MeshPath ~= heroMesh.Mesh then
        comp.SkeletalMesh = heroMesh.Mesh          -- 덮어쓴 머티리얼은 엔진이 지운다 → 텍스처 채우기·Look 다시 읽기
        FillTextures(comp, heroMesh.Textures)
        Look.RescanComponent(entry.Actor, comp)
        comp.Rotation = FRotator(0, Hero.MeshYaw, 0)
        entry.MeshPath, entry.GraphFailed, entry.GraphHero = heroMesh.Mesh, nil, heroId
        BuildGraph(entry)
    end
    local s = Hero.MeshBaseScale * (heroMesh.MeshScale or 1) * scale
    entry.Actor:SetComponentRelativeScale(comp.Name, FVector(s, s, s))
    -- 전투·세션 코드(A)는 스켈레탈 크기를 0.01 × 파티원 크기로 다시 쓴다. MeshScale이 1이 아닌 메시는 Tick에서 매번 되돌린다
    entry.ScaleFix = (heroMesh.MeshScale or 1) ~= 1 and FVector(s, s, s) or nil
end

function Hero.Apply(actor, heroId, scale)
    if not (actor and actor:IsValid()) then return end
    scale = scale or 1
    local key = actor.UUID
    local entry = Dressed[key]
    if not entry or not entry.Actor:IsValid() then
        entry = { Actor = actor, Skeletal = FindSkeletal(actor) }
        Dressed[key] = entry
    end

    local shape = Hero.Shapes[heroId] or Hero.DefaultShape
    local info = MeshInfo[shape.Mesh]
    local created = not (entry.Shape and entry.Shape:IsValid())
    if created then
        -- 캐릭터 캡슐이 게임에서 숨김이면(씬 기본값) 그 아래 메시도 전부 안 그려진다 (엔진은 부모 숨김을 자식에게 물려준다).
        -- 캡슐은 그릴 메시가 없으니 숨김만 풀어 도형·마네킹이 보이게 한다
        for _, name in ipairs(actor:GetComponentNames()) do
            local comp = actor:GetComponent(name)
            if comp and comp.ClassName == "UCapsuleComponent" and comp.HiddenInGame then comp.HiddenInGame = false end
        end
        entry.Shape = actor:AddStaticMeshComponent(Hero.ShapeName, shape.Mesh)
    elseif entry.Shape.StaticMesh ~= shape.Mesh then
        entry.Shape.StaticMesh = shape.Mesh
    end

    -- 크기·위치: 발바닥 = 스켈레탈 메시 자리 (전투 슬롯은 0, 필드 캐릭터는 캡슐 아래 -0.96)
    local sx, sy, sz = shape.Size[1] * scale, shape.Size[2] * scale, shape.Size[3] * scale
    actor:SetComponentRelativeScale(Hero.ShapeName, FVector(sx / info.W, sy / info.W, sz / info.H))
    local feet = entry.Skeletal and entry.Skeletal:IsValid() and entry.Skeletal.Location or FVector(0, 0, 0)
    entry.Shape.Location = FVector(feet.x, feet.y, feet.z + (info.Centered and sz * 0.5 or 0))

    -- Look이 이 액터를 처음 보면 그때 붙어 있는 컴포넌트를 전부 칠하기 대상으로 읽는다.
    -- 스탠디보다 먼저 등록해 두어야 Look이 스탠디 텍스처를 흰색(쓰러짐 회색)·처음 읽은 파티원 텍스처로 덮어쓰지 않는다
    Look.AddComponent(actor, entry.Shape)

    -- HD-2D 도트 스탠디 (진화 2~3단계용: 큐브·캡슐 대신 3D 공간에 세워둔 2D 도트 캐릭터)
    local frames = Hero.StandeeFrames[heroId]
    if frames then
        if not (entry.Standee and entry.Standee:IsValid()) then
            entry.StandeeMatOk, entry.StandeeTex = nil, nil
            local okS, st = pcall(function() return actor:AddStaticMeshComponent(Hero.StandeeName, Hero.StandeeMesh) end)
            if okS and st then
                entry.Standee = st
            else
                print("[EvoHero] Standee attach failed: " .. tostring(st))
            end
        end
        if entry.Standee and entry.Standee:IsValid() then
            local sh = Hero.StandeeHeight * scale
            actor:SetComponentRelativeScale(Hero.StandeeName, FVector(sh, sh, sh))
            entry.Standee.Location = FVector(feet.x, feet.y, feet.z)
            if not entry.StandeeMatOk then ApplyStandeeMaterial(entry) end
            -- 파티원이 바뀌어도(같은 자리 액터 재사용) 이 파티원의 프레임으로 바로 바꾼다
            SetStandeeTex(entry.Standee, frames[1])
            for _, slot in ipairs(StandeeSlots(entry.Standee)) do
                pcall(entry.Standee.SetMaterialVector, entry.Standee, slot, "BaseColor", 1.0, 1.0, 1.0, 1.0)
            end
            entry.StandeeTex = frames[1]
            entry.StandeePhase = ((actor.UUID or 0) % 7) * 0.13
            entry.StandeeCheckAt = nil
        end
    end

    -- 스켈레탈: 직업 메시가 있으면 그 메시로 바꾸고 그 스켈레톤용 애니 그래프를 다시 만든다
    local heroMesh = Hero.Meshes[heroId]
    if heroMesh and entry.Skeletal and entry.Skeletal:IsValid() then DressSkeletal(entry, heroId, heroMesh, scale) end

    -- 무기/방패: 4단계(StaticMesh)부터 손 본에 붙어 함께 보인다
    DressWeapons(entry, heroId, scale)

    -- 색: 도형은 직업 색. 마네킹(직업 메시 없음)도 직업 색, 직업 메시는 텍스처 색 그대로 (텍스처·빛·깜빡임·회색은 Look이 이 색 위에 얹는다)
    local c = HeroColor(heroId)
    Look.AddComponent(actor, entry.Shape)
    Look.SetColor(actor, entry.Shape, c[1], c[2], c[3])
    if not heroMesh and entry.Skeletal and entry.Skeletal:IsValid() then Look.SetColor(actor, entry.Skeletal, c[1], c[2], c[3]) end

    -- 새로 붙인 도형·무기도 그림자 토글을 따르게 한다
    local ok, Shadow = pcall(require, "jrpg_evo_shadow")
    if ok then pcall(Shadow.Apply) end

    entry.HeroId, entry.Scale = heroId, scale
    entry.IsField = actor.Name == Hero.FieldActor
    pcall(ApplyMeshProps, entry)
    pcall(ApplyPosture, entry)
    ShowVersion(entry)
    pcall(SyncWeapons, entry)
end

-- ── 자리 ↔ 파티원 (A의 Run 상태를 읽기만 한다) ──
Hero.Slots = { "BattleHero_1", "BattleHero_2", "BattleHero_3" }
Hero.FieldActor = "Player"

local Session
local function Run()
    if Session == nil then
        local ok, S = pcall(require, "jrpg_session")
        Session = (ok and type(S) == "table") and S or false
    end
    return Session and Session.Run
end

-- 이름으로 찾은 액터를 기억한다. 없는 씬이면 1초마다 다시 찾는다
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

local Failed = {}   -- 실패한 액터는 한 번만 알리고 다시 시도하지 않는다 (디렉터 Tick이 에러로 꺼지지 않게)
local function Sync(actor, member)
    if not (actor and actor:IsValid() and member and member.id) then return end
    local entry = Dressed[actor.UUID]
    local scale = member.scale or 1
    if entry and entry.HeroId == member.id and entry.Scale == scale and entry.Shape and entry.Shape:IsValid() then return end
    local failKey = actor.UUID .. "/" .. member.id
    if Failed[failKey] then return end
    local ok, err = pcall(Hero.Apply, actor, member.id, scale)
    if not ok then
        Failed[failKey] = true
        print("[EvoHero] " .. actor.Name .. " (" .. member.id .. "): " .. tostring(err))
    end
end

-- 2D(3D 기능 전)에서는 도형 방향을 화면 축에 고정한다. 캐릭터가 적·이동 방향으로 돌아도 화면에서 도형이 돌지 않게
-- (위에서 본 정육면체가 돌면 2D처럼 보이지 않는다). 3D부터는 캐릭터와 같이 돈다
local function LockYaw(entry)
    if not (entry.Actor:IsValid() and entry.Shape and entry.Shape:IsValid()) then return end
    local want = 0
    if not Evo.HasFor(entry.Actor, "3D") then
        want = (GetTopDownYaw() - entry.Actor.Rotation.yaw) % 360
    end
    if entry.LockedYaw == nil or math.abs(entry.LockedYaw - want) > 0.25 then
        entry.Shape.Rotation = FRotator(0, want, 0)
        entry.LockedYaw = want
    end
end

local function UpdateStandee(entry)
    if not (entry.Actor:IsValid() and entry.Standee and entry.Standee:IsValid() and entry.Standee.Visible) then return end
    -- Masked 머티리얼이 아직 안 들어갔으면 1초마다 다시 넣어 본다 (안 들어가면 스프라이트 배경이 사각형으로 보인다)
    if not entry.StandeeMatOk and Clock >= (entry.StandeeMatRetryAt or 0) then
        entry.StandeeMatRetryAt = Clock + 1.0
        ApplyStandeeMaterial(entry)
    end
    local frames = Hero.StandeeFrames[entry.HeroId]
    if frames then
        local idx = (math.floor((Clock + (entry.StandeePhase or 0.0)) / 0.42) % 2) + 1
        local wantTex = frames[idx]
        -- 다른 코드(Look의 피격 깜빡임·쓰러짐 회색 등)가 슬롯 텍스처를 덮어썼으면 이 파티원 프레임으로 되돌린다
        if entry.StandeeTex == wantTex and Clock >= (entry.StandeeCheckAt or 0) then
            entry.StandeeCheckAt = Clock + 0.2
            if not StandeeTexIs(entry.Standee, wantTex) then entry.StandeeTex = nil end
        end
        if entry.StandeeTex ~= wantTex then
            entry.StandeeTex = wantTex
            SetStandeeTex(entry.Standee, wantTex)
        end
    end
    -- 필드 플레이어는 A/Left · D/Right 입력에 따라 스탠디 좌우 반전 (기본 +1 = 오른쪽, -1 = 왼쪽)
    -- bTwoSided 단일 쿼드이므로 음수 스케일 대신 회전(+180도)으로 완벽하게 좌우 반전한다
    local flip = 1
    if entry.Actor.Name == Hero.FieldActor and type(IsInputKeyDown) == "function" then
        local padLX = (type(GetGamepadAxis) == "function") and GetGamepadAxis("LeftX") or 0.0
        local left  = IsInputKeyDown("A") or IsInputKeyDown("Left") or IsInputKeyDown("Gamepad_DPad_Left") or padLX < -0.25
        local right = IsInputKeyDown("D") or IsInputKeyDown("Right") or IsInputKeyDown("Gamepad_DPad_Right") or padLX > 0.25
        if left and not right then
            entry.StandeeFlip = -1
        elseif right and not left then
            entry.StandeeFlip = 1
        end
        flip = entry.StandeeFlip or 1
    end

    -- 1단계(2D 탑다운): 위에서 내려다보는 카메라를 향하도록 눕히고 화면 축에 고정
    -- 2~3단계(3D): 필드·전투 모두 지금 화면을 그리는 카메라 쪽으로 직립 빌보드(Yaw만 회전)
    local is3D = Evo.HasFor(entry.Actor, "3D")
    local wantPitch = 0.0
    local wantYaw = 0.0
    if not is3D then
        local baseYaw = (GetTopDownYaw() - entry.Actor.Rotation.yaw) % 360
        if flip < 0 then
            wantPitch = -90.0
            wantYaw = (baseYaw + 180.0) % 360
        else
            wantPitch = 90.0
            wantYaw = baseYaw
        end
    else
        local cp
        if type(GetCameraLocation) == "function" then
            local ok, loc = pcall(GetCameraLocation)
            if ok and loc then cp = loc end
        end
        if not cp and entry.Actor.Name ~= Hero.FieldActor then
            local cam = ActorNamed("BattleCamera")
            if cam and cam:IsValid() then cp = cam.Location end
        end
        if cp then
            local ap = entry.Actor.Location
            local dx, dy = cp.x - ap.x, cp.y - ap.y
            if dx * dx + dy * dy > 1e-4 then
                local worldYaw = math.deg(math.atan(dy, dx))
                wantYaw = (worldYaw - entry.Actor.Rotation.yaw) % 360
            end
        end
        if flip < 0 then
            wantYaw = (wantYaw + 180.0) % 360
        end
    end
    if entry.StandeePitch ~= wantPitch or entry.StandeeYaw == nil or math.abs(entry.StandeeYaw - wantYaw) > 0.5 then
        entry.Standee.Rotation = FRotator(wantPitch, wantYaw, 0)
        entry.StandeePitch = wantPitch
        entry.StandeeYaw = wantYaw
        local feet = entry.Skeletal and entry.Skeletal:IsValid() and entry.Skeletal.Location or FVector(0, 0, 0)
        local zOff = is3D and 0.0 or 0.12
        entry.Standee.Location = FVector(feet.x, feet.y, feet.z + zOff)
    end
end

function Hero.Tick(dt)
    Clock = Clock + (dt or 0)
    local run = Run()
    if run and run.party then
        for i, name in ipairs(Hero.Slots) do Sync(ActorNamed(name), run.party[i]) end
        Sync(ActorNamed(Hero.FieldActor), run.party[run.leaderIndex or 1])
    end
    for _, entry in pairs(Dressed) do
        if entry.ScaleFix and entry.Actor:IsValid() and entry.Skeletal:IsValid() then
            entry.Actor:SetComponentRelativeScale(entry.Skeletal.Name, entry.ScaleFix)
        end
        pcall(LockYaw, entry)
        pcall(UpdateStandee, entry)
        pcall(SyncWeapons, entry)
        pcall(TickPosture, entry, dt)
        -- 액터 스크립트(필드 jrpg_player_anim 등)가 BeginPlay·리로드에서 UAL 그래프를 다시 만들면 믹사모 그래프로 되돌린다
        if entry.MeshPath and not entry.GraphFailed and entry.Actor:IsValid() and not AnimSet.IsBuiltFor(entry.Actor, "Mixamo", entry.GraphHero) then
            local ok, err = pcall(BuildGraph, entry)
            if not ok then
                entry.GraphFailed = true
                print("[EvoHero] " .. entry.Actor.Name .. " anim graph: " .. tostring(err))
            end
        end
    end
end

function Hero.RefreshAll()
    for key, entry in pairs(Dressed) do
        if entry.Actor:IsValid() then ShowVersion(entry) else Dressed[key] = nil end
    end
end

function Hero.InitScene()
    Hero.Tick(0)
    Evo.AddApplier(Hero.RefreshAll)
end

return Hero
