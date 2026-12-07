-- ============================================================================
-- jrpg_evo_turnon.lua — 9종 기능별 켜짐 연출 (담당: B, 기획 12장 / EVO-03)
-- ============================================================================
-- 진화 연출(jrpg_evo_cutscene.lua) 4단계에서 부른다. 각 함수는 ctx를 받는다:
--   ctx.Apply()          기능을 켠다 (Evo.SetStage). 안 부르면 연출이 끝난 뒤 자동으로 켠다
--   ctx.Wait(초)          실제 시간으로 기다린다. Tab으로 넘기면 false
--   ctx.Frame()          한 프레임 기다린다. Tab으로 넘기면 false
--   ctx.Reveal(blend)    씬의 EvoReveal_<기능 Id> 카메라로 넘어간다 (없으면 nil, 지금 화면 그대로)
--   ctx.Flash(alpha, 초)  하얗게 번쩍
--   ctx.OnCleanup(fn)    연출 종료 또는 Tab 스킵 시 반드시 실행할 복구 함수 등록
--
-- 씬 배치 규칙 (C가 스테이지 씬에 둔다. Content/Evo/README.md에도 적음)
--   EvoReveal_<기능 Id>     연출 동안 쓸 카메라 (ACameraActor). 그 기능 때문에 달라지는 곳을 비춘다
--   3D      EvoReveal_3D_Focus (선택): 탑뷰가 처음 내려다볼 점. 없으면 카메라 정면 10m
--   Light   EvoLamp_1, EvoLamp_2 … : 통로를 따라 놓은 램프(광원 포함). 번호 순서로 하나씩 켜진다
--   Shadow  이름 끝 _ShadowOnly : 안 보이는 다리·발판. 그림자만 드리운다
--   Terrain _Flat / _Terrain 바닥 (jrpg_evo_terrain.lua). 지형이 아래에서 솟아오르고 평지가 사라진다
-- ============================================================================

local Evo      = require("jrpg_evolution")
local Look     = require("jrpg_evo_look")
local View     = require("jrpg_evo_view")
local Audio    = require("jrpg_evo_audio")
local Anim     = require("jrpg_evo_anim")
local Particle = require("jrpg_evo_particle")
local Terrain  = require("jrpg_evo_terrain")

local function SafeMod(name)
    local ok, m = pcall(require, name)
    if ok and type(m) == "table" then return m end
    return nil
end

-- D의 진화 리스너(Present.AttachEvolution)가 붙어 있으면 단계가 오를 때 evolve 효과음과
-- 플레이어 evolve VFX를 이미 낸다. 그 리스너는 JRPG 위젯을 만들 때 함께 붙으므로 Notice 위젯으로 판단한다
local function PresentFxAttached()
    local UI = SafeMod("jrpg_ui")
    return UI ~= nil and UI.W ~= nil and UI.W.Notice ~= nil and UI.W.Notice:IsValid()
end

-- 연출이 바꾼 색조를 연출 전 값으로 되돌린다 (피격 깜빡임 등 다른 색조를 1,1,1로 덮지 않게)
local function RememberTint(saved, actor)
    if saved[actor.UUID] == nil then
        local r, g, b = Look.GetTint(actor)
        saved[actor.UUID] = { Actor = actor, r, g, b }
    end
end

local function RestoreTints(saved)
    for _, s in pairs(saved) do
        if s.Actor:IsValid() then Look.SetTint(s.Actor, s[1], s[2], s[3]) end
    end
end

local TurnOn = {}

-- ── 공통 도우미 ─────────────────────────────────────────────────────────

local function Lerp(a, b, t) return a + (b - a) * t end
local function Ease(a) return a < 0.5 and 2 * a * a or 1 - (-2 * a + 2) ^ 2 / 2 end
local function EaseOutBack(t)
    local c1 = 1.70158
    local c3 = c1 + 1
    return 1 + c3 * (t - 1) ^ 3 + c1 * (t - 1) ^ 2
end

-- seconds 동안 매 프레임 fn(0~1). 넘기면 fn(1) 후 false
local function Animate(ctx, seconds, fn)
    local t = 0
    while t < seconds do
        fn(t / seconds)
        if not ctx.Frame() then fn(1) return false end
        t = t + GetDeltaTime()
    end
    fn(1)
    return true
end

