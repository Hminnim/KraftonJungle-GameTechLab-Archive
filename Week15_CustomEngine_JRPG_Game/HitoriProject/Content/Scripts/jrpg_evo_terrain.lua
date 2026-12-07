-- ============================================================================
-- jrpg_evo_terrain.lua — 진화 9단계 "지형" 토글: 평지 ↔ 지형 (담당: B)
-- ============================================================================
-- 씬 규칙 (C가 배치할 때): 같은 자리에 바닥 두 벌을 둔다. 액터 이름 끝으로 구분한다.
--     Ground_Flat     : 평지 (큰 큐브 판 등)          ← 지형 기능 전
--     Ground_Terrain  : 랜드스케이프 지형              ← 지형 기능 후
--   이름 앞부분은 자유 (예: Field_Flat / Field_Terrain). 짝이 안 맞아도 각각 동작한다.
--   보이기와 충돌을 함께 바꾼다 → 지형 전에는 평지 위를 걷고, 지형 후에는 언덕을 걷는다.
-- 보스 9 ("보스 주변 바닥만 솟아 있음"): 보스 주변만 덮는 작은 지형 액터를 따로 두고 예외를 건다.
--     예) 액터 "BossMound_Terrain" + Evo.SetAlwaysOn("BossMound_Terrain", "Terrain")
--
--   Terrain.InitScene()   씬 시작 때 한 번 (디렉터가 부른다)
--   Terrain.Apply()       다시 적용 (단계·보스 예외가 바뀌면 자동)
-- ============================================================================

local Evo = require("jrpg_evolution")

local Terrain = {}

local Original = {}   -- "UUID/컴포넌트 이름" → { Visible, Collision }

local function Kind(name)
    if name:sub(-5) == "_Flat" then return "Flat" end
    if name:sub(-8) == "_Terrain" then return "Terrain" end
    return nil
end

function Terrain.Apply()
    local count = 0
    for _, actor in ipairs(GetAllActors()) do
        local kind = Kind(actor.Name)
        if kind then
            count = count + 1
            local hasTerrain = Evo.HasFor(actor, "Terrain")
            local show = (kind == "Terrain") == hasTerrain
            for _, name in ipairs(actor:GetComponentNames()) do
                local comp = actor:GetComponent(name)
                if comp and comp:IsPrimitive() then
                    local key = actor.UUID .. "/" .. name
                    local orig = Original[key]
                    if not orig then
                        orig = { Visible = comp.Visible, Collision = comp.CollisionMode }
                        Original[key] = orig
                    end
                    local vis = show and orig.Visible
                    if comp.Visible ~= vis then comp.Visible = vis end
                    local col = show and orig.Collision or "None"
                    if comp.CollisionMode ~= col then comp.CollisionMode = col end
                end
            end
        end
    end
    return count
end

function Terrain.InitScene()
    print(string.format("[Evo] flat/terrain ground actors: %d", Terrain.Apply()))
    Evo.AddApplier(Terrain.Apply)
end

return Terrain
