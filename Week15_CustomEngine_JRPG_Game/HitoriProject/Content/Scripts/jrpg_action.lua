-- ============================================================================
-- jrpg_action.lua — 동작 재생 요청 (담당: B, 약속 9)
-- ============================================================================
-- 사용:  local Action = require("jrpg_action")
--
--   Action.PlayAction(actor, "Attack", { Target = enemy })   대상 쪽으로 튀어나갔다 복귀
--   Action.PlayAction(actor, "Hit")                          흔들림 + 하얗게 깜빡임
--   Action.PlayAction(actor, "Dodge", { Dir = "Left" })      로컬 Y로 1m 미끄러짐. Dir = Left / Right
--   Action.PlayAction(actor, "Jump")                         Z +1m 로 올라가 머문다
--   Action.PlayAction(actor, "Crouch")                       Z 스케일 절반으로 눌려 머문다
--   Action.PlayAction(actor, "Recenter")                     회피·점프·숙이기에서 중앙으로 복귀 (0.2초)
--   Action.PlayAction(actor, "Death")                        뒤로 넘어지며 회색
--   Action.PlayAction(actor, "Revive")                       쓰러짐에서 일어남
--   돌려주는 값: 트윈이면 끝날 때까지 걸리는 초. 애니메이션 상태 머신이면 nil (길이는 애니마다 다름)
--
--   옵션: Target(액터, Attack 방향), Distance(m), Dir(Dodge), On(지속형 끄기 = false), OnDone(fn, 트윈 끝)
--
-- 진화 단계에 따라 표현을 고른다 (기획 3.3). 부르는 쪽은 단계를 신경 쓰지 않는다.
--   애니메이션 기능 전 (또는 액터에 AnimGraph 없음): 트윈 (위치·스케일·회전)
--   애니메이션 기능 후: jrpg_battle_actor.lua 상태 머신의 bool을 켠다 (SetBattleAnim과 같은 방식)
--   회피·점프·복귀의 "자리 이동"은 두 모드 모두 트윈으로 한다 (격자 칸 위치가 판정 기준이라서. 5.6)
--
-- 프로토타입 전용 동작(Skill, Shoot, Support, Cast, Guard, Run, Land, Victory)도 이름 그대로 받는다.
--   애니메이션 모드: 해당 bool. 트윈 모드: Skill/Shoot/Support → Attack 트윈, 나머지는 아무것도 안 함
--   지속형(Cast, Guard, Run, Victory)은 opts.On = false 로 끈다.
--
-- 규칙: 캐릭터 액터의 기준점(루트)은 발바닥. 숙이기 스케일이 발을 기준으로 눌린다.
--   좌표는 Z-up, m, 로컬 X 전방, Y 오른쪽 (약속 8).
--   "쉼 자세"(Home)는 액터가 중앙에 있을 때 동작이 시작되는 순간의 위치·회전·크기다.
--   액터를 다른 자리로 옮겼으면(교대 등) 옮긴 뒤 Action.SetHome(actor)를 불러도 된다.
-- ============================================================================

local Evo = require("jrpg_evolution")
local Look = require("jrpg_evo_look")

local Action = {}

-- 수치 (기획 5.6, B 계획 9번)
Action.DodgeDistance  = 1.0    -- 좌우 회피 칸 간격 (m)
Action.DodgeTime      = 0.15   -- 회피 이동 시간
Action.RecenterTime   = 0.2    -- 중앙 복귀 시간
Action.JumpHeight     = 1.0    -- 점프 높이 (m)
Action.CrouchScale    = 0.5    -- 숙이기 = 키의 절반
Action.LungeDistance  = 1.5    -- 공격 때 튀어나가는 최대 거리 (m)
Action.LungeStop      = 1.0    -- 대상 앞에서 멈출 거리 (m)
Action.LungeOut       = 0.12
Action.LungeHold      = 0.06
Action.LungeBack      = 0.2
Action.HitTime        = 0.3
Action.HitShake       = 0.08   -- 흔들림 폭 (m)
Action.HitKnock       = 0.24   -- 피격 넉백: 맞은 쪽이 뒤(자기 전방 반대)로 밀려나는 거리 (m)
Action.HitKnockOut    = 0.06   -- 넉백 정점까지 시간 (나머지 HitTime 동안 제자리로)
Action.DodgeLean      = 12     -- 좌우 회피 때 이동 방향으로 기우는 각도 (도). 반대로 기울면 부호를 바꾼다
Action.DodgeLeanRest  = 0.35   -- 회피 자리에 머무는 동안 남는 기울기 비율
Action.CrouchLean     = 10     -- 숙이기 때 앞으로 숙이는 각도 (도, pitch +)
Action.JumpStretch    = 1.12   -- 점프 도약 순간 세로로 늘어나는 배율
Action.LandSquash     = 0.86   -- 점프에서 내려올 때 눌리는 배율
Action.BlinkPeriod    = 0.06   -- 깜빡임 반 주기 (초)
Action.BlinkBright    = 2.5    -- 깜빡일 때 색 배율 (하얗게. 빨강은 위험 칸 전용이라 안 씀)
Action.DeathTime      = 0.45
Action.DeathPitch     = -80    -- 넘어지는 각도 (도). 음수 = 뒤로 (에디터 확인)

