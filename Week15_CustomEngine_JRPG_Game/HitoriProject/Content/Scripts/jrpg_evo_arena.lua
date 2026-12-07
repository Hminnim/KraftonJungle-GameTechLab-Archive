-- ============================================================================
-- jrpg_evo_arena.lua — 이식형 3종 전투 아레나 & 진화 1~9단계 환경 연출 (담당: B, EVO-09)
-- ============================================================================
-- [이식성 규칙 (Role C 필드 씬 연동)]
--   - 필드 씬 외곽 원하는 위치에 빈 액터 "BattleArenaAnchor" 1개만 배치하면
--     3개 전투 아레나(잡몹 꽃밭 들판 / 스테이지 보스 신전 / 막보스 일식 대지)와
--     전투 좌표·조명·파티클이 모두 그 앵커 기준으로 자동 배치된다.
--   - "BattleArenaAnchor"가 없으면 기존 기본 좌표(-0.5, -35.8, 0)를 사용한다.
-- ============================================================================

local Evo  = require("jrpg_evolution")
local Look = require("jrpg_evo_look")
local Atmo = require("jrpg_evo_atmosphere")

local Arena = {}

local A = "FBX/Arena/"
local T = "FBX/Arena/Textures/"

-- 에셋 경로 표 (추후 푸른 구름 하늘 HDRI 등 추가 시 여기만 교체)
Arena.Assets = {
    -- 던전 팩 모듈 (cm 단위 -> unit 0.01)
    Floor         = A .. "MOD_Floor_01_O_straight_med_Static.fbx.bin",
    Column        = A .. "MOD_Column_01_large_Static.fbx.bin",
    ColumnBase    = A .. "MOD_Column_01_base_Static.fbx.bin",
    ColumnBlock   = A .. "MOD_Column_01_block_1_Static.fbx.bin",
    Archway       = A .. "MOD_Gateway_Arc_01_Static.fbx.bin",
    Wall          = A .. "MOD_Wall_01_O_straight_large_Static.fbx.bin",
    Railing       = A .. "MOD_Railing_01_straight_Static.fbx.bin",
    Brazier       = A .. "SM_PROP_brazier_dungeon_01_Static.fbx.bin",
    Torch         = A .. "SM_PROP_torch_standing_dungeon_Static.fbx.bin",
    Flag          = A .. "SM_PROP_flag_dungeon_01_Static.fbx.bin",
    Altar         = A .. "SM_PROP_altar_dungeon_01_Static.fbx.bin",
    Rug           = A .. "SM_PROP_rug_dungeon_01_Static.fbx.bin",
    HangingVine   = A .. "SM_PROP_vegetation_dungeon_01_Static.fbx.bin",

    -- 신규 환경 에셋 (targetSize로 자동 미터 정규화)
    Stage10Tree   = A .. "Env_Stage10Tree_Static.fbx.bin",
    FantasyTree   = A .. "Env_FantasyTree_Static.fbx.bin",
    RockBoulder   = A .. "Env_RockBoulder_Static.fbx.bin",
    ForestRock    = A .. "Env_ForestRock_Static.fbx.bin",
    DryBush       = A .. "Env_DryBush_Static.fbx.bin",
    Geranium      = A .. "Env_Geranium_Static.fbx.bin",
    WildFlowers   = A .. "Env_WildFlowers_Static.fbx.bin",

    -- 엔진 내장 프리미티브
    Cube          = "Cube",
    Sphere        = "Sphere",

    -- 하늘 파노라마 (추후 푸른 구름 하늘 HDRI 추가 시 SkyBlue 교체)
    SkyBlue       = "Effects/Textures/InitialD_Sky.hdr",
    SkyNight      = "Effects/Textures/NightSkyHDRI003_4K.hdr",
}

Arena.Textures = {
    FloorDark   = { { Base = T .. "T_ENV_MOD_Floor_01_v1_BC.png",       Normal = T .. "T_ENV_MOD_Floor_01_v1_N.png" } },
    FloorGrass  = { { Base = "Terrain/Layers/Grass_Albedo.png",         Normal = "Terrain/Layers/Grass_Normal.png" } },
    FloorRock   = { { Base = T .. "T_Ground_RockWall_BC.png",           Normal = T .. "T_Ground_RockWall_N.png" } },
    FloorRock16 = { { Base = T .. "T_Ground_Rock16_BC.png",             Normal = T .. "T_Ground_RockWall_N.png" } },
    FloorGrass037 = { { Base = T .. "T_Ground_Grass037_BC.png",       Normal = T .. "T_Ground_Grass037_N.png" } },   -- 잡몹 전투 바닥 (Ground037 1K)
    Wall        = { { Base = T .. "T_ENV_MOD_Wall_01_v1_BC.png",        Normal = T .. "T_ENV_MOD_Wall_01_v1_N.png" } },
    WallCoral   = { { Base = T .. "T_Ground_CoralFort_BC.png",          Normal = T .. "T_ENV_MOD_Wall_01_v1_N.png" } },
    Stone       = { { Base = T .. "T_ENV_MOD_StoneStack_01_v1_BC.png",  Normal = T .. "T_ENV_MOD_StoneStack_01_v1_N.png" } },
    StoneDeco   = { { Base = T .. "T_PROP_stone_deco_dungeon_BC.png",   Normal = T .. "T_PROP_stone_deco_dungeon_N.png" } },
    Metal       = { { Base = T .. "T_metal_dungeon_01_BC.png",          Normal = T .. "T_metal_dungeon_N.png" } },
    Flag        = { { Base = T .. "T_PROP_flags_dungeon_BC.png" } },
    Fabric      = { { Base = T .. "T_PROP_fabric_dungeon_BC.png" } },
    Veg         = { { Base = T .. "T_PROP_vegetation_dungeon_BC.png",   Masked = true } },

    -- 신규 환경 모델 멀티 슬롯 텍스처 (알파 컷아웃 식생은 Masked = true로 투명 처리)
    Stage10Tree = {
        { Slot = "leaves",     Base = T .. "T_Stage10Tree_Leaves_BC.png", Normal = T .. "T_Stage10Tree_Leaves_N.png", Masked = true },
        { Slot = "branch",     Base = T .. "T_Stage10Tree_Branch_BC.png", Normal = T .. "T_Stage10Tree_Branch_N.png", Masked = true },
        { Slot = "plant",      Base = T .. "T_Stage10Tree_Plant_BC.png",  Normal = T .. "T_Stage10Tree_Plant_N.png",  Masked = true },
        { Slot = "wooddebris", Base = T .. "T_Stage10Tree_Debris_BC.png", Normal = T .. "T_Stage10Tree_Debris_N.png" },
        {                      Base = T .. "T_Stage10Tree_Trunk_BC.png",  Normal = T .. "T_Stage10Tree_Trunk_N.png" },
    },
    FantasyTree = {
        { Slot = "blatt", Base = T .. "T_FantasyTree_Leaves_BC.png", Normal = T .. "T_FantasyTree_Leaves_N.png", Masked = true },
        {                 Base = T .. "T_FantasyTree_BC.png",        Normal = T .. "T_FantasyTree_N.png" },
    },
    RockBoulder = { { Base = T .. "RockBoulder_Image_0.png", Normal = T .. "RockBoulder_Image_2.png" } },
    ForestRock  = { { Base = T .. "T_ForestRock_BC.png",     Normal = T .. "T_ForestRock_N.png" } },
    DryBush     = { { Base = T .. "T_DryBush_BC.png",        Normal = T .. "T_DryBush_N.png", Masked = true } },
    Geranium    = { { Base = T .. "T_Geranium_BC.png",       Normal = T .. "T_Geranium_N.png" } },
    WildFlowers = {
        { Slot = "leaf",     Base = T .. "T_WildFlowerLeaf_BC.png" },
        { Slot = "flower_2", Base = T .. "T_WildFlower2_BC.png",      Normal = T .. "T_WildFlower2_N.png", Masked = true },
        { Slot = "flowe_3",  Base = T .. "T_WildFlower3_BC.png",      Masked = true },
        { Slot = "flower_1", Base = T .. "T_WildFlower1_BC.png",      Normal = T .. "T_WildFlower1_N.png", Masked = true },
        {                    Base = T .. "T_WildFlowerBranch_BC.png" },
    },
}

