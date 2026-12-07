local Field = require("jrpg_field")
local Checkpoint = require("jrpg_checkpoint")
local Session = require("jrpg_session")
local Transfer = require("Test.stage_preview_transfer")
local UI = require("jrpg_ui")

function BeginPlay()
    Session.Actors.Player = GetPlayerPawn()
    Session.PlayerStartPos = GetActorByName("PlayerStart_Stage02").Location
    Session.ResetRunState()
    local restored
    if GetActorByName("Stage01TopDownCamera") then
        restored = Checkpoint.RestoreStageTravel("Test_C_Stage02_TopDown")
    else
        restored = Transfer.Restore()
    end
    Session.Run.zoneName = "Stage 2 Preview"
    Session.Run.objectiveText = restored and "Party and evolution carried over." or "No Stage 1 transfer received."
    UI.CreateWidgets()
    Field.Enter(false)
    for _, name in ipairs({ "BtnBossWarp", "BtnHelp", "CheckpointText" }) do
        UI.SetChildVisible(UI.W.FieldHUD, name, false)
    end
    UI.ShowToast(Session.Run.objectiveText, 5)
    print("[Stage02 Preview] " .. Session.Run.objectiveText)
end

function Tick(dt)
    Field.Tick(dt, {})
end

function EndPlay()
    UI.DestroyWidgets()
end
