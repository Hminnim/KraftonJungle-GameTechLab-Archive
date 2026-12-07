-- ============================================================================
-- jrpg_battle_camera.lua — 전투 카메라 (담당: B, EVO-02 / 기획 5.11)
-- ============================================================================
-- 좌표를 박지 않는다. 전투에 들어갈 때 아군·적 액터 위치로 "전투 틀"을 만들고, 모든 샷을 그 틀 기준으로 계산한다.
--   틀: 원점 = 아군 중심(발 높이), 앞 = 아군 중심 → 적 중심, 오른쪽 = 앞에서 90도 오른쪽, 위 = +Z
--   → 스테이지마다 전투 무대가 어디 있든, 어느 방향을 보든 같은 구도가 나온다.
--
-- 단계별 (Evo 기준)
--   2D (3D 기능 전): 직교 탑뷰. 전장 전체 기준에서 자기 턴/발동/타격에 맞춰 초점·폭을 부드럽게 조절 (jrpg_evo_view.lua)
--   3D 이후        : 원근 시네마틱 샷
--     - Choice     : 현재 턴 캐릭터 등 뒤 오른쪽 숄더뷰 (누구 턴인지 직관적 표현 + 우측 UI 여백 확보)
--     - AimAt      : 캐릭터 어깨 너머로 대상 적을 조준하는 숄더뷰 (타겟 선택 연출용)
--     - Attack/Cast/Rapid : 발동 캐릭터를 낮고 가깝게 확대해 좌측~중앙에 강조
--     - ImpactShot : 타격 순간 캐릭터+피격 적이 한 화면에 들어오도록 대각선 측면으로 축소 전환
--     - EnemyTurn / FocusOn : 적 공격 시 피격 아군 쪽으로 부드럽게 접근
--   3D 전환 직후 첫 전투: 탑뷰에서 아군 뒤쪽으로 내려온다 (돌리 줌). Enter가 true를 돌려주면 높이 축 안내를 띄운다
--
--   BattleCam.Enter{ Camera, Allies, Enemies }     → 첫 3D 전투면 true
--   BattleCam.Intro(t)                             인트로 이동 (t 0~1)
--   BattleCam.Shot(name, actor?)                   지정 샷으로 전환 ("Choice"/"Attack"/"Cast"/"Rapid"는 활성 아군 기준)
--   BattleCam.AimAt(hero, target)                  어깨 너머 타겟 조준 샷
--   BattleCam.ImpactShot(attacker, target, sec?)   타격 순간 공격자+대상 동시 프레이밍 (축소 전환)
--   BattleCam.FocusOn(actor, attacker)             적 공격 중: 피격 아군 뒤 어깨 너머에서 아군+공격하는 적
--   BattleCam.HitShot(defender, attacker, sec)     적 공격 적중: 같은 구도로 확대했다가 sec 뒤 직전 샷으로
--   BattleCam.WideShot()                           적 전체 공격: 크게 물러나 아군 전원+적을 한 화면에 (피격·방어 컷 확대 안 함)
--   BattleCam.CloseUp(a, b, seconds)               판정 성공 확대 (ImpactShot 별칭/호환)
--   BattleCam.VictoryShot(heroes)                  승리: 아군 앞에서 파티 전원을 정면으로 (3D) / 파티 쪽 확대 (2D)
--   BattleCam.Exit()                               전투 종료 시 탑뷰 초점을 플레이어로 복귀
-- ============================================================================

local Evo  = require("jrpg_evolution")
local View = require("jrpg_evo_view")

local BattleCam = {}

BattleCam.FirstKey        = "Evo.First3DBattleDone"  -- GameInstance 값: 첫 3D 전투를 봤는가 (0/1)
BattleCam.FirstBlendTime  = 3.0     -- 첫 3D 전투: 탑뷰 → 아군 뒤 (초)
BattleCam.ChoiceBlendTime = 0.38    -- 자기 턴 숄더뷰 전환 시간
BattleCam.ActionBlendTime = 0.22    -- 공격/스킬 발동 캐릭터 확대 전환 시간
BattleCam.AimBlendTime    = 0.28    -- 타겟 조준 숄더뷰 전환 시간
BattleCam.ImpactBlendTime = 0.14    -- 타격 순간 공격자+적 동시 프레이밍 전환 시간
BattleCam.ParryBlendTime  = 0.11    -- 쳐내기 성공 시 찰나 줌인 전환 시간
BattleCam.DodgeBlendTime  = 0.14    -- 회피 성공 시 잔상 강조 앵글 전환 시간
BattleCam.FocusTime       = 0.45    -- FocusOn 이동 시간
-- 적 공격·피격 컷: 맞는 아군 뒤 어깨 너머 (m). Back = 기본 + 거리 × BackPerDist, [BackMin, BackMax]
--   Side: 아군 기준 옆 거리. 기본은 왼쪽 대각선 뒤. 그쪽 시선을 다른 아군이 가리면 오른쪽으로 바꾼다
BattleCam.HitShotPose = {
    Back = 1.9, BackPerDist = 0.18, BackMin = 2.2, BackMax = 3.8,
    Side = 1.05, Up = 1.70,
    LookUpHero = 1.10, LookUpEnemy = 1.35, EnemyBlend = 0.55,   -- 시선: 아군 가슴 → 적 가슴 쪽으로 55%
    BlockRadius = 0.85,   -- 카메라→아군 시선에서 다른 아군이 이 거리(m) 안이면 가린다고 본다
}
-- 쳐내기·회피 컷은 같은 구도에서 조금 더 가깝게 (배율)
BattleCam.DefenseShotScale = { PARRY = 0.85, DODGE = 1.0 }
-- 근접 2인샷 유지(TwoShotHold): CloseTwoShot이 켜고, 다른 샷(MoveTo/Cut)이 잡히면 꺼진다.
-- 켜져 있으면 타격·피격·회피 컷이 카메라를 옮기지 않고 펀치(양수 = 다가감, 음수 = 물러남)로만 반응한다
BattleCam.TwoShotHold = false
BattleCam.HoldIgnoredShots = { Attack = true, Rapid = true }
BattleCam.HoldPunch = {
    Hit   = { 0.10, 0.04, 0.06, 0.20 },    -- amount, inT, holdT, outT
    Dodge = { -0.07, 0.05, 0.05, 0.22 },
}
BattleCam.BreatheAmpZ     = 0.030   -- 핸드헬드 미세 호흡 상하 진폭 (m)
BattleCam.BreatheAmpR     = 0.024   -- 핸드헬드 미세 호흡 좌우 진폭 (m)
BattleCam.TopMargin       = 4.0     -- 2D 탑뷰: 전장 바깥 여유 (m, 양쪽 합). 회피 격자 좌우 1m씩 포함
BattleCam.TopMinWidth     = 10.0
BattleCam.ScreenAspect    = 16 / 9