local MASKED_MAT = "Models/Trees/M_TreeLeaves.mat"

-- 결정적 의사난수 생성기 (자연스럽고 불규칙한 배치 + 재현 가능)
local function MakeRng(seed)
    local s = seed or 1337
    return function(lo, hi)
        s = (s * 1103515245 + 12345) % 2147483648
        local u = s / 2147483648.0
        if lo and hi then return lo + (hi - lo) * u end
        return u
    end
end

-- 캐릭터·보스 전투 동선을 침범하지 않도록 검사 (COMBAT-09: 아군·적 간격 2배 → 아군 X -5.2, 적 X +4.4 부근)
local function InBattleLane(x, y, pad)
    local p = pad or 0.0
    return (x > -7.6 - p and x < 6.0 + p and y > -5.6 - p and y < 5.6 + p)
end

-- 전체 공격 WideShot(아군 뒤 대각선 (-14.2, +7.0) → (-0.9, 0)) 및 Intro/Choice 후방 카메라 시야 회랑
local function InWideCamCorridor(x, y, pad)
    local p = pad or 0.0
    -- WideShot 카메라 위치(-15..+2, -3..+11.5)와 시선 구간에 기둥·나무·바위가 걸리지 않도록 비운다
    return (x > -18.5 - p and x < 2.2 + p and y > -3.0 - p and y < 11.5 + p)
end

-- COMBAT-09: 넓힌 아레나 바닥과 둘레 벽 (아레나 중심 기준 상대 좌표, m).
--   카메라가 아군 뒤로 최대 약 16m까지 빠지므로 뒤(-X)를 더 넓게 둔다. final(막보스)은 벽 없이 바닥만 넓힌다
Arena.Bounds = {
    mob   = { xMin = -22.0, xMax = 18.0, yMin = -18.0, yMax = 18.0, tile = 4.0 },
    boss  = { xMin = -22.0, xMax = 18.0, yMin = -18.0, yMax = 18.0, tile = 4.0 },
    final = { xMin = -24.0, xMax = 20.0, yMin = -22.0, yMax = 22.0, tile = 4.0 },
}
Arena.RockWall = { inset = 1.2, spacing = 3.0, sizeMin = 4.6, sizeMax = 6.4, treeSpacing = 6.5, treeOut = 2.6 }
Arena.TempleWall = { inset = 0.6, height = 7.0, pieceLen = 6.0, columnEvery = 2, columnHeight = 8.2, faceInward = true }   -- faceInward: 한쪽 면 벽 모듈을 아레나 안쪽으로 돌린다

-- 기준 앵커 대비 3개 아레나 중심 오프셋 (서로 90m 간격)
Arena.DEFAULT_ORIGIN = FVector(-0.5, -35.8, 0.0)
Arena.OFFSETS = {
    mob   = FVector(0.0,    0.0, 0.0),   -- 3번: 잡몹 유적 꽃밭 들판
    boss  = FVector(0.0,  -90.0, 0.0),   -- 2번: 스테이지 보스 고대 신전/유적
    final = FVector(0.0, -180.0, 0.0),   -- 1번: 막보스 일식 & 부유 암석 대지
}

-- 아레나별 조명·안개·하늘 프리셋 (진화 6단계 Light 활성화 시 적용)
Arena.Atmosphere = {
    mob = {
        sky        = "SkyBlue",
        sunInt     = 3.4,
        sunColor   = { 1.00, 0.96, 0.90 },
        fogDensity = 0.009,
        fogColor   = { 0.64, 0.58, 0.70 },
        fogMaxOp   = 0.45,
    },
    boss = {
        sky        = "SkyBlue",
        sunInt     = 1.65,
        sunColor   = { 0.85, 0.88, 1.00 },
        fogDensity = 0.020,
        fogColor   = { 0.14, 0.12, 0.16 },
        fogMaxOp   = 0.70,
    },
    final = {
        sky        = "SkyBlue",
        sunInt     = 1.15,
        sunColor   = { 0.82, 0.88, 1.00 },
        fogDensity = 0.013,
        fogColor   = { 0.52, 0.60, 0.72 },
        fogMaxOp   = 0.55,
    },
}

-- 내부 상태
local HostActor    = nil
local OriginPos    = Arena.DEFAULT_ORIGIN
local ActiveTheme  = "mob"
local Built        = false
local Clock        = 0.0
local ShapeComps   = {}
local MeshComps    = {}
local TerrainComps = {}
local LightEntries = {}
local FloatEntries = {}
local UnlitComps   = {}
local CompCounter  = 0

local function FindHost()
    local anchor = GetActorByName("BattleArenaAnchor")
    if anchor and anchor:IsValid() then
        OriginPos = anchor.Location
        return anchor
    end
    OriginPos = Arena.DEFAULT_ORIGIN
    local dir = GetActorByName("EvoDirector") or GetActorByName("JRPG_GameDirector")
    if dir and dir:IsValid() then return dir end
    return nil
end

local function ToLocal(worldPos)
    local h = HostActor.Location
    local dx, dy, dz = worldPos.x - h.x, worldPos.y - h.y, worldPos.z - h.z
    local yaw = math.rad(HostActor.Rotation.yaw or 0)
    local cy, sy = math.cos(yaw), math.sin(yaw)
    return FVector(dx * cy + dy * sy, -dx * sy + dy * cy, dz)
end

