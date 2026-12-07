-- JRPG Field Player Animation Graph (AMyCharacter)
local Anim = "Content/Models/UAL1_Standard/UAL1_Standard_Armature_"

local function BuildAnimGraph()
    local graph = obj:CreateAnimGraph()
    local idle = graph:LoadSequence(Anim .. "Idle_Loop.anim.bin")
    local walk = graph:LoadSequence(Anim .. "Walk_Loop.anim.bin")
    local jog  = graph:LoadSequence(Anim .. "Jog_Fwd_Loop.anim.bin")
    local attack = graph:LoadSequence(Anim .. "Sword_Attack.anim.bin")
    local interact = graph:LoadSequence(Anim .. "Interact.anim.bin")
    local hit = graph:LoadSequence(Anim .. "Hit_Chest.anim.bin")

    local locomotion = graph:CreateBlendSpace()
    locomotion:AddSample(idle, 0)
    locomotion:AddSample(walk, 180)
    locomotion:AddSample(jog, 520)

    local locoPlayer = graph:BlendSpacePlayer(locomotion, "GroundSpeed")
    local attackPlayer = graph:SequencePlayer(attack, { Loop = false })
    local interactPlayer = graph:SequencePlayer(interact, { Loop = false })
    local hitPlayer = graph:SequencePlayer(hit, { Loop = false })

    local machine = graph:StateMachine()
    local sLoco = machine:AddState("Locomotion", locoPlayer)
    local sAttack = machine:AddState("Attack", attackPlayer, { OnExit = { Bool = "IsAttacking", Value = false } })
    local sInteract = machine:AddState("Interact", interactPlayer, { OnExit = { Bool = "IsInteracting", Value = false } })
    local sHit = machine:AddState("Hit", hitPlayer, { OnExit = { Bool = "IsHit", Value = false } })

    machine:AddTransition(sLoco, sAttack, { Bool = "IsAttacking" })
    machine:AddTransition(sAttack, sLoco, { Finished = true })
    machine:AddTransition(sLoco, sInteract, { Bool = "IsInteracting" })
    machine:AddTransition(sInteract, sLoco, { Finished = true })
    machine:AddTransition(nil, sHit, { Bool = "IsHit" }, { Priority = -1, Crossfade = 0.1 })
    machine:AddTransition(sHit, sLoco, { Finished = true })
    machine:SetInitialState(sLoco)

    graph:SetRoot(machine)
end

function BeginPlay()
    BuildAnimGraph()
end

function OnReload()
    BuildAnimGraph()
end
