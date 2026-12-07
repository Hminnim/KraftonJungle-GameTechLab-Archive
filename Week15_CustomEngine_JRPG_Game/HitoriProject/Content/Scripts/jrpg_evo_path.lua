-- ============================================================================
-- jrpg_evo_path.lua — 새로 열린 길 카메라 (담당: B, 기획 12장 7번 / B 계획 17번)
-- ============================================================================
-- 진화 연출이 끝나고 필드로 돌아오면, 카메라가 그 기능으로 열린 길을 차례로 비추고 플레이어에게 돌아온다.
--
-- 씬 배치 (C):
--   EvoPath_<기능 Id>            비출 곳 (빈 액터나 길 자체). 예: EvoPath_3D, EvoPath_Light
--   EvoPath_<기능 Id>_1, _2 …    여러 곳이면 번호 순서대로 비춘다
--   EvoPathCam_<기능 Id>         (선택) 그 기능 전용으로 놓은 카메라. 있으면 첫 곳은 그 카메라 그대로
--   EvoPathCam                   (3D 이후 필요) 자동 위치로 움직일 카메라(ACameraActor) 한 대. 씬에 하나만 두면 된다
--   2D 단계(3D 전)는 카메라 없이 탑뷰 가운데만 옮긴다.
--
--   Path.Show(featureId, done)   비출 곳이 없으면 바로 done(). 보는 동안 필드 입력은 잠긴다. Tab으로 넘긴다
--   Path.Has(featureId)
-- ============================================================================

local Evo  = require("jrpg_evolution")
local View = require("jrpg_evo_view")

local Path = {}

Path.MoveTime  = 1.2     -- 한 곳으로 날아가는 시간 (초)
Path.HoldTime  = 1.4     -- 한 곳에 머무는 시간
Path.BackTime  = 0.9     -- 플레이어에게 돌아오는 시간
Path.Back      = 7.0     -- 자동 카메라: 비출 곳에서 플레이어 쪽으로 물러나는 거리 (m)
Path.Up        = 4.5     -- 자동 카메라 높이 (m)
Path.LookUp    = 0.8     -- 비출 곳의 이 높이를 본다
Path.Width2D   = 12.0    -- 2D 탑뷰 폭
Path.SkipKey   = "Tab"

local function V(x, y, z) return FVector(x, y, z) end
local function Lerp(a, b, t) return V(a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t, a.z + (b.z - a.z) * t) end
local function EaseInOut(a) return a < 0.5 and 2 * a * a or 1 - (-2 * a + 2) ^ 2 / 2 end

local function Forward(rot)   -- 이 엔진은 pitch +가 아래
    local p, y = math.rad(rot.pitch), math.rad(rot.yaw)
    return V(math.cos(p) * math.cos(y), math.cos(p) * math.sin(y), -math.sin(p))
end