local function Components(actor, pred)
    local out = {}
    if not (actor and actor:IsValid()) then return out end
    for _, name in ipairs(actor:GetComponentNames()) do
        local c = actor:GetComponent(name)
        if c and pred(c) then table.insert(out, c) end
    end
    return out
end

local function IsDirectional(c) return c:IsLight() and c.ClassName == "UDirectionalLightComponent" end

-- 레벨의 해 (디렉셔널 라이트가 있는 액터)
local function SunActors()
    local out = {}
    for _, a in ipairs(GetAllActors()) do
        if #Components(a, IsDirectional) > 0 then table.insert(out, a) end
    end
    return out
end

-- EvoLamp_1, EvoLamp_2 … 번호 순
local function Lamps()
    local list = {}
    for _, a in ipairs(GetAllActors()) do
        local n = a.Name:match("^EvoLamp_(%d+)$")
        if n then table.insert(list, { N = tonumber(n), Actor = a }) end
    end
    table.sort(list, function(x, y) return x.N < y.N end)
    return list
end

local function Forward(rot)
    -- 이 엔진은 pitch +가 아래
    local p, y = math.rad(rot.pitch), math.rad(rot.yaw)
    return FVector(math.cos(p) * math.cos(y), math.cos(p) * math.sin(y), -math.sin(p))
end

local function DistSq2D(a, b)
    local dx, dy = a.x - b.x, a.y - b.y
    return dx * dx + dy * dy
end

local function FocusOrigin(cam)
    if cam and cam:IsValid() then return cam.Location end
    local pawn = GetPlayerPawn()
    if pawn and pawn:IsValid() then return pawn.Location end
    return FVector(0, 0, 0)
end

local function HeroActors()
    local list = {}
    local seen = {}
    local names = { "BattleHero_1", "BattleHero_2", "BattleHero_3" }
    for _, n in ipairs(names) do
        local a = GetActorByName(n)
        if a and a:IsValid() and not seen[a.UUID] then
            seen[a.UUID] = true
            table.insert(list, a)
        end
    end
    local pawn = GetPlayerPawn()
    if pawn and pawn:IsValid() and not seen[pawn.UUID] then
        seen[pawn.UUID] = true
        table.insert(list, pawn)
    end
    return list
end

-- ── 1. Texture: 기준점에서 바깥으로 텍스처 물결 스윕 ─────────────────────

TurnOn.TextureSweepTime = 2.2

TurnOn["Texture"] = function(ctx)
    local cam = ctx.Reveal(0.35)
    local origin = FocusOrigin(cam)

    local list = {}
    local maxD = 1.0
    for _, a in ipairs(GetAllActors()) do
        if a:IsValid() then
            local d = math.sqrt(DistSq2D(a.Location, origin))
            if d > maxD then maxD = d end
            table.insert(list, { Actor = a, Dist = d, Lit = false, Flash = 0 })
        end
    end
    table.sort(list, function(x, y) return x.Dist < y.Dist end)

    local saved = {}
    ctx.OnCleanup(function()
        RestoreTints(saved)
        Look.ClearForceTexture()
    end)

    ctx.Flash(0.45, 0.45)
    local ok = Animate(ctx, TurnOn.TextureSweepTime, function(a)
        local front = Ease(math.min(a / 0.78, 1.0)) * (maxD + 1.0)
        for _, item in ipairs(list) do
            if item.Actor:IsValid() then
                if not item.Lit and item.Dist <= front then
                    item.Lit = true
                    item.Flash = 1.0
                    RememberTint(saved, item.Actor)
                    Look.SetForceTexture(item.Actor, true)
                    Look.SetTint(item.Actor, 1.45, 1.45, 1.45)
                elseif item.Lit and item.Flash > 0 then
                    item.Flash = math.max(0, item.Flash - GetDeltaTime() * 3.2)
                    local boost = 1.0 + 0.45 * item.Flash
                    Look.SetTint(item.Actor, boost, boost, boost)
                end
            end
        end
    end)
    if not ok then return end

    RestoreTints(saved)
    saved = {}
    Look.ClearForceTexture()
    ctx.Apply()
    ctx.Wait(0.45)
end

-- ── 2. 3D: 탑뷰에서 기울며 다리·지붕 아래 통로가 드러난다 ────────────────

TurnOn.ThreeDTime = 3.0