-- 슬롯 이름 부분 일치 + 폴백 텍스처 적용 (Masked=true 슬롯은 알파 컷아웃·양면 머티리얼로 먼저 전환)
local function ApplyTex(comp, rules)
    if not rules then return end
    local num = comp:GetNumMaterials()
    for slot = 0, num - 1 do
        local slotName = string.lower(tostring(comp.GetMaterialSlotName and comp:GetMaterialSlotName(slot) or ""))
        for _, rule in ipairs(rules) do
            local want = rule.Slot and string.lower(rule.Slot) or nil
            if want == nil or slotName:find(want, 1, true) ~= nil then
                if rule.Masked and comp.SetMaterial then
                    pcall(comp.SetMaterial, comp, slot, MASKED_MAT)
                end
                if rule.Base then pcall(comp.SetMaterialTexture, comp, slot, "BaseColorTexture", rule.Base) end
                if rule.Normal then pcall(comp.SetMaterialTexture, comp, slot, "NormalTexture", rule.Normal) end
                break
            end
        end
    end
end

-- 부유 암석 흔들림 값. 이름(번호)으로 정해지므로 씬에 구운 컴포넌트도 같은 값을 다시 얻는다
local function FloatParams(name)
    local num = tonumber(name:match("_(%d+)$")) or 1
    local rand = MakeRng(7000 + num * 131)
    if name:find("%-floatslow") then   -- 배경 거대 모노리스: 느리고 작게
        return { Amp = 0.35, Speed = 0.45, Phase = 0.2, Spin = 2.0 }
    end
    return { Amp = rand(0.35, 0.85), Speed = rand(0.42, 0.95), Phase = rand(0, 6.28), Spin = rand(-6.0, 6.0) }
end

local function RegisterFloat(comp, name)
    local p = FloatParams(name)
    local rot = comp.Rotation
    table.insert(FloatEntries, {
        Comp = comp, BaseLoc = comp.Location, BaseYaw = rot and rot.yaw or 0,
        Amp = p.Amp, Speed = p.Speed, Phase = p.Phase, Spin = p.Spin,
    })
end

-- 컴포넌트 이름 규칙 (씬에 구운 뒤에도 이름만 보고 다시 분류한다)
--   EvoArena_<테마>_<그룹>[-float|-floatslow][-unlit]_<번호>   그룹: shape / mesh / terrain
--   EvoArenaLight_<테마>_<번호>,  EvoArenaVFX_<테마>_<번호>
-- 컴포넌트 생성 도우미
--   opts.targetSize: 지정 시 GetLocalBounds()로 실제 크기를 재서 정확히 목표 미터 크기로 정규화한다
local function AddProp(theme, meshPath, relPos, rot, scale, opts)
    if not (HostActor and HostActor:IsValid()) then return nil end
    CompCounter = CompCounter + 1
    local tags = (opts and opts.group) or "mesh"
    if opts and opts.float then tags = tags .. (opts.float.slow and "-floatslow" or "-float") end
    if opts and opts.unlit then tags = tags .. "-unlit" end
    local name = string.format("EvoArena_%s_%s_%03d", theme, tags, CompCounter)
    local ok, comp = pcall(HostActor.AddStaticMeshComponent, HostActor, name, meshPath)
    if not ok or not comp then return nil end

    local center = Arena.GetCenter(theme)
    local wPos = FVector(center.x + relPos.x, center.y + relPos.y, center.z + relPos.z)
    local lPos = ToLocal(wPos)
    comp.Location = lPos
    if rot then comp.Rotation = rot end

    local sc
    if opts and opts.targetSize and comp.GetLocalBounds then
        local mn, mx = comp:GetLocalBounds()
        local longest = math.max(mx.x - mn.x, mx.y - mn.y, mx.z - mn.z)
        local s = (longest > 1e-4) and (opts.targetSize / longest) or 0.01
        sc = FVector(s, s, s)
    else
        local unit = (meshPath:sub(-8) == ".fbx.bin") and 0.01 or 1.0
        if type(scale) == "number" then
            local s = scale * unit
            sc = FVector(s, s, s)
        elseif scale then
            sc = FVector(scale.x * unit, scale.y * unit, scale.z * unit)
        else
            sc = FVector(unit, unit, unit)
        end
    end
    HostActor:SetComponentRelativeScale(name, sc)

    if opts and opts.tex then ApplyTex(comp, opts.tex) end
    -- 색은 머티리얼에 바로 적는다 (Look은 나중에 액터를 한 번에 읽어 이 색을 원래 색으로 쓴다).
    -- 컴포넌트마다 Look.AddComponent를 부르면 액터 전체를 매번 다시 칠해 컴포넌트 수의 제곱만큼 느려진다
    if opts and opts.color then
        for slot = 0, comp:GetNumMaterials() - 1 do
            pcall(comp.SetMaterialVector, comp, slot, "BaseColor", opts.color[1], opts.color[2], opts.color[3], 1.0)
        end
    end
    if opts and opts.unlit then
        for slot = 0, comp:GetNumMaterials() - 1 do pcall(comp.SetMaterialUnlit, comp, slot, true) end
    end
    return comp, name
end

local function AddLight(theme, relPos, intensity, radius, color)
    if not (HostActor and HostActor:IsValid()) then return nil end
    if not HostActor.AddPointLightComponent then return nil end
    CompCounter = CompCounter + 1
    local name = string.format("EvoArenaLight_%s_%03d", theme, CompCounter)
    local ok, comp = pcall(HostActor.AddPointLightComponent, HostActor, name, intensity, radius, color[1], color[2], color[3])
    if not ok or not comp then return nil end
    local center = Arena.GetCenter(theme)
    comp.Location = ToLocal(FVector(center.x + relPos.x, center.y + relPos.y, center.z + relPos.z))
    return comp
end

local function AddAmbientParticle(theme, templatePath, relPos, scale)
    if not (HostActor and HostActor:IsValid()) then return nil end
    CompCounter = CompCounter + 1
    local name = string.format("EvoArenaVFX_%s_%03d", theme, CompCounter)
    local ok, comp = pcall(HostActor.AddParticleSystemComponent, HostActor, name, templatePath, true)
    if not ok or not comp then return nil end
    local center = Arena.GetCenter(theme)
    comp.Location = ToLocal(FVector(center.x + relPos.x, center.y + relPos.y, center.z + relPos.z))
    if scale then HostActor:SetComponentRelativeScale(name, FVector(scale, scale, scale)) end
    return comp
end

-- ============================================================================
-- COMBAT-09 공용: 넓힌 바닥 / 진화 0~3단계 블록아웃 벽 / 둘레 바위벽 / 신전 석벽
-- ============================================================================
local function AddFloorTiles(theme, tex, color)
    local b = Arena.Bounds[theme]
    local t = b.tile
    local nx = math.ceil((b.xMax - b.xMin) / t)
    local ny = math.ceil((b.yMax - b.yMin) / t)
    for ix = 0, nx - 1 do
        for iy = 0, ny - 1 do
            local x = b.xMin + (ix + 0.5) * t
            local y = b.yMin + (iy + 0.5) * t
            AddProp(theme, Arena.Assets.Cube, FVector(x, y, -0.10), nil, FVector(t, t, 0.20), { tex = tex, color = color })
        end
    end
