-- ============================================================================
-- jrpg_evo_campus.lua — 진화 4단계 "스태틱 메시": 정글 캠퍼스 두 벌 통째 전환 (STAGE-08)
-- ============================================================================
-- 단일 월드 정글 캠퍼스(JRPG_JungleCampus.scene)는 같은 자리에 캠퍼스를 두 벌 둔다.
--     CampusPrim_*    : 기본 도형 캠퍼스 (액터 약 160개)      ← 스태틱 메시 기능 전 (0~3단계)
--     CampusDetail_*  : 정밀 캠퍼스 (OBJ·조명·충돌체 약 3000개) ← 스태틱 메시 기능 후 (4~9단계)
--   두 벌은 1:1 짝이 없어서 _Shape/_Mesh 버전 컴포넌트 규칙(jrpg_evolution.lua) 대신 액터 이름 앞부분으로 묶는다.
--   꺼진 쪽은 프리미티브·조명 컴포넌트를 숨기고 충돌을 끈다 (보이지 않는 벽·조명이 남지 않게). 루트·씬 컴포넌트는 건드리지 않는다.
--   켜진 쪽은 씬에 저장된 원래 값으로 돌린다.
--   _Flat / _Terrain 액터(외곽 접근로)는 켜진 쪽일 때 지형 모듈(jrpg_evo_terrain.lua)이 정한 값을 그대로 둔다.
--   파티클 컴포넌트(Campus wind)는 건드리지 않는다. 파티클 모듈이 8단계 전까지 숨긴다.
--   그래서 디렉터에서 Terrain.InitScene() 다음에 불러야 한다 (지형 → 캠퍼스 순서로 다시 적용).
--
--   Campus.InitScene()   씬 시작 때 한 번 (디렉터가 부른다). 캠퍼스 액터가 없으면 아무것도 하지 않는다
--   Campus.Apply()       다시 적용 (단계가 바뀌면 자동)
-- ============================================================================

local Evo = require("jrpg_evolution")

local Campus = {}

Campus.Sets = {
    { Prefix = "CampusPrim_",   Feature = "StaticMesh", ShowWhenHas = false },
    { Prefix = "CampusDetail_", Feature = "StaticMesh", ShowWhenHas = true },
}

-- 외곽 접근로 지형: 엔진은 레벨당 지형(ALandscape)을 하나만 그리고 충돌시킨다.
--   그래서 _Flat/_Terrain 두 벌 대신 지형 하나를 두고, 9단계("지형")가 되면 높이맵·SplatMap 파일을 바꾼다.
--   경로는 Tools/Stage/build_jungle_campus.py가 씬을 만들 때 출력한다 (서베이 Stage09 = Flat, Final = Terrain).
Campus.LandscapeSwaps = {
    {
        Actor = "CampusDetail_Terrain_Heightfield_225mm",
        Feature = "Terrain",
        Flat    = { Heightmap = "Content/Models/CampusSurvey/CampusStage_Unraised_CrossingGrade.r16",
                    SplatMap  = "Content/Models/CampusSurvey/Crossing_Weights_4096.png" },
        Terrain = { Heightmap = "Content/Models/CampusSurvey/CampusStage_Raised_CrossingGrade.r16",
                    SplatMap  = "Content/Models/CampusSurvey/CampusStage_RaisedWeights.png" },
    },
}

-- 캠퍼스 장식 소품(식당 의자·정원 테이블·B1 야외 의자 45개)은 씬에서 물리 시뮬레이션이 켜져 있다.
-- 서로·캠퍼스 콜리전 박스와 계속 접촉을 풀며 잠들지 못해 PhysX 스텝이 무거워지므로 시작할 때 고정한다
Campus.FreezePhysicsProps = true
local Members = {}   -- { Actor, Set, Owned (지형 모듈 담당 여부), Comps = { { Comp, Visible, Collision } } }
local Swaps = {}     -- { Actor, Def, Raised (지금 솟은 높이맵인지) }

