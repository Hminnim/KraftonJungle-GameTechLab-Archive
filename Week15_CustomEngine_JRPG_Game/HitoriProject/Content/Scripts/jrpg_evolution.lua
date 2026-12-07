-- ============================================================================
-- jrpg_evolution.lua — 진화 단계 API (담당: B)
-- ============================================================================
-- 사용:  local Evo = require("jrpg_evolution")
--
--   Evo.GetStage()                 현재 진화 단계 0~9 (얻은 기능 수)
--   Evo.Has("Shadow")              기능을 얻었는가 (전역 기준)
--   Evo.HasFor(actor, "Shadow")    이 액터에게 켜져 있는가 (전역 + 보스 예외)
--   Evo.OnChanged(fn)              단계가 바뀌면 fn(newStage, oldStage). 해제 함수를 돌려준다
--   Evo.SetStage(n)                단계를 n으로 (보스 처치 후 진화, 디버그)
--   Evo.Advance()                  단계 +1 (보스 처치 시)
--   Evo.SetAlwaysOn(actor, "Light", ...)   보스 예외: 이 액터는 해당 기능이 항상 켜짐
--   Evo.Features                   기능 목록 (순서 = 단계 번호). 각 항목 { Id, Name }
--   Evo.Feature(n)                 n단계 기능 항목 (진화 연출의 "OO 기능 획득" 문구용)
--   Evo.InitScene()                씬 시작 때 한 번: 진화 대응 오브젝트를 찾아 지금 단계 버전으로 맞춘다
--                                  (씬에 "EvoDirector" 액터 + jrpg_evolution_director.lua를 두면 자동)
--   Evo.ApplyVersions()            버전 다시 적용 (단계가 바뀌면 자동으로 불린다)
--   Evo.ScanVersionedObjects()     레벨을 다시 훑는다 (런타임에 액터를 새로 만들었을 때)
--   Evo.AddApplier(fn)             단계나 보스 예외가 바뀌면 fn()을 부른다 (토글 모듈이 "다시 적용"을 건다)
--   버전 컴포넌트 이름 규칙(_Shape/_Tex/_Mesh)은 아래 "진화 대응 오브젝트" 절 참고
--
-- 기능 이름 (단계 순서): Texture, 3D, Audio, StaticMesh, Animation, Light, Shadow, Particle, Terrain
--   단계 N이면 1..N번 기능이 켜져 있다. 오타는 에러로 알려 준다.
--
-- 값은 GameInstance의 "Evo.Stage"에 두므로 레벨이 바뀌어도 유지된다.
-- 지금은 Lua 껍데기다. 나중에 C++ 진화 서브시스템이 생겨도 이 함수 이름은 그대로 둔다.
-- 모듈 함수라 obj가 없다. 액터가 필요한 함수는 액터를 인자로 받는다.
-- ============================================================================

local Evo = {}

-- 스켈레탈 캐릭터(영웅 6·적·보스)가 많아 JRPG 씬에서는 GPU 스키닝을 켠다. 엔진 기본값은 꺼짐 (다른 데모 씬 영향 없게)
if type(SetGPUSkinningEnabled) == "function" then pcall(SetGPUSkinningEnabled, true) end

Evo.StageKey = "Evo.Stage"
Evo.MaxStage = 9

Evo.Features = {
    { Id = "Texture",    Name = "텍스처" },
    { Id = "3D",         Name = "3D" },
    { Id = "Audio",      Name = "오디오" },
    { Id = "StaticMesh", Name = "스태틱 메시" },
    { Id = "Animation",  Name = "애니메이션" },
    { Id = "Light",      Name = "빛" },
    { Id = "Shadow",     Name = "그림자" },
    { Id = "Particle",   Name = "파티클" },
    { Id = "Terrain",    Name = "지형" },
}

local FeatureStage = {}          -- "Shadow" → 7
for i, f in ipairs(Evo.Features) do FeatureStage[f.Id] = i end

