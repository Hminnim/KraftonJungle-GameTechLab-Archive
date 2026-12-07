local BattleVFX = require("jrpg_evo_battlevfx")
local Evo = require("jrpg_evolution")
local Field = require("jrpg_field")
local Present = require("jrpg_present")
local Session = require("jrpg_session")
local UI = require("jrpg_ui")

local M = {}
local beforeReveal = {
    { speaker = "준원", line1 = "필드로 돌아왔네. 보스는 쓰러뜨렸어." },
    { speaker = "석원", line1 = "잠깐, 주변이 달라지고 있어." },
}

local westDoor, eastDoor, westPanel, eastPanel
local gate, wall, portal, pad, label
local phase = "waiting"
local wasInteractDown = false

local function SetDoorAngle(angle)
    westDoor.Rotation = FRotator(0, -angle, 0)
    eastDoor.Rotation = FRotator(0, angle, 0)
end

local function SetPortalEnabled(enabled)
    portal.CollisionMode = enabled and "QueryOnly" or "None"
    pad.Visible = enabled
    label.Visible = enabled
end

local function ResetDoor()
    phase = "waiting"
    SetDoorAngle(0)
    wall.Visible = true
    westPanel.Visible = false
    eastPanel.Visible = false
    SetPortalEnabled(false)
end

local function ShowRevealedDoor()
    wall.Visible = false
    westPanel.Visible = true
    eastPanel.Visible = true
end

local function ApplyTextureUnlock()
    local stage = math.max(1, Evo.GetStage())
    local evolutionTargets = BattleVFX.EvolutionTargets
    -- The stage-change callbacks run inside SetStage. Suppress the pillars for this reveal only.
    BattleVFX.EvolutionTargets = {}
    local ok, err = pcall(Evo.SetStage, stage)
    BattleVFX.EvolutionTargets = evolutionTargets
    if not ok then error(err, 0) end
end

function M.RestoreCheckpoint()
    ResetDoor()
    if Session.Run.defeated.boss then
        ShowRevealedDoor()
        phase = "ready"
    end
end

local function Tween(seconds, update)
    local elapsed = 0.0
    while elapsed < seconds do
        wait_frame()
        elapsed = elapsed + GetDeltaTime()
        local t = math.min(1, elapsed / seconds)
        update(t * t * (3 - 2 * t))
    end
end

local function Pan(from, to)
    Tween(0.65, function(t)
        SetTopDownView({ Focus = FVector(
            from.x + (to.x - from.x) * t,
            from.y + (to.y - from.y) * t,
            from.z + (to.z - from.z) * t) })
    end)
end

local function NearDoor()
    if phase ~= "ready" or Session.State ~= "FIELD" or Session.HelpOpen then return false end
    local player = Session.Actors.Player
    if not player or not player:IsValid() then return false end
    local pos = player.Location
    local center = gate.Location
    local dx, dy = pos.x - center.x, pos.y - center.y
    return dy > 0 and dx * dx + dy * dy <= 2.6 * 2.6
end

local function TryOpenDoor()
    if Session.InputLock > 0 or not NearDoor() then return false end
    phase = "opening"
    UI.SetChildVisible(UI.W.FieldHUD, "BtnInteract", false)
    StartCoroutine(function()
        Tween(0.70, function(t) SetDoorAngle(90 * t) end)
        SetPortalEnabled(true)
        phase = "open"
    end)
    return true
end

function M.OnBossReturn()
    if phase ~= "waiting" then return end
    phase = "revealing"
    Session.State = "NPC_DIALOGUE"
    UI.ShowOnlyScreen(nil)
    Session.LockedPlayerPos = Session.Actors.Player.Location
    local playerFocus = Session.LockedPlayerPos
    local doorFocus = gate.Location

    StartCoroutine(function()
        -- Give the field camera one frame before placing the dialogue over it.
        wait_frame()
        UI.StartDialogue(beforeReveal, false, function()
            UI.ShowOnlyScreen(nil)
            StartCoroutine(function()
                StartCameraFade(0, 1, 0.45, 1, 1, 1, true)
                wait(0.45)
                StartCameraFade(1, 1, 0.01, 1, 1, 1, true)
                wait_frame()
                -- Play the shared unlock story after the pan, without queuing it here.
                Present.BeginEvolutionReveal(1, { hideHud = false })
                ApplyTextureUnlock()
                Present.EndEvolutionReveal({ restoreHud = false, flushStory = false })
                UI.HideNoticeBanner()
                ShowRevealedDoor()
                StartCameraFade(1, 0, 0.55, 1, 1, 1, false)
                wait(0.55)
                Pan(playerFocus, doorFocus)
                Present.PlayStory("evolve_1", function()
                    StartCoroutine(function()
                        Pan(doorFocus, playerFocus)
                        SetTopDownView({ Focus = false })
                        phase = "ready"
                        Field.Enter(false)
                    end)
                end)
            end)
        end)
    end)
end

function M.Init(gateActor, portalActor)
    gate = gateActor
    westDoor = GetActorByName("Stage01_DoorWest")
    eastDoor = GetActorByName("Stage01_DoorEast")
    wall = gateActor:GetComponent("UStaticMeshComponent")
    westPanel = westDoor:GetComponent("DoorPanel")
    eastPanel = eastDoor:GetComponent("DoorPanel")
    -- The player sweeps visible meshes. Keep these out of the baked navigation geometry.
    wall.CollisionMode = "QueryOnly"
    westPanel.CollisionMode = "QueryOnly"
    eastPanel.CollisionMode = "QueryOnly"
    portal = portalActor:GetComponent("BoxComponent")
    pad = portalActor:GetComponent("PortalSurface")
    label = portalActor:GetComponent("PortalLabel")
    pad.CollisionMode = "None"
    pad:SetMaterialUnlit(0, true)
    ResetDoor()
    UI.BindButton(UI.W.FieldHUD, "BtnInteract", function()
        if not TryOpenDoor() and Session.State == "FIELD" and not Session.HelpOpen then
            Field.InteractCurrent()
        end
    end)
end

function M.Tick(defeated)
    local interactDown = IsInputKeyDown("F")
    local interactPressed = interactDown and not wasInteractDown
    wasInteractDown = interactDown

    if not defeated then
        if phase ~= "waiting" then ResetDoor() end
        return
    end
    if NearDoor() then
        UI.SetChildText(UI.W.FieldHUD, "InteractLabel", "[F] 문 밀기")
        UI.SetChildVisible(UI.W.FieldHUD, "BtnInteract", true)
        if interactPressed then TryOpenDoor() end
    end
end

return M
