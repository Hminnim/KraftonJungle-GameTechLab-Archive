-- ============================================================================
-- jrpg_evo_atmosphere.lua — 해·하늘·안개와 바깥 환경 연출을 혼자 맡는 공용 분위기 모듈 (담당: B, EVO-10)
-- ============================================================================
-- 필드와 전투 아레나는 같은 월드라 해(DirectionalLight)·하늘(SkyLight 파노라마)·높이 안개를 함께 쓴다.
-- 그래서 이 모듈만 그 값을 바꾸고, 지금 상황(Context)에 맞는 프리셋 하나를 고른다.
--     Context = "field"              필드 (진화 단계별 Atmo.Field 프리셋 + 바깥 연출)
--     Context = "mob"/"boss"/"final" 전투 (jrpg_evo_arena.lua가 넘긴 Arena.Atmosphere 프리셋)
--   전투 시작: Arena.SetActiveTheme → Atmo.EnterBattle(theme)
--   전투 끝:   Atmo.Tick이 S.State가 "FIELD"로 돌아온 것을 보고 필드 프리셋으로 되돌린다
--
-- 필드 흐름 (Docs/design/Evolution.md 6장): 빛을 얻은 뒤 하루가 저물어 가며, 단계마다 방금 얻은 기능이 잘 보이는 환경
--     6 빛      황금빛 노을 (비스듬한 따뜻한 빛 → 노멀맵·유리 반사)
--     7 그림자  흐린 해 질 녘 + 먼 번개 (낮은 해의 긴 그림자, 번개 때 그림자가 튄다)
--     8 파티클  붉은 달이 뜬 밤 + 비
--     9 지형    어두운 청회색 공허 소용돌이 + 보랏빛 차원 균열 + 보스 가는 길 폐허·부유 바위/기둥
--   0~5단계는 씬에 저장된 원래 값. 단계가 바뀌면 해·하늘빛·안개를 BlendTime초에 걸쳐 섞는다 (하늘 그림은 시작할 때 바뀐다)
--
--   Atmo.InitScene()  씬 시작 때 한 번. 아레나보다 먼저 불러야 씬에 저장된 원래 값을 기억한다
--   Atmo.Apply()      지금 Context로 다시 맞춘다 (단계가 바뀌면 자동, 필드면 섞으며 바뀐다)
--   Atmo.Tick(dt)     섞기·번개·비·떠다니는 바위·필드 복귀
-- 값은 여기 표만 고치면 된다 (C++ 다시 빌드 필요 없음)
-- ============================================================================

local Evo = require("jrpg_evolution")
local S = require("jrpg_session")

local Atmo = {}

local DIR = "Effects/Atmosphere/"
Atmo.Assets = {
    Sky0      = DIR .. "Sky_00_DayNoSun.hdr",     -- 0~5단계: 엔진 기본 하늘(Sky.hdr)에서 박혀 있던 해를 지운 사본
    Sky6      = DIR .. "Sky_06_GoldenHaze.hdr",
    Sky7      = DIR .. "Sky_07_Storm.hdr",
    Sky8      = DIR .. "Sky_08_NightRed.hdr",
    Sky9      = DIR .. "Sky_09_VoidVortex.hdr",
    Rain      = DIR .. "PS_AtmoRain.particle",
    VoidRift  = DIR .. "PS_AtmoVoidRift.particle",
    VoidDust  = DIR .. "PS_AtmoVoidDust.particle",
    MoonTex   = DIR .. "T_Moon.png",        -- png여야 에셋 목록에서 찾는다 (jpg는 못 찾았다)
    -- 천둥: 번개마다 하나를 고른다 (바로 앞과 같은 소리는 피한다)
    Thunder   = {
        "Content/Sounds/Atmosphere/Thunder_01.wav",   -- 5초, 짧고 가까운 천둥
        "Content/Sounds/Atmosphere/Thunder_02.wav",   -- 9초
        "Content/Sounds/Atmosphere/Thunder_03.wav",   -- 23초, 길게 우르릉
    },
    -- 8~9단계 필드 전용 BGM & 막스테이지 최종 보스전 전용 BGM
    FieldBgmDefault = "Content/Sounds/BGM/BGM_Field.wav",
    FieldBgmFinal   = "Content/Sounds/Atmosphere/BGM_Field_Final.wav",
    BossBgmDefault  = "Content/Sounds/BGM/BGM_Boss.wav",
    BossBgmFinal    = "Content/Sounds/Atmosphere/BGM_Boss_Final.mp3",
    RockA     = "FBX/Arena/Env_RockBoulder_Static.fbx.bin",
    RockB     = "FBX/Arena/Env_ForestRock_Static.fbx.bin",
    RockATex  = { Base = "FBX/Arena/Textures/RockBoulder_Image_0.png", Normal = "FBX/Arena/Textures/RockBoulder_Image_2.png" },
    RockBTex  = { Base = "FBX/Arena/Textures/T_ForestRock_BC.png",     Normal = "FBX/Arena/Textures/T_ForestRock_N.png" },
    -- 9단계 보스 가는 길 폐허·부유 구조물 메시/텍스처 (아레나 공용 에셋 재활용)
    Archway     = "FBX/Arena/MOD_Gateway_Arc_01_Static.fbx.bin",
    Column      = "FBX/Arena/MOD_Column_01_large_Static.fbx.bin",
    ColumnBase  = "FBX/Arena/MOD_Column_01_base_Static.fbx.bin",
    ColumnBlock = "FBX/Arena/MOD_Column_01_block_1_Static.fbx.bin",
    WallChunk   = "FBX/Arena/MOD_Wall_01_O_straight_large_Static.fbx.bin",
    FloorChunk  = "FBX/Arena/MOD_Floor_01_O_straight_med_Static.fbx.bin",
    DebrisA     = "FBX/Arena/SM_PROP_debris_stones_dungeon_01_Static.fbx.bin",
    DebrisB     = "FBX/Arena/SM_PROP_debris_stones_dungeon_02_Static.fbx.bin",
    Brazier     = "FBX/Arena/SM_PROP_brazier_dungeon_01_Static.fbx.bin",
    StoneTex    = { Base = "FBX/Arena/Textures/T_ENV_MOD_Wall_01_v1_BC.png",        Normal = "FBX/Arena/Textures/T_ENV_MOD_Wall_01_v1_N.png" },
    FloorTex    = { Base = "FBX/Arena/Textures/T_ENV_MOD_Floor_01_v1_BC.png",       Normal = "FBX/Arena/Textures/T_ENV_MOD_Floor_01_v1_N.png" },
    DebrisTex   = { Base = "FBX/Arena/Textures/T_ENV_MOD_StoneStack_01_v1_BC.png",  Normal = "FBX/Arena/Textures/T_ENV_MOD_StoneStack_01_v1_N.png" },
    MetalTex    = { Base = "FBX/Arena/Textures/T_metal_dungeon_01_BC.png",          Normal = "FBX/Arena/Textures/T_metal_dungeon_N.png" },
}

-- 씬 액터 이름: 런타임 컴포넌트(비·달·바위)를 붙일 루트(원점에 둔다)와 빗소리 AudioComponent. 없으면 EvoDirector에 붙이고 빗소리는 생략
Atmo.HostActorName = "Atmo_Root"
Atmo.BlendTime = 4.0

-- 필드 단계별 프리셋. 지금 단계 이하에서 가장 높은 것을 쓴다
--   sky: Atmo.Assets 키   sunInt/sunColor: 해   sunPitch: 해 높이(도, 클수록 높다)   skyInt/skyColor: 스카이라이트(주변광)
--   fog: { 밀도, r, g, b, 최대 불투명도 }   lightning/rain/moon/rocks: 바깥 연출 켜기
Atmo.Field = {
    [6] = { sky = "Sky6", sunInt = 2.60, sunColor = { 1.00, 0.72, 0.46 }, sunPitch = 14,
            skyInt = 0.30, skyColor = { 1.00, 0.86, 0.76 }, fog = { 0.006, 0.86, 0.70, 0.60, 0.35 } },
    [7] = { sky = "Sky7", sunInt = 1.60, sunColor = { 0.86, 0.89, 1.00 }, sunPitch = 10,
            skyInt = 0.26, skyColor = { 0.76, 0.80, 0.90 }, fog = { 0.010, 0.45, 0.48, 0.55, 0.45 },
            lightning = true },
    [8] = { sky = "Sky8", sunInt = 0.55, sunColor = { 1.00, 0.38, 0.32 }, sunPitch = 35,
            skyInt = 0.18, skyColor = { 0.90, 0.50, 0.50 }, fog = { 0.014, 0.20, 0.05, 0.05, 0.55 },
            lightning = true, rain = true, moon = true, finalBgm = true },
    [9] = { sky = "Sky9", sunInt = 0.80, sunColor = { 0.45, 0.62, 0.95 }, sunPitch = 30,
            skyInt = 0.18, skyColor = { 0.28, 0.42, 0.68 }, fog = { 0.013, 0.04, 0.07, 0.13, 0.56 },
            lightning = true, moon = false, rocks = true, bossPath = true, voidRift = true, voidDust = true, finalBgm = true },
}

