-- jrpg_evolution_director.lua — 씬마다 하나 두는 진화 디렉터 (담당: B)
-- 스테이지 씬에 "EvoDirector" 액터를 만들고 이 스크립트를 붙인다 (C가 배치).
--   BeginPlay: 진화 대응 오브젝트(_Shape/_Tex/_Mesh)를 찾아 지금 단계 버전으로 맞춘다
--   디버그 키 (발표 빌드에도 남긴다, 기획 15장):
--     PageUp   : 단계 +1 (즉시)
--     PageDown : 단계 -1 (즉시)
--     Home     : 단계 0
--     End      : 단계 9
--     Insert   : 다음 단계 진화 연출 재생 (EVO-03, 단계 9면 8->9 재재생, Tab 스킵 가능)
--     Delete   : 엔딩 월드 파노라마 카메라 토글

local Evo = require("jrpg_evolution")
local Look = require("jrpg_evo_look")
local View = require("jrpg_evo_view")
local Audio = require("jrpg_evo_audio")
local Anim = require("jrpg_evo_anim")
local Shadow = require("jrpg_evo_shadow")
local Particle = require("jrpg_evo_particle")
local Terrain = require("jrpg_evo_terrain")
-- 겉모습·연출 모듈은 하나가 깨져도(로드 에러) 디렉터와 단계 키는 살아 있게 따로 불러온다
local function SafeRequire(name)
    local ok, mod = pcall(require, name)
    if ok and type(mod) == "table" then return mod end
    print("[Evo] " .. name .. " load error: " .. tostring(mod))
    return nil
end
local Hero = SafeRequire("jrpg_evo_hero")
local Enemy = SafeRequire("jrpg_evo_enemy")
local Atmo = SafeRequire("jrpg_evo_atmosphere")
local Arena = SafeRequire("jrpg_evo_arena")
local BattleVFX = SafeRequire("jrpg_evo_battlevfx")
local EvoCut = SafeRequire("jrpg_evo_cutscene")
local Campus = SafeRequire("jrpg_evo_campus")

-- 한 시스템의 에러가 매 프레임 Tick 전체를 멈추지 않게 따로 감싼다. 같은 에러는 한 번만 알린다
local Reported = {}
local function Guard(label, fn, ...)
    if not fn then return end
    local ok, err = pcall(fn, ...)
    if not ok and not Reported[label] then
        Reported[label] = true
        print("[Evo] " .. label .. " error: " .. tostring(err))
    end
end

local Keys = { "PageUp", "PageDown", "Home", "End", "Insert", "Delete" }
local Prev = {}

local function Pressed(key)
    local down = IsInputKeyDown(key)
    local edge = down and not Prev[key]
    Prev[key] = down
    return edge
end

local function DebugPlayNextReveal()
    if not EvoCut then return end
    if EvoCut.IsPlaying() then return end
    local cur = Evo.GetStage()
    local target = cur + 1
    if target > Evo.MaxStage then
        Evo.SetStage(Evo.MaxStage - 1)
        target = Evo.MaxStage
    end
    EvoCut.Play({ Stage = target })
end

local function DebugTogglePanorama()
    if not EvoCut then return end
    if EvoCut.Path and EvoCut.Path.IsEndingPanoramaActive() then
        EvoCut.StopEndingPanorama()
        local pawn = GetPlayerPawn()
        if pawn and pawn:IsValid() then
            SetViewTargetWithBlend(pawn, 0.5, "EaseInOut", 2.0)
        end
        print("[Evo] ending panorama stopped")
    else
        EvoCut.StartEndingPanorama()
        print("[Evo] ending panorama started")
    end
end

function BeginPlay()
    Evo.InitScene()      -- 도형/텍스처/메시 버전 전환
    Look.InitScene()     -- 텍스처 토글 (평균색 단색)
    Guard("Atmo.InitScene", Atmo and Atmo.InitScene)    -- 해·하늘·안개 공용 분위기 (아레나보다 먼저: 씬 원래 값 기억, EVO-10)
    Guard("Arena.InitScene", Arena and Arena.InitScene)  -- 이식형 3종 전투 아레나 (EVO-09)
    View.InitScene()     -- 3D 토글 (직교 탑뷰 ↔ 원근, 돌리 줌)
    Audio.InitScene()    -- 오디오 토글 (무음 ↔ 소리, 페이드)
    Anim.InitScene()     -- 애니메이션 토글 (T포즈 고정 ↔ 재생)
    Shadow.InitScene()   -- 그림자 토글 (CastShadow 끔 ↔ 원래 값)
    Particle.InitScene() -- 파티클 토글 (파티클 컴포넌트 숨김 ↔ 원래 값)
    Terrain.InitScene()  -- 지형 토글 (_Flat ↔ _Terrain 액터, 보이기 + 충돌)
    Guard("Campus.InitScene", Campus and Campus.InitScene)  -- 정글 캠퍼스 두 벌 전환 (지형 다음에 둔다, STAGE-08)
    for _, k in ipairs(Keys) do Prev[k] = IsInputKeyDown(k) end
    Guard("Hero.InitScene", Hero and Hero.InitScene)     -- 아군 겉모습 (직업 도형 ↔ 직업 색 마네킹, EVO-04)
    Guard("Enemy.InitScene", Enemy and Enemy.InitScene)  -- 적 겉모습 (몹 X자 · 보스 가시 도형 ↔ 메시, EVO-04)
    print(string.format("[Evo] director ready (stage %d). PageUp/PageDown +-1, Home 0, End 9, Insert reveal, Delete panorama", Evo.GetStage()))
end

function Tick(dt)
    -- 단계 키를 먼저 본다 (아래 시스템이 에러를 내도 디버그 키는 늘 듣는다)
    local busy = EvoCut and EvoCut.IsPlaying()
    if not busy then
        if Pressed("PageUp") then Guard("PageUp", Evo.Advance) end
        if Pressed("PageDown") then Guard("PageDown", Evo.SetStage, Evo.GetStage() - 1) end
        if Pressed("Home") then Guard("Home", Evo.SetStage, 0) end
        if Pressed("End") then Guard("End", Evo.SetStage, Evo.MaxStage) end
        if Pressed("Insert") then Guard("Insert", DebugPlayNextReveal) end
        if Pressed("Delete") then Guard("Delete", DebugTogglePanorama) end
    else
        for _, k in ipairs(Keys) do Prev[k] = IsInputKeyDown(k) end
    end
    Guard("Particle.Tick", Particle.Tick, dt)
    Guard("Atmo.Tick", Atmo and Atmo.Tick, dt)         -- 전투가 끝나 필드로 돌아오면 필드 분위기로 되돌린다
    Guard("Arena.Tick", Arena and Arena.Tick, dt)       -- 막보스 일식 아레나 부유 암석 업데이트
    Guard("Hero.Tick", Hero and Hero.Tick, dt)          -- 자리의 파티원이 바뀌면 도형·색을 다시 입힌다
    Guard("Enemy.Tick", Enemy and Enemy.Tick, dt)       -- 자리의 적이 바뀌거나 2D↔3D가 바뀌면 적 도형을 다시 놓는다
    Guard("BattleVFX.Tick", BattleVFX and BattleVFX.Tick, dt) -- 전투 이벤트 → 파티클 (리본·마법·힐·쳐내기·회피, EVO-04)
end
