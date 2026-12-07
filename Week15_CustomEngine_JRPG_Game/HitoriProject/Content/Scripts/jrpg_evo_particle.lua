-- ============================================================================
-- jrpg_evo_particle.lua — 진화 8단계 "파티클" 토글 (담당: B)
-- ============================================================================
-- 파티클 기능 전에는 모든 파티클 컴포넌트(SubUV 빌보드, 파티클 시스템)를 숨긴다.
-- 재생(PlayParticle)은 그대로 불러도 된다 — 숨겨져 있어서 안 보일 뿐이다. A·D 코드는 고칠 필요 없다.
-- 보스 8은 Evo.SetAlwaysOn(보스 이름, "Particle"). 보스 주위 이펙트는 보스 액터 안의 파티클 컴포넌트로 둔다.
--   보스 이펙트를 다른 액터(예: BattleVFX_Enemy)로 띄운다면 그 액터 이름으로 예외를 건다.
-- 파티클을 얻으면 씬에 원래 적힌 보이기 값으로 되돌린다.
-- 런타임에 새로 생긴 액터도 잡도록, 파티클이 꺼져 있는 동안 디렉터가 0.5초마다 다시 적용한다.
--
--   Particle.InitScene()   씬 시작 때 한 번 (디렉터가 부른다)
--   Particle.Apply()       레벨 전체에 다시 적용 (단계·보스 예외가 바뀌면 자동)
--   Particle.Tick(dt)      디렉터 Tick에서 부른다 (꺼져 있을 때만 주기적으로 Apply)
-- ============================================================================

local Evo = require("jrpg_evolution")

local Particle = {}

Particle.RescanInterval = 0.5

local Original = {}   -- "UUID/컴포넌트 이름" → 씬에 적힌 Visible
local Timer = 0

function Particle.Apply()
    local hidden = 0
    for _, actor in ipairs(GetAllActors()) do
        local on = Evo.HasFor(actor, "Particle")
        for _, name in ipairs(actor:GetComponentNames()) do
            local comp = actor:GetComponent(name)
            if comp and comp:IsParticle() then
                local key = actor.UUID .. "/" .. name
                if Original[key] == nil then Original[key] = comp.Visible end
                local want = on and Original[key]
                if comp.Visible ~= want then comp.Visible = want end
                if not on then hidden = hidden + 1 end
            end
        end
    end
    return hidden
end

function Particle.Tick(dt)
    if Evo.Has("Particle") then return end
    Timer = Timer + dt
    if Timer >= Particle.RescanInterval then
        Timer = 0
        Particle.Apply()
    end
end

function Particle.InitScene()
    print(string.format("[Evo] particle components hidden: %d", Particle.Apply()))
    Evo.AddApplier(Particle.Apply)
end

return Particle