-- 전장 기준 고정 샷 (카메라 위치 = 아군 중심 + 앞·오른쪽·위, 바라보는 곳 = 적 중심 + LookUp)
BattleCam.Shots = {
    IntroStart = { Fwd = -6.80, Right =  1.45, Up = 2.35, LookUp = 0.95 },
    Default    = { Fwd = -5.60, Right =  2.00, Up = 2.20, LookUp = 0.80 },
    Choice     = { Fwd = -5.40, Right =  2.05, Up = 2.15, LookUp = 0.80 },
    Attack     = { Fwd = -3.00, Right = -1.25, Up = 2.05, LookUp = 1.35 },
    Rapid      = { Fwd = -2.80, Right =  1.90, Up = 2.05, LookUp = 1.35 },
    Cast       = { Fwd = -4.05, Right =  0.55, Up = 2.00, LookUp = 1.35 },
    Summon     = { Fwd = -3.45, Right = -0.65, Up = 2.00, LookUp = 1.25 },
    EnemyTurn  = { Fwd = -4.40, Right =  1.10, Up = 2.15, LookUp = 1.30 },
    EnemyRoar  = { Fwd = -1.35, Right =  0.95, Up = 1.55, LookUp = 1.95 },
}

-- 캐릭터 기준 시네마틱 샷 (발동/턴 아군 → 적 방향 로컬 축 기준: 1·2·3번 슬롯 모두 캐릭터가 좌측 1/3에 일관 배치됨)
BattleCam.HeroShots = {
    -- 자기 턴 숄더뷰: 캐릭터가 좌측 1/3에 서고 어깨 너머로 적 무리가 선명히 걸림 (영상 01:20~01:21)
    Choice    = { Fwd = -2.75, Right =  1.15, Up = 1.48, LookFwd = 2.90, LookRight =  0.95, LookUp = 1.25, EnemyBlend = 0.28, Blend = "Choice" },
    -- 기술 서브메뉴 오픈 시(영상 01:22): 어깨 쪽으로 살짝 당기며 우측 스킬 카드와 적을 함께 강조
    SkillMenu = { Fwd = -2.42, Right =  0.98, Up = 1.44, LookFwd = 2.75, LookRight =  0.85, LookUp = 1.24, EnemyBlend = 0.34, Blend = "Action" },
    -- 공격 발동: 낮고 가깝게 확대해 캐릭터의 스윙 준비 자세를 좌측~중앙에 강조
    Attack    = { Fwd = -2.20, Right =  0.62, Up = 1.22, LookFwd = 1.85, LookRight =  0.22, LookUp = 1.30, EnemyBlend = 0.30, Blend = "Action" },
    -- 마법/원거리 스킬 시전(영상 01:26~01:27): 좌측 로우앵글 어깨 너머로 시전자와 대상 적이 동시에 다이아 링 뒤에 걸림
    Cast      = { Fwd = -2.35, Right =  0.92, Up = 1.24, LookFwd = 2.40, LookRight =  0.30, LookUp = 1.28, EnemyBlend = 0.48, Blend = "Action" },
    -- 연속 사격: 활/연타 조준 강조
    Rapid     = { Fwd = -2.20, Right =  0.78, Up = 1.30, LookFwd = 2.20, LookRight =  0.30, LookUp = 1.30, EnemyBlend = 0.36, Blend = "Action" },
    -- 소환/특수: 약간 넓게 캐릭터 중심 강조
    Summon    = { Fwd = -2.75, Right = -0.80, Up = 1.42, LookFwd = 1.80, LookRight = -0.15, LookUp = 1.30, EnemyBlend = 0.30, Blend = "Action" },
}

-- 근접 2인 대형 클로즈업(공격 준비·방어·쳐내기·카운터) 기본값
BattleCam.TwoShotPose = {
    Dist       = 2.65,
    Side       = -1.12,
    Up         = 1.34,
    LookUpA    = 1.08,
    LookUpB    = 1.26,
    TargetFrac = 0.56,
    Blend      = 0.20,
}

local Frame = nil          -- { Camera, Origin, Enemy, F, R, Yaw, Center, Width }
local ActiveActor = nil    -- 마지막으로 턴을 잡은 아군 액터 (Attack/Cast 호출 시 actor 생략 대비)
local MoveToken = 0
local BreatheToken = 0
local IsMoving = false
local LastPos, LastLook = nil, nil
local GoalPos, GoalLook = nil, nil   -- 진행 중인 이동의 목적지 (타격 컷이 끝나면 돌아갈 자리)
local ImpactRestore = nil            -- { pos, look }: 3D 타격 컷 직전 샷. 다른 샷이 잡히면 버린다
local PunchAlpha = 0.0               -- 통합 카메라 펀치 줌 배율 (MoveTo/Breathing과 충돌 없이 합산)
local PunchAmount = 0.0
local PunchToken = 0

