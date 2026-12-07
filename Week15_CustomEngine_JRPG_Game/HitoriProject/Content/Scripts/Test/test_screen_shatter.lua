-- Test_B_Shatter.scene 전용: 화면 깨짐 효과 확인 (게임에서는 안 씀)
-- 시작하면 화면 깨짐과 장면 전환(카메라 + 전투 UI)을 반복한다. 조작하면 자동 반복이 멈춘다.
--   [Space] 화면 중앙에서 깨기   [F] 무작위 위치에서 깨기   [X] 중단
--   [H] 히트스톱과 함께 깨기 (효과는 느려지지 않아야 한다)   [T] 자동 반복 켜기/끄기

local CRACK_TIME = 0.4
local FALL_TIME  = 1.2
local AUTO_INTERVAL = 4.0

local VIEWS = {
    { pos = FVector(-8.2, -36.0, 2.3), target = FVector(2.0, -36.0, 1.0), battleUI = true },
    { pos = FVector(0.0, -44.0, 3.5),  target = FVector(0.0, -36.0, 1.0), battleUI = false },
}

local Util = require("jrpg_util")
local Camera, BattleWidget = nil, nil
local ViewIndex = 1
local Auto, AutoTimer = true, 2.0
local Prev = {}

local function ApplyView(index)
    ViewIndex = index
    local view = VIEWS[index]
    if Camera then Util.AimCamera(Camera, view.pos, view.target) end
    if BattleWidget and BattleWidget:IsValid() then
        if view.battleUI then BattleWidget:AddToViewport(10) else BattleWidget:RemoveFromViewport() end
    end
end

-- 효과를 켠 프레임에 바로 장면을 바꾼다. 깨지는 것은 바꾸기 전 화면이어야 한다.
local function Shatter(x, y)
    if not StartScreenShatter(x, y, CRACK_TIME, FALL_TIME) then
        print("[SHATTER] FAIL  StartScreenShatter가 false를 돌려줌")
        return
    end
    ApplyView(ViewIndex % #VIEWS + 1)
end

local function Pressed(key)
    local down = IsInputKeyDown(key)
    local edge = down and not Prev[key]
    Prev[key] = down
    return edge
end

function BeginPlay()
    Camera = GetActorByName("BattleCamera")
    BattleWidget = CreateWidget("Content/UI/JRPG/JRPG_Battle.widget")
    ApplyView(1)
    if Camera then SetViewTargetWithBlend(Camera, 0.0, "EaseInOut", 2.0) end
end

function Tick(dt)
    if Pressed("Space") then Auto = false; Shatter(0.5, 0.5) end
    if Pressed("F") then Auto = false; Shatter(math.random(), math.random()) end
    if Pressed("H") then Auto = false; Shatter(0.5, 0.5); StartHitStop(1.0, 0.05) end
    if Pressed("X") then Auto = false; StopScreenShatter() end
    if Pressed("T") then Auto = not Auto; AutoTimer = 0.0 end

    if Auto then
        AutoTimer = AutoTimer - GetDeltaTime()
        if AutoTimer <= 0.0 then
            AutoTimer = AUTO_INTERVAL
            Shatter(0.5, 0.45)
        end
    end
end