local function Targets(featureId)
    local prefix = "EvoPath_" .. featureId
    local list = {}
    for _, a in ipairs(GetAllActors()) do
        local name = a.Name
        if name == prefix then
            list[#list + 1] = { a = a, n = 0 }
        elseif name:sub(1, #prefix + 1) == prefix .. "_" then
            local n = tonumber(name:sub(#prefix + 2))
            if n then list[#list + 1] = { a = a, n = n } end
        end
    end
    table.sort(list, function(x, y) return x.n < y.n end)
    local out = {}
    for i, t in ipairs(list) do out[i] = t.a end
    return out
end

function Path.Has(featureId)
    return #Targets(featureId) > 0
end

-- 필드 입력 잠금 (A의 S.InputLock). 매 프레임 조금씩 다시 건다
local function HoldInput()
    local ok, S = pcall(require, "jrpg_session")
    if ok and type(S) == "table" then S.InputLock = math.max(S.InputLock or 0, 0.2) end
end

local function Aim(cam, pos, look)
    cam.Location = pos
    local dir = look - pos
    if dir:Length() > 0.001 then
        local rot = FRotator(0, 0, 0)
        rot:LookDirection(dir:Normalize())
        cam.Rotation = rot
    end
end

-- 자동 카메라 자리: 플레이어 → 비출 곳 방향으로, 비출 곳 앞 Back m·위 Up m에서 내려다본다
local function AutoPose(target, from)
    local p = target.Location
    local dx, dy = p.x - from.x, p.y - from.y
    local len = math.sqrt(dx * dx + dy * dy)
    if len < 0.5 then dx, dy, len = 1, 0, 1 end
    local back = math.min(Path.Back, math.max(3.0, len * 0.8))
    local pos = V(p.x - dx / len * back, p.y - dy / len * back, p.z + Path.Up)
    return pos, V(p.x, p.y, p.z + Path.LookUp)
end

function Path.Show(featureId, done)
    done = done or function() end

    -- 9단계(Terrain) 전용 시퀀서 연출: 카메라가 북쪽 보스 가는 길을 비추며 2단 대계단·아치·빛기둥·보라색 링이 땅에서 솟아오름
    if featureId == "Terrain" then
        local cam = GetActorByName("EvoPathCam_Terrain") or GetActorByName("EvoPathCam")
        local okA, Atmo = pcall(require, "jrpg_evo_atmosphere")
        if cam and cam:IsValid() and okA and type(Atmo) == "table" and Atmo.SetBossPathRise then
            StartCoroutine(function()
                local skipped = false
                local prevKey = true
                local function Frame()
                    HoldInput()
                    local down = IsInputKeyDown(Path.SkipKey) or (type(IsGamepadButtonDown) == "function" and IsGamepadButtonDown("Y"))
                    if down and not prevKey then skipped = true end
                    prevKey = down
                    wait_frame()
                    return not skipped
                end

                -- 위쪽 + 오른쪽 대각선(+X, 높은 상공)에서 2단 대계단·아치·빛기둥·보라색 링 전체가 한눈에 들어오는 항공 구도
                local camStart  = V(18.0, 44.0, 24.0)
                local camEnd    = V(24.0, 74.0, 29.0)
                local lookStart = V(-14.0, 76.0, 4.0)
                local lookEnd   = V(-14.0, 96.0, 8.5)

                Atmo.SetBossPathRise(0.0)
                Aim(cam, camStart, lookStart)
                SetViewTargetWithBlend(cam, 0.7, "EaseInOut", 2.0)

                -- 카메라 전환 대기 (0.7s)
                local t = 0
                while t < 0.7 and not skipped do
                    if not Frame() then break end
                    t = t + GetDeltaTime()
                end

                -- 3.6초 동안 계단·아치·빛기둥·보라색 링이 파도처럼 솟아오르며 카메라 전진·틸트업
                if not skipped then
                    pcall(StartCameraShake, 0.65)
                    local riseSec = 3.6
                    local elapsed = 0
                    local midShook = false
                    while elapsed < riseSec and not skipped do
                        if not Frame() then break end
                        elapsed = elapsed + GetDeltaTime()
                        local a = math.min(1.0, elapsed / riseSec)
                        local k = EaseInOut(a)
                        Atmo.SetBossPathRise(a)
                        Aim(cam, Lerp(camStart, camEnd, k), Lerp(lookStart, lookEnd, k))
                        if not midShook and a >= 0.55 then
                            midShook = true
                            pcall(StartCameraShake, 0.55)
                        end
                    end
                end

                -- 최종 위치 및 실제 물리 충돌 확정
                Atmo.SetBossPathRise(1.0)
                Aim(cam, camEnd, lookEnd)

                -- 완성된 대계단과 보라색 링 감상 (1.3s)
                if not skipped then
                    local hold = 0
                    while hold < 1.3 and not skipped do
                        if not Frame() then break end
                        hold = hold + GetDeltaTime()
                    end
                end

                -- 플레이어 카메라로 부드럽게 복귀
                local pawn = GetPlayerPawn()
                if pawn and pawn:IsValid() then
                    SetViewTargetWithBlend(pawn, skipped and 0.25 or Path.BackTime, "EaseInOut", 2.0)
                    local backT = 0
                    local backDur = skipped and 0.25 or Path.BackTime
                    while backT < backDur do
                        HoldInput()
                        wait_frame()
                        backT = backT + GetDeltaTime()
                    end
                end
                done()
            end)
            return
        end
    end

    local targets = Targets(featureId)
    if #targets == 0 then
        print("[EvoPath] " .. tostring(featureId) .. ": 비출 곳 없음 (EvoPath_" .. tostring(featureId) .. ")")
        done()
        return
    end

    local pawn = GetPlayerPawn()
    local startPos = pawn and pawn.Location or targets[1].Location
    local is3D = Evo.Has("3D")
    local fixedCam = GetActorByName("EvoPathCam_" .. featureId)
    local autoCam = GetActorByName("EvoPathCam")
    if is3D and not (fixedCam or autoCam) then
        print("[EvoPath] 3D 이후에는 카메라가 필요하다 (EvoPathCam 또는 EvoPathCam_" .. featureId .. ")")
        done()
        return
    end

    StartCoroutine(function()
        local skipped = false
        local prevKey = true
        local function Frame()
            HoldInput()
            local down = IsInputKeyDown(Path.SkipKey) or (type(IsGamepadButtonDown) == "function" and IsGamepadButtonDown("Y"))
            if down and not prevKey then skipped = true end
            prevKey = down
            wait_frame()
            return not skipped
        end
        local function Wait(s)
            local t = 0
            while t < s do
                if not Frame() then return false end
                t = t + GetDeltaTime()
            end
            return true
        end
        -- fn(a) 를 seconds 동안 0→1로
        local function Animate(seconds, fn)
            local t = 0
            while true do
                local a = EaseInOut(math.min(t / seconds, 1))
                fn(a)
                if a >= 1 then return true end
                if not Frame() then fn(1) return false end
                t = t + GetDeltaTime()
            end
        end

        print(string.format("[EvoPath] %s: %d곳", featureId, #targets))
        if is3D then
            -- 첫 곳: 고정 카메라가 있으면 그것, 없으면 자동 카메라를 그 자리에 두고 블렌드로 날아간다
            local cam, pos, look
            if fixedCam then
                cam = fixedCam
            else
                cam = autoCam
                pos, look = AutoPose(targets[1], startPos)
                Aim(cam, pos, look)
            end
            SetViewTargetWithBlend(cam, Path.MoveTime, "EaseInOut", 2.0)
            local ok = Wait(Path.MoveTime) and Wait(Path.HoldTime)
            -- 다음 곳들: 자동 카메라로 이어서 옮긴다
            if ok and #targets > 1 and autoCam then
                if cam ~= autoCam then   -- 고정 카메라 자리에서 자동 카메라로 이어 받는다
                    pos = cam.Location
                    look = pos + Forward(cam.Rotation) * 5.0
                    Aim(autoCam, pos, look)
                    SetViewTargetWithBlend(autoCam, 0, "EaseInOut", 2.0)
                end
                for i = 2, #targets do
                    local fromPos, fromLook = pos, look
                    local toPos, toLook = AutoPose(targets[i], targets[i - 1].Location)
                    if not Animate(Path.MoveTime, function(a)
                        Aim(autoCam, Lerp(fromPos, toPos, a), Lerp(fromLook, toLook, a))
                    end) then break end
                    pos, look = toPos, toLook
                    if not Wait(Path.HoldTime) then break end
                end
            end
            if pawn then SetViewTargetWithBlend(pawn, skipped and 0.3 or Path.BackTime, "EaseInOut", 2.0) end
            if not skipped then Wait(Path.BackTime) end
        else
            -- 2D: 탑뷰 가운데를 비출 곳으로 옮긴다
            local from = startPos
            for i = 1, #targets do
                local to = targets[i].Location
                if not Animate(Path.MoveTime, function(a) View.SetFocus(Lerp(from, to, a), nil, Path.Width2D) end) then break end
                from = to
                if not Wait(Path.HoldTime) then break end
            end
            local back = pawn and pawn.Location or startPos
            if not skipped then
                Animate(Path.BackTime, function(a) View.SetFocus(Lerp(from, back, a), nil, Path.Width2D) end)
            end
            View.SetFocus(nil, nil, View.DefaultWidth)
        end
        if skipped then print("[EvoPath] skipped") end
        done()
    end)
end

-- ── 엔딩 월드 파노라마 카메라 (최종 보스 격파 → 엔딩 컷신 / 스태프롤) ───
-- 씬 배치 규칙 (선택):
--   EvoEndingCam_1, _2 …  파노라마 경유 카메라(ACameraActor). 2대 이상이면 순서대로 순회 비행
--   EvoEndingFocus        자동 오르빗 중심점 (없으면 플레이어 위치 또는 원점)
--   구동 카메라 우선순위: EvoEndingCam -> TitleCamera -> EvoPathCam
--   (TitleCamera는 파노라마가 끝나면 jrpg_main의 타이틀 오르빗이 이어받으므로 화면이 멈춘 채로 남지 않는다)

Path.PanoramaRadius    = 22.0   -- 자동 파노라마 반경 (m)
Path.PanoramaHeight    = 11.0   -- 자동 파노라마 기본 높이 (m)
Path.PanoramaSpeedDeg  = 9.0    -- 자동 파노라마 초당 회전 각도 (deg/s)
Path.PanoramaLegTime   = 4.5    -- 경유점 1구간 비행 시간 (초)

local PanoramaToken = 0
local PanoramaActive = false

local function EndingWaypoints()
    local list = {}
    for _, a in ipairs(GetAllActors()) do
        local n = a.Name:match("^EvoEndingCam_(%d+)$")
        if n then table.insert(list, { a = a, n = tonumber(n) }) end
    end
    table.sort(list, function(x, y) return x.n < y.n end)
    local out = {}
    for i, t in ipairs(list) do out[i] = t.a end
    return out
end

function Path.IsEndingPanoramaActive()
    return PanoramaActive
end

function Path.StopEndingPanorama()
    PanoramaToken = PanoramaToken + 1
    PanoramaActive = false
end

function Path.StartEndingPanorama(opts)
    opts = opts or {}
    Path.StopEndingPanorama()

    local cam = GetActorByName("EvoEndingCam")
        or GetActorByName("TitleCamera")
        or GetActorByName("EvoPathCam")
    if not (cam and cam:IsValid()) then
        print("[EvoPath] 엔딩 파노라마용 카메라가 없다 (EvoEndingCam / TitleCamera / EvoPathCam)")
        return false
    end

    local waypoints = EndingWaypoints()
    local focusActor = GetActorByName("EvoEndingFocus") or GetPlayerPawn()
    local center = (focusActor and focusActor:IsValid()) and focusActor.Location or V(0, 0, 0)

    PanoramaToken = PanoramaToken + 1
    local myToken = PanoramaToken
    PanoramaActive = true

    local radius = opts.Radius or Path.PanoramaRadius
    local height = opts.Height or Path.PanoramaHeight
    local speedRad = math.rad(opts.SpeedDeg or Path.PanoramaSpeedDeg)
    local blendIn = opts.BlendTime or 1.2

    if #waypoints >= 2 then
        cam.Location = waypoints[1].Location
        cam.Rotation = waypoints[1].Rotation
    else
        local startPos = V(center.x + radius, center.y, center.z + height)
        Aim(cam, startPos, V(center.x, center.y, center.z + 1.5))
    end
    SetViewTargetWithBlend(cam, blendIn, "EaseInOut", 2.0)

    StartCoroutine(function()
        local elapsed = 0
        if #waypoints >= 2 then
            local idx = 1
            while PanoramaToken == myToken do
                if not cam:IsValid() then break end
                local nextIdx = (idx % #waypoints) + 1
                local fromA, toA = waypoints[idx], waypoints[nextIdx]
                if not (fromA:IsValid() and toA:IsValid()) then break end
                local fromPos, toPos = fromA.Location, toA.Location
                local fromLook = fromPos + Forward(fromA.Rotation) * 12.0
                local toLook   = toPos + Forward(toA.Rotation) * 12.0
                local legT = 0
                local legDur = opts.LegTime or Path.PanoramaLegTime
                while legT < legDur and PanoramaToken == myToken do
                    if not cam:IsValid() then break end
                    local k = EaseInOut(math.min(legT / legDur, 1.0))
                    Aim(cam, Lerp(fromPos, toPos, k), Lerp(fromLook, toLook, k))
                    wait_frame()
                    legT = legT + GetDeltaTime()
                end
                idx = nextIdx
            end
        else
            while PanoramaToken == myToken do
                if not cam:IsValid() then break end
                local angle = elapsed * speedRad
                local bob = math.sin(elapsed * 0.45) * 1.8
                local pos = V(
                    center.x + math.cos(angle) * radius,
                    center.y + math.sin(angle) * radius,
                    center.z + height + bob
                )
                Aim(cam, pos, V(center.x, center.y, center.z + 1.5))
                wait_frame()
                elapsed = elapsed + GetDeltaTime()
            end
        end
        if PanoramaToken == myToken then
            PanoramaActive = false
        end
    end)
    return true
end

-- ── 최종 보스 격파 전용 3컷 엔딩 연출 (대사 진행과 컷 동기화) ────────────
-- 컷 1 (StartEndingBuildingOrbit): 맑은 낮 하늘 + 건물 주위 회전 파노라마 (첫 대사 동안)
-- 컷 2 (StartEndingHeroGroupShot): 본관 앞 1층 광장 6명 파티원 승리 포즈 (다음 대사들 동안)
-- 컷 3 (PlayEndingTeaser): 암전 후 하얀 글씨 "끝" 1.2초 → "." ".." "..." "...?" 한 글자씩 → onDone(크레딧)
local TeaserWidget = nil
local EndingSeqToken = 0

local function GetEndingCam()
    return GetActorByName("EvoEndingCam")
        or GetActorByName("EvoPathCam_Terrain")
        or GetActorByName("TitleCamera")
        or GetActorByName("EvoPathCam")
end

local function CleanupEndingTeaser()
    if TeaserWidget and TeaserWidget:IsValid() then
        pcall(function() TeaserWidget.Visible = false end)
        pcall(function() TeaserWidget:RemoveFromViewport() end)
    end
    for i = 1, 6 do
        local h = GetActorByName("EndingHero_" .. tostring(i))
        if h and h:IsValid() then
            pcall(function() h.Location = V(0, 0, -50) end)
        end
    end
end

function Path.StartEndingBuildingOrbit()
    Path.StopEndingPanorama()
    EndingSeqToken = EndingSeqToken + 1
    local myToken = EndingSeqToken

    local okAtmo, Atmo = pcall(require, "jrpg_evo_atmosphere")
    if okAtmo and type(Atmo) == "table" and Atmo.EnterEndingClearSky then
        pcall(Atmo.EnterEndingClearSky)
    end

    local cam = GetEndingCam()
    if not (cam and cam:IsValid()) then return false end

    local bCenter = V(-15.0, 0.0, 6.0)
    local radius  = 52.0
    local height  = 24.0
    local startDeg = -35.0
    local speedDeg = 18.0

    local a0 = math.rad(startDeg)
    Aim(cam, V(bCenter.x + math.cos(a0) * radius, bCenter.y + math.sin(a0) * radius, bCenter.z + height), bCenter)
    SetViewTargetWithBlend(cam, 0.8, "EaseInOut", 2.0)
    pcall(StartCameraFade, 0.85, 0.0, 0.7, 0.0, 0.0, 0.0, false)

    StartCoroutine(function()
        local elapsed = 0
        while EndingSeqToken == myToken do
            if not cam:IsValid() then break end
            local deg = startDeg + elapsed * speedDeg
            local rad = math.rad(deg)
            local hBob = math.sin(elapsed * 0.4) * 3.0
            local pos = V(
                bCenter.x + math.cos(rad) * radius,
                bCenter.y + math.sin(rad) * radius,
                bCenter.z + height - hBob
            )
            Aim(cam, pos, bCenter)
            wait_frame()
            elapsed = elapsed + GetDeltaTime()
        end
    end)
    return true
end

function Path.StartEndingHeroGroupShot()
    Path.StopEndingPanorama()
    EndingSeqToken = EndingSeqToken + 1
    local myToken = EndingSeqToken

    local cam = GetEndingCam()
    if not (cam and cam:IsValid()) then return false end

    local okH, Hero = pcall(require, "jrpg_evo_hero")
    local heroIds = { "junwon", "seongmin", "jonggon", "seokwon", "seunghyun", "jeonghwan" }
    -- 정문 건물(HEAL FOUNTAIN) 앞 하얀 보도블록(X=-59.5, 바닥 Z=-0.02m)에 6명 나란히 서서 정면 응시
    local groundZ = -0.02
    local spots = {
        { -59.5,  4.2, groundZ, 174 }, -- 1: 바바리안
        { -59.5,  5.9, groundZ, 177 }, -- 2: 탱커
        { -59.5,  7.6, groundZ, 180 }, -- 3: 궁수
        { -59.5,  9.3, groundZ, 180 }, -- 4: 마법사
        { -59.5, 11.0, groundZ, 183 }, -- 5: 사제
        { -59.5, 12.7, groundZ, 186 }, -- 6: 성기사
    }
    for i = 1, 6 do
        local a = GetActorByName("EndingHero_" .. tostring(i))
        if a and a:IsValid() then
            local sp = spots[i]
            a.Location = V(sp[1], sp[2], sp[3])
            a.Rotation = FRotator(0, sp[4], 0)
            if okH and type(Hero) == "table" and Hero.Apply then
                pcall(Hero.Apply, a, heroIds[i], 1.0)
            end
            for _, cname in ipairs(a:GetComponentNames()) do
                local c = a:GetComponent(cname)
                if c and c:IsValid() and c.GetAnimGraph then
                    local okG, g = pcall(c.GetAnimGraph, c)
                    if okG and g and g.SetBool then
                        pcall(g.SetBool, g, "IsVictory", true)
                    end
                end
            end
        end
    end

    -- 로터리 광장 쪽에서 정문 건물과 나란히 선 6명을 정면으로 담는 카메라 구도
    local camFrom  = V(-70.5,  7.8, 2.30)
    local camTo    = V(-68.2,  8.3, 1.85)
    local lookFrom = V(-59.5,  8.5, 1.45)
    local lookTo   = V(-59.5,  8.5, 1.35)

    pcall(StartCameraFade, 0.75, 0.0, 0.5, 0.0, 0.0, 0.0, false)
    Aim(cam, camFrom, lookFrom)
    SetViewTargetWithBlend(cam, 0.0, "EaseInOut", 2.0)

    StartCoroutine(function()
        local elapsed = 0
        local zoomDur = 6.0
        while EndingSeqToken == myToken do
            if not cam:IsValid() then break end
            local k = EaseInOut(math.min(1.0, elapsed / zoomDur))
            Aim(cam, Lerp(camFrom, camTo, k), Lerp(lookFrom, lookTo, k))
            wait_frame()
            elapsed = elapsed + GetDeltaTime()
        end
    end)
    return true
end

function Path.PlayEndingTeaser(onDone)
    onDone = onDone or function() end
    EndingSeqToken = EndingSeqToken + 1
    local myToken = EndingSeqToken

    StartCoroutine(function()
        local skipped = false
        local prevTab = true
        local function Frame()
            HoldInput()
            local down = IsInputKeyDown(Path.SkipKey) or (type(IsGamepadButtonDown) == "function" and IsGamepadButtonDown("Y"))
            if down and not prevTab then skipped = true end
            prevTab = down
            wait_frame()
            return (not skipped) and (EndingSeqToken == myToken)
        end
        local function WaitSec(sec)
            local t = 0
            while t < sec do
                if not Frame() then return false end
                t = t + GetDeltaTime()
            end
            return true
        end

        if not (TeaserWidget and TeaserWidget:IsValid()) and type(CreateWidget) == "function" then
            TeaserWidget = CreateWidget("Content/UI/JRPG/JRPG_EndingTeaser.widget")
        end
        if TeaserWidget and TeaserWidget:IsValid() then
            local bg = TeaserWidget:Find("TeaserBg")
            local tx = TeaserWidget:Find("TeaserText")
            local sh = TeaserWidget:Find("TeaserShadow")
            if tx then pcall(tx.SetText, tx, "") end
            if sh then pcall(sh.SetText, sh, "") end
            if bg then pcall(function() bg.Opacity = 0.0 end) end
            TeaserWidget:AddToViewport(90)
            TeaserWidget.Visible = true
            TeaserWidget.Opacity = 1.0

            -- 1.2초 동안 화면 검게 페이드인
            local fadeDur = 1.2
            local ft = 0
            while ft < fadeDur and not skipped and EndingSeqToken == myToken do
                if not Frame() then break end
                ft = ft + GetDeltaTime()
                local a = EaseInOut(math.min(1.0, ft / fadeDur))
                if bg then pcall(function() bg.Opacity = a end) end
            end
            if bg then pcall(function() bg.Opacity = 1.0 end) end

            -- 정적 후 "끝"을 1.2초 동안 먼저 보여주고, 그 뒤부터 "." ".." "..." "...?" 한 글자씩 천천히 출력
            if WaitSec(0.55) then
                local steps = {
                    { "끝",     1.20 },
                    { "끝.",    0.55 },
                    { "끝..",   0.55 },
                    { "끝...",  0.80 },
                    { "끝...?", 2.20 },
                }
                for _, st in ipairs(steps) do
                    if tx then pcall(tx.SetText, tx, st[1]) end
                    if sh then pcall(sh.SetText, sh, st[1]) end
                    if not WaitSec(st[2]) then break end
                end
            end
        end

        CleanupEndingTeaser()
        if EndingSeqToken == myToken then
            onDone()
        end
    end)
    return true
end

function Path.PlayFinalEndingSequence(onDone)
    Path.PlayEndingTeaser(onDone)
    return true
end

return Path