-- 번개: 간격(초), 번쩍임 세기(해·하늘빛에 곱함), 천둥 지연(초)
Atmo.Lightning = { gapMin = 7.0, gapMax = 15.0, sunBoost = 3.5, skyBoost = 6.0, thunderMin = 0.4, thunderMax = 1.6, volume = 0.9 }
-- 붉은 달: 캠퍼스 기준 위치(m)와 지름, 색(불릿이라 색이 곧 밝기)
Atmo.Moon = { pos = { -260.0, 210.0, 150.0 }, size = 34.0, color = { 2.2, 0.55, 0.45 } }
-- 떠다니는 바위 (원경): 캠퍼스 중심, 반지름, 높이, 크기 범위, 개수
Atmo.Rocks = { center = { -14.0, 25.0 }, radiusMin = 95.0, radiusMax = 175.0, zMin = 24.0, zMax = 76.0,
               sizeMin = 2.5, sizeMax = 10.0, count = 20, color = { 0.24, 0.30, 0.38 } }
-- 9단계 보스 가는 길(건물 뒤쪽 탁 트인 구간 Y=63~101m, 지면 -0.32m 기준 단당 0.25m × 22단 = +5.18m)
Atmo.BossPath = {
    centerX = -14.0, yStart = 63.0, yEnd = 101.0, baseZ = -0.32, stepH = 0.25, maxZ = 5.18,
    stairColor = { 0.26, 0.31, 0.40 },
    stoneColor = { 0.24, 0.30, 0.40 },
    rockColor  = { 0.18, 0.23, 0.32 },
    metalColor = { 0.20, 0.26, 0.36 },
    beamColor  = { 0.35, 0.88, 2.80 },   -- 카멘 스타일 심연 청백 빛기둥 (Unlit 발광)
}
-- 9단계 하늘 공허 균열 코어 + 궤도 암석 고리 (계단 끝 정상 제단 바로 위, 아치 프레임 정중앙)
Atmo.VoidRift = {
    pos = { -14.0, 100.0, 10.2 },
    orbitCount = 10, orbitRadiusMin = 11.0, orbitRadiusMax = 19.0,
    orbitSizeMin = 1.6, orbitSizeMax = 4.2,
    color = { 0.16, 0.20, 0.28 },
}
-- 9단계 공허 상승 먼지 파티클 중심 (보스 가는 길 중앙)
Atmo.VoidDustPos = { -14.0, 82.0, 1.5 }
-- 비: 카메라 머리 위에 따라붙는 파티클 + 비 올 때 캠퍼스 노면/건물 젖음 머티리얼
Atmo.RainHeight = 0.0
-- 실내(플레이어 머리 위에 지붕)에서는 비 파티클·빗소리를 멈추고 젖은 머티리얼도 원래대로 되돌린다
Atmo.Indoor = {
    interval = 0.25,   -- 검사 간격 (초)
    headUp   = 2.0,    -- 플레이어 위치에서 이만큼 위에서 쏜다 (캡슐 밖, m)
    maxDist  = 40.0,   -- 이 거리 안에 막히는 것이 있으면 실내 (m)
}
Atmo.Wetness = {
    roughScale = 0.20,   -- 원래 Roughness에 곱함 (촉촉한 수막 반사)
    roughMin   = 0.08,
    roughMax   = 0.22,
    metalFloor = 0.12,   -- 하늘/번개/달빛 반사를 살짝 끌어올림
    albedoDim  = 0.68,   -- 젖은 벽돌·아스팔트 특유의 짙어진 색감
}

-- ── 내부 상태 ─────────────────────────────────────────────────────────────
local Suns, SkyLights, Fogs = {}, {}, {}
local Orig = nil              -- 씬에 저장된 원래 값 (첫 해·스카이라이트·안개)
local Context = "field"
local BattlePresets, BattleSkyPath = nil, nil
local Ready = false
local Host, RainAudio = nil, nil
local Cur, From, To = nil, nil, nil   -- 값 묶음 (섞는 중이면 From → To)
local BlendT = 1.0
local AppliedStage = -1
local Flash = { t = -1, thunderAt = -1, nextAt = 0 }
local Extras = {
    Rain = nil, RainOn = false, WetOn = false, WetSlots = nil,
    FinalBgmOn = false, FinalBossBgmOn = false, OrigBossBgmPath = nil,
    Moon = nil, Rocks = nil,
    BossPath = nil, BossPathSolid = nil, BossPathFloat = nil, BossPathHomes = nil,
    BossPathRising = false,
    VoidRift = nil, VoidRiftOn = false, VoidOrbit = nil,
    VoidDust = nil, VoidDustOn = false,
    Clock = 0,
}

local function Rand(a, b) return a + (b - a) * math.random() end

local function Remember(comp)
    local cls = comp.ClassName
    if cls == "UDirectionalLightComponent" then
        local r, g, b = 1, 1, 1
        if comp.GetLightColor then r, g, b = comp:GetLightColor() end
        local rot = comp.Rotation
        table.insert(Suns, { Comp = comp, Int = comp.Intensity, Color = { r or 1, g or 1, b or 1 },
                             Pitch = rot and rot.pitch or 45, Yaw = rot and rot.yaw or 0, Roll = rot and rot.roll or 0 })
    elseif cls == "USkyLightComponent" then
        local r, g, b = 1, 1, 1
        if comp.GetLightColor then r, g, b = comp:GetLightColor() end
        local sky = comp.GetSkyPanorama and comp:GetSkyPanorama() or ""
        table.insert(SkyLights, { Comp = comp, Int = comp.Intensity, Color = { r or 1, g or 1, b or 1 }, Sky = sky or "" })
    elseif cls == "UExponentialHeightFogComponent" then
        local fog = { 0, 0.5, 0.6, 0.7, 1 }
        if comp.GetFog then
            local d, r, g, b, op = comp:GetFog()
            if d then fog = { d, r, g, b, op } end
        end
        table.insert(Fogs, { Comp = comp, Fog = fog })
    end
end

local function Scan()
    Suns, SkyLights, Fogs = {}, {}, {}
    for _, a in ipairs(GetAllActors()) do
        if a and a:IsValid() then
            for _, cname in ipairs(a:GetComponentNames()) do
                local c = a:GetComponent(cname)
                if c and c:IsValid() then Remember(c) end
            end
        end
    end
    local sun, sky, fog = Suns[1], SkyLights[1], Fogs[1]
    Orig = {
        -- 씬이 하늘을 따로 안 정했으면(기본 하늘) 해를 지운 기본 하늘을 쓴다
        sky = nil, skyPath = (sky and sky.Sky ~= "" and sky.Sky) or Atmo.Assets.Sky0,
        sunInt = sun and sun.Int or 1.0, sunColor = sun and sun.Color or { 1, 1, 1 }, sunPitch = sun and sun.Pitch or 45,
        skyInt = sky and sky.Int or 1.0, skyColor = sky and sky.Color or { 1, 1, 1 },
        fog = fog and fog.Fog or { 0, 0.5, 0.6, 0.7, 1 },
    }
end

-- ── 값 묶음 ───────────────────────────────────────────────────────────────
local function Copy3(c) return { c[1], c[2], c[3] } end

local function ValuesOf(p)
    local o = Orig
    return {
        skyPath = p and p.sky and Atmo.Assets[p.sky] or o.skyPath,
        sunInt = p and p.sunInt or o.sunInt, sunColor = Copy3(p and p.sunColor or o.sunColor),
        sunPitch = p and p.sunPitch or o.sunPitch,
        skyInt = p and p.skyInt or o.skyInt, skyColor = Copy3(p and p.skyColor or o.skyColor),
        fog = { table.unpack(p and p.fog or o.fog) },
    }
end

local function Lerp(a, b, t) return a + (b - a) * t end

local function Mix(a, b, t)
    local out = { skyPath = b.skyPath, sunInt = Lerp(a.sunInt, b.sunInt, t), sunPitch = Lerp(a.sunPitch, b.sunPitch, t),
                  skyInt = Lerp(a.skyInt, b.skyInt, t), sunColor = {}, skyColor = {}, fog = {} }
    for i = 1, 3 do
        out.sunColor[i] = Lerp(a.sunColor[i], b.sunColor[i], t)
        out.skyColor[i] = Lerp(a.skyColor[i], b.skyColor[i], t)
    end
    for i = 1, 5 do out.fog[i] = Lerp(a.fog[i], b.fog[i], t) end
    return out
