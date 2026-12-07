-- ============================================================================
-- jrpg_evo_anim.lua — 진화 4·5단계: 캐릭터 도형 → T포즈 메시 → 애니메이션 (담당: B)
-- ============================================================================
-- 4단계 스태틱 메시: 진화 대응 오브젝트 규칙 그대로 (jrpg_evolution.lua). 캐릭터는 한 액터 안에
--     Body_Shape : 도형 (직업색 큐브·구·캡슐…)        ← 0~3단계
--     Body_Mesh  : 스켈레탈 메시 (마네킹)              ← 4단계부터
-- 5단계 애니메이션: 그 전까지 스켈레탈 메시는 애니를 멈추고 바인드 포즈(T포즈)로 서 있다.
--     애니메이션을 얻으면 멈춘 자리부터 상태 머신이 이어서 돈다. 보스 5는 Evo.SetAlwaysOn(이름, "Animation").
--     동작 표현(트윈 ↔ 애니)은 jrpg_action.lua가 같은 기준(Evo.HasFor(actor, "Animation"))으로 고른다.
--
--   Anim.InitScene()   씬 시작 때 한 번 (디렉터가 부른다)
--   Anim.Apply()       레벨의 모든 스켈레탈 메시에 다시 적용 (단계·보스 예외가 바뀌면 자동)
-- ============================================================================

local Evo = require("jrpg_evolution")

local Anim = {}

function Anim.Apply()
    local paused = 0
    for _, actor in ipairs(GetAllActors()) do
        local on = Evo.HasFor(actor, "Animation")
        for _, name in ipairs(actor:GetComponentNames()) do
            local comp = actor:GetComponent(name)
            if comp and comp:IsSkeletal() then
                comp.AnimationPaused = not on
                if not on then paused = paused + 1 end
            end
        end
    end
    return paused
end

function Anim.InitScene()
    print(string.format("[Evo] T-pose skeletal meshes: %d", Anim.Apply()))
    Evo.AddApplier(Anim.Apply)
end

return Anim