end

local function AddShapeFloor(theme, color)
    local b = Arena.Bounds[theme]
    local cx, cy = (b.xMin + b.xMax) * 0.5, (b.yMin + b.yMax) * 0.5
    AddProp(theme, Arena.Assets.Cube, FVector(cx, cy, -0.25), nil, FVector(b.xMax - b.xMin, b.yMax - b.yMin, 0.25),
        { group = "shape", color = color })
end

-- 진화 0~3단계(도형 단계)에도 둘레가 막혀 보이도록 단순 큐브 벽 4장
local function AddShapeWalls(theme, height, color)
    local b = Arena.Bounds[theme]
    local cx, cy = (b.xMin + b.xMax) * 0.5, (b.yMin + b.yMax) * 0.5
    local w, d, h = b.xMax - b.xMin, b.yMax - b.yMin, height
    local opts = { group = "shape", color = color }
    AddProp(theme, Arena.Assets.Cube, FVector(cx, b.yMin, h * 0.5), nil, FVector(w, 1.0, h), opts)
    AddProp(theme, Arena.Assets.Cube, FVector(cx, b.yMax, h * 0.5), nil, FVector(w, 1.0, h), opts)
    AddProp(theme, Arena.Assets.Cube, FVector(b.xMin, cy, h * 0.5), nil, FVector(1.0, d, h), opts)
    AddProp(theme, Arena.Assets.Cube, FVector(b.xMax, cy, h * 0.5), nil, FVector(1.0, d, h), opts)
end

-- 사각 둘레를 일정 간격으로 걷는 점들 (inset만큼 안쪽, 모서리 포함). fn(x, y, outwardYawDeg)
local function WalkPerimeter(theme, inset, spacing, fn)
    local b = Arena.Bounds[theme]
    local x0, x1, y0, y1 = b.xMin + inset, b.xMax - inset, b.yMin + inset, b.yMax - inset
    local sides = {
        { x0, y0, x1, y0, -90 }, { x1, y0, x1, y1, 0 },
        { x1, y1, x0, y1, 90 },  { x0, y1, x0, y0, 180 },
    }
    for _, sd in ipairs(sides) do
        local len = math.sqrt((sd[3] - sd[1]) ^ 2 + (sd[4] - sd[2]) ^ 2)
        local n = math.max(1, math.floor(len / spacing + 0.5))
        for i = 0, n - 1 do
            local u = i / n
            fn(sd[1] + (sd[3] - sd[1]) * u, sd[2] + (sd[4] - sd[2]) * u, sd[5])
        end
    end
end

-- 잡몹: 자연 바위가 빙 둘러선 벽 + 그 바깥 나무 줄 (진화 4단계 메시부터 보인다)
local function AddRockRing(theme, seed, rockColor)
    local M, Tex, cfg = Arena.Assets, Arena.Textures, Arena.RockWall
    local rand = MakeRng(seed)
    local k = 0
    WalkPerimeter(theme, cfg.inset, cfg.spacing, function(x, y)
        k = k + 1
        local isB = (k % 3 ~= 0)
        AddProp(theme, isB and M.RockBoulder or M.ForestRock,
            FVector(x + rand(-0.6, 0.6), y + rand(-0.6, 0.6), -0.35), FRotator(rand(-8, 8), rand(0, 360), rand(-8, 8)), nil,
            { targetSize = rand(cfg.sizeMin, cfg.sizeMax), tex = isB and Tex.RockBoulder or Tex.ForestRock, color = rockColor })
    end)
    -- 바위 틈 사이로 바깥이 비치지 않게 한 줄 더 바깥에 엇갈린 바위
    WalkPerimeter(theme, -0.8, cfg.spacing * 1.5, function(x, y)
        AddProp(theme, M.ForestRock, FVector(x + rand(-0.5, 0.5), y + rand(-0.5, 0.5), -0.4), FRotator(0, rand(0, 360), 0), nil,
            { targetSize = rand(cfg.sizeMin + 0.6, cfg.sizeMax + 0.8), tex = Tex.ForestRock, color = rockColor })
    end)
    WalkPerimeter(theme, -cfg.treeOut, cfg.treeSpacing, function(x, y)
        AddProp(theme, M.FantasyTree, FVector(x + rand(-1.0, 1.0), y + rand(-1.0, 1.0), 0.0), FRotator(0, rand(0, 360), 0), nil,
            { targetSize = rand(8.0, 11.0), tex = Tex.FantasyTree })
    end)
end

-- 보스: 던전 팩 석벽 모듈을 실제 크기를 재서 둘레에 빈틈 없이 잇고, 이음매마다 기둥을 세운다
local WallFit = nil   -- { lenAxis = "x"|"y", len, thick, height, cx, cy, minZ } (원본 메시 단위)
local function MeasureWall(theme)
    if WallFit then return WallFit end
    local comp, name = AddProp(theme, Arena.Assets.Wall, FVector(0, 0, -50.0), nil, 1.0, {})
    if not (comp and comp.GetLocalBounds) then return nil end
    local mn, mx = comp:GetLocalBounds()
    comp.Visible = false
    local ex, ey, ez = mx.x - mn.x, mx.y - mn.y, mx.z - mn.z
    WallFit = {
        lenAxis = (ex >= ey) and "x" or "y",
        len = math.max(ex, ey), thick = math.min(ex, ey), height = ez,
        cx = (mn.x + mx.x) * 0.5, cy = (mn.y + mx.y) * 0.5, minZ = mn.z,
    }
    return WallFit
end

local function AddTempleWalls(theme, tex, color, colTex, colColor)
    local M, cfg, b = Arena.Assets, Arena.TempleWall, Arena.Bounds[theme]
    local fit = MeasureWall(theme)
    local x0, x1, y0, y1 = b.xMin + cfg.inset, b.xMax - cfg.inset, b.yMin + cfg.inset, b.yMax - cfg.inset
    local sides = { { x0, y0, x1, y0 }, { x1, y0, x1, y1 }, { x1, y1, x0, y1 }, { x0, y1, x0, y0 } }
    for _, sd in ipairs(sides) do
        local dx, dy = sd[3] - sd[1], sd[4] - sd[2]
        local len = math.sqrt(dx * dx + dy * dy)
        local n = math.max(1, math.floor(len / cfg.pieceLen + 0.5))
        local piece = len / n
        local yaw = math.deg(math.atan(dy, dx))
        for i = 0, n - 1 do
            local u = (i + 0.5) / n
            local px, py = sd[1] + dx * u, sd[2] + dy * u
            if fit then
                -- 높이로 균일 배율을 정하고, 길이 축만 조각 길이에 맞게 늘린다
                local s = cfg.height / math.max(1e-4, fit.height)
                local sl = piece / math.max(1e-4, fit.len)
                local sx, sy = (fit.lenAxis == "x") and sl or s, (fit.lenAxis == "y") and sl or s
                -- 벽 모듈은 한쪽 면만 그려진다. 둘레를 도는 방향 그대로 두면 바깥을 향해서 전투 카메라(안쪽)에서 안 보이므로 180도 돌려 안쪽을 보게 한다
                local wyaw = ((fit.lenAxis == "x") and yaw or (yaw - 90)) + (cfg.faceInward and 180 or 0)
                -- 피벗이 메시 가운데가 아닐 수 있다: 회전·배율 적용한 중심 오프셋을 빼서 정확히 둘레 선 위에 놓는다
                local ox, oy = fit.cx * sx, fit.cy * sy
                local r = math.rad(wyaw)
                local wx, wy = ox * math.cos(r) - oy * math.sin(r), ox * math.sin(r) + oy * math.cos(r)
                AddProp(theme, M.Wall, FVector(px - wx, py - wy, -fit.minZ * s), FRotator(0, wyaw, 0),
                    FVector(sx * 100.0, sy * 100.0, s * 100.0), { tex = tex, color = color })
            else
                AddProp(theme, M.Cube, FVector(px, py, cfg.height * 0.5), FRotator(0, yaw, 0), FVector(piece, 0.8, cfg.height),
                    { color = color })
            end
            if i % cfg.columnEvery == 0 then
                local cx, cy = sd[1] + dx * (i / n), sd[2] + dy * (i / n)
                AddProp(theme, M.Column, FVector(cx, cy, 0.0), nil, nil, { targetSize = cfg.columnHeight, tex = colTex, color = colColor })
            end
        end
    end
