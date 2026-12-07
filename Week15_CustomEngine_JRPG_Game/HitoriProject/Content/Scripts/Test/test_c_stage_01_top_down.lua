local Hero = require("jrpg_evo_hero")
local Look = require("jrpg_evo_look")
local Session = require("jrpg_session")
local UI = require("jrpg_ui")
local View = require("jrpg_evo_view")

local FieldYaw = 0.0
local FieldWidth = 24.0
local lastState
local PartyTexture = "Content/Models/HondaNSX/Textures/aluminiumfoil01.png"
local texturedMeshes = {}

local function ApplyPartyTexture(actor, hero)
    if not actor or not actor:IsValid() or not hero then return end
    local shape = actor:GetComponent(Hero.ShapeName)
    if not shape or not shape:IsValid() then return end
    local mesh = shape.StaticMesh
    if texturedMeshes[actor.UUID] == mesh then return end

    for slot = 0, shape:GetNumMaterials() - 1 do
        shape:SetMaterialTexture(slot, "BaseColorTexture", PartyTexture)
    end
    -- Look records the source texture and applies the Texture and Unlit gates immediately.
    Look.RescanComponent(actor, shape)
    local color = UI.GetHeroColor(hero.id)
    Look.SetColor(actor, shape, color[1], color[2], color[3])
    texturedMeshes[actor.UUID] = mesh
end

local function ApplyPartyTextures()
    local run = Session.Run
    if not run.party then return end
    ApplyPartyTexture(Session.Actors.Player, run.party[run.leaderIndex])
    for slot = 1, #Hero.Slots do
        ApplyPartyTexture(Session.Actors[Hero.Slots[slot]], run.party[slot])
    end
end

function BeginPlay()
    ApplyPartyTextures()
end

function Tick()
    -- This scene actor ticks after EvoDirector so a newly swapped mesh can be dressed this frame.
    ApplyPartyTextures()
    local state = Session.State
    if state == lastState then return end
    local returnedFromBattle = lastState == "BATTLE" and state == "NPC_DIALOGUE"
    lastState = state

    if state == "FIELD" or returnedFromBattle then
        View.SetFocus(nil, FieldYaw, FieldWidth)
        SetTopDownView({ Mix = View.TargetMix() })
    elseif state == "BOOT_SPLASH" or state == "TITLE" or state == "INTRO_CUTSCENE" then
        SetTopDownView({ Mix = 0 })
    end
end