local function V(x, y, z) return FVector(x, y, z) end

local function Average(actors)
    local x, y, z, n = 0, 0, 0, 0
    for _, a in ipairs(actors or {}) do
        if a and a:IsValid() then
            local p = a.Location
            x, y, z, n = x + p.x, y + p.y, z + p.z, n + 1
        end
    end
    if n == 0 then return nil end
    return V(x / n, y / n, z / n)
end

-- 틀 좌표 (앞, 오른쪽, 위) → 월드
local function ToWorld(base, fwd, right, up)
    local F, R = Frame.F, Frame.R
    return V(base.x + F.x * fwd + R.x * right,
             base.y + F.y * fwd + R.y * right,
             base.z + up)
end

-- 월드 → 틀 좌표 (앞, 오른쪽)
local function ToFrame(p)
    local dx, dy = p.x - Frame.Origin.x, p.y - Frame.Origin.y
    return dx * Frame.F.x + dy * Frame.F.y, dx * Frame.R.x + dy * Frame.R.y
end

local function Lerp(a, b, t)
    return V(a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t, a.z + (b.z - a.z) * t)
end

local function Dist2D(a, b)
    local dx, dy = b.x - a.x, b.y - a.y
    return math.sqrt(dx * dx + dy * dy)
end

local function AimRaw(pos, look)
    local cam = Frame and Frame.Camera
    if not (cam and cam:IsValid()) then return end
    local finalPos = pos
    if PunchAlpha > 0.0001 and PunchAmount ~= 0.0 then
        local d = look - pos
        local k = PunchAmount * PunchAlpha
        finalPos = V(pos.x + d.x * k, pos.y + d.y * k, pos.z + d.z * k)
    end
    cam.Location = finalPos
    local dir = look - finalPos
    if dir:Length() > 0.001 then
        local rot = FRotator(0, 0, 0)
        rot:LookDirection(dir:Normalize())
        cam.Rotation = rot
    end
end

local function Aim(pos, look)
    AimRaw(pos, look)
    LastPos, LastLook = pos, look
end

-- 통합 카메라 펀치 줌: 진행 중인 MoveTo/Breathing을 깨지 않고 시선 방향으로 잠깐 다가갔다 복귀
function BattleCam.Punch(amount, inT, holdT, outT)
    if not Frame or not Evo.Has("3D") then return end
    PunchToken = PunchToken + 1
    local my = PunchToken
    PunchAmount = amount or 0.14
    inT = math.max(0.02, inT or 0.05)
    holdT = math.max(0.0, holdT or 0.08)
    outT = math.max(0.04, outT or 0.20)
    StartCoroutine(function()
        local t, total = 0.0, inT + holdT + outT
        while PunchToken == my and Frame do
            t = t + GetDeltaTime()
            if t < inT then
                local u = t / inT
                PunchAlpha = 1.0 - (1.0 - u) * (1.0 - u)
            elseif t < inT + holdT then
                PunchAlpha = 1.0
            elseif t < total then
                local u = (t - inT - holdT) / outT
                PunchAlpha = (1.0 - u) * (1.0 - u)
            else
                PunchAlpha = 0.0
                if not IsMoving and LastPos and LastLook then AimRaw(LastPos, LastLook) end
                return
            end
            if not IsMoving and LastPos and LastLook then AimRaw(LastPos, LastLook) end
            wait_frame()
        end
    end)
end

local function StartBreathing()
    BreatheToken = BreatheToken + 1
    local my = BreatheToken
    StartCoroutine(function()
        local t = 0
        while BreatheToken == my and Frame do
            t = t + GetDeltaTime()
            if Evo.Has("3D") and not IsMoving and LastPos and LastLook then
                local dr = math.sin(t * 1.15) * BattleCam.BreatheAmpR
                local dz = math.sin(t * 1.85) * BattleCam.BreatheAmpZ
                local bPos = ToWorld(LastPos, 0, dr, dz)
                AimRaw(bPos, LastLook)
            end
            wait_frame()
        end
    end)
end

local function ShotPose(shot)
    return ToWorld(Frame.Origin, shot.Fwd, shot.Right, shot.Up),
           V(Frame.Enemy.x, Frame.Enemy.y, Frame.Enemy.z + shot.LookUp)
end

-- 활성 아군 → 적 중심 로컬 축 (1·2·3번 슬롯 위치가 달라도 동일한 화면 프레이밍 유지)
local function HeroBasis(p)
    local dx, dy = Frame.Enemy.x - p.x, Frame.Enemy.y - p.y
    local len = math.sqrt(dx * dx + dy * dy)
    if len < 0.001 then return Frame.F, Frame.R end
    local F = V(dx / len, dy / len, 0)
    return F, V(-F.y, F.x, 0)
end

local function ToHeroWorld(base, F, R, fwd, right, up)
    return V(base.x + F.x * fwd + R.x * right,
             base.y + F.y * fwd + R.y * right,
             base.z + up)
end

local function HeroShotPose(actor, hs)
    local p = actor.Location
    local F, R = HeroBasis(p)
    local pos = ToHeroWorld(p, F, R, hs.Fwd, hs.Right, hs.Up)
    local heroLook = ToHeroWorld(p, F, R, hs.LookFwd or 0, hs.LookRight or 0, hs.LookUp or 1.35)
    local blend = hs.EnemyBlend or 0.0
    if blend <= 0.0 then
        return pos, heroLook
    end
    local enemyLook = V(Frame.Enemy.x, Frame.Enemy.y, Frame.Enemy.z + 1.15)
    return pos, Lerp(heroLook, enemyLook, blend)
end

local function EaseInOut(a) return a < 0.5 and 2 * a * a or 1 - (-2 * a + 2) ^ 2 / 2 end
-- B8: 턴 전환 휩 컷용 급가속/급감속 이징
local function EaseInOutExpo(a)
    if a <= 0 then return 0 end
    if a >= 1 then return 1 end
    if a < 0.5 then return (2 ^ (20 * a - 10)) / 2 end
    return (2 - (2 ^ (-20 * a + 10))) / 2