end

-- ── 엔진에 쓰기 ───────────────────────────────────────────────────────────
local function SetColor(comp, rgb)
    if rgb and comp.SetLightColor then pcall(comp.SetLightColor, comp, rgb[1], rgb[2], rgb[3]) end
end
local function SetIntensity(comp, v)
    if v then pcall(function() comp.Intensity = v end) end
end
local LastSky = {}
local function SetSky(comp, path)
    path = path or ""
    if LastSky[comp] == path then return end   -- 같은 하늘을 매 프레임 다시 지정하지 않는다
    LastSky[comp] = path
    if comp.SetSkyPanorama then pcall(comp.SetSkyPanorama, comp, path) end
end
local function SetFog(comp, f)
    if f and comp.SetFog then pcall(comp.SetFog, comp, f[1], f[2], f[3], f[4], f[5]) end
end

-- 필드 값 쓰기. flash(0~1)는 번개 번쩍임
local function WriteField(v, flash)
    flash = flash or 0
    local L = Atmo.Lightning
    for _, e in ipairs(Suns) do
        if e.Comp:IsValid() then
            SetIntensity(e.Comp, v.sunInt * (1 + (L.sunBoost - 1) * flash))
            if flash > 0 then
                SetColor(e.Comp, { Lerp(v.sunColor[1], 0.85, flash), Lerp(v.sunColor[2], 0.90, flash), Lerp(v.sunColor[3], 1.0, flash) })
            else
                SetColor(e.Comp, v.sunColor)
            end
            pcall(function() e.Comp.Rotation = FRotator(v.sunPitch, e.Yaw, e.Roll) end)
        end
    end
    for _, e in ipairs(SkyLights) do
        if e.Comp:IsValid() then
            SetIntensity(e.Comp, v.skyInt * (1 + (L.skyBoost - 1) * flash))
            SetColor(e.Comp, v.skyColor)
            SetSky(e.Comp, v.skyPath)
        end
    end
    for _, e in ipairs(Fogs) do
        if e.Comp:IsValid() then SetFog(e.Comp, v.fog) end
    end
end

-- 전투: 아레나 프리셋 (EVO-09 때 Arena.ApplyAtmosphere가 하던 것과 같은 값). 해 각도·스카이라이트 세기·색은 원래 값
local function WriteBattle(theme)
    local preset = BattlePresets and (BattlePresets[theme] or BattlePresets.mob)
    if not preset then return WriteField(ValuesOf(nil), 0) end
    local hasLight = Evo.Has("Light")
    for _, e in ipairs(Suns) do
        if e.Comp:IsValid() then
            SetIntensity(e.Comp, hasLight and preset.sunInt or 1.0)
            SetColor(e.Comp, preset.sunColor)
            pcall(function() e.Comp.Rotation = FRotator(e.Pitch, e.Yaw, e.Roll) end)
        end
    end
    for _, e in ipairs(SkyLights) do
        if e.Comp:IsValid() then
            SetIntensity(e.Comp, e.Int)
            SetColor(e.Comp, e.Color)
            SetSky(e.Comp, BattleSkyPath and BattleSkyPath(preset.sky) or "")
        end
    end
    for _, e in ipairs(Fogs) do
        if e.Comp:IsValid() then
            local f = preset.fogColor or { 0.5, 0.6, 0.7 }
            SetFog(e.Comp, { hasLight and preset.fogDensity or 0.0, f[1], f[2], f[3], preset.fogMaxOp })
        end
    end
end

-- ── 필드 프리셋 ───────────────────────────────────────────────────────────
function Atmo.FieldPreset(stage)
    stage = stage or Evo.GetStage()
    for s = stage, 0, -1 do
        if Atmo.Field[s] then return Atmo.Field[s] end
    end
    return nil
end

-- ── 바깥 연출 (필드에서만) ────────────────────────────────────────────────
local function HostActor()
    if Host and Host:IsValid() then return Host end
    Host = GetActorByName(Atmo.HostActorName)
    if not (Host and Host:IsValid()) then Host = GetActorByName("EvoDirector") end
    return Host
end

local function EnsureRain()
    if Extras.Rain and Extras.Rain:IsValid() then return Extras.Rain end
    local h = HostActor()
    if not h or not h.AddParticleSystemComponent then return nil end
    local ok, comp = pcall(h.AddParticleSystemComponent, h, "Atmo_Rain", Atmo.Assets.Rain, false)
    if ok then Extras.Rain = comp else print("[EvoAtmo] rain: " .. tostring(comp)) end
    return Extras.Rain
end

local function EnsureMoon()
    if Extras.Moon and Extras.Moon:IsValid() then return Extras.Moon end
    local h = HostActor()
    if not h then return nil end
    local ok, comp = pcall(h.AddStaticMeshComponent, h, "Atmo_Moon", "Sphere")
    if not ok or not comp then print("[EvoAtmo] moon: " .. tostring(comp)); return nil end
    local m = Atmo.Moon
    comp.Location = FVector(m.pos[1], m.pos[2], m.pos[3])
    h:SetComponentRelativeScale("Atmo_Moon", FVector(m.size, m.size, m.size))
    for slot = 0, comp:GetNumMaterials() - 1 do
        pcall(comp.SetMaterialTexture, comp, slot, "BaseColorTexture", Atmo.Assets.MoonTex)
        pcall(comp.SetMaterialVector, comp, slot, "BaseColor", m.color[1], m.color[2], m.color[3], 1.0)
        pcall(comp.SetMaterialUnlit, comp, slot, true)
    end
    pcall(function() comp.CastShadow = false end)
    pcall(function() comp.CollisionMode = "None" end)   -- 하늘 장식: 실내 판정 광선에 걸리지 않게
    Extras.Moon = comp
    return comp
end

local function EnsureRocks()
    if Extras.Rocks then return Extras.Rocks end
    local h = HostActor()
    if not h then return nil end
    local cfg, A = Atmo.Rocks, Atmo.Assets
    Extras.Rocks = {}
    for i = 1, cfg.count do
        local isA = (i % 2 == 1)
        local name = string.format("Atmo_Rock_%02d", i)
        local ok, comp = pcall(h.AddStaticMeshComponent, h, name, isA and A.RockA or A.RockB)
        if ok and comp then
            local ang = (i / cfg.count) * math.pi * 2 + Rand(-0.2, 0.2)
            local r = Rand(cfg.radiusMin, cfg.radiusMax)
            local pos = FVector(cfg.center[1] + math.cos(ang) * r, cfg.center[2] + math.sin(ang) * r, Rand(cfg.zMin, cfg.zMax))
            comp.Location = pos
            comp.Rotation = FRotator(Rand(-30, 30), Rand(0, 360), Rand(-30, 30))
            local size = Rand(cfg.sizeMin, cfg.sizeMax)
            local s = 0.01 * size
            if comp.GetLocalBounds then
                local mn, mx = comp:GetLocalBounds()
                local longest = math.max(mx.x - mn.x, mx.y - mn.y, mx.z - mn.z)
                if longest > 1e-4 then s = size / longest end
            end
            h:SetComponentRelativeScale(name, FVector(s, s, s))
            local tex = isA and A.RockATex or A.RockBTex
            for slot = 0, comp:GetNumMaterials() - 1 do
                pcall(comp.SetMaterialTexture, comp, slot, "BaseColorTexture", tex.Base)
                pcall(comp.SetMaterialTexture, comp, slot, "NormalTexture", tex.Normal)
                pcall(comp.SetMaterialVector, comp, slot, "BaseColor", cfg.color[1], cfg.color[2], cfg.color[3], 1.0)
            end
            table.insert(Extras.Rocks, { Comp = comp, Base = pos, Yaw = comp.Rotation.yaw, Pitch = comp.Rotation.pitch,
                Roll = comp.Rotation.roll, Amp = Rand(1.5, 4.0), Speed = Rand(0.15, 0.35), Phase = Rand(0, 6.28), Spin = Rand(-4, 4) })
            pcall(function() comp.CollisionMode = "None" end)
        end
    end
    return Extras.Rocks
end

