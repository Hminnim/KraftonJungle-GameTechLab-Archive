-- ============================================================================
-- jrpg_evo_shadow.lua — 진화 7단계 "그림자" 토글 (담당: B)
-- ============================================================================
-- 그림자 기능 전에는 모든 프리미티브의 CastShadow(그림자 드리우기) 플래그를 끈다.
-- 광원의 그림자 설정은 그대로 둔다 → 보스 7(Evo.SetAlwaysOn(이름, "Shadow"))만 그림자를 드리운다 (기획 3.2).
-- 그림자를 얻으면 씬에 원래 적힌 값으로 되돌린다 (원래 꺼져 있던 건 계속 꺼짐).
-- 그림자 캐시는 엔진이 CastShadow를 바꿀 때 무효화한다.
--
--   Shadow.InitScene()   씬 시작 때 한 번 (디렉터가 부른다)
--   Shadow.Apply()       레벨 전체에 다시 적용 (단계·보스 예외가 바뀌면 자동)
-- ============================================================================

local Evo = require("jrpg_evolution")

local Shadow = {}

local Original = {}   -- "UUID/컴포넌트 이름" → 씬에 적힌 CastShadow

function Shadow.Apply()
    local off = 0
    for _, actor in ipairs(GetAllActors()) do
        local on = Evo.HasFor(actor, "Shadow")
        for _, name in ipairs(actor:GetComponentNames()) do
            local comp = actor:GetComponent(name)
            if comp and comp:IsPrimitive() then
                local key = actor.UUID .. "/" .. name
                if Original[key] == nil then Original[key] = comp.CastShadow end
                local want = on and Original[key]
                if comp.CastShadow ~= want then comp.CastShadow = want end
                if Original[key] and not want then off = off + 1 end
            end
        end
    end
    return off
end

-- 이름 끝 _ShadowOnly 액터: 화면에는 안 그리고 그림자만 드리운다 (충돌은 그대로). 그림자 연출의 "안 보이는 다리"
local function SetupShadowOnly()
    for _, actor in ipairs(GetAllActors()) do
        if actor.Name:sub(-11) == "_ShadowOnly" then
            for _, name in ipairs(actor:GetComponentNames()) do
                local comp = actor:GetComponent(name)
                if comp and comp:IsPrimitive() then
                    comp.Visible = false
                    comp.CastHiddenShadow = true
                end
            end
        end
    end
end

function Shadow.InitScene()
    local ok, err = pcall(SetupShadowOnly)   -- 빌드 전 엔진이면 CastHiddenShadow가 없다
    if not ok then print("[Evo] ShadowOnly setup failed: " .. tostring(err)) end
    print(string.format("[Evo] shadow casters turned off: %d", Shadow.Apply()))
    Evo.AddApplier(Shadow.Apply)
end

return Shadow