end

-- ============================================================================
-- 아레나 1: 잡몹 전용 — 꽃피는 신묘한 유적 초원 (3번 이미지)
-- ============================================================================
local function BuildMobArena()
    local M, Tex = Arena.Assets, Arena.Textures
    local rand = MakeRng(3091)

    -- 진화 0~3단계 블록아웃
    AddShapeFloor("mob", { 0.36, 0.48, 0.34 })
    AddShapeWalls("mob", 5.0, { 0.46, 0.50, 0.44 })
    AddProp("mob", M.Cube, FVector(8.5, -5.5, 2.2), nil, FVector(0.9, 0.9, 2.2),  { group = "shape", color = { 0.55, 0.54, 0.52 } })
    AddProp("mob", M.Cube, FVector(8.5,  5.5, 2.2), nil, FVector(0.9, 0.9, 2.2),  { group = "shape", color = { 0.55, 0.54, 0.52 } })

    -- 진화 4~9단계 빈틈 없는 초원 바닥 (COMBAT-09: 40m x 36m, 4m 타일) + 둘레 자연 바위벽
    AddFloorTiles("mob", Tex.FloorGrass037, { 0.92, 0.95, 0.90 })   -- 실사 잔디 텍스처라 색조는 거의 흰색
    AddRockRing("mob", 4127, { 0.70, 0.70, 0.68 })
    -- 중앙 돌길은 없앴다 (잡몹은 전부 초원). 그 돌바닥(Tex.FloorRock)은 최종 보스 대지 바닥으로 옮김

    -- 신묘한 부서진 돌벽 & 유적 기둥 (후경 + 좌우 비대칭 배치)
    AddProp("mob", M.Wall,        FVector(11.2, -5.8, 0.0), FRotator(0,  72, 0), 1.10, { tex = Tex.WallCoral, color = { 0.76, 0.72, 0.78 } })
    AddProp("mob", M.Wall,        FVector(12.0,  6.2, 0.0), FRotator(0, 108, 0), 1.00, { tex = Tex.WallCoral, color = { 0.74, 0.70, 0.76 } })
    AddProp("mob", M.Column,      FVector(8.8,  -7.8, 0.0), FRotator(0,  18, 0), 1.00, { tex = Tex.Stone,     color = { 0.74, 0.72, 0.78 } })
    AddProp("mob", M.Column,      FVector(9.2,   8.2, 0.0), FRotator(0, -14, 0), 0.90, { tex = Tex.Stone,     color = { 0.72, 0.70, 0.76 } })

    -- 판타지 나무 6그루 (WideShot 후방 시야 회랑을 피해 초원 외곽을 자연스럽게 감싸는 배치)
    local mobTrees = {
        { 12.6, -9.2,  8.2,  25 }, { 12.0,  10.4, 7.4, 145 },
        {  5.8, -12.6, 6.8,  65 }, {  6.4,  12.6, 7.0, 200 },
        { -9.0, -13.6, 6.4, 240 }, { -9.0,  14.2, 6.2,  95 },
    }
    for _, t in ipairs(mobTrees) do
        AddProp("mob", M.FantasyTree, FVector(t[1], t[2], 0.0), FRotator(0, t[4], 0), nil, { targetSize = t[3], tex = Tex.FantasyTree })
    end

    -- 초원 꽃밭: 제라늄 22개 + 야생화 24개 + 녹색 덤불 10개 랜덤 산포 (중앙 전투 동선 제외)
    local placed = 0
    local tries = 0
    while placed < 40 and tries < 360 do
        tries = tries + 1
        local x, y = rand(-19.0, 15.0), rand(-15.0, 15.0)
        if not InBattleLane(x, y, -0.6) then
            placed = placed + 1
            AddProp("mob", M.Geranium, FVector(x, y, 0.02), FRotator(0, rand(0, 360), 0), nil,
                { targetSize = rand(0.95, 1.55), tex = Tex.Geranium })
        end
    end

    placed, tries = 0, 0
    while placed < 44 and tries < 360 do
        tries = tries + 1
        local x, y = rand(-19.0, 15.0), rand(-15.0, 15.0)
        if not InBattleLane(x, y, -0.8) then
            placed = placed + 1
            AddProp("mob", M.WildFlowers, FVector(x, y, 0.02), FRotator(0, rand(0, 360), 0), nil,
                { targetSize = rand(1.15, 1.85), tex = Tex.WildFlowers })
        end
    end

    placed, tries = 0, 0
    while placed < 18 and tries < 220 do
        tries = tries + 1
        local x, y = rand(-19.0, 15.0), rand(-15.0, 15.0)
        if not InBattleLane(x, y, 0.8) then
            placed = placed + 1
            AddProp("mob", M.DryBush, FVector(x, y, 0.02), FRotator(0, rand(0, 360), 0), nil,
                { targetSize = rand(1.25, 2.05), tex = Tex.DryBush, color = { 0.44, 0.62, 0.36 } })
        end
    end

    -- 외곽 자연 바위 7개 (9단계 지형 강조 포함, WideShot 카메라 시야 회랑 제외)
    for i = 1, 7 do
        local ang = (i / 7.0) * math.pi * 2.0 + rand(-0.2, 0.2)
        local r = rand(12.0, 15.0)
        local rx, ry = math.cos(ang) * r, math.sin(ang) * r
        if not InWideCamCorridor(rx, ry, 1.8) then
            local isB = (i % 2 == 0)
            AddProp("mob", isB and M.RockBoulder or M.ForestRock,
                FVector(rx, ry, -0.15), FRotator(0, rand(0, 360), 0), nil,
                { group = "terrain", targetSize = rand(2.6, 3.8), tex = isB and Tex.RockBoulder or Tex.ForestRock })
        end
    end

    -- 6단계 야외 햇빛 보조광
    AddLight("mob", FVector(4.0, 0.0, 7.5), 14.0, 22.0, { 1.00, 0.94, 0.84 })
    -- 바람 입자(PS_FieldWind)는 별 반짝이가 전투 화면을 가려서 뺐다