-- 애니메이션 모드: 동작 이름 → 상태 머신 bool
--   Once = 한 번 재생 (상태의 OnExit가 bool을 끈다), Hold = 켜 둔 동안 유지
local AnimBool = {
    Attack  = { Bool = "DoAttack",   Once = true },
    Skill   = { Bool = "DoSkill",    Once = true },
    Shoot   = { Bool = "DoShoot",    Once = true },
    Support = { Bool = "DoSupport",  Once = true },
    Hit     = { Bool = "DoHit",      Once = true },
    Dodge   = { Bool = "DoEvade",    Once = true },
    Parry   = { Bool = "DoParry",    Once = true },
    Land    = { Bool = "DoLand",     Once = true },
    Jump    = { Bool = "IsJumping" },
    Crouch  = { Bool = "IsCrouching" },
    Death   = { Bool = "IsDead" },
    Cast    = { Bool = "IsCasting" },
    Guard   = { Bool = "IsGuarding" },
    Run     = { Bool = "IsRunning" },
    Victory = { Bool = "IsVictory" },
}

-- ── 액터별 상태 ─────────────────────────────────────────────────────────
-- 위치 = Home + Slide(회피·점프) + Lunge(공격) + Shake(피격 흔들림·넉백)
-- 크기 = Home 크기 × (1, 1, SquashZ),  회전 = Home 회전 + Tilt(넘어짐 pitch) + Lean(숙이기 pitch) + Roll(회피 기울기)

local States = {}   -- 액터 UUID → 상태 (모듈은 월드마다 새로 읽히므로 레벨이 바뀌면 비워진다)
local Zero = FVector(0, 0, 0)

local function GetState(actor)
    local key = actor.UUID
    local s = States[key]
    if not s or not s.Actor:IsValid() then
        s = { Actor = actor, Token = {}, Slide = Zero, Lunge = Zero, Shake = Zero, SquashZ = 1, Tilt = 0, Lean = 0, Roll = 0 }
        States[key] = s
    end
    return s
end

local function IsResting(s)
    return s.Slide == Zero and s.Lunge == Zero and s.Shake == Zero and s.SquashZ == 1 and s.Tilt == 0
        and s.Lean == 0 and s.Roll == 0
end

local function CaptureHome(s)
    local a = s.Actor
    s.HomeLoc, s.HomeRot, s.HomeScale = a.Location, a.Rotation, a.Scale
end

function Action.SetHome(actor)
    local s = GetState(actor)
    CaptureHome(s)
    s.Slide, s.Lunge, s.Shake, s.SquashZ, s.Tilt, s.Lean, s.Roll = Zero, Zero, Zero, 1, 0, 0, 0
end

local function Apply(s)
    local a = s.Actor
    if not a:IsValid() then return end
    a.Location = s.HomeLoc + s.Slide + s.Lunge + s.Shake
    local hs = s.HomeScale
    a.Scale = FVector(hs.x, hs.y, hs.z * s.SquashZ)
    local hr = s.HomeRot
    a.Rotation = FRotator(hr.pitch + s.Tilt + s.Lean, hr.yaw, hr.roll + s.Roll)
end

-- 쉼 자세 기준 로컬 축 (yaw만 본다. Z-up, X 전방, Y 오른쪽)
local function Axes(s)
    local yaw = math.rad(s.HomeRot.yaw)
    local c, n = math.cos(yaw), math.sin(yaw)
    return FVector(c, n, 0), FVector(-n, c, 0)
end

