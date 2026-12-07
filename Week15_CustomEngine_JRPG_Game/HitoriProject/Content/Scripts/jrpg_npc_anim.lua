-- JRPG Field NPC & Enemy Animation Graph (ASkeletalMeshActor)
local Anim = "Content/Models/UAL1_Standard/UAL1_Standard_Armature_"

local function BuildAnimGraph()
    local graph = obj:CreateAnimGraph()
    local isNpc = string.sub(obj.Name, 1, 4) == "NPC_"

    local idleSeq = graph:LoadSequence(
        isNpc and (Anim .. "Idle_Talking_Loop.anim.bin") or (Anim .. "Sword_Idle.anim.bin")
    )
    local deathSeq = graph:LoadSequence(Anim .. "Death01.anim.bin")

    local idlePlayer = graph:SequencePlayer(idleSeq, { Loop = true })
    local deathPlayer = graph:SequencePlayer(deathSeq, { Loop = false })

    local machine = graph:StateMachine()
    local sIdle = machine:AddState("Idle", idlePlayer)
    local sDefeated = machine:AddState("Defeated", deathPlayer)

    machine:AddTransition(sIdle, sDefeated, { Bool = "IsDefeated", Value = true })
    machine:AddTransition(sDefeated, sIdle, { Bool = "IsDefeated", Value = false })
    machine:SetInitialState(sIdle)

    graph:SetRoot(machine)
end

function BeginPlay()
    BuildAnimGraph()
end

function OnReload()
    BuildAnimGraph()
end