-- 공용 장식 메시 스포너 (길 중앙 이동을 막지 않도록 CollisionMode = "None")
local function SpawnProp(h, name, meshPath, pos, rot, targetSize, tex, color)
    local ok, comp = pcall(h.AddStaticMeshComponent, h, name, meshPath)
    if not ok or not comp then return nil end
    comp.Location = pos
    comp.Rotation = rot
    local s = 0.01 * targetSize
    if comp.GetLocalBounds then
        local mn, mx = comp:GetLocalBounds()
        local longest = math.max(mx.x - mn.x, mx.y - mn.y, mx.z - mn.z)
        if longest > 1e-4 then s = targetSize / longest end
    end
    h:SetComponentRelativeScale(name, FVector(s, s, s))
    if tex or color then
        for slot = 0, comp:GetNumMaterials() - 1 do
            if tex and tex.Base then pcall(comp.SetMaterialTexture, comp, slot, "BaseColorTexture", tex.Base) end
            if tex and tex.Normal then pcall(comp.SetMaterialTexture, comp, slot, "NormalTexture", tex.Normal) end
            if color then pcall(comp.SetMaterialVector, comp, slot, "BaseColor", color[1], color[2], color[3], 1.0) end
        end
    end
    pcall(function() comp.CollisionMode = "None" end)
    return comp
end

-- 9단계 하이트필드 11.3도 램프와 일치하는 보스 가는 길 고도
local function Smoothstep(e0, e1, x)
    local t = math.max(0.0, math.min(1.0, (x - e0) / (e1 - e0)))
    return t * t * (3.0 - 2.0 * t)
end

local function BossPathZ(y)
    local bz = Atmo.BossPath.baseZ
    local midZ = bz + 12 * Atmo.BossPath.stepH
    local topZ = bz + 22 * Atmo.BossPath.stepH
    if y <= 63.0 or y >= 104.5 then return bz end
    if y < 76.2 then
        return bz + (midZ - bz) * ((y - 63.0) / (76.2 - 63.0))
    elseif y <= 80.2 then
        return midZ
    elseif y < 91.2 then
        return midZ + (topZ - midZ) * ((y - 80.2) / (91.2 - 80.2))
    elseif y <= 101.0 then
        return topZ
    else
        return bz + (topZ - bz) * (1.0 - Smoothstep(101.0, 104.5, y))
    end
end