end

BattleCam.WhipCutTime = 0.15   -- B8: 적 턴 → 아군 턴 빠른 휩 패닝 시간
local LastShotName = nil

-- 지금 위치에서 pos/look까지 seconds 동안 부드럽게
local function MoveTo(pos, look, seconds, easeFn)
    BattleCam.WideActive = false
    BattleCam.TwoShotHold = false   -- 다른 샷이 잡히면 2인샷 유지도 끝 (CloseTwoShot은 MoveTo 뒤에 다시 켠다)   -- 다른 샷이 잡히면 넓은 샷 유지는 끝 (WideShot은 MoveTo 뒤에 다시 켠다)
    MoveToken = MoveToken + 1
    local my = MoveToken
    GoalPos, GoalLook = pos, look
    ImpactRestore = nil
    if not (LastPos and seconds and seconds > 0) then
        IsMoving = false
        Aim(pos, look)
        return
    end
    local fromPos, fromLook = LastPos, LastLook
    local ease = easeFn or EaseInOut
    IsMoving = true
    StartCoroutine(function()
        local t = 0
        while MoveToken == my do
            t = t + GetDeltaTime()
            local a = ease(math.min(t / seconds, 1))
            Aim(Lerp(fromPos, pos, a), Lerp(fromLook, look, a))
            if a >= 1 then
                IsMoving = false
                return
            end
            wait_frame()
        end
    end)
end

local function Cut(pos, look)
    BattleCam.WideActive = false
    BattleCam.TwoShotHold = false
    MoveToken = MoveToken + 1   -- 진행 중인 이동을 멈춘다
    GoalPos, GoalLook = pos, look
    ImpactRestore = nil
    IsMoving = false
    Aim(pos, look)
end

-- 2D 탑뷰: 전장 전체가 들어가는 폭과 가운데
local function FitTopDown(allies, enemies)
    local minF, maxF, maxR = 0, 0, 0
    local function Add(list)
        for _, a in ipairs(list or {}) do
            if a and a:IsValid() then
                local f, r = ToFrame(a.Location)
                minF, maxF = math.min(minF, f), math.max(maxF, f)
                maxR = math.max(maxR, math.abs(r))
            end
        end
    end
    Add(allies); Add(enemies)
    local lateral = maxR * 2 + BattleCam.TopMargin
    local depth = (maxF - minF) + BattleCam.TopMargin
    Frame.Width = math.max(BattleCam.TopMinWidth, lateral, depth * BattleCam.ScreenAspect)
    Frame.Center = ToWorld(Frame.Origin, (minF + maxF) * 0.5, 0, 0)
end

-- 2D 탑뷰에서도 3D 연출과 같은 리듬(턴 강조 → 발동 확대 → 타격 프레이밍 → 전장 복귀)을 맞춘다
local function Apply2DShot(name, hero)
    if not Frame or Evo.Has("3D") then return end
    if name == "Choice" and hero and hero:IsValid() then
        local c = Lerp(Frame.Center, hero.Location, 0.28)
        View.SetFocus(c, Frame.Yaw, math.max(8.5, Frame.Width * 0.88))
    elseif (name == "Attack" or name == "Cast" or name == "Rapid" or name == "Summon") and hero and hero:IsValid() then
        local c = Lerp(Frame.Center, hero.Location, 0.45)
        View.SetFocus(c, Frame.Yaw, math.max(7.5, Frame.Width * 0.76))
    else
        View.SetFocus(Frame.Center, Frame.Yaw, Frame.Width)
    end
end

function BattleCam.Enter(opts)
    local allyPos = Average(opts.Allies)
    local enemyPos = Average(opts.Enemies)
    if not (allyPos and enemyPos) then
        print("[BattleCam] Enter: 아군 또는 적 액터가 없다")
        return false
    end
    if not (opts.Camera and opts.Camera:IsValid()) then
        print("[BattleCam] Enter: 카메라 액터가 없다 (3D 샷은 움직이지 않음)")
    end
    local dx, dy = enemyPos.x - allyPos.x, enemyPos.y - allyPos.y
    local len = math.sqrt(dx * dx + dy * dy)
    if len < 0.001 then dx, dy, len = 1, 0, 1 end
    local F = V(dx / len, dy / len, 0)
    Frame = {
        Camera = opts.Camera,
        Origin = allyPos,
        Enemy = enemyPos,
        F = F,
        R = V(-F.y, F.x, 0),                     -- 앞(X)에서 오른쪽(Y)으로 90도
        Yaw = math.deg(math.atan(dy, dx)),
        Allies = opts.Allies or {},              -- 피격·방어 컷에서 다른 아군이 가리는지 볼 때
    }
    ActiveActor = (opts.Allies and opts.Allies[1]) or nil
    FitTopDown(opts.Allies, opts.Enemies)
    LastPos, LastLook = nil, nil
    GoalPos, GoalLook, ImpactRestore = nil, nil, nil

    -- 2D든 3D든 탑뷰 초점은 전장으로 (3D에서는 Mix가 0이라 쓰이지 않지만, 진화 전환 중에도 맞게)
    View.SetFocus(Frame.Center, Frame.Yaw, Frame.Width)
    BattleCam.Intro(0)
    StartBreathing()

    local first = Evo.Has("3D") and GetGameValue(BattleCam.FirstKey, 0) < 1
    if first then
        SetGameValue(BattleCam.FirstKey, 1)
        SetTopDownView({ Mix = 1 })
        View.BlendTo(0, BattleCam.FirstBlendTime)
    end
    return first
end

