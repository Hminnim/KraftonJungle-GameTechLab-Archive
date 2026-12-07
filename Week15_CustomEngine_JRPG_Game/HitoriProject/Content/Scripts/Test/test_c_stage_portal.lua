local Transfer = require("Test.stage_preview_transfer")
local Checkpoint = require("jrpg_checkpoint")

function OnBeginOverlap(other)
    local player = GetPlayerPawn()
    if not player or not other or other.UUID ~= player.UUID then return end
    if GetActorByName("Stage01TopDownCamera") then
        -- The native trigger queues travel after delivering this overlap to Lua.
        if Checkpoint.SaveStageTravel("Test_C_Stage02_TopDown") then
            Checkpoint.SaveContinueProgress()
        end
    else
        Transfer.Save()
    end
end
