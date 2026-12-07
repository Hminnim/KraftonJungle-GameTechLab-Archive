-- ============================================================================
-- Test/test_b_battle_sandbox.lua — B 통합 전투 테스트 씬 키 (Test_B_BattleSandbox.scene, 담당: B)
-- ============================================================================
-- evotest(진화 연출) + Test_B_EnemyDB(조우 고르기) + Test_B_BattleArena(월드에 배치된 전투 아레나)를 한 씬으로 합쳤다.
-- 실제 게임(jrpg_main) 위에서 돈다. 게임이 쓰지 않는 키만 쓴다.
--
-- 조우 고르기 (필드에 있을 때만)
--   N / M : 이전 / 다음 조우 (스테이지 순서, 같은 스테이지는 잡몹 → 보스, 프로토타입 별칭은 맨 뒤)
--   B     : 고른 조우로 전투 시작. 진화 단계를 그 스테이지에 맞춘다 (스테이지 N = N-1단계, 최종 = 9단계)
--   V     : 진화 단계는 그대로 두고 전투 시작 (예: 9단계에서 1스테이지 잡몹)
--   전투 중 F5 = 즉시 승리 (jrpg_main, 보스면 진화 연출까지 이어진다)
-- 진화 연출
--   단계 키 PageUp / PageDown / Home / End 는 EvoDirector가 맡는다
--   G : 다음 기능 획득 연출 (슬로모 → 정지 → 문구 → 켜짐 → 새 길 카메라)
--   K : 마지막으로 얻은 기능의 새 길 카메라만 다시 보기
--   J : 플레이어 위치·탑뷰 섞임 정도 출력 (디버그)
-- ============================================================================

local EnemyData = require("jrpg_data_enemy")
local Evo = require("jrpg_evolution")
local EvoCut = require("jrpg_evo_cutscene")
local Session = require("jrpg_session")
local Field = require("jrpg_field")
local UI = require("jrpg_ui")
local BattleView = require("jrpg_battle_present")

local Prev = {}
local function Pressed(key)
    local down = IsInputKeyDown(key)
    local edge = down and not Prev[key]
    Prev[key] = down
    return edge
end

-- ---------------------------------------------------------------- 조우 고르기
local Ids = {}
local Cursor = 1

local function BuildList()
    local canonical, aliases = {}, {}
    for id, enc in pairs(EnemyData.ENCOUNTER_DB or {}) do
        if enc.actorName or not enc.stage or not string.find(id, "_") then
            table.insert(aliases, id)
        else
            table.insert(canonical, id)
        end
    end
    local function StageOf(id) return EnemyData.ENCOUNTER_DB[id].stage or 99 end
    table.sort(canonical, function(a, b)
        if StageOf(a) ~= StageOf(b) then return StageOf(a) < StageOf(b) end
        local ab, bb = EnemyData.ENCOUNTER_DB[a].isBoss and 1 or 0, EnemyData.ENCOUNTER_DB[b].isBoss and 1 or 0
        if ab ~= bb then return ab < bb end
        return a < b
    end)
    table.sort(aliases)
    Ids = canonical
    for _, id in ipairs(aliases) do table.insert(Ids, id) end
end

local function Describe(id)
    local enc = EnemyData.ENCOUNTER_DB[id]
    local names = {}
    for _, eid in ipairs(enc.enemies or {}) do
        local t = EnemyData.ENEMY_DB[eid]
        table.insert(names, t and t.name or ("?" .. eid))
    end
    return string.format("[%d/%d] %s (스테이지 %s, %s): %s", Cursor, #Ids, id, tostring(enc.stage),
        enc.isBoss and "보스" or "잡몹", table.concat(names, ", "))
end

local function Show()
    local text = Describe(Ids[Cursor])
    print("[Sandbox] " .. text)
    UI.ShowToast(text .. "  |  B 시작, V 단계 유지", 3.0)
end

local function StartSelected(matchStage)
    if Session.State ~= "FIELD" then
        UI.ShowToast("필드에서만 시작할 수 있다", 2.0)
        return
    end
    local id = Ids[Cursor]
    local enc = EnemyData.ENCOUNTER_DB[id]
    if matchStage then
        local stage = math.max(0, math.min(Evo.MaxStage, (enc.stage or 1) - 1))
        Session.SetEvoStage(stage, true)   -- 합류 알림은 띄우지 않는다 (전투 전환과 겹치지 않게)
        print(string.format("[Sandbox] 진화 단계 %d로 맞춤", stage))
    end
    -- 첫 조우 튜토리얼은 한 번 보면 다시 안 뜬다 (에디터를 끌 때까지 남는다). 테스트에서는 매번 보이게 지운다
    BattleView.ResetTutorials()
    Session.Run.tutorialSeen = {}
    print("[Sandbox] 전투 시작: " .. id .. (enc.tutorialId and (" (튜토리얼 " .. enc.tutorialId .. ")") or ""))
    Field.Flow.StartBattle(id)
end

local function EncounterKeys()
    if #Ids == 0 then return end
    local n, m, b, v = Pressed("N"), Pressed("M"), Pressed("B"), Pressed("V")
    if n then Cursor = (Cursor - 2) % #Ids + 1; Show() end
    if m then Cursor = Cursor % #Ids + 1; Show() end
    if b then StartSelected(true) end
    if v then StartSelected(false) end
end

-- ---------------------------------------------------------------- 진화 연출
local function EvoKeys()
    local g, k, j = Pressed("G"), Pressed("K"), Pressed("J")
    if j then
        local p = GetPlayerPawn()
        local l = p and p.Location
        print(string.format("[Sandbox] pawn %s at (%.1f, %.1f, %.1f), topdown mix %.2f",
            p and p.Name or "nil", l and l.x or 0, l and l.y or 0, l and l.z or 0, GetTopDownMix()))
    end
    if g and not EvoCut.IsPlaying() then
        if Evo.GetStage() >= Evo.MaxStage then
            print("[Sandbox] 이미 9단계. Home으로 0단계")
        else
            EvoCut.Play({})
        end
    end
    if k and not EvoCut.IsPlaying() then
        local f = Evo.Feature(Evo.GetStage())
        if not f then
            print("[Sandbox] 아직 얻은 기능이 없다 (G 또는 PageUp)")
        else
            EvoCut.Path.Show(f.Id, function() print("[Sandbox] path done") end)
        end
    end
end

function BeginPlay()
    BuildList()
    print(string.format("[Sandbox] 조우 %d개. N/M 고르기, B 시작(단계 맞춤), V 시작(단계 유지) | G 다음 기능 연출, K 새 길 카메라, 단계 PageUp/PageDown/Home/End", #Ids))
end

function Tick(dt)
    -- 에러 한 번이면 엔진이 이 스크립트 Tick을 끄므로 감싼다
    local ok, err = pcall(EncounterKeys)
    if not ok then print("[Sandbox] encounter keys error: " .. tostring(err)) end
    ok, err = pcall(EvoKeys)
    if not ok then print("[Sandbox] evo keys error: " .. tostring(err)) end
end