end

-- ============================================================================
-- 아레나 2: 스테이지 보스(1~9) 전용 — 빛이 스며드는 고대 신전/유적 (2번 이미지)
-- ============================================================================
local function BuildBossTempleArena()
    local M, Tex = Arena.Assets, Arena.Textures

    -- 진화 0~3단계 블록아웃
    AddShapeFloor("boss", { 0.24, 0.22, 0.24 })
    AddShapeWalls("boss", 7.0, { 0.40, 0.36, 0.32 })
    AddProp("boss", M.Cube, FVector(6.5, -3.5, 3.2), nil, FVector(0.8, 0.8, 3.2), { group = "shape", color = { 0.44, 0.38, 0.30 } })
    AddProp("boss", M.Cube, FVector(6.5,  3.5, 3.2), nil, FVector(0.8, 0.8, 3.2), { group = "shape", color = { 0.44, 0.38, 0.30 } })
    AddProp("boss", M.Cube, FVector(6.5,  0.0, 6.4), nil, FVector(0.9, 4.4, 0.6), { group = "shape", color = { 0.46, 0.40, 0.32 } })

    -- 어두운 석조 신전 바닥 (COMBAT-09: 40m x 36m, 4m 타일) + 중앙 고대 카펫 + 둘레 신전 석벽·기둥
    AddFloorTiles("boss", Tex.FloorDark, { 0.42, 0.40, 0.42 })
    AddTempleWalls("boss", Tex.Wall, { 0.46, 0.42, 0.38 }, Tex.Stone, { 0.56, 0.50, 0.42 })
    AddProp("boss", M.Rug, FVector(0.5, 0.0, 0.02), FRotator(0, 90, 0), FVector(1.5, 1.4, 1.0),
        { tex = Tex.Fabric, color = { 0.55, 0.42, 0.28 } })

    -- 보스 뒤쪽 대형 아치 + 제단 + 좌우 신전 벽
    AddProp("boss", M.Archway, FVector(7.2,  0.0, 0.0), FRotator(0,  90, 0), 1.55, { tex = Tex.StoneDeco, color = { 0.62, 0.55, 0.44 } })
    AddProp("boss", M.Altar,   FVector(9.2,  0.0, 0.0), FRotator(0,  90, 0), 1.25, { tex = Tex.StoneDeco, color = { 0.52, 0.46, 0.38 } })
    AddProp("boss", M.Wall,    FVector(7.4, -5.8, 0.0), FRotator(0,  82, 0), 1.20, { tex = Tex.Wall,      color = { 0.46, 0.42, 0.38 } })
    AddProp("boss", M.Wall,    FVector(7.4,  5.8, 0.0), FRotator(0,  98, 0), 1.20, { tex = Tex.Wall,      color = { 0.46, 0.42, 0.38 } })

    -- 좌우 열주(기둥 6개 + 받침 + 난간): 전체 공격 WideShot 시야((-14.2, +7.0) → (-0.9, 0))를 가리지 않도록 좌우 외곽으로 넓힘
    local colPos = {
        {  6.2,  -5.8 }, {  6.2,  5.8 },
        {  1.2, -10.8 }, {  1.2, 12.2 },
        { -6.5, -11.4 }, { -6.5, 13.2 },
    }
    for _, cp in ipairs(colPos) do
        AddProp("boss", M.ColumnBase, FVector(cp[1], cp[2], 0.0), nil, 1.15, { tex = Tex.Stone, color = { 0.56, 0.50, 0.42 } })
        AddProp("boss", M.Column,     FVector(cp[1], cp[2], 0.0), nil, 1.15, { tex = Tex.Stone, color = { 0.58, 0.52, 0.44 } })
    end
    AddProp("boss", M.Railing, FVector(-2.4, -11.2, 0.45), FRotator(0, 0, 0), 1.10, { tex = Tex.StoneDeco, color = { 0.48, 0.44, 0.38 } })
    AddProp("boss", M.Railing, FVector(-2.4,  12.6, 0.45), FRotator(0, 0, 0), 1.10, { tex = Tex.StoneDeco, color = { 0.48, 0.44, 0.38 } })

    -- 벽면 덩굴 + 양옆 장식 덤불/제라늄 + 깃발
    AddProp("boss", M.HangingVine, FVector(7.1, -3.4, 3.6), FRotator(0,  90, 0), 1.45, { tex = Tex.Veg,  color = { 0.38, 0.48, 0.34 } })
    AddProp("boss", M.HangingVine, FVector(7.1,  3.4, 3.6), FRotator(0,  90, 0), 1.45, { tex = Tex.Veg,  color = { 0.38, 0.48, 0.34 } })
    AddProp("boss", M.DryBush,     FVector(6.0, -3.1, 0.0), FRotator(0,  20, 0), nil,  { targetSize = 1.45, tex = Tex.DryBush, color = { 0.42, 0.50, 0.36 } })
    AddProp("boss", M.DryBush,     FVector(6.0,  3.1, 0.0), FRotator(0, -30, 0), nil,  { targetSize = 1.45, tex = Tex.DryBush, color = { 0.42, 0.50, 0.36 } })
    AddProp("boss", M.Flag,        FVector(6.8, -4.6, 1.2), FRotator(0,  90, 0), 1.00, { tex = Tex.Flag, color = { 0.72, 0.56, 0.36 } })
    AddProp("boss", M.Flag,        FVector(6.8,  4.6, 1.2), FRotator(0,  90, 0), 1.00, { tex = Tex.Flag, color = { 0.72, 0.56, 0.36 } })

    -- 스탠딩 횃불 4개 + 천장 화로 2개 + 6단계 불빛 + 8단계 불꽃 파티클
    local torches = {
        { 4.8, -5.4 }, { 4.8,  5.4 },
        { -0.6, -9.8 }, { -0.6, 11.4 },   -- COMBAT-09: WideShot 시야 회랑 밖으로 배치
    }
    for _, bp in ipairs(torches) do
        AddProp("boss", M.Torch, FVector(bp[1], bp[2], 0.0), nil, 1.35, { tex = Tex.Metal, color = { 0.58, 0.50, 0.42 } })
        AddLight("boss", FVector(bp[1], bp[2], 2.55), 16.0, 11.5, { 1.00, 0.58, 0.24 })
        AddAmbientParticle("boss", "Evo/Effects/FieldGimmick/PS_FieldFire.particle", FVector(bp[1], bp[2], 2.35), 0.60)
    end
    AddProp("boss", M.Brazier, FVector(3.8, -2.8, 6.2), nil, 0.85, { tex = Tex.Metal, color = { 0.52, 0.46, 0.40 } })
    AddProp("boss", M.Brazier, FVector(3.8,  2.8, 6.2), nil, 0.85, { tex = Tex.Metal, color = { 0.52, 0.46, 0.40 } })

    -- 천장 틈에서 보스 머리 위로 스며드는 야외 햇빛
    AddLight("boss", FVector(3.2, 0.0, 8.2), 18.0, 16.0, { 0.86, 0.90, 1.00 })

    -- 9단계 지형 외곽 폐허 바위 (WideShot 시야 회랑을 제외한 외곽에 배치)
    for i = 1, 6 do
        local ang = (i / 6.0) * math.pi * 2.0
        local rx, ry = math.cos(ang) * 14.8, math.sin(ang) * 14.8
        if not InWideCamCorridor(rx, ry, 2.0) then
            local isB = (i % 2 == 0)
            AddProp("boss", isB and M.RockBoulder or M.ForestRock,
                FVector(rx, ry, -0.15), FRotator(0, i * 55, 0), nil,
                { group = "terrain", targetSize = 3.2, tex = isB and Tex.RockBoulder or Tex.ForestRock, color = { 0.45, 0.42, 0.44 } })
        end
    end