-- 숫자·FVector 둘 다 된다. t >= 1이면 정확히 b (쉼 자세 판정이 == 비교라서)
local function Lerp(a, b, t)
    if t >= 1 then return b end
    return a + (b - a) * t
end
local function EaseOut(t) return 1 - (1 - t) * (1 - t) end
local function EaseInOut(t) return t < 0.5 and 2 * t * t or 1 - (-2 * t + 2) ^ 2 / 2 end

-- 채널마다 트윈은 하나만 돈다. 같은 채널에 새 트윈을 걸면 이전 것은 다음 프레임에 멈춘다
local function Tween(s, channel, duration, step, onDone)
    s.Token[channel] = (s.Token[channel] or 0) + 1
    local my = s.Token[channel]
    StartCoroutine(function()
        local t = 0
        while true do
            if s.Token[channel] ~= my or not s.Actor:IsValid() then return end
            t = t + GetDeltaTime()
            local a = duration > 0 and math.min(t / duration, 1) or 1
            step(a)
            Apply(s)
            if a >= 1 then break end
            wait_frame()
        end
        if onDone then onDone() end
    end)
    return duration
end

-- 현재 값에서 목표 값으로 (Slide 같은 FVector, Tilt 같은 숫자 모두)
local function TweenField(s, channel, field, target, duration, ease, onDone)
    local from = s[field]
    return Tween(s, channel, duration, function(a)
        s[field] = Lerp(from, target, a >= 1 and 1 or ease(a))
    end, onDone)
end

-- ── 트윈 동작 ───────────────────────────────────────────────────────────

local Tweens = {}

function Tweens.Attack(s, opts)
    local fwd = Axes(s)
    local dist = opts.Distance or Action.LungeDistance
    local target = opts.Target
    if target and target:IsValid() then
        local to = target.Location - s.HomeLoc
        to = FVector(to.x, to.y, 0)
        local len = to:Length()
        if len > 0.001 then
            fwd = to / len
            dist = math.max(0, math.min(dist, len - Action.LungeStop))
        end
    end
    local peak = fwd * dist
    local out, hold, back = Action.LungeOut, Action.LungeHold, Action.LungeBack
    local total = out + hold + back
    return Tween(s, "Lunge", total, function(a)
        local t = a * total
        if t < out then s.Lunge = peak * EaseOut(t / out)
        elseif t < out + hold then s.Lunge = peak
        else s.Lunge = peak * (1 - EaseInOut((t - out - hold) / back)) end
        if a >= 1 then s.Lunge = Zero end
    end, opts.OnDone)
end
Tweens.Skill, Tweens.Shoot, Tweens.Support = Tweens.Attack, Tweens.Attack, Tweens.Attack

-- 피격 하얀 깜빡임 (피격 클립이 있어도 같이 튼다: 맞은 순간이 한눈에 보이게)
local function HitBlink(s)
    local actor = s.Actor
    Tween(s, "Blink", Action.HitTime, function(a)
        local on = a < 1 and math.floor(a * Action.HitTime / Action.BlinkPeriod) % 2 == 0
        local k = on and Action.BlinkBright or 1
        if k ~= s.BlinkK then s.BlinkK = k; Look.SetTint(actor, k, k, k) end
    end)
end

-- 깜빡임 + 좌우 흔들림 + 뒤로 밀려났다 돌아오는 넉백 (피격 클립이 없는 적, 애니메이션 단계 전)
function Tweens.Hit(s, opts)
    local fwd, right = Axes(s)
    local amp = Action.HitShake
    local knock = opts.Knock or Action.HitKnock
    local total, out = Action.HitTime, Action.HitKnockOut
    HitBlink(s)
    return Tween(s, "Shake", total, function(a)
        local t = a * total
        local k = (t < out) and EaseOut(t / out) or (1 - EaseInOut((t - out) / (total - out)))
        s.Shake = right * (math.sin(a * math.pi * 8) * amp * (1 - a)) - fwd * (knock * k)
        if a >= 1 then s.Shake = Zero end
    end, opts.OnDone)
end

local function SlideTo(s, offset, duration, opts)
    return TweenField(s, "Slide", "Slide", offset, duration, EaseOut, opts.OnDone)
end