-- 9단계 보스 가는 길 전용: +7.2m 상승 벽돌 계단 + 폐허 아치·화로·푸른 빛기둥 + 부유 기둥/바위 군집
local function EnsureBossPath()
    if Extras.BossPath then return Extras.BossPath end
    local h = HostActor()
    if not h then return nil end
    local cfg, A = Atmo.BossPath, Atmo.Assets
    local cx = cfg.centerX
    Extras.BossPath = {}
    Extras.BossPathSolid = {}
    Extras.BossPathFloat = {}
    Extras.BossPathHomes = {}
    local idx = 0

    local function RecordHome(comp, orderY)
        if not comp then return end
        local loc = comp.Location
        table.insert(Extras.BossPathHomes, {
            Comp = comp,
            Home = FVector(loc.x, loc.y, loc.z),
            Order = math.max(0.0, math.min(1.0, ((orderY or loc.y) - 62.0) / 42.0)),
        })
    end

    local function AddStatic(mesh, x, y, z, pitch, yaw, roll, size, tex, color)
        idx = idx + 1
        local comp = SpawnProp(h, string.format("Atmo_BossPath_%02d", idx), mesh,
            FVector(x, y, z), FRotator(pitch, yaw, roll), size, tex, color)
        if comp then
            table.insert(Extras.BossPath, comp)
            RecordHome(comp, y)
        end
    end

    -- 실제 충돌이 있는 단단한 석조 스태틱 메시 계단 블록 (Cube 기반, 면 겹침 0 → Z-파이팅 원천 차단)
    local function AddStairBox(x, y, topZ, width, depth, height, tex, color)
        idx = idx + 1
        local name = string.format("Atmo_BossStair_%02d", idx)
        local ok, comp = pcall(h.AddStaticMeshComponent, h, name, "Cube")
        if not ok or not comp then return nil end
        local sx, sy, sz = width, depth, height
        if comp.GetLocalBounds then
            local mn, mx = comp:GetLocalBounds()
            local bx, by, bz = mx.x - mn.x, mx.y - mn.y, mx.z - mn.z
            if bx > 1e-4 then sx = width / bx end
            if by > 1e-4 then sy = depth / by end
            if bz > 1e-4 then sz = height / bz end
        end
        comp.Rotation = FRotator(0, 0, 0)
        comp.Location = FVector(x, y, topZ - height * 0.5)
        h:SetComponentRelativeScale(name, FVector(sx, sy, sz))
        for slot = 0, comp:GetNumMaterials() - 1 do
            if tex and tex.Base then pcall(comp.SetMaterialTexture, comp, slot, "BaseColorTexture", tex.Base) end
            if tex and tex.Normal then pcall(comp.SetMaterialTexture, comp, slot, "NormalTexture", tex.Normal) end
            if color then pcall(comp.SetMaterialVector, comp, slot, "BaseColor", color[1], color[2], color[3], 1.0) end
        end
        -- Location/Scale 세팅 완료 후 실제 PhysX 충돌 바디 생성 (0~8단계에서는 ApplyExtras가 None으로 끔)
        pcall(function() comp.CollisionMode = "QueryAndPhysics" end)
        table.insert(Extras.BossPathSolid, { Comp = comp, Collision = "QueryAndPhysics" })
        RecordHome(comp, y)
        return comp
    end

    local function AddBeam(x, y, z, radius, height)
        idx = idx + 1
        local name = string.format("Atmo_BossBeam_%02d", idx)
        local ok, comp = pcall(h.AddStaticMeshComponent, h, name, "Cylinder")
        if ok and comp then
            comp.Location = FVector(x, y, z + height * 0.5)
            h:SetComponentRelativeScale(name, FVector(radius, radius, height))
            local bc = cfg.beamColor
            for slot = 0, comp:GetNumMaterials() - 1 do
                pcall(comp.SetMaterialVector, comp, slot, "BaseColor", bc[1], bc[2], bc[3], 1.0)
                pcall(comp.SetMaterialUnlit, comp, slot, true)
            end
            pcall(function() comp.CastShadow = false end)
            pcall(function() comp.CollisionMode = "None" end)
            table.insert(Extras.BossPath, comp)
            RecordHome(comp, y)
        end
    end

    local function AddFloat(mesh, x, y, z, pitch, yaw, roll, size, tex, color, amp, speed, phase, spin, pitchSpin)
        idx = idx + 1
        local pos = FVector(x, y, z)
        local comp = SpawnProp(h, string.format("Atmo_BossPath_%02d", idx), mesh,
            pos, FRotator(pitch, yaw, roll), size, tex, color)
        if comp then
            table.insert(Extras.BossPath, comp)
            table.insert(Extras.BossPathFloat, {
                Comp = comp, Base = pos, Pitch = pitch, Yaw = yaw, Roll = roll,
                Amp = amp, Speed = speed, Phase = phase, Spin = spin, PitchSpin = pitchSpin or 0,
            })
            RecordHome(comp, y)
        end
    end

    -- 1) 단단한 스태틱 메시 2단 대계단 (Y=63..101m, 지면 baseZ=-0.32m부터 단당 0.25m씩 낮게 시작해 100% 등반 가능)
    local bz = cfg.baseZ
    --    1차 대계단 (12단, Y=63.0..76.2, 폭 14.0m, 발판 깊이 1.10m, 1단 윗면 -0.07m)
    for step = 0, 11 do
        local y = 63.0 + (step + 0.5) * 1.10
        local topZ = bz + (step + 1) * cfg.stepH
        AddStairBox(cx, y, topZ, 14.0, 1.09, math.max(0.60, topZ - bz + 0.50), A.FloorTex, cfg.stairColor)
    end
    -- 중간 참 광장 (Y=76.2..80.2, 폭 14.0m, 윗면 Z=+2.68m)
    local midZ = bz + 12 * cfg.stepH
    AddStairBox(cx, 78.2, midZ, 14.0, 3.98, midZ - bz + 0.50, A.FloorTex, cfg.stairColor)
    -- 2차 대계단 (10단, Y=80.2..91.2, 폭 11.6m, 발판 깊이 1.10m)
    for step = 0, 9 do
        local y = 80.2 + (step + 0.5) * 1.10
        local topZ = bz + (13 + step) * cfg.stepH
        AddStairBox(cx, y, topZ, 11.6, 1.09, topZ - bz + 0.50, A.FloorTex, cfg.stairColor)
    end
    -- 정상 고지대 보스 제단 광장 (Y=91.2..101.0, 폭 13.6m, 윗면 Z=+5.18m)
    local sumZ = bz + 22 * cfg.stepH
    AddStairBox(cx, 96.1, sumZ, 13.6, 9.78, sumZ - bz + 0.50, A.FloorTex, cfg.stairColor)
    -- 계단 양옆 석조 난간 단차 (좌/우 테두리 벽)
    for step = 0, 11 do
        local y = 63.0 + (step + 0.5) * 1.10
        local topZ = bz + (step + 1) * cfg.stepH + 0.50
        AddStairBox(cx - 7.45, y, topZ, 0.85, 1.09, topZ - bz + 0.50, A.StoneTex, cfg.stoneColor)
        AddStairBox(cx + 7.45, y, topZ, 0.85, 1.09, topZ - bz + 0.50, A.StoneTex, cfg.stoneColor)
    end
    for step = 0, 9 do
        local y = 80.2 + (step + 0.5) * 1.10
        local topZ = bz + (13 + step) * cfg.stepH + 0.50
        AddStairBox(cx - 6.25, y, topZ, 0.85, 1.09, topZ - bz + 0.50, A.StoneTex, cfg.stoneColor)
        AddStairBox(cx + 6.25, y, topZ, 0.85, 1.09, topZ - bz + 0.50, A.StoneTex, cfg.stoneColor)
    end

    -- 아치 게이트 전용 스포너: 로컬 바운즈 중심/바닥 오프셋을 보정해 계단 정중앙에 넓고 길게(웅장하게) 배치
    local function AddArch(x, y, groundZ, targetWidth, heightMult, yaw)
        idx = idx + 1
        local name = string.format("Atmo_BossArch_%02d", idx)
        local ok, comp = pcall(h.AddStaticMeshComponent, h, name, A.Archway)
        if not ok or not comp then return end
        local sx, sy, sz = 0.01 * targetWidth, 0.01 * targetWidth, 0.01 * targetWidth * heightMult
        local offX, offY, offZ = 0, 0, 0
        if comp.GetLocalBounds then
            local mn, mx = comp:GetLocalBounds()
            local dx, dy, dz = mx.x - mn.x, mx.y - mn.y, mx.z - mn.z
            local horiz = math.max(dx, dy)
            if horiz > 1e-4 then
                local s = targetWidth / horiz
                sx, sy, sz = s, s, s * heightMult
            end
            local cxL = (mn.x + mx.x) * 0.5
            local cyL = (mn.y + mx.y) * 0.5
            -- Yaw=90 회전 시 로컬 (cxL, cyL) → 월드 (-cyL, cxL)
            local rad = math.rad(yaw)
            local c, sR = math.cos(rad), math.sin(rad)
            offX = (cxL * c - cyL * sR) * sx
            offY = (cxL * sR + cyL * c) * sy
            offZ = mn.z * sz
        end
        comp.Rotation = FRotator(0, yaw, 0)
        comp.Location = FVector(x - offX, y - offY, groundZ - offZ - 0.15)
        h:SetComponentRelativeScale(name, FVector(sx, sy, sz))
        for slot = 0, comp:GetNumMaterials() - 1 do
            pcall(comp.SetMaterialTexture, comp, slot, "BaseColorTexture", A.StoneTex.Base)
            pcall(comp.SetMaterialTexture, comp, slot, "NormalTexture", A.StoneTex.Normal)
            pcall(comp.SetMaterialVector, comp, slot, "BaseColor", cfg.stoneColor[1], cfg.stoneColor[2], cfg.stoneColor[3], 1.0)
        end
        pcall(function() comp.CollisionMode = "None" end)
        table.insert(Extras.BossPath, comp)
        RecordHome(comp, y)
    end

    -- 2) 중간 참(Y=78.2)과 정상 보스 관문(Y=93.5)에만 대형 아치 배치 (입구 앞은 탁 트이게 비움!)
    AddArch(cx, 78.2, BossPathZ(78.2), 22.0, 1.35, 90)
    AddArch(cx, 93.5, BossPathZ(93.5), 23.0, 1.40, 90)

    -- 3) 계단 양옆 경사를 따라 높아지는 난간 기둥·화로·돌잔해 + 카멘 스타일 수직 푸른 빛기둥
    local ys = { 65.0, 71.0, 78.2, 85.0, 91.5, 97.5 }
    for i, y in ipairs(ys) do
        local gz = BossPathZ(y)
        local edgeX = (y < 79.0) and 8.6 or 7.2
        for _, side in ipairs({ -1, 1 }) do
            local sx = cx + side * edgeX
            AddStatic(A.ColumnBase, sx, y, gz - 0.1, side * 2, side * 15, side * -3, 3.0, A.StoneTex, cfg.stoneColor)
            if i == 1 or i == 3 or i == 5 then
                AddStatic(A.Brazier, cx + side * (edgeX + 0.2), y, gz + 0.05, 0, side * 90, 0, 2.2, A.MetalTex, cfg.metalColor)
                AddBeam(cx + side * (edgeX + 0.2), y, gz + 0.7, 0.24, 42.0)
            else
                AddStatic(A.DebrisA, sx + side * 1.4, y, gz - 0.1, 0, i * 57 + side * 30, 0, 3.4, A.DebrisTex, cfg.stoneColor)
            end
        end
    end
    -- 정상 제단 끝 포털 뒤쪽 메인 심연 빛기둥
    AddBeam(cx, 102.0, BossPathZ(100.0) + 0.4, 0.55, 58.0)

    -- 4) 공중에 비스듬히 떠다니는 부서진 고대 기둥 & 성벽/바닥 파편 (계단 고도 + 상공)
    local floatRuins = {
        -- { mesh, dx, y, dzAbovePath, pitch, yaw, roll, size, tex, amp, speed, spin }
        { A.Column,      -12.5, 60.0,  7.5,  32,  25, -18, 7.2, A.StoneTex, 1.1, 0.32,  3.5 },
        { A.Column,       13.5, 63.0, 10.5, -28, 140,  24, 8.0, A.StoneTex, 1.3, 0.28, -3.0 },
        { A.ColumnBlock, -10.5, 68.0,  5.5,  45,  60,  15, 4.2, A.StoneTex, 0.9, 0.42,  5.0 },
        { A.FloorChunk,   12.0, 71.0,  6.5,  18,  35, -26, 6.2, A.FloorTex, 1.0, 0.30, -2.5 },
        { A.Column,      -15.0, 75.5, 13.5, -38, 210,  32, 8.8, A.StoneTex, 1.5, 0.25,  2.8 },
        { A.WallChunk,    16.5, 78.0, 11.0,  22, 110, -20, 7.8, A.StoneTex, 1.2, 0.24, -2.2 },
        { A.Column,       11.5, 83.5,  8.5,  42,  15,  28, 7.5, A.StoneTex, 1.1, 0.34,  4.0 },
        { A.ColumnBlock, -11.0, 86.0,  6.8, -34, 175, -22, 4.6, A.StoneTex, 0.9, 0.40, -4.8 },
        { A.FloorChunk,  -17.5, 91.0, 15.0, -24,  75,  30, 6.8, A.FloorTex, 1.4, 0.26,  3.0 },
        { A.Column,       15.0, 94.0, 16.5,  36, 260, -34, 9.2, A.StoneTex, 1.6, 0.22, -2.6 },
        -- 머리 위 고고도 부유 기둥/파편
        { A.Column,       -6.0, 72.0, 21.0,  52,  40, -35, 8.5, A.StoneTex, 1.8, 0.20,  2.4 },
        { A.WallChunk,     7.5, 84.0, 23.5, -40, 160,  25, 8.2, A.StoneTex, 1.7, 0.22, -2.0 },
        { A.Column,       -8.5, 98.0, 25.0,  48, 290,  20, 9.5, A.StoneTex, 2.0, 0.19,  2.2 },
        { A.ColumnBlock,   6.0, 64.0, 18.5, -45, 115, -30, 5.2, A.StoneTex, 1.3, 0.35, -4.2 },
    }
    for i, f in ipairs(floatRuins) do
        local sz = f[8] * Rand(0.45, 0.72)
        AddFloat(f[1], cx + f[2], f[3], BossPathZ(f[3]) + f[4], f[5], f[6], f[7], sz, f[9], cfg.stoneColor,
            f[10], f[11], i * 0.73, f[12], (i % 2 == 0) and 1.2 or -1.0)
    end

    -- 5) 보스 가는 길 위를 감싸며 하늘 소용돌이로 솟아오르는 부유 바위 & 돌 파편 군집 (34개, 크기 1/2 + 랜덤)
    for i = 1, 34 do
        local t = (i - 1) / 33.0
        local side = (i % 2 == 0) and 1 or -1
        local y = 52.0 + t * 56.0 + Rand(-4.0, 4.0)
        local spread = 11.5 + t * 15.0 + Rand(0.0, 6.5)
        local x = cx + side * spread + Rand(-2.5, 2.5)
        local z = BossPathZ(y) + 3.5 + t * 32.0 + Rand(0.0, 10.0)
        local isDebris = (i % 3 == 0)
        local mesh = isDebris and ((i % 2 == 0) and A.DebrisA or A.DebrisB)
                  or ((i % 2 == 0) and A.RockA or A.RockB)
        local tex = isDebris and A.DebrisTex or ((i % 2 == 0) and A.RockATex or A.RockBTex)
        -- 1/2 축소 + 작은 자갈부터 중간 바위까지 다양한 랜덤 크기
        local size = isDebris and Rand(0.8, 2.2) or Rand(1.4, 4.8 + t * 1.4)
        AddFloat(mesh, x, y, z, Rand(-45, 45), Rand(0, 360), Rand(-45, 45),
            size, tex, cfg.rockColor, Rand(0.8, 2.4), Rand(0.18, 0.48), Rand(0, 6.28), side * Rand(1.5, 5.5), 0.6)
    end

    return Extras.BossPath