local Listeners = {}             -- OnChanged 콜백 (등록 순서대로 부른다)
local AlwaysOn = {}              -- 액터 이름 → { [기능 Id] = true }
local Appliers = {}               -- 단계·예외가 바뀌면 다시 적용할 함수들

local function RunAppliers()
    for _, fn in ipairs(Appliers) do
        local ok, err = pcall(fn)
        if not ok then print("[Evo] applier error: " .. tostring(err)) end
    end
end

-- 토글 모듈이 "지금 단계로 다시 적용" 함수를 건다. 단계 변경 + 보스 예외 변경 때 불린다
function Evo.AddApplier(fn)
    assert(type(fn) == "function", "Evo.AddApplier needs a function")
    table.insert(Appliers, fn)
end

local function StageOf(feature)
    local n = FeatureStage[feature]
    if not n then
        error("Evo: unknown feature '" .. tostring(feature) .. "'", 3)
    end
    return n
end

local function ClampStage(n)
    n = math.floor(tonumber(n) or 0)
    if n < 0 then return 0 end
    if n > Evo.MaxStage then return Evo.MaxStage end
    return n
end

-- 액터 키: 씬에서 정한 이름. 같은 이름의 액터는 레벨이 바뀌어도 같은 예외를 쓴다
local function ActorKey(actor)
    if type(actor) == "string" then return actor end
    if actor and actor:IsValid() then return actor.Name end
    return nil
end

-- ── 조회 ────────────────────────────────────────────────────────────────

function Evo.GetStage()
    return ClampStage(GetGameValue(Evo.StageKey, 0))
end

function Evo.Has(feature)
    return Evo.GetStage() >= StageOf(feature)
end

function Evo.HasFor(actor, feature)
    local need = StageOf(feature)
    if Evo.GetStage() >= need then return true end
    local key = ActorKey(actor)
    local set = key and AlwaysOn[key]
    return set ~= nil and set[feature] == true
end

function Evo.Feature(n)
    return Evo.Features[n]
end

-- ── 변경 ────────────────────────────────────────────────────────────────

function Evo.SetStage(n)
    local new = ClampStage(n)
    local old = Evo.GetStage()
    if new == old then return new end
    SetGameValue(Evo.StageKey, new)
    print(string.format("[Evo] stage %d -> %d", old, new))
    -- 콜백 안에서 등록·해제해도 이번 순회가 깨지지 않게 복사본으로 돈다
    RunAppliers()                 -- 토글 먼저 적용하고 나서 알린다
    local snapshot = {}
    for i, fn in ipairs(Listeners) do snapshot[i] = fn end
    for _, fn in ipairs(snapshot) do
        local ok, err = pcall(fn, new, old)
        if not ok then print("[Evo] OnChanged listener error: " .. tostring(err)) end
    end
    return new
end

function Evo.Advance()
    return Evo.SetStage(Evo.GetStage() + 1)
end

function Evo.OnChanged(fn)
    assert(type(fn) == "function", "Evo.OnChanged needs a function")
    table.insert(Listeners, fn)
    return function()
        for i, f in ipairs(Listeners) do
            if f == fn then table.remove(Listeners, i) return end
        end
    end
end

-- ── 보스 예외 ───────────────────────────────────────────────────────────
-- 보스 N은 자기 기능을 이미 가진 유일한 존재다 (기획 3.2).
-- 예: Evo.SetAlwaysOn(GetActorByName("Boss_06"), "Light")
-- 나중에 진화 대응 컴포넌트의 속성(씬에서 지정)으로도 같은 표를 채운다.

local Versioned = nil             -- ScanVersionedObjects 결과 (nil = 아직 안 찾음)

function Evo.SetAlwaysOn(actor, ...)
    local key = ActorKey(actor)
    if not key then error("Evo.SetAlwaysOn: invalid actor", 2) end
    local set = AlwaysOn[key] or {}
    for _, feature in ipairs({ ... }) do
        StageOf(feature)          -- 오타 검사
        set[feature] = true
    end
    AlwaysOn[key] = set
    RunAppliers()                 -- 이미 적용된 씬이면 바로 반영
end