-- 회피 기울기: 빠르게 이동 방향으로 기울었다가, 그 자리에 머무는 동안 조금만 남긴다
local function LeanPulse(s, field, peak, rest)
    local from = s[field]
    local inT = Action.DodgeTime * 0.6
    local total = inT + 0.22
    Tween(s, field, total, function(a)
        local t = a * total
        if t < inT then s[field] = Lerp(from, peak, EaseOut(t / inT))
        else s[field] = Lerp(peak, rest, a >= 1 and 1 or EaseInOut((t - inT) / (total - inT))) end
    end)
end

function Tweens.Dodge(s, opts)
    local _, right = Axes(s)
    local dir = opts.Dir or "Left"
    if dir == "Up" then return Tweens.Jump(s, opts) end
    if dir == "Down" then return Tweens.Crouch(s, opts) end
    local sign = (dir == "Right") and 1 or -1
    LeanPulse(s, "Roll", sign * Action.DodgeLean, sign * Action.DodgeLean * Action.DodgeLeanRest)
    return SlideTo(s, right * (sign * Action.DodgeDistance), Action.DodgeTime, opts)
end

function Tweens.Jump(s, opts)
    -- 도약 순간 세로로 늘었다가 공중에서 원래 크기로
    local total = Action.DodgeTime + 0.12
    Tween(s, "Squash", total, function(a)
        s.SquashZ = (a >= 1) and 1 or (1 + (Action.JumpStretch - 1) * math.sin(a * math.pi))
    end)
    return SlideTo(s, FVector(0, 0, Action.JumpHeight), Action.DodgeTime, opts)
end

function Tweens.Crouch(s, opts)
    local from = s.SquashZ
    TweenField(s, "Lean", "Lean", Action.CrouchLean, Action.DodgeTime, EaseOut)
    return Tween(s, "Squash", Action.DodgeTime, function(a)
        s.SquashZ = Lerp(from, Action.CrouchScale, a >= 1 and 1 or EaseOut(a))
    end, opts.OnDone)
end

function Tweens.Recenter(s, opts)
    local from = s.SquashZ
    local wasAir = s.Slide.z > 0.05
    if wasAir then
        -- 점프에서 내려오면 착지 순간 살짝 눌렸다가 펴진다
        Tween(s, "Squash", Action.RecenterTime + 0.12, function(a)
            local land = Action.RecenterTime / (Action.RecenterTime + 0.12)
            if a < land then s.SquashZ = Lerp(from, 1, EaseInOut(a / land))
            else s.SquashZ = (a >= 1) and 1 or (1 - (1 - Action.LandSquash) * math.sin((a - land) / (1 - land) * math.pi)) end
        end)
    else
        Tween(s, "Squash", Action.RecenterTime, function(a)
            s.SquashZ = Lerp(from, 1, a >= 1 and 1 or EaseInOut(a))
        end)
    end
    TweenField(s, "Roll", "Roll", 0, Action.RecenterTime, EaseInOut)
    TweenField(s, "Lean", "Lean", 0, Action.RecenterTime, EaseInOut)
    return TweenField(s, "Slide", "Slide", Zero, Action.RecenterTime, EaseInOut, opts.OnDone)
end

function Tweens.Death(s, opts)
    local from = s.Tilt
    Look.SetGray(s.Actor, true)
    return Tween(s, "Tilt", Action.DeathTime, function(a)
        local e = a * a   -- 점점 빨라지며 넘어진다
        s.Tilt = Lerp(from, Action.DeathPitch, a >= 1 and 1 or e)
    end, opts.OnDone)
end

function Tweens.Revive(s, opts)
    Look.SetGray(s.Actor, false)
    return TweenField(s, "Tilt", "Tilt", 0, Action.RecenterTime, EaseInOut, opts.OnDone)
end

-- B5: 적 사망 가라앉기 트윈 (Slide 채널 Z 오프셋으로 처리해 Apply()와 위치 충돌 방지)
function Tweens.Sink(s, opts)
    local depth = (opts and opts.Depth) or 0.30
    local dur = (opts and opts.Duration) or 0.50
    return TweenField(s, "Slide", "Slide", FVector(0, 0, -depth), dur, EaseInOut, opts and opts.OnDone)
end

Tweens.Parry = Tweens.Attack

-- ── 애니메이션 모드 ─────────────────────────────────────────────────────

local RangedFloatActors = {}
function Action.SetRangedFloat(actor, on)
    if not (actor and actor:IsValid()) then return end
    RangedFloatActors[actor.UUID] = on and true or nil
end