end

-- 9단계 하늘 공허 균열 코어 (보랏빛 차원 균열 파티클 + 주위를 공전하는 암석 실루엣 고리)
local function EnsureVoidRift()
    local h = HostActor()
    if not h then return nil end
    local cfg, A = Atmo.VoidRift, Atmo.Assets
    if not (Extras.VoidRift and Extras.VoidRift:IsValid()) and h.AddParticleSystemComponent then
        local ok, comp = pcall(h.AddParticleSystemComponent, h, "Atmo_VoidRift", A.VoidRift, false)
        if ok and comp then
            comp.Location = FVector(cfg.pos[1], cfg.pos[2], cfg.pos[3])
            Extras.VoidRift = comp
        end
    end
    if not Extras.VoidOrbit then
        Extras.VoidOrbit = {}
        for i = 1, cfg.orbitCount do
            local ang = (i / cfg.orbitCount) * math.pi * 2 + Rand(-0.18, 0.18)
            local rad = Rand(cfg.orbitRadiusMin, cfg.orbitRadiusMax)
            local dz = Rand(-9.0, 9.0)
            local mesh = (i % 3 == 0) and A.Column or ((i % 2 == 0) and A.RockA or A.RockB)
            local tex = (i % 3 == 0) and A.StoneTex or ((i % 2 == 0) and A.RockATex or A.RockBTex)
            local size = Rand(cfg.orbitSizeMin, cfg.orbitSizeMax)
            local x = cfg.pos[1] + math.cos(ang) * rad
            local y = cfg.pos[2] + math.sin(ang) * rad * 0.45
            local z = cfg.pos[3] + dz
            local comp = SpawnProp(h, string.format("Atmo_VoidOrbit_%02d", i), mesh,
                FVector(x, y, z), FRotator((i * 37) % 60 - 30, (i * 53) % 360, (i * 23) % 50 - 25),
                size, tex, cfg.color)
            if comp then
                pcall(function() comp.CastShadow = false end)
                table.insert(Extras.VoidOrbit, {
                    Comp = comp, Angle = ang, Radius = rad, Dz = dz,
                    Speed = 0.08 + (i % 3) * 0.025, BobAmp = 2.0 + (i % 3) * 0.8,
                    Pitch = comp.Rotation.pitch, Yaw = comp.Rotation.yaw, Roll = comp.Rotation.roll,
                    Spin = ((i % 2 == 0) and 1 or -1) * (3.0 + (i % 3) * 1.5),
                })
            end
        end
    end
    return Extras.VoidRift
end

local function EnsureVoidDust()
    if Extras.VoidDust and Extras.VoidDust:IsValid() then return Extras.VoidDust end
    local h = HostActor()
    if not h or not h.AddParticleSystemComponent then return nil end
    local ok, comp = pcall(h.AddParticleSystemComponent, h, "Atmo_VoidDust", Atmo.Assets.VoidDust, false)
    if ok and comp then
        local p = Atmo.VoidDustPos
        comp.Location = FVector(p[1], p[2], p[3])
        Extras.VoidDust = comp
    end
    return Extras.VoidDust
end

-- 합쳐진 건물 메시(CampusDetail_Merged_*)에는 유리 슬롯이 섞여 있다. 유리·Unlit 슬롯은 젖음에서 뺀다
-- (반투명 유리를 동적 머티리얼로 바꾸면 창문이 뿌옇게 막혀 보인다)
local function IsWetExcludedSlot(comp, slot)
    local okU, unlit = pcall(comp.IsMaterialUnlit, comp, slot)
    if okU and unlit then return true end
    local okN, name = pcall(comp.GetMaterialSlotName, comp, slot)
    local low = string.lower(tostring(okN and name or ""))
    if low:find("glass") or low:find("window") or low:find("glazing") then return true end
    local okT, tex = pcall(comp.GetMaterialTexture, comp, slot, "BaseColorTexture")
    low = string.lower(tostring(okT and tex or ""))
    return low:find("glass") ~= nil or low:find("glazing") ~= nil
end

