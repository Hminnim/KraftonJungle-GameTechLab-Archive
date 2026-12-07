local Checkpoint = require("jrpg_checkpoint")
local CheckpointPreview = require("Test.stage_checkpoint_preview")
local Session = require("jrpg_session")
local UI = require("jrpg_ui")
local View = require("jrpg_evo_view")

local travelHeld = false
local previousState
local LevelName = "Test_C_Stage01_Checkpoint"
local Destination = "Test_C_Stage02_Checkpoint"
-- World-space half-height of Player's capsule in this scene.
local PlayerCapsuleHalfHeight = 0.96

function BeginPlay()
    CheckpointPreview.Install(LevelName, PlayerCapsuleHalfHeight, function()
        Session.Run.checkpointPreviewReady = true
    end)
    print("[STAGE-01] Checkpoint preview loaded. L defeats the party during battle.")
end

function Tick()
    CheckpointPreview.Tick()
    local state = Session.State
    if state ~= previousState then
        previousState = state
        if state == "FIELD" then
            View.SetFocus(nil, 0, 24)
            SetTopDownView({ Mix = View.TargetMix() })
        elseif state == "TITLE" or state == "INTRO_CUTSCENE" or state == "BOOT_SPLASH" then
            SetTopDownView({ Mix = 0 })
        end
    end

    local run = Session.Run
    if Session.State == "FIELD" and not run.checkpointPreviewReady then
        -- Start with a visible injury so restoring the snapshot differs from a full heal.
        local hero = run.party[1]
        hero.hp = math.min(hero.hp, math.max(1, math.floor(hero.maxHp / 2)))
        run.checkpointPreviewReady = true
        UI.ShowToast(string.format("1번 HP %d/%d | 전투 [L] 패배 | 필드 [N] 이동", hero.hp, hero.maxHp), 5.0)
    end

    local travelDown = IsInputKeyDown("N")
    if travelDown and not travelHeld and Session.State == "FIELD" and not Session.HelpOpen
        and Checkpoint.SaveStageTravel(Destination) then
        Checkpoint.SaveContinueProgress()
        OpenLevel(Destination)
    end
    travelHeld = travelDown
end

function EndPlay()
    CheckpointPreview.Uninstall()
end