TurnOn["3D"] = function(ctx)
    local cam = ctx.Reveal(0)          -- 탑뷰(Mix 1) 상태라 화면은 아직 위에서 본 그대로
    if cam then
        local focus = GetActorByName("EvoReveal_3D_Focus")
        local point = focus and focus.Location or (cam.Location + Forward(cam.Rotation) * 10)
        View.SetFocus(point, nil, View.DefaultWidth)   -- yaw nil = 카메라 방향이 화면 위쪽
    end
    ctx.OnCleanup(function()
        View.BlendTo(View.TargetMix(), 0)
    end)
    ctx.Apply()                                       -- 3D 얻음 (기본 2초 전환이 시작된다)
    View.BlendTo(0, TurnOn.ThreeDTime)                -- 더 천천히: 덮개 → 입구가 드러나는 시간을 준다
    ctx.Wait(TurnOn.ThreeDTime + 0.4)
end

-- ── 3. Audio: 무음 해제 + 사운드 페이드인 + 파동 펄스 ────────────────────

TurnOn.AudioFadeTime = 2.0

TurnOn["Audio"] = function(ctx)
    ctx.Reveal(0.4)
    ctx.OnCleanup(function()
        Audio.FadeTo(1.0, 0)
    end)

    -- 잠시 정적 유지 후 소리가 트인다
    if not ctx.Wait(0.25) then return end
    ctx.Flash(0.65, 0.55)
    ctx.Apply()
    Audio.FadeTo(1.0, TurnOn.AudioFadeTime)

    -- D 리스너가 붙어 있으면 위 Apply에서 이미 evolve가 울렸다 (두 번 겹치면 소리가 커진다)
    if not PresentFxAttached() then
        local FX = SafeMod("jrpg_fx")
        if FX and FX.PlaySfx then pcall(FX.PlaySfx, "evolve") end
    end

    -- 소리가 차오르는 동안 3회 미세 진동으로 파동감 전달
    local pulses = { 0.05, 0.55, 1.15 }
    local fired = {}
    local ok = Animate(ctx, TurnOn.AudioFadeTime, function(a)
        local t = a * TurnOn.AudioFadeTime
        for i, pt in ipairs(pulses) do
            if not fired[i] and t >= pt then
                fired[i] = true
                StartCameraShake(0.28 + i * 0.08)
            end
        end
    end)
    if not ok then return end
    ctx.Wait(0.4)
end

-- ── 4. StaticMesh: 도형 → 실제 모델 교체 + 스케일 팝 ─────────────────────

TurnOn.MeshPopTime = 0.65

TurnOn["StaticMesh"] = function(ctx)
    ctx.Reveal(0.35)

    -- 교체 전 영웅/플레이어 원래 스케일 기록
    local popTargets = {}
    for _, a in ipairs(HeroActors()) do
        table.insert(popTargets, { Actor = a, Scale = a.Scale })
    end
    ctx.OnCleanup(function()
        for _, p in ipairs(popTargets) do
            if p.Actor:IsValid() then p.Actor.Scale = p.Scale end
        end
    end)

    ctx.Flash(0.85, 0.55)
    StartCameraShake(0.45)
    ctx.Apply()   -- _Shape -> _Mesh, 영웅/적 실제 메시 즉시 적용

    local ok = Animate(ctx, TurnOn.MeshPopTime, function(a)
        -- 0.80 -> 1.08 -> 1.0 탄성 팝
        local mult = Lerp(0.80, 1.0, EaseOutBack(a))
        for _, p in ipairs(popTargets) do
            if p.Actor:IsValid() then
                local s = p.Scale
                p.Actor.Scale = FVector(s.x * mult, s.y * mult, s.z * mult)
            end
        end
    end)
    if not ok then return end
    ctx.Wait(1.35)
end

-- ── 5. Animation: T포즈에서 차례로 깨어나는 애니메이션 기상 ───────────────

TurnOn.AnimWakeTime = 1.9

