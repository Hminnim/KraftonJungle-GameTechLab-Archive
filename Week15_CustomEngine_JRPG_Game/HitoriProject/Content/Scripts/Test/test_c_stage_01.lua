local Battle = require("jrpg_battle")
local EnemyData = require("jrpg_data_enemy")
local Evo = require("jrpg_evolution")
local Session = require("jrpg_session")
local Transfer = require("Test.stage_preview_transfer")
local UI = require("jrpg_ui")
local CheckpointPreview = require("Test.stage_checkpoint_preview")

local originalBoss
local originalEncounters
local originalEnterField
local door
local doorReveal
local barrier
local portal
local portalTrigger
local portalSurface
local portalLabel
local markers = {}
local exitOpen = false
local skipHeld = false

local function SetTopDownEnemyTextures()
    local Enemy = require("jrpg_evo_enemy")
    local textures = {
        mob = "Content/Terrain/Layers/Rock_Albedo.png",
        boss_tex = "Content/Effects/Textures/T_Akina_StoneWall_BaseColor.png",
    }
    for kind, texture in pairs(textures) do
        for _, parts in pairs(Enemy.Layouts[kind]) do
            for _, part in ipairs(parts) do part.BaseTex = texture end
        end
    end
end

local function SetExitOpen(open)
    door.Visible = not open
    barrier.CollisionMode = open and "None" or "QueryAndPhysics"
    portalTrigger.CollisionMode = open and "QueryOnly" or "None"
    portalSurface.Visible = open
    portalLabel.Visible = open
    for _, marker in ipairs(markers) do
        marker.Visible = open
        marker.CollisionMode = "None"
    end
    exitOpen = open
end

local function EnterFieldAfterBattle(showWelcomeToast)
    originalEnterField(showWelcomeToast)
    local battle = Battle.GetBattleState()
    if battle.encounterId == "boss" and Session.Run.defeated.boss then
        doorReveal.OnBossReturn()
    end
end

function BeginPlay()
    Transfer.Clear()
    local gate = GetActorByName("Stage01_ExitWall")
    portal = GetActorByName("Stage02_Portal")
    if GetActorByName("Stage01_DoorWest") then
        SetTopDownEnemyTextures()
        doorReveal = require("Test.stage01_door_reveal")
        doorReveal.Init(gate, portal)
        originalEnterField = Battle.Flow.EnterField
        Battle.Flow.EnterField = EnterFieldAfterBattle
        -- The world-space half-height is serialized on the top-down player's capsule.
        CheckpointPreview.Install("Test_C_Stage01_TopDown", 0.96, doorReveal.RestoreCheckpoint)
    else
        door = gate:GetComponent("UStaticMeshComponent")
        door.CollisionMode = "None"
        barrier = gate:GetComponent("GateBarrier")
        portalTrigger = portal:GetComponent("BoxComponent")
        portalSurface = portal:GetComponent("PortalSurface")
        portalLabel = portal:GetComponent("PortalLabel")
        portalSurface.CollisionMode = "None"
        portalSurface:SetMaterialUnlit(0, true)
        for _, name in ipairs({ "Stage01_DoorMarker_Tex_Left", "Stage01_DoorMarker_Tex_Right" }) do
            table.insert(markers, GetActorByName(name):GetComponent("UStaticMeshComponent"))
        end
        SetExitOpen(false)
    end

    originalBoss = EnemyData.ENEMY_DB.boss
    originalEncounters = EnemyData.ENCOUNTER_DB
    EnemyData.ENEMY_DB.boss = {
        id = "boss", kind = "boss", name = "Stage 1: Texture", maxHp = 110,
        atk = 14, spd = 8, scale = originalBoss and originalBoss.scale or 1.65, actorName = "Enemy_Boss",
        unlockFeature = not doorReveal and "texture" or nil, bossException = "texture",
        patterns = {{
            id = "texture_slam", name = "Slam", targetRule = "random", warnLeadMs = 650,
            hits = {{ timeMs = 1100, cells = "VERTICAL", dmgMult = 1, telegraph = { "grid" }, element = "none" }},
        }},
    }
    -- STAGE-03 이후 goblin/knight/boss는 조우 별칭이다. 보스만 위의 테스트용 적을 쓰도록 조우 별칭에서 뺀다
    local encounters = {}
    for id, enc in pairs(originalEncounters or {}) do encounters[id] = enc end
    encounters.boss = nil
    EnemyData.ENCOUNTER_DB = encounters
    Evo.SetAlwaysOn("Enemy_Boss", "Texture")
end

function Tick()
    Session.Run.zoneName = "스테이지 1"
    local skip = IsInputKeyDown("K")
    if skip and not skipHeld and Session.State == "BATTLE" then
        Battle.DebugForceWin()
    end
    skipHeld = skip

    local defeated = Session.Run.defeated and Session.Run.defeated.boss == true
    if doorReveal then
        CheckpointPreview.Tick()
        doorReveal.Tick(defeated)
        return
    end
    if exitOpen ~= defeated then
        if defeated then Evo.SetStage(math.max(Evo.GetStage(), 1)) end
        SetExitOpen(defeated)
        if defeated then
            UI.ShowToast("Texture unlocked. The exit is open.", 4)
            print("[Stage01 Preview] Boss cleared, texture unlocked, exit opened")
        end
    end
end

function EndPlay()
    if doorReveal then CheckpointPreview.Uninstall() end
    if Battle.Flow.EnterField == EnterFieldAfterBattle then
        Battle.Flow.EnterField = originalEnterField
    end
    EnemyData.ENEMY_DB.boss = originalBoss
    EnemyData.ENCOUNTER_DB = originalEncounters
    Evo.ClearAlwaysOn("Enemy_Boss")
end