function BattleCam.Intro(t)
    if not Frame then return end
    local s = BattleCam.Shots
    local p0, l0 = ShotPose(s.IntroStart)
    -- 첫 턴 캐릭터가 있으면 드롭인 끝자세를 바로 첫 턴 숄더뷰로 연결해 끊김 없이 이어준다
    local p1, l1
    if ActiveActor and ActiveActor:IsValid() and BattleCam.HeroShots.Choice then
        p1, l1 = HeroShotPose(ActiveActor, BattleCam.HeroShots.Choice)
    else
        p1, l1 = ShotPose(s.Default)
    end
    Cut(Lerp(p0, p1, EaseInOut(math.max(0, math.min(1, t or 0)))), Lerp(l0, l1, EaseInOut(math.max(0, math.min(1, t or 0)))))
end

function BattleCam.Shot(name, actor)
    if not Frame then return end
    -- 근접 2인샷 중 타격 순간의 공격 샷 요청은 무시한다 (구도를 끊지 않고 펀치·흔들림으로만 타격감)
    if BattleCam.TwoShotHold and BattleCam.HoldIgnoredShots[name] then return end
    if actor and actor:IsValid() then ActiveActor = actor end
    local hero = (actor and actor:IsValid()) and actor or (ActiveActor and ActiveActor:IsValid() and ActiveActor or nil)

    local hs = BattleCam.HeroShots[name]
    if hs and hero then
        local pos, look = HeroShotPose(hero, hs)
        -- B8: 적 턴 → 아군 턴 전환 시 0.15초 휩 컷(easeInOutExpo) + 짧은 흰 플래시 (TwoShotHold 중이면 건너뜀)
        local isWhipCut = (name == "Choice") and (LastShotName == "EnemyTurn") and (not BattleCam.TwoShotHold)
        local dur = isWhipCut and BattleCam.WhipCutTime or ((hs.Blend == "Choice") and BattleCam.ChoiceBlendTime or BattleCam.ActionBlendTime)
        LastShotName = name
        MoveTo(pos, look, dur, isWhipCut and EaseInOutExpo or nil)
        if isWhipCut then
            local okUi, UI = pcall(require, "jrpg_ui")
            if okUi and UI and UI.PlayTurnWhipFlash then UI.PlayTurnWhipFlash() end
        end
        Apply2DShot(name, hero)
        return
    end

    local shot = BattleCam.Shots[name]
    if not shot then error("BattleCam.Shot: unknown shot '" .. tostring(name) .. "'", 2) end
    local pos, look = ShotPose(shot)
    LastShotName = name
    if name == "EnemyTurn" or name == "Default" then
        MoveTo(pos, look, BattleCam.ChoiceBlendTime)
    else
        Cut(pos, look)
    end
    Apply2DShot(name, hero)
end

-- 공격/스킬 대상 선택 시: 캐릭터 어깨 너머로 대상 적을 겨누는 숄더뷰
function BattleCam.AimAt(hero, target)
    if not Frame then return end
    hero = (hero and hero:IsValid()) and hero or ActiveActor
    if not (hero and hero:IsValid()) then return end
    ActiveActor = hero
    local hp = hero.Location
    local tp = (target and target:IsValid()) and target.Location or Frame.Enemy

    if not Evo.Has("3D") then
        local mid = Lerp(hp, tp, 0.5)
        View.SetFocus(mid, Frame.Yaw, math.max(7.0, Dist2D(hp, tp) + 4.0))
        return
    end

    local dx, dy = tp.x - hp.x, tp.y - hp.y
    local len = math.sqrt(dx * dx + dy * dy)
    if len < 0.001 then dx, dy, len = Frame.F.x, Frame.F.y, 1 end
    local fx, fy = dx / len, dy / len
    local rx, ry = -fy, fx
    local pos = V(hp.x - fx * 1.85 + rx * 0.68, hp.y - fy * 1.85 + ry * 0.68, hp.z + 1.58)
    local look = V(tp.x, tp.y, tp.z + 1.15)
    MoveTo(pos, look, BattleCam.AimBlendTime)
end

-- #14 (영상 01:25): 기술 대상 선택(SKILL_TARGET) 시 시전자를 화면에서 빼고 적을 정면에서 비추는 샷
BattleCam.TargetFocusPose = { Dist = 4.5, Up = 1.50, LookUp = 1.15, Blend = 0.26 }

function BattleCam.TargetFocus(target)
    if not Frame then return end
    local tp = (target and target:IsValid()) and target.Location or Frame.Enemy
    if not Evo.Has("3D") then
        View.SetFocus(tp, Frame.Yaw, math.max(6.5, BattleCam.TopMinWidth * 0.72))
        return
    end
    local cfg = BattleCam.TargetFocusPose
    local dx, dy = Frame.Origin.x - tp.x, Frame.Origin.y - tp.y
    local len = math.sqrt(dx * dx + dy * dy)
    if len < 0.001 then dx, dy, len = -Frame.F.x, -Frame.F.y, 1 end
    local fx, fy = dx / len, dy / len
    local pos = V(tp.x + fx * cfg.Dist, tp.y + fy * cfg.Dist, tp.z + cfg.Up)
    local look = V(tp.x, tp.y, tp.z + cfg.LookUp)
    MoveTo(pos, look, cfg.Blend)
end

-- 타격 순간: 캐릭터 확대에서 살짝 물러나며 대각선 측면으로 전환해 공격자와 피격 대상이 함께 보이게 함
local PlayImpactPose   -- 아래 BattleCam.HitShot 뒤에 정의

local BehindPose       -- 아래 정의
-- 아군(defender) 뒤 어깨 너머에서 적(attacker)을 본다. 둘 사이가 멀수록 뒤로 더 빠져 둘 다 화면에 들어온다
-- 점 p에서 선분 a-b까지의 수평 거리
local function DistToSegment2D(p, a, b)
    local abx, aby = b.x - a.x, b.y - a.y
    local l2 = abx * abx + aby * aby
    local t = l2 > 0 and math.max(0, math.min(1, ((p.x - a.x) * abx + (p.y - a.y) * aby) / l2)) or 0
    local cx, cy = a.x + abx * t - p.x, a.y + aby * t - p.y
    return math.sqrt(cx * cx + cy * cy)