TurnOn["Animation"] = function(ctx)
    local cam = ctx.Reveal(0.35)
    local origin = FocusOrigin(cam)

    local skelActors = {}
    for _, a in ipairs(GetAllActors()) do
        local comps = Components(a, function(c) return c:IsSkeletal() end)
        if #comps > 0 then
            table.insert(skelActors, {
                Actor = a,
                Comps = comps,
                Dist = math.sqrt(DistSq2D(a.Location, origin)),
                Woke = false,
                Flash = 0,
            })
        end
    end
    table.sort(skelActors, function(x, y) return x.Dist < y.Dist end)

    local saved = {}
    ctx.OnCleanup(function()
        RestoreTints(saved)
        Anim.Apply()
    end)

    ctx.Flash(0.5, 0.45)
    local count = #skelActors
    local ok = Animate(ctx, TurnOn.AnimWakeTime, function(a)
        local wave = a * math.max(count, 1)
        for i, item in ipairs(skelActors) do
            if item.Actor:IsValid() then
                if not item.Woke and (count <= 1 or (i - 1) <= wave) then
                    item.Woke = true
                    item.Flash = 1.0
                    RememberTint(saved, item.Actor)
                    for _, c in ipairs(item.Comps) do
                        if c:IsValid() then c.AnimationPaused = false end
                    end
                    Look.SetTint(item.Actor, 1.35, 1.35, 1.35)
                elseif item.Woke and item.Flash > 0 then
                    item.Flash = math.max(0, item.Flash - GetDeltaTime() * 3.0)
                    local boost = 1.0 + 0.35 * item.Flash
                    Look.SetTint(item.Actor, boost, boost, boost)
                end
            end
        end
    end)
    if not ok then return end

    RestoreTints(saved)
    saved = {}
    ctx.Apply()
    ctx.Wait(0.55)
end

-- ── 6. Light: 암전 → Lit + 해가 서서히 → 통로 램프가 하나씩 ─────────────

TurnOn.LightRampTime = 1.6
TurnOn.LampInterval  = 0.25