local function EnsureWetSlots()
    if Extras.WetSlots then return Extras.WetSlots end
    Extras.WetSlots = {}
    for _, actor in ipairs(GetAllActors()) do
        if actor and actor:IsValid() then
            local aname = actor.Name or ""
            if aname:sub(1, 13) == "CampusDetail_" then
                local low = aname:lower()
                -- 유리/조명 등은 제외하고 바닥·벽돌·건물 외벽·기둥 등 노면/구조물만 젖게 한다
                if not low:find("glass") and not low:find("window") and not low:find("light") then
                    for _, cname in ipairs(actor:GetComponentNames()) do
                        local comp = actor:GetComponent(cname)
                        if comp and comp:IsValid() and comp.ClassName == "UStaticMeshComponent" and comp.GetNumMaterials then
                            local n = comp:GetNumMaterials() or 0
                            for slot = 0, n - 1 do
                                if not IsWetExcludedSlot(comp, slot) then
                                    local okR, r = pcall(comp.GetMaterialScalar, comp, slot, "Roughness")
                                    local okM, m = pcall(comp.GetMaterialScalar, comp, slot, "Metallic")
                                    local okC, cr, cg, cb, ca = pcall(comp.GetMaterialVector, comp, slot, "BaseColor")
                                    if okR and okM and okC then
                                        table.insert(Extras.WetSlots, {
                                            Comp = comp, Slot = slot,
                                            Rough = r or 0.7, Metal = m or 0.0,
                                            R = cr or 1.0, G = cg or 1.0, B = cb or 1.0, A = ca or 1.0,
                                        })
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end
    end
    print(string.format("[EvoAtmo] wet material slots cached: %d", #Extras.WetSlots))
    return Extras.WetSlots
end

local function SetWetness(on)
    on = on and true or false
    if on == Extras.WetOn then return end
    if on then EnsureWetSlots() end
    local slots = Extras.WetSlots
    if not slots then Extras.WetOn = on; return end
    local W = Atmo.Wetness
    for _, s in ipairs(slots) do
        if s.Comp and s.Comp:IsValid() then
            if on then
                local baseRough = (s.Rough > 0.001) and s.Rough or 0.75
                local wetRough = math.max(W.roughMin, math.min(W.roughMax, baseRough * W.roughScale))
                local wetMetal = math.max(s.Metal, W.metalFloor)
                pcall(s.Comp.SetMaterialScalar, s.Comp, s.Slot, "Roughness", wetRough)
                pcall(s.Comp.SetMaterialScalar, s.Comp, s.Slot, "Metallic", wetMetal)
                pcall(s.Comp.SetMaterialVector, s.Comp, s.Slot, "BaseColor",
                    s.R * W.albedoDim, s.G * W.albedoDim, s.B * W.albedoDim, s.A)
            else
                pcall(s.Comp.SetMaterialScalar, s.Comp, s.Slot, "Roughness", s.Rough)
                pcall(s.Comp.SetMaterialScalar, s.Comp, s.Slot, "Metallic", s.Metal)
                pcall(s.Comp.SetMaterialVector, s.Comp, s.Slot, "BaseColor", s.R, s.G, s.B, s.A)
            end
        end
    end
    Extras.WetOn = on
end

-- 비 파티클·빗소리를 실제로 켜고 끈다 (비가 오는 단계라도 실내면 끈다)
local function SetRainPlaying(play)
    if play == (Extras.RainPlaying == true) then return end
    if play then
        local rain = EnsureRain()
        if rain then pcall(rain.ActivateParticle, rain, true) end
        if RainAudio and RainAudio:IsValid() then pcall(RainAudio.PlayAudio, RainAudio) end
    else
        if Extras.Rain and Extras.Rain:IsValid() then pcall(Extras.Rain.DeactivateParticle, Extras.Rain) end
        if RainAudio and RainAudio:IsValid() then pcall(RainAudio.StopAudio, RainAudio) end
    end
    Extras.RainPlaying = play
end

-- 플레이어 머리 위로 광선을 쏴서 지붕·천장이 있으면 실내
local function IsPlayerIndoors()
    if not (PhysicsRaycast and GetPlayerPawn) then return false end
    local pawn = GetPlayerPawn()
    if not (pawn and pawn:IsValid()) then return false end
    local loc = pawn.Location
    local cfg = Atmo.Indoor
    local ok, hit = pcall(PhysicsRaycast, FVector(loc.x, loc.y, loc.z + cfg.headUp), FVector(0, 0, 1), cfg.maxDist)
    return ok and hit ~= nil
end

local function SetRain(on)
    on = on and true or false
    if on and not Extras.RainOn then
        Extras.Indoor = IsPlayerIndoors()
        Extras.IndoorCheck = Atmo.Indoor.interval
    end
    Extras.RainOn = on
    SetRainPlaying(on and not Extras.Indoor)
    SetWetness(on and not Extras.Indoor)
end

local function SetParticleExtra(comp, isOn, flagKey, ensureFn)
    if isOn then
        local c = ensureFn()
        if c and c:IsValid() then
            c.Visible = true
            if not Extras[flagKey] then pcall(c.ActivateParticle, c, true) end
        end
    else
        if comp and comp:IsValid() then
            if Extras[flagKey] then pcall(comp.DeactivateParticle, comp) end
            comp.Visible = false
        end
    end
    Extras[flagKey] = isOn and true or false
end

-- 8~9단계 필드 BGM 교체 (전투 BGM은 건드리지 않고 필드 BGM_Field만 교체, 7단계 이하로 내려가면 원래 BGM 복구)
local function SetFieldBgm(useFinal)
    useFinal = useFinal and true or false
    if useFinal == Extras.FinalBgmOn then return end
    Extras.FinalBgmOn = useFinal

    local path = useFinal and Atmo.Assets.FieldBgmFinal or Atmo.Assets.FieldBgmDefault
    local okFX, FX = pcall(require, "jrpg_fx")
    if okFX and type(FX) == "table" and FX.BGM_PATHS then
        FX.BGM_PATHS.field = path
    end

    local bgm = GetActorByName("BGM_Field")
    if bgm and bgm:IsValid() and bgm.SetAudioSound then
        pcall(bgm.SetAudioSound, bgm, path)
        if Context == "field" and S.State == "FIELD" and Evo.Has("Audio") then
            pcall(bgm.StopAudio, bgm)
            pcall(bgm.PlayAudio, bgm)
        end
    elseif okFX and type(FX) == "table" and Context == "field" and S.State == "FIELD" and Evo.Has("Audio") then
        if FX.StopBgm and FX.PlayBgm then
            pcall(FX.StopBgm)
            pcall(FX.PlayBgm, "field")
        end
    end
end

-- 막스테이지 최종 보스전("final") 전용 전투 BGM 교체 (일반 보스전에서는 원래 보스 BGM 복구)
local function SetFinalBossBgm(useFinal)
    useFinal = useFinal and true or false
    if useFinal == Extras.FinalBossBgmOn then return end
    Extras.FinalBossBgmOn = useFinal

    local okFX, FX = pcall(require, "jrpg_fx")
    if okFX and type(FX) == "table" and FX.BGM_PATHS then
        if not Extras.OrigBossBgmPath then
            Extras.OrigBossBgmPath = FX.BGM_PATHS.boss or Atmo.Assets.BossBgmDefault
        end
        FX.BGM_PATHS.boss = useFinal and Atmo.Assets.BossBgmFinal or Extras.OrigBossBgmPath
    end

    local actorPath = useFinal and Atmo.Assets.BossBgmFinal or Atmo.Assets.BossBgmDefault
    local bgm = GetActorByName("BGM_Boss")
    if bgm and bgm:IsValid() and bgm.SetAudioSound then
        pcall(bgm.SetAudioSound, bgm, actorPath)
        if useFinal and Context == "final" and Evo.Has("Audio") then
            pcall(bgm.StopAudio, bgm)
            pcall(bgm.PlayAudio, bgm)
        end
    elseif useFinal and okFX and type(FX) == "table" and Context == "final" and Evo.Has("Audio") then
        if FX.StopBgm and FX.PlayBgm then
            pcall(FX.StopBgm)
            pcall(FX.PlayBgm, "boss")
        end
    end
end

local function ApplyExtras()
    local field = (Context == "field")
    local p = field and Atmo.FieldPreset() or nil
    local hasTerrain = Evo.Has("Terrain")
    -- 필드 BGM은 현재 진화 단계 프리셋 기준으로 교체 (전투 중에는 트랙만 바꿔 두고 재생은 건드리지 않음)
    local stagePreset = Atmo.FieldPreset()
    SetFieldBgm(stagePreset and stagePreset.finalBgm or false)
    SetFinalBossBgm(Context == "final")
    SetRain(p and p.rain and Evo.Has("Particle") or false)
    local moonOn = p and p.moon or false
    if moonOn then EnsureMoon() end
    if Extras.Moon and Extras.Moon:IsValid() then Extras.Moon.Visible = moonOn end

    local rocksOn = (p and p.rocks and hasTerrain) or false
    if rocksOn then EnsureRocks() end
    for _, r in ipairs(Extras.Rocks or {}) do
        if r.Comp:IsValid() then r.Comp.Visible = rocksOn end
    end

    local bossPathOn = (p and p.bossPath and hasTerrain) or false
    if bossPathOn then EnsureBossPath() end
    for _, comp in ipairs(Extras.BossPath or {}) do
        if comp:IsValid() then comp.Visible = bossPathOn end
    end
    for _, entry in ipairs(Extras.BossPathSolid or {}) do
        if entry.Comp:IsValid() then
            entry.Comp.Visible = bossPathOn
            pcall(function() entry.Comp.CollisionMode = bossPathOn and entry.Collision or "None" end)
        end
    end

    local riftOn = (p and p.voidRift and hasTerrain) or false
    if riftOn then EnsureVoidRift() end
    SetParticleExtra(Extras.VoidRift, riftOn and Evo.Has("Particle"), "VoidRiftOn", EnsureVoidRift)
    for _, o in ipairs(Extras.VoidOrbit or {}) do
        if o.Comp:IsValid() then o.Comp.Visible = riftOn end
    end

    local dustOn = (p and p.voidDust and hasTerrain and Evo.Has("Particle")) or false
    SetParticleExtra(Extras.VoidDust, dustOn, "VoidDustOn", EnsureVoidDust)

    if not (p and p.lightning) then Flash.t = -1; Flash.thunderAt = -1 end
end

-- ── 적용 ─────────────────────────────────────────────────────────────────
local function StartFieldBlend(instant)
    local stage = Evo.GetStage()
    To = ValuesOf(Atmo.FieldPreset(stage))
    if instant or not Cur then
        Cur, From, BlendT = To, To, 1.0
    else
        From, BlendT = Cur, 0.0
        Cur = Mix(From, To, 0.0)
        Cur.skyPath = To.skyPath   -- 하늘 그림은 섞을 수 없어서 바로 바꾼다
    end
    AppliedStage = stage
    WriteField(Cur, 0)
end

function Atmo.Apply()
    if not Ready then return end
    if Context == "field" then
        if Evo.GetStage() ~= AppliedStage then StartFieldBlend(false) else WriteField(Cur, 0) end
    else
        WriteBattle(Context)
    end
    ApplyExtras()
end

-- 아레나가 자기 프리셋 표와 하늘 경로 함수(키 → 경로)를 넘긴다
function Atmo.SetBattlePresets(presets, skyPathOf)
    BattlePresets = presets
    BattleSkyPath = skyPathOf
end

function Atmo.EnterBattle(theme)
    Context = theme or "mob"
    Atmo.Apply()
end

function Atmo.EnterField()
    Context = "field"
    if Ready then
        StartFieldBlend(true)
        ApplyExtras()
    end
end

-- 최종 엔딩 시퀀스 전용: 어두운 9단계 공허/안개/부유 구조물을 끄고 맑고 밝은 낮 하늘·햇살로 전환
function Atmo.EnterEndingClearSky()
    Context = "ending"
    if not Ready then return end
    ApplyExtras()
    WriteField({
        skyPath  = Atmo.Assets.Sky0,
        sunInt   = 2.40,
        sunColor = { 1.00, 0.96, 0.88 },
        sunPitch = 38,
        skyInt   = 0.55,
        skyColor = { 0.85, 0.92, 1.00 },
        fog      = { 0.0, 0.72, 0.84, 0.96, 0.0 },
    }, 0)
end

function Atmo.GetContext() return Context end

-- 9단계 지형 해금 시퀀서용: 계단·아치·빛기둥·보라색 링·부유 바위가 땅 아래에서 파도처럼 솟아오른다
-- progress: 0.0 (땅 아래 숨김) ~ 1.0 (최종 위치 안착 + 충돌 확정)
function Atmo.SetBossPathRise(progress)
    progress = math.max(0.0, math.min(1.0, progress or 1.0))
    EnsureBossPath()
    EnsureVoidRift()
    EnsureVoidDust()
    Extras.BossPathRising = (progress < 0.999)

    local riseDepth = 10.5
    for _, item in ipairs(Extras.BossPathHomes or {}) do
        if item.Comp and item.Comp:IsValid() then
            -- 앞쪽 계단(Order=0)부터 정상 제단(Order=1)까지 파도처럼 순차 상승
            local startAt = item.Order * 0.42
            local localT = math.max(0.0, math.min(1.0, (progress - startAt) / 0.58))
            local k = localT * localT * (3.0 - 2.0 * localT)
            item.Comp.Visible = (localT > 0.01) or (progress >= 0.999)
            item.Comp.Location = FVector(item.Home.x, item.Home.y, item.Home.z - riseDepth * (1.0 - k))
        end
    end

    -- 보라색 공허 링 & 공전 암석은 후반부(0.55~1.0)에 정상 제단 위로 솟아오름
    local riftT = math.max(0.0, math.min(1.0, (progress - 0.50) / 0.50))
    local rk = riftT * riftT * (3.0 - 2.0 * riftT)
    local cp = Atmo.VoidRift.pos
    if Extras.VoidRift and Extras.VoidRift:IsValid() then
        Extras.VoidRift.Location = FVector(cp[1], cp[2], cp[3] - 8.0 * (1.0 - rk))
        Extras.VoidRift.Visible = (riftT > 0.05)
        if riftT > 0.05 and not Extras.VoidRiftOn then
            pcall(Extras.VoidRift.ActivateParticle, Extras.VoidRift, true)
            Extras.VoidRiftOn = true
        end
    end
    for _, o in ipairs(Extras.VoidOrbit or {}) do
        if o.Comp and o.Comp:IsValid() then
            o.Comp.Visible = (riftT > 0.05)
        end
    end
    -- 완료 시(1.0) 충돌·가시성 최종 상태로 확정
    if progress >= 0.999 then
        Extras.BossPathRising = false
        for _, entry in ipairs(Extras.BossPathSolid or {}) do
            if entry.Comp and entry.Comp:IsValid() then
                entry.Comp.Visible = true
                pcall(function() entry.Comp.CollisionMode = entry.Collision end)
            end
        end
    end
end

local function TickLightning(dt, p)
    local L = Atmo.Lightning
    Flash.nextAt = Flash.nextAt - dt
    if Flash.nextAt <= 0 and Flash.t < 0 then
        Flash.t = 0
        Flash.thunderAt = Rand(L.thunderMin, L.thunderMax)
        Flash.nextAt = Rand(L.gapMin, L.gapMax)
    end
    local flash = 0
    if Flash.t >= 0 then
        Flash.t = Flash.t + dt
        local t = Flash.t
        -- 두 번 번쩍이는 모양: 0~0.08 강하게, 0.16~0.26 약하게
        if t < 0.08 then flash = 1.0
        elseif t < 0.16 then flash = 0.15
        elseif t < 0.26 then flash = 0.6
        elseif t < 0.5 then flash = 0.6 * (1 - (t - 0.26) / 0.24)
        else Flash.t = -1 end
    end
    if Flash.thunderAt >= 0 then
        Flash.thunderAt = Flash.thunderAt - dt
        if Flash.thunderAt < 0 then
            Flash.thunderAt = -1
            local list = Atmo.Assets.Thunder
            local n = #list
            if PlaySound2D and n > 0 then
                local pick = math.random(n)
                if n > 1 and pick == Flash.lastThunder then pick = pick % n + 1 end
                Flash.lastThunder = pick
                pcall(PlaySound2D, list[pick], L.volume)
            end
        end
    end
    return flash
end

function Atmo.Tick(dt)
    if not Ready then return end
    dt = dt or 0
    if Context ~= "field" then
        if S.State == "FIELD" then Atmo.EnterField() end
        return
    end
    local p = Atmo.FieldPreset()
    local dirty = false
    if BlendT < 1.0 then
        BlendT = math.min(1.0, BlendT + dt / math.max(Atmo.BlendTime, 0.01))
        local t = BlendT * BlendT * (3 - 2 * BlendT)
        Cur = Mix(From, To, t)
        dirty = true
    end
    local flash = 0
    if p and p.lightning and S.State == "FIELD" then
        flash = TickLightning(dt, p)
        if flash > 0 or Flash.t >= 0 then dirty = true end
    end
    if dirty or Flash.wasOn then WriteField(Cur, flash) end
    Flash.wasOn = flash > 0

    -- 비는 카메라 머리 위를 따라간다 (호스트 루트는 원점)
    if Extras.RainOn and Extras.Rain and Extras.Rain:IsValid() and GetCameraLocation then
        local cam = GetCameraLocation()
        if cam then Extras.Rain.Location = FVector(cam.x, cam.y, cam.z + Atmo.RainHeight) end
    end
    -- 건물 안에 들어가면 비와 젖음을 멈추고, 나오면 다시 내린다
    if Extras.RainOn then
        Extras.IndoorCheck = (Extras.IndoorCheck or 0) - dt
        if Extras.IndoorCheck <= 0 then
            Extras.IndoorCheck = Atmo.Indoor.interval
            local indoor = IsPlayerIndoors()
            if indoor ~= Extras.Indoor then
                Extras.Indoor = indoor
                SetRainPlaying(not indoor)
                SetWetness(not indoor)
            end
        end
    end
    -- 떠다니는 바위 · 보스 가는 길 부유 기둥/파편 · 공허 균열 궤도 암석 (9단계 전용)
    local stage9Active = p and Evo.Has("Terrain") and (p.rocks or p.bossPath or p.voidRift)
    if stage9Active then
        Extras.Clock = Extras.Clock + dt
        local clk = Extras.Clock
        if Extras.Rocks and p.rocks then
            for _, r in ipairs(Extras.Rocks) do
                if r.Comp:IsValid() then
                    local dz = math.sin(clk * r.Speed + r.Phase) * r.Amp
                    r.Comp.Location = FVector(r.Base.x, r.Base.y, r.Base.z + dz)
                    r.Comp.Rotation = FRotator(r.Pitch, r.Yaw + clk * r.Spin, r.Roll)
                end
            end
        end
        if Extras.BossPathFloat and p.bossPath and not Extras.BossPathRising then
            for _, r in ipairs(Extras.BossPathFloat) do
                if r.Comp:IsValid() then
                    local dz = math.sin(clk * r.Speed + r.Phase) * r.Amp
                    local dp = math.sin(clk * r.Speed * 0.7 + r.Phase) * r.PitchSpin
                    r.Comp.Location = FVector(r.Base.x, r.Base.y, r.Base.z + dz)
                    r.Comp.Rotation = FRotator(r.Pitch + dp, r.Yaw + clk * r.Spin, r.Roll)
                end
            end
        end
        if Extras.VoidOrbit and p.voidRift then
            local cp = Atmo.VoidRift.pos
            for _, o in ipairs(Extras.VoidOrbit) do
                if o.Comp:IsValid() then
                    local a = o.Angle + clk * o.Speed
                    local x = cp[1] + math.cos(a) * o.Radius
                    local y = cp[2] + math.sin(a) * o.Radius * 0.45
                    local z = cp[3] + o.Dz + math.sin(clk * 0.45 + o.Angle) * o.BobAmp
                    o.Comp.Location = FVector(x, y, z)
                    o.Comp.Rotation = FRotator(o.Pitch, o.Yaw + clk * o.Spin, o.Roll)
                end
            end
        end
    end
end

function Atmo.InitScene()
    Scan()
    Context = (S.State == "BATTLE") and "mob" or "field"
    local h = HostActor()
    RainAudio = GetActorByName(Atmo.HostActorName)
    if RainAudio and not (RainAudio:IsValid() and RainAudio.HasComponent and RainAudio:HasComponent("UAudioComponent")) then RainAudio = nil end
    Flash.nextAt = Rand(Atmo.Lightning.gapMin * 0.5, Atmo.Lightning.gapMax * 0.5)
    Ready = true
    Cur = nil
    AppliedStage = -1
    if Context == "field" then StartFieldBlend(true) end
    Atmo.Apply()
    Evo.AddApplier(Atmo.Apply)
    print(string.format("[EvoAtmo] suns %d, sky lights %d, fogs %d, host %s, rain audio %s",
        #Suns, #SkyLights, #Fogs, h and h.Name or "none", RainAudio and "yes" or "no"))
end

return Atmo