local function SetOf(name)
    for _, set in ipairs(Campus.Sets) do
        if name:sub(1, #set.Prefix) == set.Prefix then return set end
    end
    return nil
end

local function TerrainOwned(name)
    return name:sub(-5) == "_Flat" or name:sub(-8) == "_Terrain"
end

local FrozenProps = 0
local function Scan()
    Members = {}
    FrozenProps = 0
    for _, actor in ipairs(GetAllActors()) do
        local set = SetOf(actor.Name)
        if set then
            local m = { Actor = actor, Set = set, Owned = TerrainOwned(actor.Name), Comps = {} }
            for _, name in ipairs(actor:GetComponentNames()) do
                local comp = actor:GetComponent(name)
                -- 그리는 컴포넌트(프리미티브)와 조명만 다룬다.
                --   루트·씬 컴포넌트는 건드리지 않는다: Lua Visible은 자식에게 퍼지고, 엔진은 부모가 하나라도 숨김이면 자식을 안 그린다.
                --   지형 액터는 실행 중에 만든 청크(TerrainChunk_X_Y)가 루트에 붙어서, 루트를 숨기면 잔디·바닥 타일이 통째로 사라졌다.
                -- 파티클은 파티클 모듈이 보이기를 맡는다 (8단계 전에는 이미 숨겨 둔다). 여기서 되돌리면 일찍 켜진다
                if comp and not comp:IsParticle() then
                    local prim = comp:IsPrimitive()
                    if prim and Campus.FreezePhysicsProps and comp.SimulatePhysics then
                        comp.SimulatePhysics = false   -- 동적 → 키네마틱 (제자리에 고정)
                        FrozenProps = FrozenProps + 1
                    end
                    if prim or comp:IsLight() then
                        table.insert(m.Comps, {
                            Comp = comp,
                            Visible = comp.Visible,
                            Collision = prim and comp.CollisionMode or nil,
                        })
                    end
                end
            end
            table.insert(Members, m)
        end
    end
    Swaps = {}
    for _, def in ipairs(Campus.LandscapeSwaps) do
        local actor = GetActorByName(def.Actor)
        if actor and actor:IsValid() then
            table.insert(Swaps, { Actor = actor, Def = def, Raised = false })   -- 씬에는 Flat 높이맵이 저장돼 있다
        else
            print("[Evo] campus landscape not found: " .. def.Actor)
        end
    end
    return #Members
end

-- 지형 기능이 있으면 솟은 높이맵, 없으면 평지 높이맵. 바뀔 때만 다시 만든다 (정점·충돌 재생성이라 무겁다)
local function ApplyLandscapes()
    for _, s in ipairs(Swaps) do
        local want = Evo.Has(s.Def.Feature)
        if s.Actor:IsValid() and want ~= s.Raised then
            local data = want and s.Def.Terrain or s.Def.Flat
            if s.Actor:SwapLandscapeHeightmap(data.Heightmap, data.SplatMap) then
                s.Raised = want
            else
                print("[Evo] campus landscape swap failed: " .. s.Def.Actor)
            end
        end
    end
end

local function Active(set)
    return Evo.Has(set.Feature) == set.ShowWhenHas
end

function Campus.Apply()
    local cache = {}
    for _, m in ipairs(Members) do
        if m.Actor:IsValid() then
            local on = cache[m.Set]
            if on == nil then on = Active(m.Set); cache[m.Set] = on end
            -- 켜진 쪽의 지형 액터는 지형 모듈이 이미 정했다
            if not (on and m.Owned) then
                for _, c in ipairs(m.Comps) do
                    local comp = c.Comp
                    if comp:IsValid() then
                        if c.Visible ~= nil then
                            local vis = on and c.Visible
                            if comp.Visible ~= vis then comp.Visible = vis end
                        end
                        if c.Collision then
                            local col = on and c.Collision or "None"
                            if comp.CollisionMode ~= col then comp.CollisionMode = col end
                        end
                    end
                end
            end
        end
    end
    ApplyLandscapes()   -- 보이기·충돌을 정한 다음 (꺼진 지형이면 충돌 없이 다시 만든다)
end

function Campus.InitScene()
    local n = Scan()
    if n == 0 then return end
    Campus.Apply()
    Evo.AddApplier(Campus.Apply)
    print(string.format("[Evo] campus set actors: %d, physics props frozen: %d", n, FrozenProps))
end

return Campus