end

-- 카메라 pos에서 defender를 볼 때 가장 가까이 끼어드는 다른 아군까지의 거리 (클수록 안 가림)
local function Clearance(pos, defender, pd)
    local best = math.huge
    for _, a in ipairs(Frame.Allies or {}) do
        if a:IsValid() then
            local q = a.Location
            -- 방어자 자신은 뺀다 (액터 참조는 같은 액터여도 ==로 비교되지 않을 수 있어 위치로 본다)
            if (q.x - pd.x) ^ 2 + (q.y - pd.y) ^ 2 > 0.09 then
                best = math.min(best, DistToSegment2D(q, pos, pd))
            end
        end
    end
    return best
end

BehindPose = function(defender, attacker, scale)
    local pd = (defender and defender:IsValid()) and defender.Location or Frame.Origin
    local pa = (attacker and attacker:IsValid()) and attacker.Location or Frame.Enemy
    local dx, dy = pa.x - pd.x, pa.y - pd.y
    local len = math.sqrt(dx * dx + dy * dy)
    if len < 0.001 then dx, dy, len = Frame.F.x, Frame.F.y, 1 end
    local fx, fy = dx / len, dy / len
    local rx, ry = -fy, fx                                   -- 적을 바라볼 때 오른쪽
    local s = BattleCam.HitShotPose
    local k = scale or 1.0
    local back = math.max(s.BackMin, math.min(s.BackMax, s.Back + len * s.BackPerDist)) * k
    local function At(side)   -- side: -1 왼쪽, +1 오른쪽
        local off = s.Side * k * side
        return V(pd.x - fx * back + rx * off, pd.y - fy * back + ry * off, pd.z + s.Up)
    end
    -- 왼쪽 대각선 뒤가 기본. 그쪽을 다른 아군이 가리고 오른쪽이 더 트였으면 오른쪽
    local pos = At(-1)
    local clearL = Clearance(pos, defender, pd)
    if clearL < s.BlockRadius then
        local alt = At(1)
        if Clearance(alt, defender, pd) > clearL then pos = alt end
    end
    local look = Lerp(V(pd.x, pd.y, pd.z + s.LookUpHero), V(pa.x, pa.y, pa.z + s.LookUpEnemy), s.EnemyBlend)
    return pos, look
end

function BattleCam.ImpactShot(attacker, target, seconds)
    if not Frame then return end
    if BattleCam.TwoShotHold then return end   -- 2인샷 유지: 판정 펀치(jrpg_fx)가 이미 타격을 준다
    seconds = seconds or 0.70
    local pa = (attacker and attacker:IsValid()) and attacker.Location or Frame.Origin
    local pb = (target and target:IsValid()) and target.Location or Frame.Enemy
    local mid = Lerp(pa, pb, 0.5)
    local dist = Dist2D(pa, pb)

    if not Evo.Has("3D") then
        View.SetFocus(mid, Frame.Yaw, math.max(7.5, dist + 4.5))
        local my = MoveToken
        StartCoroutine(function()
            local t = 0
            while t < seconds do
                t = t + GetDeltaTime()
                wait_frame()
            end
            if Frame and MoveToken == my then
                View.SetFocus(Frame.Center, Frame.Yaw, Frame.Width)
            end
        end)
        return
    end

    local side = math.max(3.2, math.min(6.2, dist * 0.72 + 1.8))
    local pos = ToWorld(mid, -side * 0.42, side * 0.92, 1.65)
    local look = V(mid.x, mid.y, mid.z + 1.05)
    PlayImpactPose(pos, look, seconds)
end

-- 맞는 아군 뒤에서 그 아군과 때리는 적을 함께 본다 (3D). 2D는 둘 사이로 탑뷰 확대
function BattleCam.HitShot(defender, attacker, seconds)
    if not Frame or BattleCam.WideActive then return end
    if BattleCam.TwoShotHold then
        local p = BattleCam.HoldPunch.Hit
        BattleCam.Punch(p[1], p[2], p[3], p[4])
        return
    end   -- 전체 공격 중엔 넓은 샷 유지
    if not Evo.Has("3D") then BattleCam.ImpactShot(attacker, defender, seconds) return end
    local pos, look = BehindPose(defender, attacker)
    if pos then PlayImpactPose(pos, look, seconds or 0.70) end
end

-- (내부) 타격 컷: pos/look로 빠르게 옮겼다가 seconds 뒤 직전 샷으로 돌아온다
PlayImpactPose = function(pos, look, seconds)
    -- 연속 타격이면 첫 타격 직전 샷을 그대로 돌아갈 자리로 둔다
    local restore = ImpactRestore or ((GoalPos or LastPos) and { GoalPos or LastPos, GoalLook or LastLook }) or nil
    MoveTo(pos, look, BattleCam.ImpactBlendTime)
    ImpactRestore = restore
    local my = MoveToken
    StartCoroutine(function()
        local t = 0
        while t < seconds do
            t = t + GetDeltaTime()
            wait_frame()
        end
        -- 그 사이 다른 샷(턴 전환·방어 컷 등)이 잡혔으면 돌아가지 않는다
        if Frame and MoveToken == my and ImpactRestore then
            local r = ImpactRestore
            MoveTo(r[1], r[2], BattleCam.ImpactBlendTime * 2.0)
        end
    end)
end