-- 부유 원거리 보스(예: 최종 보스)용 리프트-슬램 캐스팅 모션: 위로 살짝 들었다가 내리면서 공격
function Tweens.FloatCast(s, opts)
    local lift = FVector(0, 0, 0.85)
    local drop = FVector(0, 0, -0.18)
    TweenField(s, "Lunge", "Lunge", lift, 0.22, EaseOut, function()
        StartCoroutine(function()
            local t = 0
            while t < 0.06 do t = t + GetDeltaTime(); wait_frame() end
            if not s.Actor:IsValid() then return end
            TweenField(s, "Lunge", "Lunge", drop, 0.14, EaseInOut, function()
                TweenField(s, "Lunge", "Lunge", Zero, 0.18, EaseOut, opts and opts.OnDone)
            end)
        end)
    end)
    return 0.60
end

-- 소멸 연출(DissolveFx)이 숨기거나 멈춘 컴포넌트만 되돌린다.
-- 진화 단계가 정한 표시·T포즈 멈춤(jrpg_evo_anim, jrpg_evo_hero/enemy)은 건드리지 않는다
local function RestoreDissolve(s)
    local d = s.Dissolved
    if not d then return end
    s.Dissolved = nil
    if not s.Actor:IsValid() then return end
    for _, cname in ipairs(d.Paused) do
        local c = s.Actor:GetComponent(cname)
        if c and c:IsValid() then c.AnimationPaused = false end
    end
    for _, cname in ipairs(d.Hidden) do
        local c = s.Actor:GetComponent(cname)
        if c and c:IsValid() then c.Visible = true end
    end
end

local function PlayAnim(s, graph, action, opts)
    local on = opts.On ~= false
    if action == "Sink" then
        return Tweens.Sink(s, opts)
    end
    if action == "Recenter" then
        graph:SetBool("IsJumping", false)
        graph:SetBool("IsCrouching", false)
        Tweens.Recenter(s, opts)
        return nil
    end
    if action == "Revive" then
        graph:SetBool("IsDead", false)
        Look.SetGray(s.Actor, false)
        Look.SetTint(s.Actor, 1, 1, 1)
        s.SquashZ, s.Tilt, s.Lean, s.Roll = 1, 0, 0, 0
        RestoreDissolve(s)
        Apply(s)
        return nil
    end
    local entry = AnimBool[action]
    graph:SetBool(entry.Bool, entry.Once and true or on)
    -- 부유 원거리 보스는 근접 돌진 대신 위로 들었다가 내리는 캐스팅 모션
    if (action == "Attack" or action == "Skill") and RangedFloatActors[s.Actor.UUID] then
        Tweens.FloatCast(s, opts)
    -- 공격 클립이 없는 적(예: Idle만 있거나 Static인 잡몹)은 몸통박치기 트윈으로 대체한다
    elseif (action == "Attack" or action == "Skill") and not graph:GetBool("AnimSet_HasAttack", true) then
        Tweens.Attack(s, opts)
    end
    -- 피격: 클립이 있으면 깜빡임만 더하고, 없는 적(12종 중 11종)은 깜빡임 + 흔들림 + 넉백 트윈으로 맞은 티를 낸다
    if action == "Hit" then
        if graph:GetBool("AnimSet_HasHit", true) then
            HitBlink(s)
        else
            graph:SetBool("DoHit", false)   -- 받을 상태가 없어 켜진 채 남지 않게
            Tweens.Hit(s, opts)
        end
    end
    -- 쓰러짐 클립이 없는 적: 보스(DissolveFx > 0)는 즉시 동작 정지 → 파티클 폭발 + 0.45초 내 완전 소멸
    if action == "Death" and not graph:GetBool("AnimSet_HasDeath", true) then
        local dissolve = math.floor(graph:GetFloat("AnimSet_DissolveFx", 0) + 0.5)
        if dissolve > 0 then
            graph:SetBool("DoAttack", false)
            graph:SetBool("DoSkill", false)
            s.Dissolved = s.Dissolved or { Paused = {}, Hidden = {} }
            for _, cname in ipairs(s.Actor:GetComponentNames()) do
                local c = s.Actor:GetComponent(cname)
                if c and c:IsValid() and c.IsSkeletal and c:IsSkeletal() and not c.AnimationPaused then
                    c.AnimationPaused = true
                    table.insert(s.Dissolved.Paused, cname)
                end
            end
            local okVfx, VFX = pcall(require, "jrpg_evo_vfx")
            if okVfx and VFX and VFX.Play then
                if dissolve == 2 then
                    pcall(VFX.Play, "IceBossDeath", s.Actor, { scale = 1.45, force = true })
                elseif dissolve == 3 then
                    pcall(VFX.Play, "EnemyDeath", s.Actor, { scale = 2.4, force = true })
                    pcall(VFX.Play, "FireMagic", s.Actor, { scale = 2.3, force = true })
                else
                    pcall(VFX.Play, "EnemyDeath", s.Actor, { scale = 2.4, force = true })
                end
            end
            Look.SetTint(s.Actor, 2.4, 2.4, 2.6)
            Look.SetGray(s.Actor, true)
            TweenField(s, "SquashZ", "SquashZ", 0.001, 0.42, EaseInOut, function()
                if s.Actor:IsValid() then
                    Look.SetTint(s.Actor, 1, 1, 1)
                    for _, cname in ipairs(s.Actor:GetComponentNames()) do
                        local c = s.Actor:GetComponent(cname)
                        if c and c:IsValid() and c.Visible and ( (c.IsSkeletal and c:IsSkeletal()) or cname == "EvoEnemyModel" ) then
                            c.Visible = false
                            if s.Dissolved then table.insert(s.Dissolved.Hidden, cname) end
                        end
                    end
                end
                if opts.OnDone then opts.OnDone() end
            end)
        else
            Tweens.Death(s, opts)
        end
    end
    -- 자리 이동은 애니메이션이어도 트윈으로 (격자 칸 위치)
    if action == "Dodge" then
        local dir = opts.Dir or "Left"
        if dir == "Up" then
            graph:SetBool("DoEvade", false)
            graph:SetBool("IsJumping", true)
            Tweens.Jump(s, opts)
        elseif dir == "Down" then
            graph:SetBool("DoEvade", false)
            graph:SetBool("IsCrouching", true)
        elseif dir == "Left" then
            graph:SetBool("DoEvade", false)
            graph:SetBool("DoEvadeLeft", true)
            Tweens.Dodge(s, opts)
        elseif dir == "Right" then
            graph:SetBool("DoEvade", false)
            graph:SetBool("DoEvadeRight", true)
            Tweens.Dodge(s, opts)
        else
            Tweens.Dodge(s, opts)
        end
    elseif action == "Jump" then
        Tweens.Jump(s, opts)
    end
    return nil