function Evo.ClearAlwaysOn(actor)
    local key = ActorKey(actor)
    if key then AlwaysOn[key] = nil end
    RunAppliers()
end

-- ── 진화 대응 오브젝트 (도형 / 텍스처 / 메시 버전 전환) ──────────────────
-- 씬 규칙 (C가 배치할 때):
--   한 액터 안에 같은 이름 + 접미사로 버전 컴포넌트를 형제로 둔다.
--     Wall_Shape  : 도형 (단색 큐브 등)            ← 0단계
--     Wall_Tex    : 텍스처 입은 도형 (선택)         ← Texture 이후
--     Wall_Mesh   : 실제 모델                       ← StaticMesh 이후
--   없는 버전은 건너뛴다 (예: _Shape와 _Mesh만 있으면 Texture 단계에서도 _Shape).
--   지금 단계에 맞는 버전만 보이고 충돌한다. 나머지는 숨기고 충돌을 끈다.
--   버전을 서로의 자식으로 두지 말 것 (숨기기가 자식까지 퍼진다).
--   보스 예외는 Evo.SetAlwaysOn(액터 이름, "StaticMesh") 등으로 지정하면 그 액터만 앞 버전을 쓴다.

local Suffixes = { "_Shape", "_Tex", "_Mesh" }
local VersionOrder = { Shape = 1, Tex = 2, Mesh = 3 }

-- 레벨의 모든 액터에서 버전 컴포넌트를 찾는다. 씬 시작 때 한 번 (디렉터 스크립트가 부른다)
function Evo.ScanVersionedObjects()
    Versioned = {}
    for _, actor in ipairs(GetAllActors()) do
        local groups = {}
        for _, name in ipairs(actor:GetComponentNames()) do
            for _, suffix in ipairs(Suffixes) do
                if #name > #suffix and name:sub(-#suffix) == suffix then
                    local base = name:sub(1, -#suffix - 1)
                    local version = suffix:sub(2)
                    local comp = actor:GetComponent(name)
                    groups[base] = groups[base] or {}
                    groups[base][version] = {
                        Comp = comp,
                        -- 끄기 전 충돌 방식을 기억해 두었다가 켤 때 되돌린다
                        Collision = comp:IsPrimitive() and comp.CollisionMode or nil,
                    }
                end
            end
        end
        for base, versions in pairs(groups) do
            table.insert(Versioned, { Actor = actor, Base = base, Versions = versions })
        end
    end
    print(string.format("[Evo] versioned objects: %d", #Versioned))
    return #Versioned
end

-- 이 액터가 지금 써야 할 버전 이름 ("Shape" / "Tex" / "Mesh"). 없는 버전은 한 단계씩 내려간다
local function PickVersion(actor, versions)
    local want = 1
    if Evo.HasFor(actor, "StaticMesh") then want = 3
    elseif Evo.HasFor(actor, "Texture") then want = 2 end
    local best, bestOrder = nil, 0
    local lowest, lowestOrder = nil, 99
    for version in pairs(versions) do
        local order = VersionOrder[version]
        if order <= want and order > bestOrder then best, bestOrder = version, order end
        if order < lowestOrder then lowest, lowestOrder = version, order end
    end
    return best or lowest    -- 원하는 단계 이하가 하나도 없으면 가장 낮은 버전
end

function Evo.ApplyVersions()
    if not Versioned then return end
    for _, entry in ipairs(Versioned) do
        if entry.Actor:IsValid() then
            local pick = PickVersion(entry.Actor, entry.Versions)
            for version, v in pairs(entry.Versions) do
                if v.Comp:IsValid() then
                    local on = version == pick
                    v.Comp.Visible = on
                    if v.Collision then v.Comp.CollisionMode = on and v.Collision or "None" end
                end
            end
        end
    end
end

-- 씬 시작 때 디렉터가 부른다: 찾기 + 적용 + 단계 변경 시 자동 적용
function Evo.InitScene()
    Evo.ScanVersionedObjects()
    Evo.ApplyVersions()
    Evo.AddApplier(Evo.ApplyVersions)
end

return Evo