function BattleCam.FocusOn(actor, attacker)
    if not Frame then return end
    if not (actor and actor:IsValid()) then BattleCam.Shot("EnemyTurn") return end
    local p = actor.Location
    -- 공격받을 아군 뒤에서 그 아군과 공격하는 적이 함께 보이게 (attacker가 없으면 적 무리 중심)
    local pos, look = BehindPose(actor, attacker)
    MoveTo(pos, look, BattleCam.FocusTime)
    if not Evo.Has("3D") then
        local c = Lerp(Frame.Center, p, 0.25)
        View.SetFocus(c, Frame.Yaw, math.max(8.5, Frame.Width * 0.90))
    end
end

-- 쳐내기(PARRY)·회피(DODGE) 성공 시 전용 동적 카메라 리액션
function BattleCam.DefenseShot(kind, defender, attacker)
    if not Frame or BattleCam.WideActive then return end   -- 전체 공격 중엔 넓은 샷 유지
    local pd = (defender and defender:IsValid()) and defender.Location or Frame.Origin
    local pa = (attacker and attacker:IsValid()) and attacker.Location or Frame.Enemy
    local mid = Lerp(pd, pa, 0.42)

    if not Evo.Has("3D") then
        local w = (kind == "PARRY") and 6.8 or 8.2
        View.SetFocus(kind == "PARRY" and mid or pd, Frame.Yaw, w)
        return
    end

    -- 쳐내기(PARRY): 방어자와 적이 화면에 크게 걸리는 2인 근접 샷 (참고 10~11)
    if kind == "PARRY" then
        BattleCam.CloseTwoShot(defender, attacker, { dist = 2.25, side = -1.02, up = 1.32, blend = BattleCam.ParryBlendTime })
        return
    end
    -- 회피(DODGE): 2인샷 유지 중이면 구도는 그대로 두고 살짝 물러나는 펀치만, 아니면 방어자 뒤 대각선 샷
    if BattleCam.TwoShotHold then
        local p = BattleCam.HoldPunch.Dodge
        BattleCam.Punch(p[1], p[2], p[3], p[4])
        return
    end
    local pos, look = BehindPose(defender, attacker, BattleCam.DefenseShotScale[kind] or 1.0)
    MoveTo(pos, look, BattleCam.DodgeBlendTime)
end

-- 적 전체 공격: 파티 옆 대각선 뒤 높은 곳으로 크게 물러나 아군 전원 + 공격하는 적 + 광역 이펙트가 한 화면에 들어오게.
-- 거리는 아군 중심~적 중심 거리에 비례 (Back = Base + 거리 × PerDist, 최대 Max)
BattleCam.WideShotPose = {
    Base = 6.0, PerDist = 0.55, Max = 13.0,
    BackRatio = 0.80, SideRatio = 0.62, UpRatio = 0.42, UpMin = 3.2,
    LookAt = 0.45, LookUp = 1.1,   -- 시선: 아군 중심 → 적 중심 45% 지점, 높이 1.1m
}
BattleCam.WideBlendTime = 0.55
BattleCam.WideActive = false   -- true면 피격·방어 컷이 확대하지 않고 넓은 샷을 유지한다

function BattleCam.WideShot()
    if not Frame then return end
    local s = BattleCam.WideShotPose
    local d = Dist2D(Frame.Origin, Frame.Enemy)
    local dist = math.min(s.Max, s.Base + d * s.PerDist)
    local pos = ToWorld(Frame.Origin, -dist * s.BackRatio, dist * s.SideRatio, math.max(s.UpMin, dist * s.UpRatio))
    local mid = Lerp(Frame.Origin, Frame.Enemy, s.LookAt)
    MoveTo(pos, V(mid.x, mid.y, mid.z + s.LookUp), BattleCam.WideBlendTime)
    BattleCam.WideActive = true
    if not Evo.Has("3D") then
        View.SetFocus(Frame.Center, Frame.Yaw, Frame.Width * 1.15)
    end
end

-- 근접 접근 샷(참고 5, 7): 원거리에서 돌진하는 아군과 대상 적을 한눈에 잡는다
function BattleCam.ApproachShot(attacker, target, seconds)
    if not Frame then return end
    local pa = (attacker and attacker:IsValid()) and attacker.Location or Frame.Origin
    local pb = (target and target:IsValid()) and target.Location or Frame.Enemy
    local mid = Lerp(pa, pb, 0.5)
    if not Evo.Has("3D") then
        View.SetFocus(mid, Frame.Yaw, math.max(8.5, Dist2D(pa, pb) + 4.5))
        return
    end
    local d = Dist2D(pa, pb)
    local back = math.max(3.8, math.min(6.4, d * 0.65 + 2.4))
    local pos = ToWorld(pa, -back * 0.72, back * 0.62, 2.25)
    local look = V(mid.x, mid.y, mid.z + 1.15)
    MoveTo(pos, look, seconds or 0.28)
end