end

-- ── 공개 함수 ───────────────────────────────────────────────────────────

local Known = { Recenter = true, Revive = true, Sink = true }
for name in pairs(AnimBool) do Known[name] = true end

function Action.UsesAnimation(actor)
    return Evo.HasFor(actor, "Animation") and actor:GetAnimGraph() ~= nil
end

function Action.PlayAction(actor, action, opts)
    if not Known[action] then error("PlayAction: unknown action '" .. tostring(action) .. "'", 2) end
    if not (actor and actor:IsValid()) then return nil end
    opts = opts or {}
    local s = GetState(actor)
    if not s.HomeLoc or IsResting(s) then CaptureHome(s) end

    if Action.UsesAnimation(actor) then
        return PlayAnim(s, actor:GetAnimGraph(), action, opts)
    end
    if (action == "Attack" or action == "Skill") and RangedFloatActors[actor.UUID] then
        return Tweens.FloatCast(s, opts)
    end
    local fn = Tweens[action]
    if not fn then
        if opts.OnDone then opts.OnDone() end
        return 0
    end
    return fn(s, opts)
end

-- 진행 중인 트윈을 멈추고 쉼 자세로 즉시 되돌린다 (전투 종료, 씬 정리)
function Action.Reset(actor)
    if not (actor and actor:IsValid()) then return end
    local s = GetState(actor)
    for k, v in pairs(s.Token) do s.Token[k] = v + 1 end
    local g = actor:GetAnimGraph()
    local dissolvedDead = g and g:GetBool("IsDead", false) and (g:GetFloat("AnimSet_DissolveFx", 0) > 0.5)
    if not dissolvedDead then RestoreDissolve(s) end
    if s.HomeLoc then
        s.Slide, s.Lunge, s.Shake, s.SquashZ, s.Tilt, s.Lean, s.Roll = Zero, Zero, Zero, dissolvedDead and 0.001 or 1, 0, 0, 0
        Apply(s)
    end
    s.BlinkK = nil
    Look.SetTint(actor, 1, 1, 1)
    Look.SetGray(actor, false)
end

return Action