end

-- ============================================================================
-- 아레나 3: 최종 보스(수료 심사) 전용 — 일식의 하늘 & 부유 암석 대지 (1번 이미지)
-- ============================================================================
local function BuildFinalEclipseArena()
    local M, Tex = Arena.Assets, Arena.Textures
    local rand = MakeRng(9047)

    -- 진화 0~3단계 블록아웃
    AddShapeFloor("final", { 0.32, 0.36, 0.42 })   -- 막보스 대지는 벽 없이 탁 트인 채로 둔다

    -- 광활한 돌바닥: 3m x 3m 작은 큐브 타일 10x10 격자(30m x 30m, 빈틈·늘어짐 없음).
    -- 잡몹 초원 중앙 돌길에 쓰던 암석 바닥(Tex.FloorRock)을 전체에 깐다. 일식 아래라 살짝 차갑고 어둡게
    AddFloorTiles("final", Tex.FloorRock, { 0.70, 0.70, 0.75 })   -- COMBAT-09: 44m x 44m

    -- 10스테이지 막보스 전용 고목 (Env_Stage10Tree) 10그루 — 좌우·후경 자연 산포 (WideShot 시야 회랑 및 일식 시야 완전 제외)
    local placed, tries = 0, 0
    while placed < 10 and tries < 280 do
        tries = tries + 1
        local x, y = rand(-13.5, 18.0), rand(-18.5, 18.5)
        -- 중앙 전투 동선, 보스 뒤 일식 시야(X>7, Y 2.5..11.5), 그리고 WideShot 후방 카메라 시야 회랑을 모두 비운다
        local blocksEclipse = (x > 7.0 and y > 2.5 and y < 11.5)
        if not InBattleLane(x, y, 2.8) and not InWideCamCorridor(x, y, 2.6) and not blocksEclipse then
            placed = placed + 1
            local shade = rand(0.64, 0.82)
            AddProp("final", M.Stage10Tree, FVector(x, y, 0.0), FRotator(rand(-4, 4), rand(0, 360), rand(-4, 4)), nil,
                { targetSize = rand(5.8, 10.5), tex = Tex.Stage10Tree, color = { shade, shade + 0.02, shade + 0.08 } })
        end
    end

    -- 바닥 마른 덤불 (Env_DryBush, 알파 컷아웃 적용) 38곳 — 불규칙 자연 군락 산포
    placed, tries = 0, 0
    while placed < 38 and tries < 320 do
        tries = tries + 1
        local x, y = rand(-12.5, 14.5), rand(-13.5, 13.5)
        if not InBattleLane(x, y, -0.3) then
            placed = placed + 1
            local tone = rand(0.55, 0.78)
            AddProp("final", M.DryBush, FVector(x, y, 0.0), FRotator(rand(-6, 6), rand(0, 360), rand(-6, 6)), nil,
                { targetSize = rand(0.95, 2.35), tex = Tex.DryBush, color = { tone, tone * 0.94, tone * 0.84 } })
        end
    end

    -- 개기일식 (하늘 후경 우측 상단): 무광 암청색 달 + 노란빛·하얀빛 코로나 번짐 파티클
    AddProp("final", M.Sphere, FVector(32.0, 8.2, 13.4), nil, FVector(3.35, 3.35, 3.35), { color = { 0.06, 0.08, 0.13 }, unlit = true })
    AddAmbientParticle("final", "Evo/Effects/SolarEclipse/PS_SolarEclipse.particle", FVector(33.2, 8.4, 13.5), 1.0)
    AddLight("final", FVector(16.0, 4.0, 10.0), 22.0, 32.0, { 1.00, 0.94, 0.78 })

    -- 배경 중앙 기울어진 거대 부유 거석(모노리스)
    AddProp("final", M.Column, FVector(16.5, -2.2, 4.8), FRotator(14, 25, -18), FVector(2.8, 2.8, 3.6),
        { tex = Tex.Stone, color = { 0.14, 0.16, 0.22 }, float = { slow = true } })

    -- 공중에 둥둥 떠다니는 자연 바위 14개 (Env_RockBoulder + Env_ForestRock)
    for i = 1, 14 do
        local isB = (i % 2 == 0)
        local x = rand(5.5, 22.0)
        local y = (i % 2 == 0) and rand(4.0, 14.0) or rand(-14.0, -3.5)
        local z = rand(2.6, 10.2)
        AddProp("final", isB and M.RockBoulder or M.ForestRock,
            FVector(x, y, z), FRotator(rand(-25, 25), rand(0, 360), rand(-25, 25)), nil, {
            targetSize = rand(1.8, 4.0),
            tex   = isB and Tex.RockBoulder or Tex.ForestRock,
            color = { 0.42, 0.45, 0.52 },
            float = {},   -- 흔들림 값은 FloatParams(이름)가 정한다
        })
    end

    -- 바람 입자(PS_FieldWind)는 별 반짝이가 전투 화면을 가려서 뺐다
end

-- ============================================================================
-- 공개 API
-- ============================================================================

function Arena.GetCenter(theme)
    local off = Arena.OFFSETS[theme or ActiveTheme or "mob"] or Arena.OFFSETS.mob
    return FVector(OriginPos.x + off.x, OriginPos.y + off.y, OriginPos.z + off.z)
end

function Arena.GetActiveTheme()
    return ActiveTheme
end

