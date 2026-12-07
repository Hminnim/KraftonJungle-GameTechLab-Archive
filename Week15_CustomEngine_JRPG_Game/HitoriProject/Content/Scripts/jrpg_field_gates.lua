-- ============================================================================
-- jrpg_field_gates.lua — 정글 캠퍼스 스테이지 관문·숨은 길 (STAGE-10)
-- ============================================================================
-- 에디터에서 액터를 놓고 이름 앞에 스테이지 번호를 붙인다. 번호 = 그 스테이지 보스를 잡으면(기능 N 해금) 열린다.
--     Stage01_Gate_*   : 관문·막는 벽. 닫힌 동안 제자리에서 길을 막고, 열리면 사라진다
--                        안 보이는 벽: 빈 액터에 Box Component + bBlockComponent 켜기 (충돌 켜 둠).
--                        에디터에서는 와이어프레임으로 보이고 게임에서는 안 보인 채 캐릭터를 막는다
--                        (엔진이 bBlockComponent 켠 도형만 캐릭터 이동에서 막는다, CollisionQueryFilterCallback.cpp)
--                        보이는 벽이면 큐브 같은 스태틱 메시 + 충돌
--     Stage01_Path_*   : 숨은 길 (다리·계단·문 등). 열리기 전에는 없고, 열리면 나타난다
--   예) Stage01_Gate_Main, Stage03_Path_Bridge, Stage09_Gate_Approach
--   열림 조건: 진화 단계 >= 번호 (1스테이지 보스 → 텍스처 해금 → 진화 1단계 → Stage01_* 열림)
--   사라진 액터는 땅 밑으로 치운다 → 보이지도 막지도 않는다. 디버그 키로 단계를 내리면 다시 닫힌다.
--   씬 다시 생성(Tools/Stage/build_jungle_campus.py)에도 남는다 (이름이 StageNN_ 로 시작하는 액터는 손 배치로 본다)
--
--   Gates.Sync()   필드에 들어올 때·매 Tick 부른다 (jrpg_field.lua). 바뀐 것만 옮긴다
-- ============================================================================

local Evo = require("jrpg_evolution")

local Gates = {}

local HIDDEN_POS = FVector(0, 0, -60)
local Entries = nil   -- { Actor, Stage, Kind ("Gate"|"Path"), Home, Open }

local function Scan()
    Entries = {}
    for _, actor in ipairs(GetAllActors()) do
        local stage, kind = string.match(actor.Name, "^Stage(%d%d)_(%a+)_")
        if stage and (kind == "Gate" or kind == "Path") then
            table.insert(Entries, { Actor = actor, Stage = tonumber(stage), Kind = kind, Home = actor.Location })
        end
    end
    if #Entries > 0 then print(string.format("[Field] stage gates/paths placed: %d", #Entries)) end
end

function Gates.Sync()
    if Entries == nil then Scan() end
    local stage = Evo.GetStage()
    for _, e in ipairs(Entries) do
        if e.Actor:IsValid() then
            local open = stage >= e.Stage
            if open ~= e.Open then
                e.Open = open
                local present = (e.Kind == "Gate") ~= open   -- 관문은 닫혔을 때, 길은 열렸을 때 제자리
                e.Actor.Location = present and e.Home or HIDDEN_POS
            end
        end
    end
end

-- 이어하기 등으로 액터 위치가 초기화됐을 때 다음 Sync에서 다시 맞추게 한다
function Gates.Invalidate()
    for _, e in ipairs(Entries or {}) do e.Open = nil end
end

return Gates