TurnOn["Light"] = function(ctx)
    ctx.Reveal(0)
    local lights = {}
    ctx.OnCleanup(function()
        for _, l in ipairs(lights) do
            if l.Comp:IsValid() then l.Comp.Intensity = l.Orig end
        end
        StartCameraFade(0.0, 0.0, 0.01, 0, 0, 0, false)
    end)

    StartCameraFade(0.0, 1.0, 0.4, 0, 0, 0, true)     -- 암전 (유지)
    if not ctx.Wait(0.5) then return end

    -- 모든 광원 밝기를 기억하고 0으로
    for _, a in ipairs(GetAllActors()) do
        for _, c in ipairs(Components(a, function(c) return c:IsLight() end)) do
            table.insert(lights, { Comp = c, Orig = c.Intensity, Actor = a })
            c.Intensity = 0
        end
    end
    ctx.Apply()                                       -- Unlit → Lit
    StartCameraFade(1.0, 0.0, 0.3, 0, 0, 0, false)

    local lamps = Lamps()
    local lampOf = {}                                  -- 액터 → 몇 번째 램프인지
    for i, l in ipairs(lamps) do lampOf[l.Actor.Name] = i end
    local total = math.max(TurnOn.LightRampTime, #lamps * TurnOn.LampInterval + 0.4)

    Animate(ctx, total, function(a)
        local t = a * total
        for _, l in ipairs(lights) do
            if l.Comp:IsValid() then
                local idx = lampOf[l.Actor.Name]
                local k
                if idx then
                    k = (t >= (idx - 1) * TurnOn.LampInterval) and 1 or 0   -- 램프: 차례로 탁
                else
                    k = Ease(math.min(t / TurnOn.LightRampTime, 1))       -- 해·그 밖: 서서히
                end
                l.Comp.Intensity = l.Orig * k
            end
        end
    end)
    ctx.Wait(0.6)
end

-- ── 7. Shadow: 해가 돌며 안 보이는 다리의 그림자가 바닥에 나타난다 ───────

TurnOn.ShadowSweepTime = 2.6
TurnOn.ShadowSweepYaw  = 70      -- 해가 이만큼 돌아서 원래 각도에 도착한다

TurnOn["Shadow"] = function(ctx)
    ctx.Reveal(0)
    local suns = {}
    for _, a in ipairs(SunActors()) do
        local r = a.Rotation
        table.insert(suns, { Actor = a, Pitch = r.pitch, Yaw = r.yaw, Roll = r.roll })
    end
    local function SetSun(a)
        for _, s in ipairs(suns) do
            if s.Actor:IsValid() then
                s.Actor.Rotation = FRotator(s.Pitch, s.Yaw - TurnOn.ShadowSweepYaw * (1 - a), s.Roll)
            end
        end
    end
    ctx.OnCleanup(function()
        SetSun(1)
    end)
    SetSun(0)
    ctx.Flash(0.5, 0.5)
    ctx.Apply()                                       -- 그림자 켜짐
    Animate(ctx, TurnOn.ShadowSweepTime, function(a) SetSun(Ease(a)) end)
    ctx.Wait(0.6)
end

-- ── 8. Particle: 파티클 일괄 해방 + 영웅 연쇄 진화 버스트 ────────────────

TurnOn.ParticleBurstTime = 2.2

TurnOn["Particle"] = function(ctx)
    ctx.Reveal(0.35)
    ctx.OnCleanup(function()
        Particle.Apply()
    end)

    ctx.Flash(0.75, 0.55)
    StartCameraShake(0.6)
    ctx.Apply()   -- 씬 전체 파티클 컴포넌트 보이기 복원

    local VFX = SafeMod("jrpg_evo_vfx")
    local targets = HeroActors()
    -- D 리스너가 붙어 있으면 위 Apply에서 플레이어 evolve VFX가 이미 터졌다 → 플레이어는 연쇄에서 뺀다
    if PresentFxAttached() then
        local pawn = GetPlayerPawn()
        for i = #targets, 1, -1 do
            if pawn and targets[i].UUID == pawn.UUID then table.remove(targets, i) end
        end
    end
    if VFX and VFX.PlayEvolution then
        for i, actor in ipairs(targets) do
            if actor:IsValid() then
                pcall(VFX.PlayEvolution, actor, { force = true, scale = 1.35 })
            end
            if i < #targets then
                if not ctx.Wait(0.22) then return end
            end
        end
    end
    ctx.Wait(math.max(0.8, TurnOn.ParticleBurstTime - #targets * 0.22))
end

-- ── 9. Terrain: 바닥이 아래에서 솟아오른다 ───────────────────────────────

TurnOn.RiseTime  = 2.6
TurnOn.RiseDepth = 9.0          -- m. 지형이 이만큼 아래에서 올라온다

TurnOn["Terrain"] = function(ctx)
    ctx.Reveal(0)
    local terrains, flats = {}, {}
    for _, a in ipairs(GetAllActors()) do
        if a.Name:sub(-8) == "_Terrain" then
            table.insert(terrains, { Actor = a, Home = a.Location, Comps = Components(a, function(c) return c:IsPrimitive() end) })
        elseif a.Name:sub(-5) == "_Flat" then
            table.insert(flats, Components(a, function(c) return c:IsPrimitive() end))
        end
    end
    ctx.OnCleanup(function()
        for _, t in ipairs(terrains) do
            if t.Actor:IsValid() then t.Actor.Location = t.Home end
        end
        Terrain.Apply()
    end)
    -- 지형을 아래로 내려 두고 보이게만 한다 (평지는 충돌 그대로 → 캐릭터가 안 떨어진다)
    for _, t in ipairs(terrains) do
        t.Actor.Location = FVector(t.Home.x, t.Home.y, t.Home.z - TurnOn.RiseDepth)
        for _, c in ipairs(t.Comps) do c.Visible = true end
    end
    StartCameraShake(0.8)
    local flatHidden = false
    Animate(ctx, TurnOn.RiseTime, function(a)
        local k = Ease(a)
        for _, t in ipairs(terrains) do
            if t.Actor:IsValid() then
                t.Actor.Location = FVector(t.Home.x, t.Home.y, t.Home.z - TurnOn.RiseDepth * (1 - k))
            end
        end
        if not flatHidden and k > 0.75 then        -- 지형이 평지를 뚫고 올라올 즈음 평지를 지운다
            flatHidden = true
            for _, comps in ipairs(flats) do for _, c in ipairs(comps) do if c:IsValid() then c.Visible = false end end end
            StartCameraShake(0.5)
        end
    end)
    for _, t in ipairs(terrains) do
        if t.Actor:IsValid() then t.Actor.Location = t.Home end
    end
    ctx.Apply()                                       -- 보이기·충돌을 최종 상태로 (jrpg_evo_terrain)
    ctx.Wait(0.6)
end

return TurnOn