-- 근접 2인 대형 클로즈업(참고 6, 9, 10, 11, 12): 앞쪽 인물(actorA)과 맞선 상대(actorB)를 화면에 크게 담는다
function BattleCam.CloseTwoShot(actorA, actorB, opts)
    if not Frame or BattleCam.WideActive then return end
    local pa = (actorA and actorA:IsValid()) and actorA.Location or Frame.Origin
    local pb = (actorB and actorB:IsValid()) and actorB.Location or Frame.Enemy
    if not Evo.Has("3D") then
        local mid = Lerp(pa, pb, 0.5)
        View.SetFocus(mid, Frame.Yaw, math.max(6.8, Dist2D(pa, pb) + 3.8))
        MoveToken = MoveToken + 1   -- 진행 중인 ImpactShot 복귀를 취소
        BattleCam.TwoShotHold = true
        return
    end
    local cfg = BattleCam.TwoShotPose
    local dx, dy = pb.x - pa.x, pb.y - pa.y
    local len = math.sqrt(dx * dx + dy * dy)
    if len < 0.001 then dx, dy, len = Frame.F.x, Frame.F.y, 1 end
    local fx, fy = dx / len, dy / len
    local rx, ry = -fy, fx
    local dist = (opts and opts.dist) or cfg.Dist
    local sideBase = (opts and opts.side) or cfg.Side
    local up = (opts and opts.up) or cfg.Up
    local frac = (opts and opts.targetFrac) or cfg.TargetFrac

    local function PoseAt(sideVal)
        return V(pa.x - fx * dist + rx * sideVal, pa.y - fy * dist + ry * sideVal, pa.z + up)
    end
    local pos = PoseAt(sideBase)
    -- 다른 아군이 시선을 가리면 반대편 대각선으로 자동 전환
    local clearA = Clearance(pos, actorA, pa)
    if clearA < BattleCam.HitShotPose.BlockRadius then
        local alt = PoseAt(-sideBase)
        if Clearance(alt, actorA, pa) > clearA then pos = alt end
    end
    local lookA = V(pa.x, pa.y, pa.z + ((opts and opts.lookUpA) or cfg.LookUpA))
    local lookB = V(pb.x, pb.y, pb.z + ((opts and opts.lookUpB) or cfg.LookUpB))
    local look = Lerp(lookA, lookB, frac)
    MoveTo(pos, look, (opts and opts.blend) or cfg.Blend)
    BattleCam.TwoShotHold = true
end

-- P0 #4 / #18: 막타 피니시 시네마틱 로우앵글 샷 (영상 01:58: 바닥 가까이서 공격자+적을 가파르게 올려다봄)
BattleCam.FinisherPose = {
    Dist = 4.2, Side = -1.2, Up = 0.25, LookUp = 2.8, TargetLerp = 0.35, Blend = 0.22,
}

function BattleCam.FinisherShot(attacker, target)
    if not Frame then return end
    BattleCam.TwoShotHold = false
    BattleCam.WideActive = false
    local pa = (attacker and attacker:IsValid()) and attacker.Location or Frame.Origin
    local pb = (target and target:IsValid()) and target.Location or Frame.Enemy
    local cfg = BattleCam.FinisherPose
    local anchor = Lerp(pa, pb, cfg.TargetLerp or 0.35)
    if not Evo.Has("3D") then
        View.SetFocus(anchor, Frame.Yaw, math.max(6.5, Dist2D(pa, pb) + 3.0))
        return
    end
    local dx, dy = pb.x - pa.x, pb.y - pa.y
    local len = math.sqrt(dx * dx + dy * dy)
    if len < 0.001 then dx, dy, len = Frame.F.x, Frame.F.y, 1 end
    local fx, fy = dx / len, dy / len
    local rx, ry = -fy, fx
    -- 경사 지형(9단계)에서도 바닥 아래로 파고들지 않도록 공격자/적 발높이 중 높은 쪽 + Up 이상 유지
    local camZ = math.max(pa.z + cfg.Up, pb.z + cfg.Up, anchor.z + cfg.Up)
    local pos = V(anchor.x - fx * cfg.Dist + rx * cfg.Side, anchor.y - fy * cfg.Dist + ry * cfg.Side, camZ)
    local look = V(anchor.x, anchor.y, anchor.z + cfg.LookUp)
    MoveTo(pos, look, cfg.Blend)
end

function BattleCam.CloseUp(a, b, seconds)
    BattleCam.ImpactShot(a, b, seconds)
end

function BattleCam.Exit()
    BattleCam.WideActive = false
    BattleCam.TwoShotHold = false
    MoveToken = MoveToken + 1
    BreatheToken = BreatheToken + 1
    PunchToken = PunchToken + 1
    PunchAlpha = 0.0
    IsMoving = false
    Frame = nil
    ActiveActor = nil
    View.SetFocus(nil, nil, View.DefaultWidth)
end

-- 승리: 아군 앞(적 쪽)에서 돌아서 파티 전원이 한 화면에 들어오게 본다.
-- 거리 = 파티 좌우 폭(+양쪽 Margin)이 가로 화각 HalfFovDeg 안에 들어오는 거리, [Dist, DistMax].
-- 적보다 멀리 나가면(쓰러진 적 너머) 넘어간 만큼 OverEnemyLift 비율로 높여 내려다본다
BattleCam.VictoryShotPose = {
    Dist = 5.0, DistMax = 11.0, Margin = 1.4, HalfFovDeg = 26.0,
    Up = 1.75, LookUp = 1.0, OverEnemyLift = 0.35,
}
BattleCam.VictoryBlendTime = 0.9

function BattleCam.VictoryShot(heroes)
    if not Frame then return end
    local list = {}
    for _, a in ipairs(heroes or Frame.Allies or {}) do
        if a and a:IsValid() then table.insert(list, a) end
    end
    local c = Average(list) or Frame.Origin

    local minR, maxR = 0, 0
    local _, rc = ToFrame(c)
    for _, a in ipairs(list) do
        local _, r = ToFrame(a.Location)
        minR, maxR = math.min(minR, r - rc), math.max(maxR, r - rc)
    end
    local width = maxR - minR

    local p = BattleCam.VictoryShotPose
    local fit = (width * 0.5 + p.Margin) / math.tan(math.rad(p.HalfFovDeg))
    local dist = math.max(p.Dist, math.min(p.DistMax, fit))
    local over = math.max(0, dist - Dist2D(c, Frame.Enemy) * 0.8)
    local pos = ToWorld(c, dist, 0, p.Up + over * p.OverEnemyLift)
    local look = V(c.x, c.y, c.z + p.LookUp)
    MoveTo(pos, look, BattleCam.VictoryBlendTime)   -- 진행 중인 타격 컷·복귀도 이걸로 끊긴다

    if not Evo.Has("3D") then                         -- 2D 탑뷰: 파티 쪽으로 확대
        View.SetFocus(c, Frame.Yaw, math.max(7.0, width + 5.0))
    end
end

function BattleCam.GetFrame() return Frame end

return BattleCam