function Arena.ApplyEvo()
    if not Built then return end
    local hasMesh    = Evo.Has("StaticMesh")
    local hasLight   = Evo.Has("Light")
    local hasTerrain = Evo.Has("Terrain")

    for _, c in ipairs(ShapeComps) do
        if c and c:IsValid() then c.Visible = not hasMesh end
    end
    for _, c in ipairs(MeshComps) do
        if c and c:IsValid() then c.Visible = hasMesh end
    end
    for _, c in ipairs(TerrainComps) do
        if c and c:IsValid() then c.Visible = hasMesh and hasTerrain end
    end
    for _, le in ipairs(LightEntries) do
        if le.Comp and le.Comp:IsValid() then
            local on = hasLight and (le.Theme == ActiveTheme)
            pcall(function() le.Comp.Intensity = on and le.BaseIntensity or 0.0 end)
        end
    end
    -- 일식의 달처럼 늘 빛을 안 받는 메시: Look이 빛 단계에 맞춰 칠한 뒤(이 applier가 그 뒤에 등록됨) 다시 Unlit으로
    for _, c in ipairs(UnlitComps) do
        if c and c:IsValid() then
            for slot = 0, c:GetNumMaterials() - 1 do pcall(c.SetMaterialUnlit, c, slot, true) end
        end
    end
    Arena.ApplyAtmosphere(ActiveTheme)
end

-- 해·하늘·안개는 공용 분위기 모듈이 맡는다 (EVO-10). 아레나는 프리셋만 넘긴다
--   전투 중이면 이 아레나 프리셋, 필드면 필드 프리셋이 다시 적용된다 (theme 인자는 예전 호출 호환용)
function Arena.ApplyAtmosphere(theme)
    Atmo.Apply()
end

function Arena.SetActiveTheme(theme)
    if not Arena.OFFSETS[theme] then theme = "mob" end
    ActiveTheme = theme
    Atmo.EnterBattle(theme)   -- 전투 시작: 이 아레나의 분위기로 (필드 복귀는 Atmo.Tick이 본다)
    if Built then
        Arena.ApplyEvo()
    end
    return Arena.GetCenter(theme)
end

local LEGACY_ARENA_ACTORS = {
    "Battle_Floor", "Battle_Ring",
    "Battle_Pillar_1", "Battle_Pillar_2", "Battle_Pillar_3", "Battle_Pillar_4",
}

local function HideLegacyBattlePlaceholders()
    for _, aname in ipairs(LEGACY_ARENA_ACTORS) do
        local a = GetActorByName(aname)
        if a and a:IsValid() then
            for _, cname in ipairs(a:GetComponentNames()) do
                local c = a:GetComponent(cname)
                if c and c:IsValid() and c:IsPrimitive() then
                    c.Visible = false
                end
            end
        end
    end
end

-- 호스트 액터의 아레나 컴포넌트를 이름으로 분류한다 (씬에 구운 것이든 방금 만든 것이든 같다)
local function IndexComponents()
    local found = 0
    for _, cname in ipairs(HostActor:GetComponentNames()) do
        local c = HostActor:GetComponent(cname)
        if c and c:IsValid() then
            local lightTheme = cname:match("^EvoArenaLight_(%a+)_%d+$")
            local theme, tags = cname:match("^EvoArena_(%a+)_([%a%-]+)_%d+$")
            if lightTheme then
                found = found + 1
                local base = 0
                pcall(function() base = c.Intensity end)
                table.insert(LightEntries, { Comp = c, Theme = lightTheme, BaseIntensity = base })
            elseif theme and tags then
                found = found + 1
                local grp = tags:match("^(%a+)")
                if grp == "shape" then
                    table.insert(ShapeComps, c)
                elseif grp == "terrain" then
                    table.insert(TerrainComps, c)
                else
                    table.insert(MeshComps, c)
                end
                if tags:find("%-float") then RegisterFloat(c, cname) end
                if tags:find("%-unlit") then table.insert(UnlitComps, c) end
            elseif cname:match("^EvoArenaVFX_") then
                found = found + 1
            end
        end
    end
    return found
end

-- 씬에 아직 안 구운 경우: 실행 중에 3개 아레나를 만든다 (느리고 시작할 때 생겨나는 게 보인다).
-- 호스트가 BattleArenaAnchor면 만든 직후(Look이 칠하기 전) 그 액터를 Saved/EvoArenaBake.json으로 저장한다.
-- 그 파일을 씬에 합치면(Tools/Evo/arena-bake.js) 다음부터는 씬에 있는 컴포넌트를 그대로 쓴다
Arena.BakeFile = "EvoArenaBake.json"

local function BuildAtRuntime()
    WallFit = nil
    BuildMobArena()
    BuildBossTempleArena()
    BuildFinalEclipseArena()
    if HostActor.Name == "BattleArenaAnchor" and SaveActorToFile then
        local ok, saved = pcall(SaveActorToFile, HostActor, Arena.BakeFile)
        if ok and saved then
            print("[EvoArena] 아레나를 Saved/" .. Arena.BakeFile .. " 로 저장했다. 씬에 합치려면: node Tools/Evo/arena-bake.js merge <씬>")
        else
            print("[EvoArena] 아레나 저장 실패: " .. tostring(saved))
        end
    end
    -- Look은 씬 시작 때 이미 이 액터를 읽었다. 새 컴포넌트를 한 번에 다시 읽게 한다
    if Look.RescanActor then Look.RescanActor(HostActor) end
end

function Arena.InitScene()
    Built = false
    ShapeComps, MeshComps, TerrainComps, LightEntries, FloatEntries, UnlitComps = {}, {}, {}, {}, {}, {}
    CompCounter = 0

    HostActor = FindHost()
    if not HostActor then
        print("[EvoArena] no anchor/director actor found; skipping arena build")
        return
    end

    HideLegacyBattlePlaceholders()
    local baked = IndexComponents()
    local how = "scene"
    if baked == 0 then
        how = "runtime"
        BuildAtRuntime()
        IndexComponents()
    end
    Built = true

    Atmo.SetBattlePresets(Arena.Atmosphere, function(key) return Arena.Assets[key] or "" end)
    Arena.ApplyEvo()
    Evo.AddApplier(Arena.ApplyEvo)
    print(string.format("[EvoArena] 3 arenas (%s, %d meshes, %d lights) at origin (%.1f, %.1f, %.1f) via %s",
        how, #ShapeComps + #MeshComps + #TerrainComps, #LightEntries, OriginPos.x, OriginPos.y, OriginPos.z, HostActor.Name))
end

function Arena.Tick(dt)
    if not Built or #FloatEntries == 0 then return end
    if ActiveTheme ~= "final" and not Evo.Has("StaticMesh") then return end
    Clock = Clock + (dt or 0)
    for _, fe in ipairs(FloatEntries) do
        if fe.Comp and fe.Comp:IsValid() then
            local dz = math.sin(Clock * fe.Speed + fe.Phase) * fe.Amp
            fe.Comp.Location = FVector(fe.BaseLoc.x, fe.BaseLoc.y, fe.BaseLoc.z + dz)
            local rot = fe.Comp.Rotation
            fe.Comp.Rotation = FRotator(rot.pitch, fe.BaseYaw + Clock * fe.Spin, rot.roll)
        end
    end
end

return Arena
