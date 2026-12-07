-- ============================================================================
-- jrpg_evo_view.lua — 진화 2단계 "3D" 토글: 직교 탑뷰 ↔ 원근 (담당: B)
-- ============================================================================
-- 3D 기능 전에는 어떤 카메라로 보든 최종 화면이 위에서 내려다보는 직교 탑뷰가 된다 (엔진 APlayerCameraManager::TopDownView).
-- 3D를 얻으면 돌리 줌으로 원래 카메라(필드 카메라, 전투 카메라)로 이어진다.
--
--   View.InitScene()                 씬 시작 때 한 번 (디렉터가 부른다). 지금 단계로 바로 맞추고, 단계가 바뀌면 전환
--   View.SetFocus(focus, yaw, width) 화면 가운데·위쪽 방향·폭. focus = 액터 / FVector / nil(플레이어 폰)
--                                    yaw = 화면 위쪽이 가리킬 방향(도), nil이면 원래 카메라 방향
--                                    예) 전투: View.SetFocus(전장 중심, 아군→적 yaw, 전장 폭)  (B 계획 10번)
--   View.BlendTo(mix, seconds)       직접 섞기. 1 = 탑뷰, 0 = 원래 카메라. 진화 연출이 시간을 바꿔 부른다
--   View.TransitionTime              단계가 바뀔 때 기본 전환 시간 (초)
--
-- 엔진 함수: SetTopDownView{ Mix, Focus, Yaw, Width, Height, MinFOV }, GetTopDownMix()
-- 2D 단계의 W/S(점프·숙이기) 막기는 A가 Evo.Has("3D")로 처리한다.
-- 3D 전에는 높이 안개(ExponentialHeightFog)도 끈다 (탑뷰가 멀리서 보므로 화면이 뿌옇게 덮인다).
-- ============================================================================

local Evo = require("jrpg_evolution")

local View = {}

View.TransitionTime = 2.0
View.DefaultWidth = 20.0   -- 2D 필드 화면 가로 폭 (m). 16에서 1.25배로 넓혔다 (STAGE-10, 정글 캠퍼스에서 플레이어가 너무 가까웠다)
-- 3D 해금 이후 필드 숄더뷰 스프링암 설정 (마우스 좌우/상하 회전 + WASD 카메라 방향 이동, 33원정대 스타일)
View.ShoulderArm = {
    Length        = 3.2,
    SocketOffset  = FVector(0.0, 0.58, 0.22),
    TargetOffset  = FVector(0.0, 0.0, 0.62),
    Pitch         = 14.0,
    UseControlRot = true,
    InheritYaw    = true,
    InheritPitch  = true,
    CollisionTest = true,
    Lag           = true,
    LagSpeed      = 12.0,
    RotLag        = true,
    RotLagSpeed   = 14.0,
}

-- 3D 필드 숄더뷰를 대화 상대 쪽으로 돌린다 (플레이어 → actor 방향). 스프링암 회전 지연(RotLag)으로 부드럽게 돈다.
-- 2D(탑뷰)이거나 바인딩이 없으면 아무것도 안 한다 (EVO-03)
function View.FaceFieldCameraTo(actor)
    if not Evo.Has("3D") or type(SetControlYaw) ~= "function" then return false end
    local pawn = GetPlayerPawn()
    if not (actor and actor:IsValid() and pawn and pawn:IsValid()) then return false end
    local from, to = pawn.Location, actor.Location
    local dx, dy = to.x - from.x, to.y - from.y
    if dx * dx + dy * dy < 0.0001 then return false end
    return SetControlYaw(math.deg(math.atan(dy, dx)))
end

local function ApplyFieldShoulderView()
    local is3D = Evo.Has("3D")
    -- 필드 탐험 중에는 2D·3D 모두 마우스 커서를 숨겨 화면 중앙에 잠근다
    local okS, Sess = pcall(require, "jrpg_session")
    if okS and type(Sess) == "table" and Sess.State == "FIELD" and not Sess.HelpOpen then
        if type(SetMouseCursorVisible) == "function" then
            SetMouseCursorVisible(false)
        end
    end
    if not is3D then return end
    local player = GetActorByName("Player")
    if player and player:IsValid() and player.SetCameraArm then
        pcall(player.SetCameraArm, player, View.ShoulderArm)
    end
end

local Token = 0

local function EaseInOut(a) return a < 0.5 and 2 * a * a or 1 - (-2 * a + 2) ^ 2 / 2 end

function View.TargetMix()
    return Evo.Has("3D") and 0 or 1
end

function View.BlendTo(target, seconds, onDone)
    Token = Token + 1
    local my = Token
    local from = GetTopDownMix()
    seconds = seconds or View.TransitionTime
    if seconds <= 0 or from == target then
        SetTopDownView({ Mix = target })
        if onDone then onDone() end
        return
    end
    StartCoroutine(function()
        local t = 0
        while Token == my do
            t = t + GetDeltaTime()
            local a = math.min(t / seconds, 1)
            SetTopDownView({ Mix = from + (target - from) * EaseInOut(a) })
            if a >= 1 then
                if onDone then onDone() end
                return
            end
            wait_frame()
        end
    end)
end

function View.SetFocus(focus, yaw, width)
    SetTopDownView({
        Focus = focus or false,
        Yaw = yaw or false,
        Width = width or View.DefaultWidth,
    })
end

-- 2D 탑뷰는 아주 멀리서 좁은 화각으로 보므로 높이 안개가 화면 전체를 뿌옇게 덮는다 → 3D 전에는 안개를 끈다
local function ApplyFog()
    local on = Evo.Has("3D")
    for _, actor in ipairs(GetAllActors()) do
        for _, name in ipairs(actor:GetComponentNames()) do
            local comp = actor:GetComponent(name)
            if comp and comp.ClassName == "UExponentialHeightFogComponent" and comp.Visible ~= on then
                comp.Visible = on
            end
        end
    end
end

function View.InitScene()
    -- 진화 테스트 씬도 게임처럼: 우클릭 지점 이동 끔
    if type(SetClickMoveEnabled) == "function" then pcall(SetClickMoveEnabled, false) end
    SetTopDownView({ Mix = View.TargetMix(), Width = View.DefaultWidth })   -- 엔진 기본 폭(16)이 아니라 DefaultWidth로 시작
    pcall(ApplyFog)
    pcall(ApplyFieldShoulderView)
    Evo.AddApplier(function()
        local target = View.TargetMix()
        if GetTopDownMix() ~= target then View.BlendTo(target, View.TransitionTime) end
        pcall(ApplyFog)
        pcall(ApplyFieldShoulderView)
    end)
end

return View
